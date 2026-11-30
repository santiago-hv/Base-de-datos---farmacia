import { crearRouter } from '../lib/rutas.js';
import { pool, transaccion, siguienteId, auditar } from '../db.js';
import { permitir } from '../lib/auth.js';
import { noEncontrado } from '../lib/errores.js';
import { texto, entero } from '../lib/validar.js';

const r = crearRouter();

const datos = (b) => ({
  nombre: texto(b.nombre, 'Nombre'),
  direccion: texto(b.direccion, 'Dirección'),
  telefono: texto(b.telefono, 'Teléfono', { max: 30 }),
  idciudad: entero(b.idciudad, 'Ciudad'),
});

r.get('/', async (req, res) => {
  const { rows } = await pool.query(
    `SELECT f.idfarmacia, f.nombre, f.direccion, f.telefono, f.idciudad, c.nombre AS ciudad,
            (SELECT COUNT(*)::int FROM empleado e WHERE e.idfarmacia = f.idfarmacia) AS empleados
       FROM farmacia f JOIN ciudad c ON c.idciudad = f.idciudad
      ORDER BY c.nombre, f.nombre`,
  );
  res.json(rows);
});

r.post('/', permitir('admin'), async (req, res) => {
  const d = datos(req.body);
  const fila = await transaccion(req.usuario, async (c) => {
    const id = await siguienteId(c, 'farmacia');
    const { rows } = await c.query(
      'INSERT INTO farmacia (idfarmacia, nombre, direccion, telefono, idciudad) VALUES ($1, $2, $3, $4, $5) RETURNING *',
      [id, d.nombre, d.direccion, d.telefono, d.idciudad],
    );
    await auditar(c, req.usuario, 'farmacia', 'INSERT', id, `Registro de la farmacia ${d.nombre}`);
    return rows[0];
  });
  res.status(201).json(fila);
});

r.put('/:id', permitir('admin'), async (req, res) => {
  const id = entero(req.params.id, 'ID');
  const d = datos(req.body);
  const fila = await transaccion(req.usuario, async (c) => {
    const { rows } = await c.query(
      'UPDATE farmacia SET nombre = $2, direccion = $3, telefono = $4, idciudad = $5 WHERE idfarmacia = $1 RETURNING *',
      [id, d.nombre, d.direccion, d.telefono, d.idciudad],
    );
    if (!rows[0]) throw noEncontrado('La farmacia');
    await auditar(c, req.usuario, 'farmacia', 'UPDATE', id, `Actualización de la farmacia ${d.nombre}`);
    return rows[0];
  });
  res.json(fila);
});

r.delete('/:id', permitir('admin'), async (req, res) => {
  const id = entero(req.params.id, 'ID');
  await transaccion(req.usuario, async (c) => {
    const { rowCount } = await c.query('DELETE FROM farmacia WHERE idfarmacia = $1', [id]);
    if (!rowCount) throw noEncontrado('La farmacia');
    await auditar(c, req.usuario, 'farmacia', 'DELETE', id, 'Eliminación de una farmacia');
  });
  res.json({ ok: true });
});

export default r;
