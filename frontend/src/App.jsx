import { Navigate, Route, Routes, useLocation } from 'react-router-dom';
import { useSesion } from './lib/sesion.jsx';
import Layout, { MENU } from './components/Layout.jsx';
import Login from './pages/Login.jsx';
import NuevaVenta from './pages/NuevaVenta.jsx';
import Ventas from './pages/Ventas.jsx';
import Inventario from './pages/Inventario.jsx';
import Clientes from './pages/Clientes.jsx';
import { Productos, Medicamentos } from './pages/Productos.jsx';
import { Farmacias, Empleados, Turnos } from './pages/Personal.jsx';
import { Descuentos, Planillas, Usuarios, Bitacoras } from './pages/Administracion.jsx';

const PAGINAS = {
  '/venta': NuevaVenta, '/ventas': Ventas, '/productos': Productos, '/medicamentos': Medicamentos,
  '/inventario': Inventario, '/farmacias': Farmacias, '/empleados': Empleados, '/turnos': Turnos,
  '/clientes': Clientes, '/descuentos': Descuentos, '/planillas': Planillas, '/usuarios': Usuarios,
  '/bitacoras': Bitacoras,
};

const inicio = (rol) => (rol === 'encargado' ? '/inventario' : '/venta');

/** Solo muestra la página si el rol la tiene en su menú. */
function Protegida({ ruta }) {
  const { usuario } = useSesion();
  const item = MENU.flatMap((g) => g.items).find((i) => i.a === ruta);
  if (!item.roles.includes(usuario.rol)) return <Navigate to={inicio(usuario.rol)} replace />;
  const Pagina = PAGINAS[ruta];
  return <Pagina />;
}

export default function App() {
  const { usuario, cargando, catalogos } = useSesion();
  const ubicacion = useLocation();

  if (cargando) return <p className="vacio">Cargando…</p>;
  if (!usuario) {
    return (
      <Routes>
        <Route path="/login" element={<Login />} />
        <Route path="*" element={<Navigate to="/login" replace state={{ desde: ubicacion.pathname }} />} />
      </Routes>
    );
  }
  if (!catalogos) return <p className="vacio">Cargando datos del sistema…</p>;
  return (
    <Routes>
      <Route element={<Layout />}>
        {Object.keys(PAGINAS).map((r) => <Route key={r} path={r} element={<Protegida ruta={r} />} />)}
        <Route path="*" element={<Navigate to={inicio(usuario.rol)} replace />} />
      </Route>
    </Routes>
  );
}
