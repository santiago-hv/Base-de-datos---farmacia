import { useState } from 'react';
import { api, qs } from '../lib/api.js';
import { useSesion, useDatos } from '../lib/sesion.jsx';
import { fecha } from '../lib/formato.js';
import Crud from '../components/Crud.jsx';
import { SelectorFarmacia } from '../components/comunes.jsx';

const opciones = (lista, valor, texto) => (lista || []).map((x) => ({ valor: String(x[valor]), texto: typeof texto === 'function' ? texto(x) : x[texto] }));

// ------------------------------------------------------------------ Farmacias
export function Farmacias() {
  const { catalogos } = useSesion();
  return (
    <Crud
      titulo="Farmacias" descripcion={(d) => `${d.length} sucursales en ${new Set(d.map((f) => f.ciudad)).size} ciudades`}
      cargar={() => api.get('/farmacias')} clave={(f) => f.idfarmacia}
      buscarEn={(f) => `${f.nombre} ${f.ciudad} ${f.direccion}`} buscarTexto="Nombre, ciudad o dirección"
      columnas={[
        { titulo: 'Farmacia', valor: (f) => <><div style={{ fontWeight: 500 }}>{f.nombre}</div><div className="sub">{f.direccion}</div></> },
        { titulo: 'Ciudad', valor: (f) => f.ciudad },
        { titulo: 'Teléfono', valor: (f) => <span className="num">{f.telefono}</span> },
        { titulo: 'Empleados', valor: (f) => f.empleados, der: true },
      ]}
      campos={[
        { nombre: 'nombre', etiqueta: 'Nombre', requerido: true, ancho: true },
        { nombre: 'direccion', etiqueta: 'Dirección', requerido: true, ancho: true },
        { nombre: 'telefono', etiqueta: 'Teléfono', requerido: true, num: true },
        { nombre: 'idciudad', etiqueta: 'Ciudad', tipo: 'select', requerido: true, opciones: opciones(catalogos?.ciudades, 'idciudad', 'nombre') },
      ]}
      vacio={{ nombre: '', direccion: '', telefono: '', idciudad: '' }}
      aFormulario={(f) => ({ nombre: f.nombre, direccion: f.direccion, telefono: f.telefono, idciudad: String(f.idciudad) })}
      guardar={(d, f) => (f ? api.put(`/farmacias/${f.idfarmacia}`, d) : api.post('/farmacias', d))}
      eliminar={(f) => api.del(`/farmacias/${f.idfarmacia}`)}
      nombreItem={(f) => f.nombre} textoNuevo="Nueva farmacia"
    />
  );
}

// ------------------------------------------------------------------ Empleados
export function Empleados() {
  const { catalogos, usuario, puede } = useSesion();
  const [farmacia, setFarmacia] = useState('');
  return (
    <Crud
      titulo="Empleados"
      descripcion={usuario.rol === 'admin' ? (d) => `${d.length} empleados` : `Personal de ${usuario.farmacia}`}
      cargar={() => api.get(`/empleados${qs({ farmacia })}`)} deps={[farmacia]} clave={(e) => e.idempleado}
      soloLectura={!puede('admin')}
      filtros={usuario.rol === 'admin' && <SelectorFarmacia valor={farmacia} onChange={setFarmacia} todas />}
      buscarEn={(e) => `${e.nombre} ${e.cargo} ${e.titulo || ''}`} buscarTexto="Nombre, cargo o título"
      columnas={[
        { titulo: 'Empleado', valor: (e) => <><div style={{ fontWeight: 500 }}>{e.nombre}</div><div className="sub">{e.titulo || 'Sin título registrado'}</div></> },
        { titulo: 'Cargo', valor: (e) => e.cargo },
        ...(usuario.rol === 'admin' ? [{ titulo: 'Farmacia', valor: (e) => e.farmacia }] : []),
        { titulo: 'Teléfono', valor: (e) => <span className="num">{e.telefono || '—'}</span> },
        { titulo: 'Ingreso', valor: (e) => <span className="num">{fecha(e.fechaingreso)}</span> },
      ]}
      campos={[
        { nombre: 'nombre', etiqueta: 'Nombre completo', requerido: true, ancho: true },
        { nombre: 'idfarmacia', etiqueta: 'Farmacia', tipo: 'select', requerido: true, opciones: opciones(catalogos?.farmacias, 'idfarmacia', 'nombre') },
        { nombre: 'idcargo', etiqueta: 'Cargo', tipo: 'select', requerido: true, opciones: opciones(catalogos?.cargos, 'idcargo', 'nombre') },
        { nombre: 'titulo', etiqueta: 'Título', ancho: true },
        { nombre: 'telefono', etiqueta: 'Teléfono', num: true, placeholder: '70712345' },
        { nombre: 'fechanacimiento', etiqueta: 'Fecha de nacimiento', tipo: 'date' },
        { nombre: 'fechaingreso', etiqueta: 'Fecha de ingreso', tipo: 'date', requerido: true },
        { nombre: 'direccion', etiqueta: 'Dirección', ancho: true },
      ]}
      vacio={{ nombre: '', idfarmacia: farmacia, idcargo: '2', titulo: '', telefono: '', fechanacimiento: '', fechaingreso: '', direccion: '' }}
      aFormulario={(e) => ({ nombre: e.nombre, idfarmacia: String(e.idfarmacia), idcargo: String(e.idcargo), titulo: e.titulo || '', telefono: e.telefono ? String(e.telefono) : '', fechanacimiento: e.fechanacimiento || '', fechaingreso: e.fechaingreso || '', direccion: e.direccion || '' })}
      guardar={(d, e) => (e ? api.put(`/empleados/${e.idempleado}`, d) : api.post('/empleados', d))}
      eliminar={(e) => api.del(`/empleados/${e.idempleado}`)}
      nombreItem={(e) => e.nombre} textoNuevo="Nuevo empleado"
    />
  );
}

