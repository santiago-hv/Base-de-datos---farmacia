import { crearRouter } from '../lib/rutas.js';
import { pool, transaccion, siguienteId, auditar } from '../db.js';
import { permitir, farmaciaDe } from '../lib/auth.js';
import { noEncontrado } from '../lib/errores.js';
import { texto, entero, fecha, telefono } from '../lib/validar.js';

const r = crearRouter();

const datos = (b) => ({
  nombre: texto(b.nombre, 'Nombre'),
  direccion: texto(b.direccion, 'Dirección', { requerido: false }),
  fechanacimiento: fecha(b.fechanacimiento, 'Fecha de nacimiento', { requerido: false }),
  telefono: telefono(b.telefono),
  titulo: texto(b.titulo, 'Título', { requerido: false }),
  fechaingreso: fecha(b.fechaingreso, 'Fecha de ingreso'),
  idfarmacia: entero(b.idfarmacia, 'Farmacia'),
  idcargo: entero(b.idcargo, 'Cargo'),
});

// Lista (el cajero y el encargado ven solo los de su farmacia; el cajero la usa para filtrar el historial de ventas)
r.get('/', async (req, res) => {
  const farmacia = farmaciaDe(req, req.query.farmacia);
  const buscar = `%${(req.query.buscar || '').trim()}%`;
  const { rows } = await pool.query(
    `SELECT e.idempleado, e.nombre, e.direccion, e.fechanacimiento, e.telefono, e.titulo, e.fechaingreso,
            e.idfarmacia, f.nombre AS farmacia, e.idcargo, c.nombre AS cargo, c.sueldobase
       FROM empleado e
       JOIN farmacia f ON f.idfarmacia = e.idfarmacia
       JOIN cargo c ON c.idcargo = e.idcargo
      WHERE ($1::int IS NULL OR e.idfarmacia = $1) AND e.nombre ILIKE $2
      ORDER BY f.idfarmacia, c.idcargo, e.nombre`,
    [farmacia, buscar],
  );
  res.json(rows);
});

r.post('/', permitir('admin'), async (req, res) => {
  const d = datos(req.body);
  const fila = await transaccion(req.usuario, async (c) => {
    const id = await siguienteId(c, 'empleado');
    const { rows } = await c.query(
      `INSERT INTO empleado (idempleado, nombre, direccion, fechanacimiento, telefono, titulo, fechaingreso, idfarmacia, idcargo)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING *`,
      [id, d.nombre, d.direccion, d.fechanacimiento, d.telefono, d.titulo, d.fechaingreso, d.idfarmacia, d.idcargo],
    );
    await auditar(c, req.usuario, 'empleado', 'INSERT', id, `Registro del empleado ${d.nombre}`);
    return rows[0];
  });
  res.status(201).json(fila);
});

r.put('/:id', permitir('admin'), async (req, res) => {
  const id = entero(req.params.id, 'ID');
  const d = datos(req.body);
  const fila = await transaccion(req.usuario, async (c) => {
    const { rows } = await c.query(
      `UPDATE empleado SET nombre = $2, direccion = $3, fechanacimiento = $4, telefono = $5, titulo = $6,
              fechaingreso = $7, idfarmacia = $8, idcargo = $9
        WHERE idempleado = $1 RETURNING *`,
      [id, d.nombre, d.direccion, d.fechanacimiento, d.telefono, d.titulo, d.fechaingreso, d.idfarmacia, d.idcargo],
    );
    if (!rows[0]) throw noEncontrado('El empleado');
    await auditar(c, req.usuario, 'empleado', 'UPDATE', id, `Actualización del empleado ${d.nombre}`);
    return rows[0];
  });
  res.json(fila);
});

r.delete('/:id', permitir('admin'), async (req, res) => {
  const id = entero(req.params.id, 'ID');
  await transaccion(req.usuario, async (c) => {
    const { rowCount } = await c.query('DELETE FROM empleado WHERE idempleado = $1', [id]);
    if (!rowCount) throw noEncontrado('El empleado');
    await auditar(c, req.usuario, 'empleado', 'DELETE', id, 'Eliminación de un empleado');
  });
  res.json({ ok: true });
});

export default r;
