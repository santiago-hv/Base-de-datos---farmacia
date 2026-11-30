import { crearRouter } from '../lib/rutas.js';
import { pool, transaccion, siguienteId, auditar } from '../db.js';
import { permitir } from '../lib/auth.js';
import { noEncontrado } from '../lib/errores.js';
import { texto, entero, decimal, fecha } from '../lib/validar.js';

const r = crearRouter();

// ---------- Descuentos (promociones) ----------
r.get('/', async (req, res) => {
  const { rows } = await pool.query(
    `SELECT d.iddescuento, d.descripcion, d.porcentaje,
            COUNT(dp.idproducto)::int AS asignaciones,
            COUNT(dp.idproducto) FILTER (WHERE CURRENT_DATE BETWEEN dp.fechainicio AND COALESCE(dp.fechafin, CURRENT_DATE))::int AS vigentes,
            MIN(dp.fechainicio) AS desde, MAX(dp.fechafin) AS hasta
       FROM descuento d LEFT JOIN descuento_producto dp ON dp.iddescuento = d.iddescuento
      GROUP BY d.iddescuento ORDER BY d.iddescuento`,
  );
  res.json(rows);
});

const datos = (b) => ({
  descripcion: texto(b.descripcion, 'Descripción'),
  porcentaje: decimal(b.porcentaje, 'Porcentaje', { min: 0.01, max: 100 }),
});

r.post('/', permitir('admin'), async (req, res) => {
  const d = datos(req.body);
  const fila = await transaccion(req.usuario, async (c) => {
    const id = await siguienteId(c, 'descuento');
    const { rows } = await c.query('INSERT INTO descuento (iddescuento, descripcion, porcentaje) VALUES ($1, $2, $3) RETURNING *', [id, d.descripcion, d.porcentaje]);
    await auditar(c, req.usuario, 'descuento', 'INSERT', id, `Registro del descuento ${d.descripcion}`);
    return rows[0];
  });
  res.status(201).json(fila);
});

r.put('/:id', permitir('admin'), async (req, res) => {
  const id = entero(req.params.id, 'ID');
  const d = datos(req.body);
  const fila = await transaccion(req.usuario, async (c) => {
    const { rows } = await c.query('UPDATE descuento SET descripcion = $2, porcentaje = $3 WHERE iddescuento = $1 RETURNING *', [id, d.descripcion, d.porcentaje]);
    if (!rows[0]) throw noEncontrado('El descuento');
    await auditar(c, req.usuario, 'descuento', 'UPDATE', id, `Actualización del descuento ${d.descripcion}`);
    return rows[0];
  });
  res.json(fila);
});

r.delete('/:id', permitir('admin'), async (req, res) => {
  const id = entero(req.params.id, 'ID');
  await transaccion(req.usuario, async (c) => {
    const { rowCount } = await c.query('DELETE FROM descuento WHERE iddescuento = $1', [id]);
    if (!rowCount) throw noEncontrado('El descuento');
    await auditar(c, req.usuario, 'descuento', 'DELETE', id, 'Eliminación de un descuento');
  });
  res.json({ ok: true });
});

// ---------- Productos de un descuento (descuento_producto) ----------
r.get('/:id/productos', async (req, res) => {
  const id = entero(req.params.id, 'ID');
  const { rows } = await pool.query(
    `SELECT dp.iddescuento, dp.idproducto, p.codigo, p.nombre AS producto, dp.idciudad, c.nombre AS ciudad,
            dp.fechainicio, dp.fechafin,
            (CURRENT_DATE BETWEEN dp.fechainicio AND COALESCE(dp.fechafin, CURRENT_DATE)) AS vigente
       FROM descuento_producto dp
       JOIN producto p ON p.idproducto = dp.idproducto
       JOIN ciudad c ON c.idciudad = dp.idciudad
      WHERE dp.iddescuento = $1
      ORDER BY dp.fechainicio DESC, c.nombre, p.nombre`,
    [id],
  );
  res.json(rows);
});

// La fecha final anterior a la inicial la rechaza el trigger trg_fecha_descuento.
r.post('/:id/productos', permitir('admin'), async (req, res) => {
  const iddescuento = entero(req.params.id, 'Descuento');
  const idproducto = entero(req.body.idproducto, 'Producto');
  const idciudad = entero(req.body.idciudad, 'Ciudad');
  const fechainicio = fecha(req.body.fechainicio, 'Desde');
  const fechafin = fecha(req.body.fechafin, 'Hasta', { requerido: false });
  const fila = await transaccion(req.usuario, async (c) => {
    const { rows } = await c.query(
      `INSERT INTO descuento_producto (iddescuento, idproducto, idciudad, fechainicio, fechafin)
       VALUES ($1, $2, $3, $4, $5) RETURNING *`,
      [iddescuento, idproducto, idciudad, fechainicio, fechafin],
    );
    await auditar(c, req.usuario, 'descuento_producto', 'INSERT', iddescuento, `Producto ${idproducto} en ciudad ${idciudad} desde ${fechainicio}`);
    return rows[0];
  });
  res.status(201).json(fila);
});

r.put('/:id/productos/:idProducto/:idCiudad/:fechaInicio', permitir('admin'), async (req, res) => {
  const iddescuento = entero(req.params.id, 'Descuento');
  const idproducto = entero(req.params.idProducto, 'Producto');
  const idciudad = entero(req.params.idCiudad, 'Ciudad');
  const fechainicio = fecha(req.params.fechaInicio, 'Desde');
  const fechafin = fecha(req.body.fechafin, 'Hasta', { requerido: false });
  const fila = await transaccion(req.usuario, async (c) => {
    const { rows } = await c.query(
      `UPDATE descuento_producto SET fechafin = $5
        WHERE iddescuento = $1 AND idproducto = $2 AND idciudad = $3 AND fechainicio = $4 RETURNING *`,
      [iddescuento, idproducto, idciudad, fechainicio, fechafin],
    );
    if (!rows[0]) throw noEncontrado('La asignación del descuento');
    await auditar(c, req.usuario, 'descuento_producto', 'UPDATE', iddescuento, `Vigencia del producto ${idproducto} cambiada hasta ${fechafin ?? 'sin fecha'}`);
    return rows[0];
  });
  res.json(fila);
});

r.delete('/:id/productos/:idProducto/:idCiudad/:fechaInicio', permitir('admin'), async (req, res) => {
  const iddescuento = entero(req.params.id, 'Descuento');
  const idproducto = entero(req.params.idProducto, 'Producto');
  const idciudad = entero(req.params.idCiudad, 'Ciudad');
  const fechainicio = fecha(req.params.fechaInicio, 'Desde');
  await transaccion(req.usuario, async (c) => {
    const { rowCount } = await c.query(
      'DELETE FROM descuento_producto WHERE iddescuento = $1 AND idproducto = $2 AND idciudad = $3 AND fechainicio = $4',
      [iddescuento, idproducto, idciudad, fechainicio],
    );
    if (!rowCount) throw noEncontrado('La asignación del descuento');
    await auditar(c, req.usuario, 'descuento_producto', 'DELETE', iddescuento, `Producto ${idproducto} quitado del descuento`);
  });
  res.json({ ok: true });
});

export default r;
