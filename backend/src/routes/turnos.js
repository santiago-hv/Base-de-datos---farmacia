import { crearRouter } from '../lib/rutas.js';
import { pool, transaccion, auditar } from '../db.js';
import { permitir, farmaciaDe } from '../lib/auth.js';
import { noEncontrado, invalido } from '../lib/errores.js';
import { entero, fecha } from '../lib/validar.js';

const r = crearRouter();

/**
 * Asignaciones de turno (empleado_turno).
 * Filtros: farmacia, empleado, turno y un periodo (desde/hasta): aparece toda
 * asignación que se cruce con ese periodo. Así se responde "qué empleados
 * trabajaron en una farmacia, turno y periodo".
 */
r.get('/', permitir('admin', 'encargado'), async (req, res) => {
  const farmacia = farmaciaDe(req, req.query.farmacia);
  const empleado = req.query.empleado ? entero(req.query.empleado, 'Empleado') : null;
  const turno = req.query.turno ? entero(req.query.turno, 'Turno') : null;
  const desde = fecha(req.query.desde, 'Desde', { requerido: false });
  const hasta = fecha(req.query.hasta, 'Hasta', { requerido: false });
  const { rows } = await pool.query(
    `SELECT et.idempleado, e.nombre AS empleado, e.idfarmacia, f.nombre AS farmacia,
            et.idturno, t.nombre AS turno, to_char(t.horainicio, 'HH24:MI') AS horainicio, to_char(t.horafin, 'HH24:MI') AS horafin,
            et.fechainicio, et.fechafin
       FROM empleado_turno et
       JOIN empleado e ON e.idempleado = et.idempleado
       JOIN farmacia f ON f.idfarmacia = e.idfarmacia
       JOIN turno t ON t.idturno = et.idturno
      WHERE ($1::int IS NULL OR e.idfarmacia = $1)
        AND ($2::int IS NULL OR et.idempleado = $2)
        AND ($3::int IS NULL OR et.idturno = $3)
        AND ($4::date IS NULL OR et.fechafin >= $4)
        AND ($5::date IS NULL OR et.fechainicio <= $5)
      ORDER BY et.fechainicio DESC, e.nombre`,
    [farmacia, empleado, turno, desde, hasta],
  );
  res.json(rows);
});

const periodo = (b) => {
  const fechainicio = fecha(b.fechainicio, 'Desde');
  const fechafin = fecha(b.fechafin, 'Hasta');
  if (fechafin < fechainicio) throw invalido('La fecha final no puede ser anterior a la inicial.');
  return { fechainicio, fechafin };
};

r.post('/', permitir('admin'), async (req, res) => {
  const idempleado = entero(req.body.idempleado, 'Empleado');
  const idturno = entero(req.body.idturno, 'Turno');
  const p = periodo(req.body);
  const fila = await transaccion(req.usuario, async (c) => {
    const { rows } = await c.query(
      'INSERT INTO empleado_turno (idempleado, idturno, fechainicio, fechafin) VALUES ($1, $2, $3, $4) RETURNING *',
      [idempleado, idturno, p.fechainicio, p.fechafin],
    );
    await auditar(c, req.usuario, 'empleado_turno', 'INSERT', idempleado, `Turno ${idturno} asignado del ${p.fechainicio} al ${p.fechafin}`);
    return rows[0];
  });
  res.status(201).json(fila);
});

r.put('/:idEmpleado/:idTurno', permitir('admin'), async (req, res) => {
  const idempleado = entero(req.params.idEmpleado, 'Empleado');
  const idturno = entero(req.params.idTurno, 'Turno');
  const p = periodo(req.body);
  const fila = await transaccion(req.usuario, async (c) => {
    const { rows } = await c.query(
      'UPDATE empleado_turno SET fechainicio = $3, fechafin = $4 WHERE idempleado = $1 AND idturno = $2 RETURNING *',
      [idempleado, idturno, p.fechainicio, p.fechafin],
    );
    if (!rows[0]) throw noEncontrado('La asignación de turno');
    await auditar(c, req.usuario, 'empleado_turno', 'UPDATE', idempleado, `Turno ${idturno} cambiado al periodo ${p.fechainicio} a ${p.fechafin}`);
    return rows[0];
  });
  res.json(fila);
});

r.delete('/:idEmpleado/:idTurno', permitir('admin'), async (req, res) => {
  const idempleado = entero(req.params.idEmpleado, 'Empleado');
  const idturno = entero(req.params.idTurno, 'Turno');
  await transaccion(req.usuario, async (c) => {
    const { rowCount } = await c.query('DELETE FROM empleado_turno WHERE idempleado = $1 AND idturno = $2', [idempleado, idturno]);
    if (!rowCount) throw noEncontrado('La asignación de turno');
    await auditar(c, req.usuario, 'empleado_turno', 'DELETE', idempleado, `Turno ${idturno} quitado`);
  });
  res.json({ ok: true });
});

export default r;
