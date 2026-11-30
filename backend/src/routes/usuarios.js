import { crearRouter } from '../lib/rutas.js';
import { pool, transaccion, siguienteId, auditar } from '../db.js';
import { noEncontrado, invalido, ErrorApp } from '../lib/errores.js';
import { texto, entero } from '../lib/validar.js';

const r = crearRouter();

r.get('/', async (req, res) => {
  const { rows } = await pool.query(
    `SELECT u.idusuario, u.nombreusuario, u.estado, u.idrol, r.nombre AS rol, u.idempleado,
            e.nombre AS empleado, f.nombre AS farmacia
       FROM usuario u
       JOIN rol r ON r.idrol = u.idrol
       LEFT JOIN empleado e ON e.idempleado = u.idempleado
       LEFT JOIN farmacia f ON f.idfarmacia = e.idfarmacia
      ORDER BY u.idrol, f.idfarmacia NULLS FIRST, u.nombreusuario`,
  );
  res.json(rows);
});

function datos(b, { nuevo }) {
  const nombreusuario = texto(b.nombreusuario, 'Nombre de usuario', { max: 50 });
  if (!/^[a-z0-9._]+$/.test(nombreusuario)) throw invalido('El nombre de usuario solo puede tener minúsculas, números, punto y guion bajo.');
  const contrasena = (b.contrasena || '').toString();
  if (nuevo && !contrasena) throw invalido('Escribe una contraseña.');
  if (contrasena && contrasena.length < 8) throw invalido('La contraseña debe tener al menos 8 caracteres.');
  const estado = b.estado === 'INACTIVO' ? 'INACTIVO' : 'ACTIVO';
  const idrol = entero(b.idrol, 'Rol');
  const idempleado = b.idempleado ? entero(b.idempleado, 'Empleado') : null;
  if (idrol !== 1 && !idempleado) throw invalido('Encargados y cajeros deben estar asociados a un empleado de su farmacia.');
  return { nombreusuario, contrasena, estado, idrol, idempleado };
}

// La contraseña se guarda cifrada con SHA-256, igual que en los datos de prueba
r.post('/', async (req, res) => {
  const d = datos(req.body, { nuevo: true });
  const fila = await transaccion(req.usuario, async (c) => {
    const id = await siguienteId(c, 'usuario');
    const { rows } = await c.query(
      `INSERT INTO usuario (idusuario, nombreusuario, contrasena, estado, idrol, idempleado)
       VALUES ($1, $2, encode(sha256(convert_to($3, 'UTF8')), 'hex'), $4, $5, $6)
       RETURNING idusuario, nombreusuario, estado, idrol, idempleado`,
      [id, d.nombreusuario, d.contrasena, d.estado, d.idrol, d.idempleado],
    );
    await auditar(c, req.usuario, 'usuario', 'INSERT', id, `Alta del usuario ${d.nombreusuario}`);
    return rows[0];
  });
  res.status(201).json(fila);
});

r.put('/:id', async (req, res) => {
  const id = entero(req.params.id, 'ID');
  const d = datos(req.body, { nuevo: false });
  if (id === req.usuario.idusuario && (d.estado !== 'ACTIVO' || d.idrol !== 1)) {
    throw invalido('No puedes desactivar tu propio usuario ni quitarte el rol de administrador.');
  }
  const fila = await transaccion(req.usuario, async (c) => {
    const { rows } = await c.query(
      `UPDATE usuario SET nombreusuario = $2, estado = $3, idrol = $4, idempleado = $5,
              contrasena = CASE WHEN $6::text <> '' THEN encode(sha256(convert_to($6, 'UTF8')), 'hex') ELSE contrasena END
        WHERE idusuario = $1
        RETURNING idusuario, nombreusuario, estado, idrol, idempleado`,
      [id, d.nombreusuario, d.estado, d.idrol, d.idempleado, d.contrasena],
    );
    if (!rows[0]) throw noEncontrado('El usuario');
    const detalle = d.contrasena ? `Actualización del usuario ${d.nombreusuario} (con cambio de contraseña)` : `Actualización del usuario ${d.nombreusuario}`;
    await auditar(c, req.usuario, 'usuario', 'UPDATE', id, detalle);
    return rows[0];
  });
  res.json(fila);
});

// Un usuario con operaciones en auditoria_sistema no se puede eliminar: se desactiva.
r.delete('/:id', async (req, res) => {
  const id = entero(req.params.id, 'ID');
  if (id === req.usuario.idusuario) throw invalido('No puedes eliminar tu propio usuario.');
  try {
    await transaccion(req.usuario, async (c) => {
      const { rowCount } = await c.query('DELETE FROM usuario WHERE idusuario = $1', [id]);
      if (!rowCount) throw noEncontrado('El usuario');
      await auditar(c, req.usuario, 'usuario', 'DELETE', id, 'Eliminación de un usuario');
    });
  } catch (e) {
    if (e.code === '23503') throw new ErrorApp(409, 'No se puede eliminar: el usuario tiene operaciones registradas en la auditoría. Cámbialo a inactivo.');
    throw e;
  }
  res.json({ ok: true });
});

export default r;
