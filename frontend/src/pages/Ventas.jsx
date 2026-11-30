import { useState } from 'react';
import { api, qs } from '../lib/api.js';
import { useSesion, useDatos } from '../lib/sesion.jsx';
import { bs, fecha, plural } from '../lib/formato.js';
import { Aviso, Cabecera, SelectorFarmacia } from '../components/comunes.jsx';

export default function Ventas() {
  const { usuario } = useSesion();
  const [filtros, setFiltros] = useState({ farmacia: '', desde: '', hasta: '', empleado: '', cliente: '' });
  const [aplicados, setAplicados] = useState(filtros);
  const [elegida, setElegida] = useState(null);
  const set = (k) => (v) => setFiltros((f) => ({ ...f, [k]: v, ...(k === 'farmacia' ? { empleado: '' } : {}) }));

  const ventas = useDatos(() => api.get(`/ventas${qs(aplicados)}`), [aplicados]);
  const empleados = useDatos(() => api.get(`/empleados${qs({ farmacia: filtros.farmacia })}`), [filtros.farmacia]);
  const clientes = useDatos(() => api.get('/clientes'), []);
  const detalle = useDatos(() => (elegida ? api.get(`/ventas/${elegida}`) : Promise.resolve(null)), [elegida]);

  const lista = ventas.datos || [];
  const suma = lista.reduce((s, v) => s + v.total, 0);
  const buscar = (e) => { e.preventDefault(); setAplicados(filtros); setElegida(null); };
  const limpiar = () => { const v = { farmacia: '', desde: '', hasta: '', empleado: '', cliente: '' }; setFiltros(v); setAplicados(v); setElegida(null); };

  return (
    <>
      <Cabecera titulo="Historial de ventas"
        descripcion={usuario.rol === 'admin' ? 'Ventas de todas las farmacias, la más reciente primero.' : `Ventas de ${usuario.farmacia}, la más reciente primero.`} />

      <form className="filtros" onSubmit={buscar}>
        <SelectorFarmacia valor={filtros.farmacia} onChange={set('farmacia')} todas id="f-farmacia" />
        <div className="campo-grupo"><label htmlFor="f-desde">Desde</label><input id="f-desde" type="date" className="campo" value={filtros.desde} onChange={(e) => set('desde')(e.target.value)} /></div>
        <div className="campo-grupo"><label htmlFor="f-hasta">Hasta</label><input id="f-hasta" type="date" className="campo" value={filtros.hasta} onChange={(e) => set('hasta')(e.target.value)} /></div>
        <div className="campo-grupo">
          <label htmlFor="f-empleado">Empleado</label>
          <select id="f-empleado" className="campo" value={filtros.empleado} onChange={(e) => set('empleado')(e.target.value)}>
            <option value="">Todos</option>
            {(empleados.datos || []).map((e) => <option key={e.idempleado} value={e.idempleado}>{e.nombre}</option>)}
          </select>
        </div>
        <div className="campo-grupo">
          <label htmlFor="f-cliente">Cliente</label>
          <select id="f-cliente" className="campo" value={filtros.cliente} onChange={(e) => set('cliente')(e.target.value)}>
            <option value="">Todos</option>
            {(clientes.datos || []).map((c) => <option key={c.idcliente} value={c.idcliente}>{c.apellido}, {c.nombre}</option>)}
          </select>
        </div>
        <div className="botones">
          <button type="submit" className="boton boton-primario">Filtrar</button>
          <button type="button" className="boton" onClick={limpiar}>Quitar filtros</button>
        </div>
      </form>

      {ventas.error && <Aviso>{ventas.error}</Aviso>}
      {ventas.datos && <p className="num"><strong>{plural(lista.length, 'venta', 'ventas')}</strong> por un total de <strong>{bs(suma)}</strong>{lista.length >= 300 ? ' (se muestran las 300 más recientes; filtra por fecha para ver otras)' : ''}.</p>}

      <div className="columnas">
        <div className="columna-principal">
          <div className="tabla-caja">
            <table style={{ minWidth: 640 }}>
              <thead>
                <tr>
                  <th scope="col">N.º</th><th scope="col">Fecha</th>
                  {usuario.rol === 'admin' && <th scope="col">Farmacia</th>}
                  <th scope="col">Atendió</th><th scope="col">Cliente</th><th scope="col" className="der">Total</th>
                  <th scope="col"><span className="oculto">Acción</span></th>
                </tr>
              </thead>
              <tbody>
                {lista.map((v) => (
                  <tr key={v.idventa} className={elegida === v.idventa ? 'elegida' : undefined}>
                    <td className="num">{v.idventa}</td>
                    <td className="num" style={{ whiteSpace: 'nowrap' }}>{fecha(v.fecha)}</td>
                    {usuario.rol === 'admin' && <td>{v.farmacia}</td>}
                    <td>{v.empleado}</td>
                    <td>{v.cliente || <span className="suave">Sin cliente</span>}</td>
                    <td className="der num" style={{ whiteSpace: 'nowrap', fontWeight: 600 }}>{bs(v.total)}</td>
                    <td className="acciones"><button type="button" className="boton boton-chico" onClick={() => setElegida(v.idventa)} aria-label={`Ver detalle de la venta ${v.idventa}`}>Ver detalle</button></td>
                  </tr>
                ))}
              </tbody>
            </table>
            {ventas.datos && !lista.length && <p className="vacio">No hay ventas con esos filtros.</p>}
            {!ventas.datos && !ventas.error && <p className="vacio">Cargando…</p>}
          </div>
        </div>

        <aside className="columna-lateral" aria-label="Detalle de la venta">
          <div className="panel">
            {!elegida && <p className="suave">Elige Ver detalle en una venta para ver sus productos.</p>}
            {detalle.error && <Aviso>{detalle.error}</Aviso>}
            {elegida && detalle.datos && detalle.datos.idventa === elegida && (
              <>
                <div>
                  <h2>Venta {detalle.datos.idventa}</h2>
                  <p className="sub num">{fecha(detalle.datos.fecha)}, {detalle.datos.farmacia} ({detalle.datos.ciudad})</p>
                </div>
                <dl style={{ margin: 0, display: 'grid', gridTemplateColumns: 'auto 1fr', gap: '4px 12px', fontSize: 14 }}>
                  <dt className="suave">Atendió</dt><dd style={{ margin: 0 }}>{detalle.datos.empleado}</dd>
                  <dt className="suave">Cliente</dt><dd style={{ margin: 0 }}>{detalle.datos.cliente ? `${detalle.datos.cliente}, CI ${detalle.datos.ci}` : 'Sin cliente registrado'}</dd>
                  {detalle.datos.nit && <><dt className="suave">NIT</dt><dd style={{ margin: 0 }} className="num">{detalle.datos.nit}</dd></>}
                </dl>
                <div>
                  {detalle.datos.detalles.map((d) => (
                    <div className="ticket-linea historial-linea" key={d.idproducto}>
                      <div style={{ flex: '1 1 140px', minWidth: 0 }}>
                        <div style={{ fontWeight: 500 }}>{d.nombre}</div>
                        <div className="sub num">{d.cantidad} × {bs(d.precioventa)}{d.descuentoaplicado > 0 ? `, descuento ${bs(d.descuentoaplicado)}` : ''}</div>
                      </div>
                      <div className="num" style={{ fontWeight: 600 }}>{bs(d.subtotal)}</div>
                    </div>
                  ))}
                </div>
                <div className="total"><span className="suave">Total</span><strong style={{ fontSize: 32 }}>{bs(detalle.datos.total)}</strong></div>
              </>
            )}
          </div>
        </aside>
      </div>
    </>
  );
}
