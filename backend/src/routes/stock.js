import { crearRouter } from '../lib/rutas.js';
import { pool, transaccion, auditar } from '../db.js';
import { permitir, farmaciaDe, exigirFarmacia } from '../lib/auth.js';
import { noEncontrado, invalido } from '../lib/errores.js';
import { entero, fecha } from '../lib/validar.js';

const r = crearRouter();

/** Existencias por lote. El administrador elige la farmacia; los demás ven la suya. */
r.get('/', async (req, res) => {
  const farmacia = farmaciaDe(req, req.query.farmacia);
  if (!farmacia) throw invalido('Elige una farmacia.');
  const buscar = `%${(req.query.buscar || '').trim()}%`;
  const soloBajos = req.query.bajos === '1';
  const { rows } = await pool.query(
    `SELECT s.idfarmacia, s.idproducto, p.codigo, p.nombre AS producto, c.nombre AS categoria,
            s.fechavencimiento, s.cantidad, s.stockminimo, s.fechaactualizacion,
            (s.cantidad < s.stockminimo) AS bajominimo,
            (s.fechavencimiento < CURRENT_DATE) AS vencido
       FROM stock_existencia s
       JOIN producto p ON p.idproducto = s.idproducto
       JOIN categoria c ON c.idcategoria = p.idcategoria
      WHERE s.idfarmacia = $1 AND (p.nombre ILIKE $2 OR p.codigo ILIKE $2)
        AND (NOT $3 OR s.cantidad < s.stockminimo)
      ORDER BY p.nombre, s.fechavencimiento`,
    [farmacia, buscar, soloBajos],
  );
  res.json(rows);
});

// Registrar un lote nuevo (llega mercadería con otra fecha de vencimiento)
r.post('/', permitir('admin', 'encargado'), async (req, res) => {
  const idfarmacia = entero(req.body.idfarmacia, 'Farmacia');
  exigirFarmacia(req, idfarmacia);
  const idproducto = entero(req.body.idproducto, 'Producto');
  const fechavencimiento = fecha(req.body.fechavencimiento, 'Fecha de vencimiento');
  const cantidad = entero(req.body.cantidad, 'Cantidad', { min: 0 });
  const stockminimo = entero(req.body.stockminimo, 'Stock mínimo', { min: 0 });
  const fila = await transaccion(req.usuario, async (c) => {
    const { rows } = await c.query(
      `INSERT INTO stock_existencia (idfarmacia, idproducto, fechavencimiento, cantidad, stockminimo, fechaactualizacion)
       VALUES ($1, $2, $3, $4, $5, CURRENT_DATE) RETURNING *`,
      [idfarmacia, idproducto, fechavencimiento, cantidad, stockminimo],
    );
    await auditar(c, req.usuario, 'stock_existencia', 'INSERT', idproducto, `Lote nuevo (vence ${fechavencimiento}) de ${cantidad} unidades en farmacia ${idfarmacia}`);
    return rows[0];
  });
  res.status(201).json(fila);
});

// Ajustar la cantidad o el mínimo de un lote. El cambio de cantidad lo registra trg_bitacora_cambio_stock.
r.put('/:idFarmacia/:idProducto/:fechaVencimiento', permitir('admin', 'encargado'), async (req, res) => {
  const idfarmacia = entero(req.params.idFarmacia, 'Farmacia');
  exigirFarmacia(req, idfarmacia);
  const idproducto = entero(req.params.idProducto, 'Producto');
  const fv = fecha(req.params.fechaVencimiento, 'Fecha de vencimiento');
  const cantidad = entero(req.body.cantidad, 'Cantidad', { min: 0 });
  const stockminimo = entero(req.body.stockminimo, 'Stock mínimo', { min: 0 });
  const fila = await transaccion(req.usuario, async (c) => {
    const { rows } = await c.query(
      `UPDATE stock_existencia SET cantidad = $4, stockminimo = $5, fechaactualizacion = CURRENT_DATE
        WHERE idfarmacia = $1 AND idproducto = $2 AND fechavencimiento = $3 RETURNING *`,
      [idfarmacia, idproducto, fv, cantidad, stockminimo],
    );
    if (!rows[0]) throw noEncontrado('El lote');
    await auditar(c, req.usuario, 'stock_existencia', 'UPDATE', idproducto, `Ajuste del lote que vence ${fv} en farmacia ${idfarmacia}`);
    return rows[0];
  });
  res.json(fila);
});

export default r;
