import { createContext, useCallback, useContext, useEffect, useState } from 'react';
import { api, token, onSesionExpirada } from './api.js';

const SesionContexto = createContext(null);

export function SesionProvider({ children }) {
  const [usuario, setUsuario] = useState(null);
  const [cargando, setCargando] = useState(true);
  const [catalogos, setCatalogos] = useState(null);

  const salir = useCallback(async () => {
    try { if (token.leer()) await api.post('/auth/logout'); } catch { /* la sesión ya no existía */ }
    token.borrar();
    setUsuario(null);
    setCatalogos(null);
  }, []);

  useEffect(() => {
    onSesionExpirada(() => { token.borrar(); setUsuario(null); });
    if (!token.leer()) { setCargando(false); return; }
    api.get('/auth/yo').then(setUsuario).catch(() => token.borrar()).finally(() => setCargando(false));
  }, []);

  useEffect(() => {
    if (usuario) api.get('/catalogos').then(setCatalogos).catch(() => {});
  }, [usuario]);

  const entrar = async (usuarioTexto, contrasena) => {
    const r = await api.post('/auth/login', { usuario: usuarioTexto, contrasena });
    token.guardar(r.token);
    setUsuario(r.usuario);
    return r.usuario;
  };

  const puede = (...roles) => !!usuario && roles.includes(usuario.rol);

  return (
    <SesionContexto.Provider value={{ usuario, cargando, catalogos, entrar, salir, puede }}>
      {children}
    </SesionContexto.Provider>
  );
}

export const useSesion = () => useContext(SesionContexto);

/** Página de inicio de cada rol. El administrador no vende (no es un empleado): entra al historial de ventas. */
export const inicio = (rol) => ({ encargado: '/inventario', cajero: '/venta' })[rol] || '/ventas';

/** Carga datos de la API y los recarga cuando cambian las dependencias. */
export function useDatos(cargar, deps) {
  const [datos, setDatos] = useState(null);
  const [error, setError] = useState('');
  const [version, setVersion] = useState(0);
  useEffect(() => {
    let vigente = true;
    setError('');
    cargar()
      .then((d) => vigente && setDatos(d))
      .catch((e) => vigente && setError(e.message));
    return () => { vigente = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [...deps, version]);
  return { datos, error, recargar: () => setVersion((v) => v + 1), setDatos };
}
