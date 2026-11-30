import { useEffect, useState } from 'react';
import { api, qs } from '../lib/api.js';
import { useSesion, useDatos } from '../lib/sesion.jsx';
import { fecha, plural } from '../lib/formato.js';
import { Aviso, Cabecera, SelectorFarmacia } from '../components/comunes.jsx';

export default function Inventario() {
  const { usuario, catalogos, puede } = useSesion();
  const editable = puede('admin', 'encargado');
  const [farmacia, setFarmacia] = useState(usuario.idfarmacia || '');
  const [buscar, setBuscar] = useState('');
  const [soloBajos, setSoloBajos] = useState(false);
  const [elegido, setElegido] = useState(null);
  const [form, setForm] = useState({});
  const [modo, setModo] = useState(null); // 'ajuste' | 'lote'
  const [error, setError] = useState('');
  const [aviso, setAviso] = useState('');

  useEffect(() => {
    if (!farmacia && catalogos?.farmacias?.length) setFarmacia(String(catalogos.farmacias[0].idfarmacia));
  }, [catalogos, farmacia]);

  const lotes = useDatos(() => (farmacia ? api.get(`/stock${qs({ farmacia, bajos: soloBajos ? 1 : '' })}`) : Promise.resolve(null)), [farmacia, soloBajos]);
  const productos = useDatos(() => (editable ? api.get('/productos') : Promise.resolve([])), [editable]);

  const q = buscar.trim().toLowerCase();
  const lista = (lotes.datos || []).filter((l) => !q || l.producto.toLowerCase().includes(q) || l.codigo.toLowerCase().includes(q));
  const bajos = (lotes.datos || []).filter((l) => l.bajominimo).length;
  const clave = (l) => `${l.idproducto}-${l.fechavencimiento}`;

  const ajustar = (l) => { setModo('ajuste'); setElegido(l); setForm({ cantidad: String(l.cantidad), stockminimo: String(l.stockminimo) }); setError(''); setAviso(''); };
  const nuevoLote = () => { setModo('lote'); setElegido(null); setForm({ idproducto: '', fechavencimiento: '', cantidad: '', stockminimo: '10' }); setError(''); setAviso(''); };
  const cerrar = () => { setModo(null); setElegido(null); setError(''); };

  const guardar = async (e) => {
    e.preventDefault();
    setError('');
    try {
      if (modo === 'ajuste') {
        await api.put(`/stock/${farmacia}/${elegido.idproducto}/${elegido.fechavencimiento}`, form);
        setAviso(`${elegido.producto}: de ${elegido.cantidad} a ${form.cantidad} unidades. Quedó registrado en la bitácora de stock.`);
      } else {
        await api.post('/stock', { ...form, idfarmacia: Number(farmacia) });
        setAviso('Lote registrado.');
      }
      cerrar();
      lotes.recargar();
    } catch (err) {
      setError(err.message);
    }
  };

  return (
    <>
      <Cabecera titulo="Inventario" descripcion="Existencias por lote. Cada venta descuenta del lote que vence primero.">
        <div className="filtros">
          <SelectorFarmacia valor={farmacia} onChange={(v) => { setFarmacia(v); cerrar(); }} />
          {editable && <button type="button" className="boton boton-primario" onClick={nuevoLote}>Registrar lote</button>}
        </div>
      </Cabecera>

      <div className="filtros">
        <div className="campo-grupo" style={{ flex: '0 1 360px' }}>
          <label htmlFor="buscar">Buscar</label>
          <input id="buscar" type="search" className="campo" placeholder="Producto o código" value={buscar} onChange={(e) => setBuscar(e.target.value)} />
        </div>
        <label className="casilla" style={{ minHeight: 44 }}>
          <input type="checkbox" checked={soloBajos} onChange={(e) => setSoloBajos(e.target.checked)} />
          Mostrar solo los que hay que reponer
        </label>
        {lotes.datos && !soloBajos && <p className="num" style={{ alignSelf: 'center' }}><strong>{plural(bajos, 'lote está', 'lotes están')}</strong> bajo su stock mínimo.</p>}
      </div>

      {aviso && <Aviso tipo="ok">{aviso}</Aviso>}
      {lotes.error && <Aviso>{lotes.error}</Aviso>}

      <div className="columnas">
        <div className="columna-principal">
          <div className="tabla-caja">
            <table style={{ minWidth: 600 }}>
              <thead>
                <tr>
                  <th scope="col">Producto</th><th scope="col">Vence</th><th scope="col" className="der">Cantidad</th>
                  <th scope="col" className="der">Mínimo</th><th scope="col">Actualizado</th>
                  {editable && <th scope="col"><span className="oculto">Acción</span></th>}
                </tr>
              </thead>
              <tbody>
                {lista.map((l) => (
                  <tr key={clave(l)} className={elegido && clave(elegido) === clave(l) ? 'elegida' : l.bajominimo ? 'alerta' : undefined}>
                    <td><div style={{ fontWeight: 500 }}>{l.producto}</div><div className="sub">{l.codigo}, {l.categoria}</div></td>
                    <td className="num" style={{ whiteSpace: 'nowrap' }}>{fecha(l.fechavencimiento)}{l.vencido && <div className="texto-rojo" style={{ fontSize: 13 }}>Vencido</div>}</td>
                    <td className={`der num${l.bajominimo ? ' texto-ambar' : ''}`} style={{ fontWeight: 600 }}>{l.cantidad}</td>
                    <td className="der num suave">{l.stockminimo}</td>
                    <td className="num suave" style={{ whiteSpace: 'nowrap' }}>{fecha(l.fechaactualizacion)}</td>
                    {editable && <td className="acciones"><button type="button" className="boton boton-chico" onClick={() => ajustar(l)} aria-label={`Ajustar ${l.producto}, lote ${fecha(l.fechavencimiento)}`}>Ajustar</button></td>}
                  </tr>
                ))}
              </tbody>
            </table>
            {lotes.datos && !lista.length && <p className="vacio">{soloBajos ? 'No hay lotes bajo el mínimo.' : 'No hay lotes que coincidan.'}</p>}
            {!lotes.datos && !lotes.error && <p className="vacio">Cargando…</p>}
          </div>
          {lotes.datos && <p className="sub num">{plural(lista.length, 'lote', 'lotes')}</p>}
        </div>

        {editable && (
          <aside className="columna-lateral" aria-label="Ajuste de inventario">
            {!modo && <div className="panel"><p className="suave">Elige Ajustar en un lote para corregir su cantidad, o registra un lote nuevo cuando llega mercadería.</p></div>}
            {modo && (
              <form className="panel" onSubmit={guardar} noValidate>
                {modo === 'ajuste' ? (
                  <div><h2>{elegido.producto}</h2><p className="sub num">Lote que vence el {fecha(elegido.fechavencimiento)}. Antes: {elegido.cantidad} unidades.</p></div>
                ) : <h2>Registrar lote</h2>}
                <div className="rejilla">
                  {modo === 'lote' && (
                    <>
                      <div className="campo-grupo ancho">
                        <label htmlFor="l-producto">Producto</label>
                        <select id="l-producto" className="campo" value={form.idproducto} onChange={(e) => setForm({ ...form, idproducto: e.target.value })}>
                          <option value="">Elegir…</option>
                          {(productos.datos || []).map((p) => <option key={p.idproducto} value={p.idproducto}>{p.codigo}, {p.nombre}</option>)}
                        </select>
                      </div>
                      <div className="campo-grupo ancho">
                        <label htmlFor="l-vence">Fecha de vencimiento</label>
                        <input id="l-vence" type="date" className="campo" value={form.fechavencimiento} onChange={(e) => setForm({ ...form, fechavencimiento: e.target.value })} />
                      </div>
                    </>
                  )}
                  <div className="campo-grupo">
                    <label htmlFor="l-cantidad">{modo === 'ajuste' ? 'Cantidad nueva' : 'Cantidad'}</label>
                    <input id="l-cantidad" type="number" min="0" className="campo num" value={form.cantidad} onChange={(e) => setForm({ ...form, cantidad: e.target.value })} />
                  </div>
                  <div className="campo-grupo">
                    <label htmlFor="l-minimo">Stock mínimo</label>
                    <input id="l-minimo" type="number" min="0" className="campo num" value={form.stockminimo} onChange={(e) => setForm({ ...form, stockminimo: e.target.value })} />
                  </div>
                </div>
                {modo === 'ajuste' && <p className="sub">El cambio de cantidad queda en la bitácora de stock con tu usuario y la hora.</p>}
                {error && <Aviso>{error}</Aviso>}
                <div className="botones">
                  <button type="submit" className="boton boton-primario">{modo === 'ajuste' ? 'Guardar ajuste' : 'Registrar lote'}</button>
                  <button type="button" className="boton" onClick={cerrar}>Cancelar</button>
                </div>
              </form>
            )}
          </aside>
        )}
      </div>
    </>
  );
}
