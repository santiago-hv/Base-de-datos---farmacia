import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { useSesion } from '../lib/sesion.jsx';
import { Aviso } from '../components/comunes.jsx';

export default function Login() {
  const { entrar } = useSesion();
  const navegar = useNavigate();
  const [usuario, setUsuario] = useState('');
  const [contrasena, setContrasena] = useState('');
  const [error, setError] = useState('');
  const [enviando, setEnviando] = useState(false);

  const enviar = async (e) => {
    e.preventDefault();
    setError('');
    setEnviando(true);
    try {
      const u = await entrar(usuario.trim(), contrasena);
      navegar(u.rol === 'encargado' ? '/inventario' : '/venta', { replace: true });
    } catch (err) {
      setError(err.message);
      setEnviando(false);
    }
  };

  return (
    <div className="login">
      <main className="login-form">
        <form onSubmit={enviar}>
          <div>
            <strong style={{ fontSize: 17 }}>FarmaVida</strong>
            <h1>Ingresa con tu usuario de la farmacia</h1>
          </div>
          <div className="campo-grupo">
            <label htmlFor="usuario" style={{ fontSize: 15, fontWeight: 600, color: 'var(--tinta)' }}>Usuario</label>
            <input id="usuario" className="campo" autoComplete="username" autoFocus value={usuario} onChange={(e) => setUsuario(e.target.value)} required />
          </div>
          <div className="campo-grupo">
            <label htmlFor="clave" style={{ fontSize: 15, fontWeight: 600, color: 'var(--tinta)' }}>Contraseña</label>
            <input id="clave" type="password" className="campo" autoComplete="current-password" value={contrasena} onChange={(e) => setContrasena(e.target.value)} required />
          </div>
          {error && <Aviso>{error}</Aviso>}
          <button type="submit" className="boton boton-primario" style={{ minHeight: 52, fontSize: 16 }} disabled={enviando || !usuario || !contrasena}>
            {enviando ? 'Ingresando…' : 'Ingresar'}
          </button>
          <p className="sub">¿Olvidaste tu contraseña? Pídele al administrador que la cambie desde Usuarios.</p>
        </form>
      </main>
      <aside className="login-roles" aria-label="Qué puede hacer cada rol">
        <h2 style={{ fontSize: 18, fontWeight: 600 }}>Lo que ves depende de tu rol</h2>
        <dl>
          <div><dt>Cajero</dt><dd>Registra ventas, consulta las de su farmacia y su inventario.</dd></div>
          <div><dt>Encargado de farmacia</dt><dd>Además, gestiona productos, precios y el inventario de su sucursal.</dd></div>
          <div><dt>Administrador</dt><dd>Ve todas las farmacias y administra personal, clientes, descuentos, planillas, usuarios y bitácoras.</dd></div>
        </dl>
        <p className="sub">Cochabamba, La Paz y Santa Cruz: 6 sucursales.</p>
      </aside>
    </div>
  );
}