// ------------------------------------------------------------------ Turnos
export function Turnos() {
  const { catalogos, usuario, puede } = useSesion();
  const [f, setF] = useState({ farmacia: '', empleado: '', turno: '', desde: '', hasta: '' });
  const set = (k) => (v) => setF((x) => ({ ...x, [k]: v }));
  const empleados = useDatos(() => api.get(`/empleados${qs({ farmacia: f.farmacia })}`), [f.farmacia]);
  const turnoTexto = (t) => `${t.nombre} (${t.horainicio} a ${t.horafin})`;
  return (
    <Crud
      titulo="Turnos del personal"
      descripcion="Quién trabajó en qué turno y en qué fechas. Filtra por farmacia, turno y periodo."
      cargar={() => api.get(`/empleado-turnos${qs(f)}`)} deps={[f.farmacia, f.empleado, f.turno, f.desde, f.hasta]}
      clave={(t) => `${t.idempleado}-${t.idturno}`}
      soloLectura={!puede('admin')}
      filtros={(
        <>
          {usuario.rol === 'admin' && <SelectorFarmacia valor={f.farmacia} onChange={(v) => setF((x) => ({ ...x, farmacia: v, empleado: '' }))} todas id="t-farmacia" />}
          <div className="campo-grupo">
            <label htmlFor="t-empleado">Empleado</label>
            <select id="t-empleado" className="campo" value={f.empleado} onChange={(e) => set('empleado')(e.target.value)}>
              <option value="">Todos</option>
              {(empleados.datos || []).map((e) => <option key={e.idempleado} value={e.idempleado}>{e.nombre}</option>)}
            </select>
          </div>
          <div className="campo-grupo">
            <label htmlFor="t-turno">Turno</label>
            <select id="t-turno" className="campo" value={f.turno} onChange={(e) => set('turno')(e.target.value)}>
              <option value="">Todos</option>
              {(catalogos?.turnos || []).map((t) => <option key={t.idturno} value={t.idturno}>{turnoTexto(t)}</option>)}
            </select>
          </div>
          <div className="campo-grupo"><label htmlFor="t-desde">Desde</label><input id="t-desde" type="date" className="campo" value={f.desde} onChange={(e) => set('desde')(e.target.value)} /></div>
          <div className="campo-grupo"><label htmlFor="t-hasta">Hasta</label><input id="t-hasta" type="date" className="campo" value={f.hasta} onChange={(e) => set('hasta')(e.target.value)} /></div>
        </>
      )}
      columnas={[
        { titulo: 'Empleado', valor: (t) => <><div style={{ fontWeight: 500 }}>{t.empleado}</div><div className="sub">{t.farmacia}</div></> },
        { titulo: 'Turno', valor: (t) => <><div>{t.turno}</div><div className="sub num">{t.horainicio} a {t.horafin}</div></> },
        { titulo: 'Desde', valor: (t) => <span className="num">{fecha(t.fechainicio)}</span> },
        { titulo: 'Hasta', valor: (t) => <span className="num">{fecha(t.fechafin)}</span> },
      ]}
      campos={[
        { nombre: 'idempleado', etiqueta: 'Empleado', tipo: 'select', requerido: true, ancho: true, soloAlCrear: true, opciones: opciones(empleados.datos, 'idempleado', (e) => `${e.nombre}, ${e.farmacia}`) },
        { nombre: 'idturno', etiqueta: 'Turno', tipo: 'select', requerido: true, ancho: true, soloAlCrear: true, opciones: opciones(catalogos?.turnos, 'idturno', turnoTexto) },
        { nombre: 'fechainicio', etiqueta: 'Desde', tipo: 'date', requerido: true },
        { nombre: 'fechafin', etiqueta: 'Hasta', tipo: 'date', requerido: true },
      ]}
      vacio={{ idempleado: f.empleado, idturno: '', fechainicio: '', fechafin: '' }}
      aFormulario={(t) => ({ idempleado: String(t.idempleado), idturno: String(t.idturno), fechainicio: t.fechainicio, fechafin: t.fechafin })}
      guardar={(d, t) => (t ? api.put(`/empleado-turnos/${t.idempleado}/${t.idturno}`, d) : api.post('/empleado-turnos', d))}
      eliminar={(t) => api.del(`/empleado-turnos/${t.idempleado}/${t.idturno}`)}
      nombreItem={(t) => `el turno ${t.turno} de ${t.empleado}`} textoNuevo="Asignar turno"
      tituloForm={(t) => (t ? `Cambiar fechas de ${t.empleado}` : 'Asignar turno')}
    />
  );
}
