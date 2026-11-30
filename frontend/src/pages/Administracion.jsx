import { useState } from 'react';
import { api, qs } from '../lib/api.js';
import { useSesion, useDatos } from '../lib/sesion.jsx';
import { bs, fecha, fechaHora, hoy, periodo as textoPeriodo } from '../lib/formato.js';
import Crud from '../components/Crud.jsx';
import { Aviso, BotonEliminar, Cabecera, SelectorFarmacia } from '../components/comunes.jsx';

const opciones = (lista, valor, texto) => (lista || []).map((x) => ({ valor: String(x[valor]), texto: typeof texto === 'function' ? texto(x) : x[texto] }));

// ------------------------------------------------------------------ Descuentos
export function Descuentos() {
  const [elegido, setElegido] = useState(null);
  const [version, setVersion] = useState(0); // recarga la lista cuando cambian las asignaciones
  const refrescar = () => { asign.recargar(); setVersion((v) => v + 1); };
  const productos = useDatos(() => api.get('/productos'), []);
  const { catalogos } = useSesion();
  const asign = useDatos(() => (elegido ? api.get(`/descuentos/${elegido.iddescuento}/productos`) : Promise.resolve(null)), [elegido]);
  const [form, setForm] = useState({ idproducto: '', idciudad: '', fechainicio: hoy(), fechafin: '' });
  const [editFin, setEditFin] = useState({});
  const [msg, setMsg] = useState(null);

  const agregar = async (e) => {
    e.preventDefault();
    setMsg(null);
    try {
      await api.post(`/descuentos/${elegido.iddescuento}/productos`, form);
      setForm({ ...form, idproducto: '' });
      setMsg({ tipo: 'ok', texto: 'Producto agregado a la promoción.' });
      refrescar();
    } catch (err) { setMsg({ tipo: 'error', texto: err.message }); }
  };
  const ruta = (a) => `/descuentos/${a.iddescuento}/productos/${a.idproducto}/${a.idciudad}/${a.fechainicio}`;
  const cambiarFin = async (a) => {
    setMsg(null);
    try {
      await api.put(ruta(a), { fechafin: editFin[ruta(a)] ?? a.fechafin });
      setMsg({ tipo: 'ok', texto: `Vigencia de ${a.producto} actualizada.` });
      refrescar();
    } catch (err) { setMsg({ tipo: 'error', texto: err.message }); }
  };
  const quitar = async (a) => {
    setMsg(null);
    try { await api.del(ruta(a)); refrescar(); setMsg({ tipo: 'ok', texto: `${a.producto} ya no está en la promoción.` }); } catch (err) { setMsg({ tipo: 'error', texto: err.message }); }
  };

  return (
    <>
      <Crud
        titulo="Descuentos y promociones" descripcion="Cada promoción tiene un porcentaje y se aplica a productos de una ciudad durante un periodo."
        cargar={() => api.get('/descuentos')} deps={[version]}
        clave={(d) => d.iddescuento}
        columnas={[
          { titulo: 'Promoción', valor: (d) => <button type="button" className="boton boton-chico" style={{ border: 0, padding: 0, background: 'none', color: 'var(--verde)', textDecoration: 'underline', textAlign: 'left', whiteSpace: 'normal' }} onClick={() => { setElegido(d); setMsg(null); }}>{d.descripcion}</button> },
          { titulo: 'Descuento', valor: (d) => `${d.porcentaje} %`, der: true },
          { titulo: 'Productos', valor: (d) => <>{d.asignaciones}{d.vigentes > 0 && <div><span className="etiqueta-chip">{d.vigentes} vigentes hoy</span></div>}</>, der: true },
        ]}
        campos={[
          { nombre: 'descripcion', etiqueta: 'Descripción', requerido: true, ancho: true },
          { nombre: 'porcentaje', etiqueta: 'Porcentaje de descuento', tipo: 'number', step: '0.01', min: '0', requerido: true, num: true },
        ]}
        vacio={{ descripcion: '', porcentaje: '' }}
        aFormulario={(d) => ({ descripcion: d.descripcion, porcentaje: String(d.porcentaje) })}
        guardar={(d, f) => (f ? api.put(`/descuentos/${f.iddescuento}`, d) : api.post('/descuentos', d))}
        eliminar={async (d) => { await api.del(`/descuentos/${d.iddescuento}`); if (elegido?.iddescuento === d.iddescuento) setElegido(null); }}
        nombreItem={(d) => d.descripcion} textoNuevo="Nueva promoción"
        ayudaPanel="Elige el nombre de una promoción para ver y asignar sus productos, o Editar para cambiar su porcentaje."
      />

      {elegido && (
        <section className="panel" aria-labelledby="titulo-asign" style={{ background: '#FFFFFF' }}>
          <div className="cabecera">
            <div>
              <h2 id="titulo-asign">Productos de «{elegido.descripcion}»</h2>
              <p className="sub">{elegido.porcentaje} % de descuento en la ciudad y el periodo de cada fila.</p>
            </div>
            <button type="button" className="boton" onClick={() => setElegido(null)}>Cerrar</button>
          </div>
          {msg && <Aviso tipo={msg.tipo}>{msg.texto}</Aviso>}
          <form className="filtros" onSubmit={agregar}>
            <div className="campo-grupo" style={{ flex: '1 1 260px' }}>
              <label htmlFor="d-producto">Producto</label>
              <select id="d-producto" className="campo" value={form.idproducto} onChange={(e) => setForm({ ...form, idproducto: e.target.value })}>
                <option value="">Elegir…</option>
                {(productos.datos || []).map((p) => <option key={p.idproducto} value={p.idproducto}>{p.codigo}, {p.nombre}</option>)}
              </select>
            </div>
            <div className="campo-grupo">
              <label htmlFor="d-ciudad">Ciudad</label>
              <select id="d-ciudad" className="campo" value={form.idciudad} onChange={(e) => setForm({ ...form, idciudad: e.target.value })}>
                <option value="">Elegir…</option>
                {(catalogos?.ciudades || []).map((c) => <option key={c.idciudad} value={c.idciudad}>{c.nombre}</option>)}
              </select>
            </div>
            <div className="campo-grupo"><label htmlFor="d-desde">Desde</label><input id="d-desde" type="date" className="campo" value={form.fechainicio} onChange={(e) => setForm({ ...form, fechainicio: e.target.value })} /></div>
            <div className="campo-grupo"><label htmlFor="d-hasta">Hasta</label><input id="d-hasta" type="date" className="campo" value={form.fechafin} onChange={(e) => setForm({ ...form, fechafin: e.target.value })} /></div>
            <button type="submit" className="boton boton-primario">Agregar producto</button>
          </form>
          <div className="tabla-caja">
            <table style={{ minWidth: 640 }}>
              <thead><tr><th scope="col">Producto</th><th scope="col">Ciudad</th><th scope="col">Desde</th><th scope="col">Hasta</th><th scope="col"><span className="oculto">Acciones</span></th></tr></thead>
              <tbody>
                {(asign.datos || []).map((a) => (
                  <tr key={ruta(a)}>
                    <td><div style={{ fontWeight: 500 }}>{a.producto}</div><div className="sub">{a.codigo}{a.vigente && <> <span className="etiqueta-chip">Vigente hoy</span></>}</div></td>
                    <td>{a.ciudad}</td>
                    <td className="num">{fecha(a.fechainicio)}</td>
                    <td>
                      <label className="oculto" htmlFor={`fin-${ruta(a)}`}>Hasta para {a.producto} en {a.ciudad}</label>
                      <input id={`fin-${ruta(a)}`} type="date" className="campo num" style={{ height: 36, width: 150 }} value={editFin[ruta(a)] ?? a.fechafin ?? ''} onChange={(e) => setEditFin({ ...editFin, [ruta(a)]: e.target.value })} />
                    </td>
                    <td className="acciones">
                      <button type="button" className="boton boton-chico" onClick={() => cambiarFin(a)}>Guardar fecha</button>{' '}
                      <BotonEliminar etiqueta={`Quitar ${a.producto}`} onEliminar={() => quitar(a)} />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
            {asign.datos && !asign.datos.length && <p className="vacio">Esta promoción todavía no tiene productos.</p>}
          </div>
          <p className="sub">Si la fecha final queda antes que la inicial, la base de datos rechaza el cambio.</p>
        </section>
      )}
    </>
  );
}

// ------------------------------------------------------------------ Planillas
export function Planillas() {
  const [filtro, setFiltro] = useState({ periodo: '', farmacia: '' });
  const periodos = useDatos(() => api.get('/salarios/periodos'), []);
  const empleados = useDatos(() => api.get('/empleados'), []);
  const porId = Object.fromEntries((empleados.datos || []).map((e) => [String(e.idempleado), e]));

  const vistaPrevia = (form) => {
    const e = porId[form.idempleado];
    if (!e || !form.fechaelaboracion) return <p className="sub">Elige el empleado y la fecha de elaboración para ver el cálculo.</p>;
    const ingreso = new Date(e.fechaingreso);
    const elab = new Date(form.fechaelaboracion);
    let anios = elab.getFullYear() - ingreso.getFullYear();
    if (elab.getMonth() < ingreso.getMonth() || (elab.getMonth() === ingreso.getMonth() && elab.getDate() < ingreso.getDate())) anios -= 1;
    anios = Math.max(0, anios);
    const base = Number(e.sueldobase);
    const antig = Math.round(base * 0.05 * anios * 100) / 100;
    const total = base + antig + Number(form.bonos || 0) - Number(form.descuentos || 0);
    return (
      <dl className="num" style={{ margin: 0, display: 'grid', gridTemplateColumns: '1fr auto', gap: '4px 12px', fontSize: 14 }}>
        <dt className="suave">Sueldo base ({e.cargo})</dt><dd style={{ margin: 0, textAlign: 'right' }}>{bs(base)}</dd>
        <dt className="suave">Antigüedad ({anios} años × 5 %)</dt><dd style={{ margin: 0, textAlign: 'right' }}>{bs(antig)}</dd>
        <dt className="suave">Bonos − descuentos</dt><dd style={{ margin: 0, textAlign: 'right' }}>{bs(Number(form.bonos || 0) - Number(form.descuentos || 0))}</dd>
        <dt style={{ fontWeight: 600 }}>Total a cobrar</dt><dd style={{ margin: 0, textAlign: 'right', fontWeight: 700 }}>{bs(total)}</dd>
      </dl>
    );
  };

  return (
    <Crud
      titulo="Planillas salariales" descripcion={(d) => `${d.length} boletas${filtro.periodo ? ` de ${textoPeriodo(filtro.periodo)}` : ''}, total ${bs(d.reduce((s, x) => s + x.totalcobrar, 0))}`}
      cargar={() => api.get(`/salarios${qs(filtro)}`)} deps={[filtro.periodo, filtro.farmacia]} clave={(s) => s.idsalario}
      buscarEn={(s) => `${s.empleado} ${s.cargo}`} buscarTexto="Nombre del empleado"
      filtros={(
        <>
          <div className="campo-grupo">
            <label htmlFor="s-periodo">Periodo</label>
            <select id="s-periodo" className="campo" value={filtro.periodo} onChange={(e) => setFiltro({ ...filtro, periodo: e.target.value })}>
              <option value="">Todos</option>
              {(periodos.datos || []).map((p) => <option key={p} value={p}>{textoPeriodo(p)}</option>)}
            </select>
          </div>
          <SelectorFarmacia valor={filtro.farmacia} onChange={(v) => setFiltro({ ...filtro, farmacia: v })} todas id="s-farmacia" />
        </>
      )}
      columnas={[
        { titulo: 'Empleado', valor: (s) => <><div style={{ fontWeight: 500 }}>{s.empleado}</div><div className="sub">{s.cargo}, {s.farmacia}</div></> },
        { titulo: 'Periodo', valor: (s) => textoPeriodo(s.periodo) },
        { titulo: 'Base', valor: (s) => bs(s.sueldobase), der: true },
        { titulo: 'Antigüedad', valor: (s) => bs(s.montoantiguedad), der: true },
        { titulo: 'Bonos', valor: (s) => bs(s.bonos), der: true },
        { titulo: 'Descuentos', valor: (s) => bs(s.descuentos), der: true },
        { titulo: 'Total', valor: (s) => <strong>{bs(s.totalcobrar)}</strong>, der: true },
        { titulo: 'Cobro', valor: (s) => <span className="num">{fecha(s.fechacobro)}</span> },
      ]}
      campos={[
        { nombre: 'idempleado', etiqueta: 'Empleado', tipo: 'select', requerido: true, ancho: true, opciones: opciones(empleados.datos, 'idempleado', (e) => `${e.nombre}, ${e.farmacia}`) },
        { nombre: 'periodo', etiqueta: 'Periodo (AAAA-MM)', requerido: true, num: true, placeholder: '2026-11' },
        { nombre: 'fechaelaboracion', etiqueta: 'Elaboración de la boleta', tipo: 'date', requerido: true },
        { nombre: 'bonos', etiqueta: 'Bonos (Bs)', tipo: 'number', step: '0.01', min: '0', num: true },
        { nombre: 'descuentos', etiqueta: 'Descuentos (Bs)', tipo: 'number', step: '0.01', min: '0', num: true },
        { nombre: 'fechacobro', etiqueta: 'Fecha de cobro (desembolso)', tipo: 'date', ancho: true },
      ]}
      vacio={{ idempleado: '', periodo: hoy().slice(0, 7), fechaelaboracion: hoy(), bonos: '0', descuentos: '0', fechacobro: '' }}
      aFormulario={(s) => ({ idempleado: String(s.idempleado), periodo: s.periodo, fechaelaboracion: s.fechaelaboracion, bonos: String(s.bonos), descuentos: String(s.descuentos), fechacobro: s.fechacobro || '' })}
      guardar={(d, s) => (s ? api.put(`/salarios/${s.idsalario}`, d) : api.post('/salarios', d))}
      eliminar={(s) => api.del(`/salarios/${s.idsalario}`)}
      extraFormulario={(form) => <div className="aviso aviso-info">{vistaPrevia(form)}</div>}
      nombreItem={(s) => `la boleta de ${s.empleado}`} textoNuevo="Nueva boleta"
      tituloForm={(s) => (s ? `Boleta de ${s.empleado}` : 'Nueva boleta')}
    />
  );
}

// ------------------------------------------------------------------ Usuarios
export function Usuarios() {
  const { catalogos, usuario } = useSesion();
  const empleados = useDatos(() => api.get('/empleados'), []);
  return (
    <Crud
      titulo="Usuarios del sistema" descripcion={(d) => `${d.filter((u) => u.estado === 'ACTIVO').length} activos de ${d.length}`}
      cargar={() => api.get('/usuarios')} clave={(u) => u.idusuario}
      buscarEn={(u) => `${u.nombreusuario} ${u.empleado || ''} ${u.rol} ${u.farmacia || ''}`} buscarTexto="Usuario, empleado o farmacia"
      claseFila={(u) => (u.estado !== 'ACTIVO' ? 'alerta' : undefined)}
      columnas={[
        { titulo: 'Usuario', valor: (u) => <><div style={{ fontWeight: 500 }}>{u.nombreusuario}</div><div className="sub">{u.empleado || 'Sin empleado asociado'}</div></> },
        { titulo: 'Rol', valor: (u) => u.rol },
        { titulo: 'Farmacia', valor: (u) => u.farmacia || 'Todas' },
        { titulo: 'Estado', valor: (u) => <span className={`etiqueta-chip${u.estado === 'ACTIVO' ? '' : ' gris'}`}>{u.estado === 'ACTIVO' ? 'Activo' : 'Inactivo'}</span> },
      ]}
      campos={[
        { nombre: 'nombreusuario', etiqueta: 'Nombre de usuario', requerido: true, placeholder: 'dtorrico' },
        { nombre: 'contrasena', etiqueta: 'Contraseña', tipo: 'password' },
        { nombre: 'idrol', etiqueta: 'Rol', tipo: 'select', requerido: true, opciones: opciones(catalogos?.roles, 'idrol', 'nombre') },
        { nombre: 'estado', etiqueta: 'Estado', tipo: 'select', requerido: true, opciones: [{ valor: 'ACTIVO', texto: 'Activo' }, { valor: 'INACTIVO', texto: 'Inactivo' }] },
        { nombre: 'idempleado', etiqueta: 'Empleado asociado', tipo: 'select', ancho: true, vacio: 'Ninguno (solo administradores)', opciones: opciones(empleados.datos, 'idempleado', (e) => `${e.nombre}, ${e.farmacia}`) },
      ]}
      vacio={{ nombreusuario: '', contrasena: '', idrol: '3', estado: 'ACTIVO', idempleado: '' }}
      aFormulario={(u) => ({ nombreusuario: u.nombreusuario, contrasena: '', idrol: String(u.idrol), estado: u.estado, idempleado: u.idempleado ? String(u.idempleado) : '' })}
      guardar={(d, u) => (u ? api.put(`/usuarios/${u.idusuario}`, d) : api.post('/usuarios', d))}
      eliminar={(u) => api.del(`/usuarios/${u.idusuario}`)}
      puedeEliminar={(u) => u.idusuario !== usuario.idusuario}
      extraFormulario={(f, u) => <p className="sub">{u ? 'Deja la contraseña vacía para no cambiarla. ' : ''}Mínimo 8 caracteres; se guarda cifrada con SHA-256. Para quitar el acceso a alguien con operaciones registradas, cámbialo a inactivo.</p>}
      nombreItem={(u) => `el usuario ${u.nombreusuario}`} textoNuevo="Nuevo usuario"
    />
  );
}

// ------------------------------------------------------------------ Bitácoras
const PESTANAS = [
  { id: 'ventas', texto: 'Ventas' },
  { id: 'precios', texto: 'Cambios de precio' },
  { id: 'stock', texto: 'Cambios de stock' },
  { id: 'auditoria', texto: 'Auditoría del sistema' },
];

export function Bitacoras() {
  const [tab, setTab] = useState('ventas');
  const datos = useDatos(() => api.get(`/bitacoras/${tab}`), [tab]);
  const filas = datos.datos || [];
  return (
    <>
      <Cabecera titulo="Bitácoras" descripcion="Las llenan los triggers de la base de datos cada vez que se registra una venta o cambia un precio o un stock.">
        <button type="button" className="boton" onClick={datos.recargar}>Actualizar</button>
      </Cabecera>
      <div className="pestanas" role="tablist" aria-label="Bitácoras">
        {PESTANAS.map((p) => (
          <button key={p.id} type="button" role="tab" aria-selected={tab === p.id} aria-controls="panel-bitacora" onClick={() => setTab(p.id)}>{p.texto}</button>
        ))}
      </div>
      {datos.error && <Aviso>{datos.error}</Aviso>}
      <div id="panel-bitacora" role="tabpanel" className="tabla-caja">
        <table style={{ minWidth: 720 }}>
          {tab === 'ventas' && (
            <>
              <thead><tr><th scope="col">Fecha y hora</th><th scope="col">Usuario</th><th scope="col">Acción</th><th scope="col" className="der">Venta</th><th scope="col">Farmacia</th><th scope="col" className="der">Monto total</th></tr></thead>
              <tbody>{filas.map((b) => <tr key={b.idbitacora}><td className="num">{fechaHora(b.fechahora)}</td><td>{b.usuario}</td><td>{b.accion}</td><td className="der num">{b.idventa}</td><td>{b.farmacia || '—'}</td><td className="der num" style={{ fontWeight: 600 }}>{bs(b.montototal)}</td></tr>)}</tbody>
            </>
          )}
          {tab === 'precios' && (
            <>
              <thead><tr><th scope="col">Fecha y hora</th><th scope="col">Usuario</th><th scope="col">Producto</th><th scope="col" className="der">Antes</th><th scope="col" className="der">Ahora</th></tr></thead>
              <tbody>{filas.map((b) => <tr key={b.idbitacora}><td className="num">{fechaHora(b.fechahora)}</td><td>{b.usuario}</td><td>{b.nombreproducto} <span className="sub">(ID {b.idproducto})</span></td><td className="der num">{bs(b.precioanterior)}</td><td className="der num" style={{ fontWeight: 600 }}>{bs(b.precionuevo)}</td></tr>)}</tbody>
            </>
          )}
          {tab === 'stock' && (
            <>
              <thead><tr><th scope="col">Fecha y hora</th><th scope="col">Usuario</th><th scope="col">Farmacia</th><th scope="col">Producto</th><th scope="col" className="der">Antes</th><th scope="col" className="der">Ahora</th><th scope="col" className="der">Cambio</th></tr></thead>
              <tbody>{filas.map((b) => <tr key={b.idbitacora}><td className="num">{fechaHora(b.fechahora)}</td><td>{b.usuario}</td><td>{b.farmacia}</td><td>{b.nombreproducto}</td><td className="der num">{b.cantidadanterior}</td><td className="der num">{b.cantidadnueva}</td><td className={`der num${b.diferencia < 0 ? ' texto-rojo' : ''}`} style={{ fontWeight: 600 }}>{b.diferencia > 0 ? `+${b.diferencia}` : b.diferencia}</td></tr>)}</tbody>
            </>
          )}
          {tab === 'auditoria' && (
            <>
              <thead><tr><th scope="col">Fecha y hora</th><th scope="col">Usuario</th><th scope="col">Tabla</th><th scope="col">Operación</th><th scope="col">Detalle</th></tr></thead>
              <tbody>{filas.map((b) => <tr key={b.idauditoria}><td className="num">{fechaHora(b.fechahora)}</td><td>{b.usuario}</td><td>{b.tablaafectada}</td><td>{b.operacion}</td><td>{b.detalle}</td></tr>)}</tbody>
            </>
          )}
        </table>
        {datos.datos && !filas.length && <p className="vacio">Todavía no hay registros. Aparecen en cuanto alguien registra una venta o cambia un precio o un stock.</p>}
        {!datos.datos && !datos.error && <p className="vacio">Cargando…</p>}
      </div>
      {datos.datos && filas.length > 0 && <p className="sub">Se muestran los {filas.length} registros más recientes.</p>}
    </>
  );
}
