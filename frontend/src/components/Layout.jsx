import { NavLink, Outlet } from 'react-router-dom';
import { useSesion } from '../lib/sesion.jsx';

// Menú por rol: cada opción indica qué roles la ven
export const MENU = [
  { grupo: 'Ventas', items: [
    { a: '/venta', texto: 'Nueva venta', roles: ['admin', 'encargado', 'cajero'] },
    { a: '/ventas', texto: 'Historial de ventas', roles: ['admin', 'encargado', 'cajero'] },
  ] },
  { grupo: 'Productos e inventario', items: [
    { a: '/productos', texto: 'Productos', roles: ['admin', 'encargado'] },
    { a: '/medicamentos', texto: 'Medicamentos', roles: ['admin', 'encargado'] },
    { a: '/inventario', texto: 'Inventario', roles: ['admin', 'encargado', 'cajero'] },
  ] },
  { grupo: 'Farmacias y personal', items: [
    { a: '/farmacias', texto: 'Farmacias', roles: ['admin'] },
    { a: '/empleados', texto: 'Empleados', roles: ['admin', 'encargado'] },
    { a: '/turnos', texto: 'Turnos', roles: ['admin', 'encargado'] },
  ] },
  { grupo: 'Administración', items: [
    { a: '/clientes', texto: 'Clientes', roles: ['admin', 'encargado', 'cajero'] },
    { a: '/descuentos', texto: 'Descuentos', roles: ['admin'] },
    { a: '/planillas', texto: 'Planillas', roles: ['admin'] },
    { a: '/usuarios', texto: 'Usuarios', roles: ['admin'] },
    { a: '/bitacoras', texto: 'Bitácoras', roles: ['admin'] },
  ] },
];

export default function Layout() {
  const { usuario, salir } = useSesion();
  return (
    <div className="app">
      <nav className="menu" aria-label="Menú principal">
        <div className="menu-marca">
          <strong>FarmaVida</strong>
          <span className="sub">Sistema de la cadena</span>
        </div>
        {MENU.map((g) => {
          const items = g.items.filter((i) => i.roles.includes(usuario.rol));
          if (!items.length) return null;
          return (
            <div className="menu-grupo" key={g.grupo}>
              <span>{g.grupo}</span>
              {items.map((i) => (
                <NavLink key={i.a} to={i.a} className={({ isActive }) => (isActive ? 'activo' : undefined)}>{i.texto}</NavLink>
              ))}
            </div>
          );
        })}
        <div className="menu-pie">
          <strong>{usuario.nombre}</strong>
          <span>{usuario.rolnombre}{usuario.farmacia ? `, ${usuario.farmacia}` : ''}</span>
          <div><button type="button" onClick={salir}>Cerrar sesión</button></div>
        </div>
      </nav>
      <main className="contenido">
        <Outlet />
      </main>
    </div>
  );
}
