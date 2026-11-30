import { crearRouter } from '../lib/rutas.js';
import { pool, transaccion, siguienteId, auditar } from '../db.js';
import { noEncontrado, invalido, ErrorApp } from '../lib/errores.js';
import { entero, decimal, fecha } from '../lib/validar.js';

const r = crearRouter();

r.get('/', async (req, res) => {
  const periodo = req.query.periodo || null;
  const farmacia = req.query.farmacia ? entero(req.query.farmacia, 'Farmacia') : null;
  const empleado = req.query.empleado ? entero(req.query.empleado, 'Empleado') : null;
  const { rows } = await pool.query(
    `SELECT s.idsalario, s.periodo, s.sueldobase, s.montoantiguedad, s.bonos, s.descuentos, s.totalcobrar,
            s.fechaelaboracion, s.fechacobro, s.idempleado, e.nombre AS empleado, c.nombre AS cargo,
            e.idfarmacia, f.nombre AS farmacia
       FROM salario s
       JOIN empleado e ON e.idempleado = s.idempleado
       JOIN cargo c ON c.idcargo = e.idcargo
       JOIN farmacia f ON f.idfarmacia = e.idfarmacia
      WHERE ($1::text IS NULL OR s.periodo = $1) AND ($2::int IS NULL OR e.idfarmacia = $2) AND ($3::int IS NULL OR s.idempleado = $3)
      ORDER BY s.periodo DESC, f.idfarmacia, e.nombre`,
    [periodo, farmacia, empleado],
  );
  res.json(rows);
});

r.get('/periodos', async (req, res) => {
  const { rows } = await pool.query('SELECT DISTINCT periodo FROM salario ORDER BY periodo DESC');
  res.json(rows.map((x) => x.periodo));
});

/**
 * Calcula la boleta como en los datos de prueba:
 *   antigüedad = sueldo base del cargo × 5 % × años completos desde la fecha de ingreso
 *   total      = sueldo base + antigüedad + bonos − descuentos
 */
async function calcular(c, b) {
  const idempleado = entero(b.idempleado, 'Empleado');
  const periodo = (b.periodo || '').toString().trim();
  if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(periodo)) throw invalido('El periodo debe tener el formato AAAA-MM, por ejemplo 2026-11.');
  const bonos = decimal(b.bonos ?? 0, 'Bonos', { min: 0 });
  const descuentos = decimal(b.descuentos ?? 0, 'Descuentos', { min: 0 });
  const fechaelaboracion = fecha(b.fechaelaboracion, 'Fecha de elaboración');
  const fechacobro = fecha(b.fechacobro, 'Fecha de cobro', { requerido: false });
  if (fechacobro && fechacobro < fechaelaboracion) throw invalido('La fecha de cobro no puede ser anterior a la de elaboración.');
  const { rows } = await c.query(
    `SELECT c.sueldobase, EXTRACT(YEAR FROM age($2::date, e.fechaingreso))::int AS anios
       FROM empleado e JOIN cargo c ON c.idcargo = e.idcargo WHERE e.idempleado = $1`,
    [idempleado, fechaelaboracion],
  );
  if (!rows[0]) throw invalido('El empleado no existe.');
  const sueldobase = Number(rows[0].sueldobase);
  const anios = Math.max(0, rows[0].anios);
  const montoantiguedad = Math.round(sueldobase * 0.05 * anios * 100) / 100;
  const totalcobrar = Math.round((sueldobase + montoantiguedad + bonos - descuentos) * 100) / 100;
  if (totalcobrar < 0) throw invalido('Los descuentos no pueden superar lo ganado.');
  return { idempleado, periodo, sueldobase, montoantiguedad, bonos, descuentos, totalcobrar, fechaelaboracion, fechacobro };
}

async function existePeriodo(c, idempleado, periodo, salvo = null) {
  const { rows } = await c.query(
    'SELECT 1 FROM salario WHERE idempleado = $1 AND periodo = $2 AND ($3::int IS NULL OR idsalario <> $3)',
    [idempleado, periodo, salvo],
  );
  if (rows[0]) throw new ErrorApp(409, 'Ese empleado ya tiene la boleta de ese periodo.');
}

r.post('/', async (req, res) => {
  const fila = await transaccion(req.usuario, async (c) => {
    const s = await calcular(c, req.body);
    await existePeriodo(c, s.idempleado, s.periodo);
    const id = await siguienteId(c, 'salario');
    const { rows } = await c.query(
      `INSERT INTO salario (idsalario, periodo, sueldobase, montoantiguedad, bonos, descuentos, totalcobrar, fechaelaboracion, fechacobro, idempleado)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10) RETURNING *`,
      [id, s.periodo, s.sueldobase, s.montoantiguedad, s.bonos, s.descuentos, s.totalcobrar, s.fechaelaboracion, s.fechacobro, s.idempleado],
    );
    await auditar(c, req.usuario, 'salario', 'INSERT', id, `Boleta ${s.periodo} del empleado ${s.idempleado}`);
    return rows[0];
  });
  res.status(201).json(fila);
});

r.put('/:id', async (req, res) => {
  const id = entero(req.params.id, 'ID');
  const fila = await transaccion(req.usuario, async (c) => {
    const s = await calcular(c, req.body);
    await existePeriodo(c, s.idempleado, s.periodo, id);
    const { rows } = await c.query(
      `UPDATE salario SET periodo = $2, sueldobase = $3, montoantiguedad = $4, bonos = $5, descuentos = $6,
              totalcobrar = $7, fechaelaboracion = $8, fechacobro = $9, idempleado = $10
        WHERE idsalario = $1 RETURNING *`,
      [id, s.periodo, s.sueldobase, s.montoantiguedad, s.bonos, s.descuentos, s.totalcobrar, s.fechaelaboracion, s.fechacobro, s.idempleado],
    );
    if (!rows[0]) throw noEncontrado('La boleta');
    await auditar(c, req.usuario, 'salario', 'UPDATE', id, `Boleta ${s.periodo} actualizada`);
    return rows[0];
  });
  res.json(fila);
});

r.delete('/:id', async (req, res) => {
  const id = entero(req.params.id, 'ID');
  await transaccion(req.usuario, async (c) => {
    const { rowCount } = await c.query('DELETE FROM salario WHERE idsalario = $1', [id]);
    if (!rowCount) throw noEncontrado('La boleta');
    await auditar(c, req.usuario, 'salario', 'DELETE', id, 'Eliminación de una boleta');
  });
  res.json({ ok: true });
});

export default r;
