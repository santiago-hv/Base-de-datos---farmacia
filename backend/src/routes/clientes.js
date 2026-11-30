import { crearRouter } from '../lib/rutas.js';
import { pool, transaccion, siguienteId, auditar } from '../db.js';
import { permitir } from '../lib/auth.js';
import { noEncontrado } from '../lib/errores.js';
import { texto, entero, telefono } from '../lib/validar.js';

const r = crearRouter();

const datos = (b) => ({
  nombre: texto(b.nombre, 'Nombres'),
  apellido: texto(b.apellido, 'Apellidos'),
  telefono: telefono(b.telefono),
  direccion: texto(b.direccion, 'Dirección', { requerido: false }),
  ci: texto(b.ci, 'CI', { max: 20 }),
  nit: texto(b.nit, 'NIT', { requerido: false, max: 20 }),
});

r.get('/', async (req, res) => {
  const buscar = `%${(req.query.buscar || '').trim()}%`;
  const { rows } = await pool.query(
    `SELECT c.idcliente, c.nombre, c.apellido, c.telefono, c.direccion, c.ci, c.nit,
            (SELECT COUNT(*)::int FROM venta v WHERE v.idcliente = c.idcliente) AS compras
       FROM cliente c
      WHERE c.nombre ILIKE $1 OR c.apellido ILIKE $1 OR (c.nombre || ' ' || c.apellido) ILIKE $1 OR c.ci ILIKE $1
      ORDER BY c.apellido, c.nombre`,
    [buscar],
  );
  res.json(rows);
});

// Cualquier rol puede registrar o corregir un cliente (el cajero lo hace al vender)
r.post('/', async (req, res) => {
  const d = datos(req.body);
  const fila = await transaccion(req.usuario, async (c) => {
    const id = await siguienteId(c, 'cliente');
    const { rows } = await c.query(
      `INSERT INTO cliente (idcliente, nombre, apellido, telefono, direccion, ci, nit)
       VALUES ($1, $2, $3, $4, $5, $6, $7) RETURNING *`,
      [id, d.nombre, d.apellido, d.telefono, d.direccion, d.ci, d.nit],
    );
    await auditar(c, req.usuario, 'cliente', 'INSERT', id, `Registro del cliente ${d.nombre} ${d.apellido}`);
    return { ...rows[0], compras: 0 };
  });
  res.status(201).json(fila);
});

r.put('/:id', async (req, res) => {
  const id = entero(req.params.id, 'ID');
  const d = datos(req.body);
  const fila = await transaccion(req.usuario, async (c) => {
    const { rows } = await c.query(
      `UPDATE cliente SET nombre = $2, apellido = $3, telefono = $4, direccion = $5, ci = $6, nit = $7
        WHERE idcliente = $1 RETURNING *`,
      [id, d.nombre, d.apellido, d.telefono, d.direccion, d.ci, d.nit],
    );
    if (!rows[0]) throw noEncontrado('El cliente');
    await auditar(c, req.usuario, 'cliente', 'UPDATE', id, `Actualización del cliente ${d.nombre} ${d.apellido}`);
    return rows[0];
  });
  res.json(fila);
});

// Un cliente con compras no se puede eliminar: la clave foránea de venta lo impide.
r.delete('/:id', permitir('admin'), async (req, res) => {
  const id = entero(req.params.id, 'ID');
  await transaccion(req.usuario, async (c) => {
    const { rowCount } = await c.query('DELETE FROM cliente WHERE idcliente = $1', [id]);
    if (!rowCount) throw noEncontrado('El cliente');
    await auditar(c, req.usuario, 'cliente', 'DELETE', id, 'Eliminación de un cliente');
  });
  res.json({ ok: true });
});

export default r;
