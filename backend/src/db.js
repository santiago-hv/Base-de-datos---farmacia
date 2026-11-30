import 'dotenv/config';
import pg from 'pg';

// NUMERIC (precios, sueldos) como número de JavaScript en lugar de texto
pg.types.setTypeParser(1700, (v) => (v === null ? null : Number(v)));
// DATE y TIMESTAMP tal como vienen de PostgreSQL ('2026-11-30'), sin conversión de zona horaria
pg.types.setTypeParser(1082, (v) => v);
pg.types.setTypeParser(1114, (v) => v);

export const pool = new pg.Pool({
  host: process.env.DB_HOST || 'localhost',
  port: Number(process.env.DB_PORT || 5432),
  database: process.env.DB_NAME || 'cadena_farmacias',
  user: process.env.DB_USER || 'postgres',
  password: process.env.DB_PASSWORD || '',
  max: 10,
});

// Si PostgreSQL cierra una conexión inactiva (por ejemplo, al reiniciarse), el pool la descarta
// y crea otra en la siguiente consulta, en lugar de detener el servidor.
pool.on('error', (err) => {
  console.error('Conexión con PostgreSQL perdida; se reintentará en la siguiente consulta:', err.message);
});

/**
 * Ejecuta fn(client) dentro de una transacción.
 * Indica a PostgreSQL qué usuario del sistema hace la operación, para que
 * los triggers de las bitácoras lo registren (ver database/04_ajustes_bitacoras.sql).
 * Si algo falla, se deshace todo (ROLLBACK).
 */
export async function transaccion(usuario, fn) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    if (usuario) {
      await client.query("SELECT set_config('app.usuario', $1, true)", [usuario.nombreusuario]);
    }
    const resultado = await fn(client);
    await client.query('COMMIT');
    return resultado;
  } catch (e) {
    await client.query('ROLLBACK').catch(() => {});
    throw e;
  } finally {
    client.release();
  }
}

// Tablas y columnas permitidas para calcular el siguiente ID (las tablas originales no usan SERIAL)
const IDS = {
  ciudad: 'idciudad', farmacia: 'idfarmacia', empleado: 'idempleado', producto: 'idproducto',
  cliente: 'idcliente', venta: 'idventa', descuento: 'iddescuento', salario: 'idsalario',
  usuario: 'idusuario', auditoria_sistema: 'idauditoria',
};

/** Siguiente ID de una tabla (MAX + 1), con un bloqueo para que dos operaciones no tomen el mismo. */
export async function siguienteId(client, tabla) {
  const col = IDS[tabla];
  if (!col) throw new Error(`Tabla sin ID calculable: ${tabla}`);
  await client.query('SELECT pg_advisory_xact_lock(hashtext($1))', [tabla]);
  const { rows } = await client.query(`SELECT COALESCE(MAX(${col}), 0) + 1 AS id FROM ${tabla}`);
  return rows[0].id;
}

/** Registra la operación en auditoria_sistema (quién, qué tabla, qué operación y cuándo). */
export async function auditar(client, usuario, tabla, operacion, idRegistro, detalle) {
  if (!usuario) return;
  const id = await siguienteId(client, 'auditoria_sistema');
  await client.query(
    `INSERT INTO auditoria_sistema (idauditoria, idusuario, tablaafectada, operacion, idregistroafectado, fechahora, detalle)
     VALUES ($1, $2, $3, $4, $5, LOCALTIMESTAMP(0), $6)`,
    [id, usuario.idusuario, tabla, operacion, idRegistro ?? null, detalle ?? null],
  );
}
