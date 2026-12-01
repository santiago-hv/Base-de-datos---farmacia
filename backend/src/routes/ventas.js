import { crearRouter } from '../lib/rutas.js';
import { pool, transaccion, siguienteId, auditar } from '../db.js';
import { permitir, farmaciaDe, exigirFarmacia } from '../lib/auth.js';
import { noEncontrado, invalido, ErrorApp } from '../lib/errores.js';
import { entero, fecha } from '../lib/validar.js';

const r = crearRouter();

// Descuento vigente de un producto en la ciudad de una farmacia, en una fecha (el mayor, si hay varios)
const DESCUENTO_VIGENTE = `
  COALESCE((SELECT MAX(d.porcentaje)
              FROM descuento_producto dp
              JOIN descuento d ON d.iddescuento = dp.iddescuento
              JOIN farmacia fx ON fx.idciudad = dp.idciudad
             WHERE fx.idfarmacia = $1 AND dp.idproducto = p.idproducto
               AND $2::date BETWEEN dp.fechainicio AND COALESCE(dp.fechafin, $2::date)), 0)`;

// Fecha de hoy según el servidor de PostgreSQL (evita desfases de zona horaria)
const fechaHoy = async (c) => (await c.query('SELECT CURRENT_DATE::text AS d')).rows[0].d;

/** Productos que se pueden vender en una farmacia: precio, stock total y descuento vigente hoy. */
r.get('/productos', async (req, res) => {
  const farmacia = farmaciaDe(req, req.query.farmacia);
  if (!farmacia) throw invalido('Elige una farmacia.');
  const buscar = `%${(req.query.buscar || '').trim()}%`;
  const hoy = await fechaHoy(pool);
  const { rows } = await pool.query(
    `SELECT p.idproducto, p.codigo, p.nombre, p.precioventa, c.nombre AS categoria,
            COALESCE((SELECT SUM(s.cantidad) FROM stock_existencia s
                       WHERE s.idfarmacia = $1 AND s.idproducto = p.idproducto), 0)::int AS stock,
            COALESCE((SELECT MIN(s.stockminimo) FROM stock_existencia s
                       WHERE s.idfarmacia = $1 AND s.idproducto = p.idproducto), 0)::int AS stockminimo,
            ${DESCUENTO_VIGENTE} AS descuento
       FROM producto p JOIN categoria c ON c.idcategoria = p.idcategoria
      WHERE p.nombre ILIKE $3 OR p.codigo ILIKE $3
      ORDER BY p.nombre`,
    [farmacia, hoy, buscar],
  );
  res.json(rows);
});

/** Historial con filtros por farmacia, fechas, empleado y cliente. */
r.get('/', async (req, res) => {
  const farmacia = farmaciaDe(req, req.query.farmacia);
  const desde = fecha(req.query.desde, 'Desde', { requerido: false });
  const hasta = fecha(req.query.hasta, 'Hasta', { requerido: false });
  const empleado = req.query.empleado ? entero(req.query.empleado, 'Empleado') : null;
  const cliente = req.query.cliente ? entero(req.query.cliente, 'Cliente') : null;
  const limite = Math.min(entero(req.query.limite || 300, 'Límite', { min: 1 }), 2000);
  const { rows } = await pool.query(
    `SELECT v.idventa, v.fecha, v.idfarmacia, f.nombre AS farmacia, v.idempleado, e.nombre AS empleado,
            v.idcliente, NULLIF(TRIM(COALESCE(cl.nombre, '') || ' ' || COALESCE(cl.apellido, '')), '') AS cliente,
            COUNT(dv.idproducto)::int AS productos,
            COALESCE(SUM(dv.cantidad), 0)::int AS unidades,
            COALESCE(SUM(dv.descuentoaplicado), 0) AS descuento,
            COALESCE(SUM(dv.subtotal), 0) AS total
       FROM venta v
       JOIN farmacia f ON f.idfarmacia = v.idfarmacia
       JOIN empleado e ON e.idempleado = v.idempleado
       LEFT JOIN cliente cl ON cl.idcliente = v.idcliente
       LEFT JOIN detalle_venta dv ON dv.idventa = v.idventa
      WHERE ($1::int IS NULL OR v.idfarmacia = $1)
        AND ($2::date IS NULL OR v.fecha >= $2)
        AND ($3::date IS NULL OR v.fecha <= $3)
        AND ($4::int IS NULL OR v.idempleado = $4)
        AND ($5::int IS NULL OR v.idcliente = $5)
      GROUP BY v.idventa, f.nombre, e.nombre, cl.nombre, cl.apellido
      ORDER BY v.fecha DESC, v.idventa DESC
      LIMIT $6`,
    [farmacia, desde, hasta, empleado, cliente, limite],
  );
  res.json(rows);
});

