import { randomUUID } from 'node:crypto';
import { pool } from '../db.js';
import { ErrorApp, prohibido } from './errores.js';

// Sesiones en memoria: token -> usuario. Se pierden al reiniciar el servidor (hay que volver a ingresar).
const sesiones = new Map();
const DURACION_MS = 12 * 60 * 60 * 1000;

const ROLES = { Administrador: 'admin', 'Encargado de Farmacia': 'encargado', Cajero: 'cajero' };

export async function iniciarSesion(nombreusuario, contrasena) {
  const { rows } = await pool.query(
    `SELECT u.idusuario, u.nombreusuario, u.estado, r.nombre AS rolnombre,
            e.idempleado, e.nombre AS nombreempleado, e.idfarmacia, f.nombre AS farmacia
       FROM usuario u
       JOIN rol r ON r.idrol = u.idrol
       LEFT JOIN empleado e ON e.idempleado = u.idempleado
       LEFT JOIN farmacia f ON f.idfarmacia = e.idfarmacia
      WHERE u.nombreusuario = $1
        AND u.contrasena = encode(sha256(convert_to($2, 'UTF8')), 'hex')`,
    [nombreusuario, contrasena],
  );
  const u = rows[0];
  if (!u) throw new ErrorApp(401, 'Usuario o contraseña incorrectos.');
  if (u.estado !== 'ACTIVO') throw new ErrorApp(403, 'Este usuario está inactivo. Pide al administrador que lo active.');
  const rol = ROLES[u.rolnombre];
  if (!rol) throw new ErrorApp(403, 'El rol de este usuario no tiene acceso al sistema.');
  if (rol !== 'admin' && !u.idfarmacia) throw new ErrorApp(403, 'Este usuario no está asociado a una farmacia.');
  const usuario = {
    idusuario: u.idusuario,
    nombreusuario: u.nombreusuario,
    rol,
    rolnombre: u.rolnombre,
    idempleado: u.idempleado,
    nombre: u.nombreempleado || u.nombreusuario,
    idfarmacia: u.idfarmacia,
    farmacia: u.farmacia,
  };
  const token = randomUUID();
  sesiones.set(token, { usuario, vence: Date.now() + DURACION_MS });
  return { token, usuario };
}

export function cerrarSesion(token) {
  sesiones.delete(token);
}

/** Middleware: exige un token válido y deja el usuario en req.usuario. */
export function autenticar(req, res, next) {
  const token = (req.headers.authorization || '').replace(/^Bearer\s+/i, '');
  const s = sesiones.get(token);
  if (!s || s.vence < Date.now()) {
    sesiones.delete(token);
    return res.status(401).json({ error: 'Tu sesión terminó. Vuelve a ingresar.' });
  }
  req.usuario = s.usuario;
  req.token = token;
  next();
}

/** Middleware: solo deja pasar a los roles indicados ('admin', 'encargado', 'cajero'). */
export const permitir = (...roles) => (req, res, next) => {
  if (!roles.includes(req.usuario.rol)) return next(prohibido());
  next();
};

/**
 * Farmacia con la que trabaja la petición.
 * El administrador puede elegir cualquiera (o ninguna = todas);
 * encargado y cajero siempre trabajan con la suya, aunque pidan otra.
 */
export function farmaciaDe(req, solicitada) {
  if (req.usuario.rol === 'admin') {
    const n = Number(solicitada);
    return Number.isInteger(n) && n > 0 ? n : null;
  }
  return req.usuario.idfarmacia;
}

/** Lanza 403 si un encargado o cajero intenta operar sobre otra farmacia. */
export function exigirFarmacia(req, idfarmacia) {
  if (req.usuario.rol !== 'admin' && Number(idfarmacia) !== req.usuario.idfarmacia) {
    throw new ErrorApp(403, 'Solo puedes trabajar con los datos de tu farmacia.');
  }
}
