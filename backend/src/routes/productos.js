import { crearRouter } from '../lib/rutas.js';
import { pool, transaccion, siguienteId, auditar } from '../db.js';
import { permitir } from '../lib/auth.js';
import { noEncontrado } from '../lib/errores.js';
import { texto, entero, decimal } from '../lib/validar.js';

const r = crearRouter();

// El precio de venta lo valida el trigger trg_validar_precio_venta (debe ser mayor a 0);
// aquí solo se exige que sea un número.
export const datosProducto = (b) => ({
  codigo: texto(b.codigo, 'Código', { max: 20 }),
  nombre: texto(b.nombre, 'Nombre'),
  descripcion: texto(b.descripcion, 'Descripción', { requerido: false, max: 300 }),
  preciocompra: decimal(b.preciocompra, 'Precio de compra', { min: 0 }),
  precioventa: decimal(b.precioventa, 'Precio de venta', { requerido: false }),
  idcategoria: entero(b.idcategoria, 'Categoría'),
  idpresentacion: entero(b.idpresentacion, 'Presentación'),
});

r.get('/', async (req, res) => {
  const buscar = `%${(req.query.buscar || '').trim()}%`;
  const categoria = req.query.categoria ? entero(req.query.categoria, 'Categoría') : null;
  const { rows } = await pool.query(
    `SELECT p.idproducto, p.codigo, p.nombre, p.descripcion, p.preciocompra, p.precioventa,
            p.idcategoria, c.nombre AS categoria, p.idpresentacion, pr.descripcion AS presentacion,
            (m.idproducto IS NOT NULL) AS esmedicamento
       FROM producto p
       JOIN categoria c ON c.idcategoria = p.idcategoria
       JOIN presentacion pr ON pr.idpresentacion = p.idpresentacion
       LEFT JOIN medicamento m ON m.idproducto = p.idproducto
      WHERE (p.nombre ILIKE $1 OR p.codigo ILIKE $1) AND ($2::int IS NULL OR p.idcategoria = $2)
      ORDER BY p.codigo`,
    [buscar, categoria],
  );
  res.json(rows);
});

r.post('/', permitir('admin', 'encargado'), async (req, res) => {
  const d = datosProducto(req.body);
  const fila = await transaccion(req.usuario, async (c) => {
    const id = await siguienteId(c, 'producto');
    const { rows } = await c.query(
      `INSERT INTO producto (idproducto, codigo, nombre, descripcion, preciocompra, precioventa, idcategoria, idpresentacion)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING *`,
      [id, d.codigo, d.nombre, d.descripcion, d.preciocompra, d.precioventa, d.idcategoria, d.idpresentacion],
    );
    await auditar(c, req.usuario, 'producto', 'INSERT', id, `Registro del producto ${d.nombre}`);
    return rows[0];
  });
  res.status(201).json(fila);
});

r.put('/:id', permitir('admin', 'encargado'), async (req, res) => {
  const id = entero(req.params.id, 'ID');
  const d = datosProducto(req.body);
  const fila = await transaccion(req.usuario, async (c) => {
    const { rows } = await c.query(
      `UPDATE producto SET codigo = $2, nombre = $3, descripcion = $4, preciocompra = $5, precioventa = $6,
              idcategoria = $7, idpresentacion = $8
        WHERE idproducto = $1 RETURNING *`,
      [id, d.codigo, d.nombre, d.descripcion, d.preciocompra, d.precioventa, d.idcategoria, d.idpresentacion],
    );
    if (!rows[0]) throw noEncontrado('El producto');
    await auditar(c, req.usuario, 'producto', 'UPDATE', id, `Actualización del producto ${d.nombre}`);
    return rows[0];
  });
  res.json(fila);
});

r.delete('/:id', permitir('admin', 'encargado'), async (req, res) => {
  const id = entero(req.params.id, 'ID');
  await transaccion(req.usuario, async (c) => {
    const { rowCount } = await c.query('DELETE FROM producto WHERE idproducto = $1', [id]);
    if (!rowCount) throw noEncontrado('El producto');
    await auditar(c, req.usuario, 'producto', 'DELETE', id, 'Eliminación de un producto');
  });
  res.json({ ok: true });
});

export default r;