/** Detalle de una venta. */
r.get('/:id', async (req, res) => {
  const id = entero(req.params.id, 'ID');
  const { rows } = await pool.query(
    `SELECT v.idventa, v.fecha, v.idfarmacia, f.nombre AS farmacia, c.nombre AS ciudad,
            v.idempleado, e.nombre AS empleado, v.idcliente,
            NULLIF(TRIM(COALESCE(cl.nombre, '') || ' ' || COALESCE(cl.apellido, '')), '') AS cliente, cl.ci, cl.nit
       FROM venta v
       JOIN farmacia f ON f.idfarmacia = v.idfarmacia
       JOIN ciudad c ON c.idciudad = f.idciudad
       JOIN empleado e ON e.idempleado = v.idempleado
       LEFT JOIN cliente cl ON cl.idcliente = v.idcliente
      WHERE v.idventa = $1`,
    [id],
  );
  const venta = rows[0];
  if (!venta) throw noEncontrado('La venta');
  exigirFarmacia(req, venta.idfarmacia);
  const det = await pool.query(
    `SELECT dv.idproducto, p.codigo, p.nombre, dv.cantidad, dv.precioventa, dv.descuentoaplicado, dv.subtotal
       FROM detalle_venta dv JOIN producto p ON p.idproducto = dv.idproducto
      WHERE dv.idventa = $1 ORDER BY p.nombre`,
    [id],
  );
  const total = det.rows.reduce((s, d) => s + Number(d.subtotal), 0);
  res.json({ ...venta, detalles: det.rows, total: Math.round(total * 100) / 100 });
});

/**
 * Registrar una venta con sus detalles en UNA transacción.
 * El backend solo inserta: los triggers validan el stock (trg_control_stock_ventas),
 * lo descuentan por lotes (trg_actualizar_inventario) y llenan las bitácoras.
 * Si un producto no tiene stock suficiente, el trigger lanza el error y se deshace toda la venta.
 * Atiende siempre el empleado de la cuenta con la que se ingresó: se ignora cualquier idempleado
 * del cuerpo. Por eso solo venden encargados y cajeros (el administrador no es un empleado).
 */
r.post('/', permitir('encargado', 'cajero'), async (req, res) => {
  const idfarmacia = entero(req.body.idfarmacia ?? req.usuario.idfarmacia, 'Farmacia');
  exigirFarmacia(req, idfarmacia);
  const idempleado = req.usuario.idempleado;
  const idcliente = req.body.idcliente ? entero(req.body.idcliente, 'Cliente') : null;
  const detalles = Array.isArray(req.body.detalles) ? req.body.detalles : [];
  if (!detalles.length) throw invalido('Agrega al menos un producto a la venta.');
  const items = detalles.map((d) => ({
    idproducto: entero(d.idproducto, 'Producto'),
    cantidad: entero(d.cantidad, 'Cantidad', { min: 1 }),
  }));
  if (new Set(items.map((i) => i.idproducto)).size !== items.length) throw invalido('Un producto aparece dos veces en la venta.');

  const venta = await transaccion(req.usuario, async (c) => {
    const hoy = await fechaHoy(c);
    const emp = await c.query('SELECT idfarmacia FROM empleado WHERE idempleado = $1', [idempleado]);
    // La sesión guarda la farmacia del momento del ingreso: si el empleado cambió de farmacia o se borró, se detecta aquí
    if (!emp.rows[0]) throw invalido('Tu usuario ya no está asociado a un empleado. Pide al administrador que lo revise.');
    if (emp.rows[0].idfarmacia !== idfarmacia) throw invalido('Ya no trabajas en esta farmacia. Vuelve a ingresar.');

    const idventa = await siguienteId(c, 'venta');
    await c.query(
      'INSERT INTO venta (idventa, fecha, idfarmacia, idempleado, idcliente) VALUES ($1, $2, $3, $4, $5)',
      [idventa, hoy, idfarmacia, idempleado, idcliente],
    );

    let total = 0;
    for (const it of items) {
      const { rows } = await c.query(
        `SELECT p.nombre, p.precioventa, ${DESCUENTO_VIGENTE} AS descuento FROM producto p WHERE p.idproducto = $3`,
        [idfarmacia, hoy, it.idproducto],
      );
      const p = rows[0];
      if (!p) throw invalido('Uno de los productos no existe.');
      const bruto = Math.round(Number(p.precioventa) * it.cantidad * 100) / 100;
      const descuento = Math.round(bruto * Number(p.descuento)) / 100;
      const subtotal = Math.round((bruto - descuento) * 100) / 100;
      try {
        await c.query(
          `INSERT INTO detalle_venta (idventa, idproducto, cantidad, precioventa, descuentoaplicado, subtotal)
           VALUES ($1, $2, $3, $4, $5, $6)`,
          [idventa, it.idproducto, it.cantidad, p.precioventa, descuento, subtotal],
        );
      } catch (e) {
        if (e.code === 'P0001') throw new ErrorApp(400, `${p.nombre}: ${e.message}`);
        throw e;
      }
      total += subtotal;
    }
    await auditar(c, req.usuario, 'venta', 'INSERT', idventa, `Registro de la venta ${idventa} en farmacia ${idfarmacia}`);
    return { idventa, total: Math.round(total * 100) / 100 };
  });
  res.status(201).json(venta);
});

export default r;
