import { crearRouter } from '../lib/rutas.js';
import { iniciarSesion, cerrarSesion, autenticar } from '../lib/auth.js';
import { texto } from '../lib/validar.js';

const r = crearRouter();

r.post('/login', async (req, res) => {
  const usuario = texto(req.body.usuario, 'Usuario');
  const contrasena = texto(req.body.contrasena, 'Contraseña');
  res.json(await iniciarSesion(usuario, contrasena));
});

r.get('/yo', autenticar, (req, res) => res.json(req.usuario));

r.post('/logout', autenticar, (req, res) => {
  cerrarSesion(req.token);
  res.json({ ok: true });
});

export default r;
