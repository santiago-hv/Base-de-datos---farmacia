import { useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { api, qs } from '../lib/api.js';
import { useSesion, useDatos } from '../lib/sesion.jsx';
import { bs, fecha, hoy, plural } from '../lib/formato.js';
import { Aviso, Cabecera, SelectorFarmacia } from '../components/comunes.jsx';

export default function NuevaVenta() {
  const { usuario, catalogos } = useSesion();
  const [farmacia, setFarmacia] = useState(usuario.idfarmacia || '');
  const [busqueda, setBusqueda] = useState('');
  const [carrito, setCarrito] = useState({}); // idproducto -> cantidad
  const [idempleado, setIdempleado] = useState(usuario.idempleado || '');
  const [idcliente, setIdcliente] = useState('');
  const [error, setError] = useState('');
  const [hecho, setHecho] = useState(null);
  const [enviando, setEnviando] = useState(false);

  // El administrador no tiene farmacia propia: arranca con la primera
  useEffect(() => {
    if (!farmacia && catalogos?.farmacias?.length) setFarmacia(String(catalogos.farmacias[0].idfarmacia));
  }, [catalogos, farmacia]);

  const productos = useDatos(() => (farmacia ? api.get(`/ventas/productos${qs({ farmacia })}`) : Promise.resolve(null)), [farmacia]);
  const empleados = useDatos(() => (farmacia ? api.get(`/empleados${qs({ farmacia })}`) : Promise.resolve([])), [farmacia]);
  const clientes = useDatos(() => api.get('/clientes'), []);

  // Al cambiar de farmacia se vacía la venta y se elige a quien atiende
  const cambiarFarmacia = (v) => { setFarmacia(v); setCarrito({}); setError(''); setHecho(null); setIdempleado(''); };
  useEffect(() => {
    const lista = empleados.datos || [];
    if (lista.length && !lista.some((e) => String(e.idempleado) === String(idempleado))) {
      setIdempleado(String(lista.find((e) => e.idempleado === usuario.idempleado)?.idempleado ?? lista[0].idempleado));
    }
  }, [empleados.datos, idempleado, usuario.idempleado]);

  const porId = useMemo(() => Object.fromEntries((productos.datos || []).map((p) => [p.idproducto, p])), [productos.datos]);
  const visibles = useMemo(() => {
    const q = busqueda.trim().toLowerCase();
    const lista = productos.datos || [];
    return (q ? lista.filter((p) => p.nombre.toLowerCase().includes(q) || p.codigo.toLowerCase().includes(q)) : lista).slice(0, 60);
  }, [productos.datos, busqueda]);

  const lineas = Object.entries(carrito).map(([id, cantidad]) => {
    const p = porId[id];
    const bruto = p.precioventa * cantidad;
    const descuento = Math.round(bruto * p.descuento) / 100;
    return { ...p, cantidad, bruto, descuento, subtotal: bruto - descuento, excede: cantidad > p.stock };
  });
  const total = lineas.reduce((s, l) => s + l.subtotal, 0);
  const ahorro = lineas.reduce((s, l) => s + l.descuento, 0);
  const unidades = lineas.reduce((s, l) => s + l.cantidad, 0);

  const poner = (id, cantidad) => {
    setError(''); setHecho(null);
    setCarrito((c) => {
      const n = { ...c };
      if (!cantidad || cantidad < 1) delete n[id]; else n[id] = cantidad;
      return n;
    });
  };

  const registrar = async () => {
    setEnviando(true); setError(''); setHecho(null);
    try {
      const r = await api.post('/ventas', {
        idfarmacia: Number(farmacia),
        idempleado: Number(idempleado),
        idcliente: idcliente ? Number(idcliente) : null,
        detalles: lineas.map((l) => ({ idproducto: l.idproducto, cantidad: l.cantidad })),
      });
      setHecho(r);
      setCarrito({});
      setIdcliente('');
      productos.recargar();
    } catch (e) {
      setError(e.message);
    } finally {
      setEnviando(false);
    }
  };

  const nombreFarmacia = catalogos?.farmacias?.find((f) => String(f.idfarmacia) === String(farmacia));

  return (
    <>
      <Cabecera titulo="Nueva venta" descripcion={nombreFarmacia ? `${nombreFarmacia.nombre}, ${nombreFarmacia.ciudad}. El stock que ves es el de esta farmacia.` : ''}>
        <div className="filtros">
          <SelectorFarmacia valor={farmacia} onChange={cambiarFarmacia} />
          <p className="suave num" style={{ alignSelf: 'center' }}>Fecha: {fecha(hoy())}</p>
        </div>
      </Cabecera>

      <div className="columnas">
        <section className="columna-principal" aria-label="Productos">
          <label htmlFor="buscar-producto" style={{ fontWeight: 600 }}>Buscar producto</label>
          <input id="buscar-producto" type="search" className="campo" placeholder="Nombre o código, por ejemplo MED-002" value={busqueda} onChange={(e) => setBusqueda(e.target.value)} />
          {productos.error && <Aviso>{productos.error}</Aviso>}
          <div className="tabla-caja">
            <table style={{ minWidth: 520 }}>
              <thead>
                <tr><th scope="col">Producto</th><th scope="col" className="der">Precio</th><th scope="col" className="der">Disponible</th><th scope="col"><span className="oculto">Acción</span></th></tr>
              </thead>
              <tbody>
                {visibles.map((p) => (
                  <tr key={p.idproducto}>
                    <td>
                      <div style={{ fontWeight: 500 }}>{p.nombre}</div>
                      <div className="sub">{p.codigo}{p.descuento > 0 && <> <span className="etiqueta-chip">{p.descuento} % de descuento</span></>}</div>
                    </td>
                    <td className="der num" style={{ whiteSpace: 'nowrap' }}>{bs(p.precioventa)}</td>
                    <td className="der num" style={{ whiteSpace: 'nowrap' }}>
                      {p.stock === 0 ? <span className="texto-rojo">Sin stock</span>
                        : p.stock < p.stockminimo ? <span className="texto-ambar">{p.stock} unid., bajo el mínimo</span>
                          : `${p.stock} unid.`}
                    </td>
                    <td className="acciones">
                      <button type="button" className="boton boton-chico boton-borde" aria-label={`Agregar ${p.nombre}`}
                        onClick={() => poner(p.idproducto, (carrito[p.idproducto] || 0) + 1)}>Agregar</button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
            {productos.datos && !visibles.length && <p className="vacio">Ningún producto coincide con la búsqueda. Prueba con el código.</p>}
            {!productos.datos && !productos.error && <p className="vacio">Cargando productos…</p>}
          </div>
          {productos.datos && productos.datos.length > visibles.length && !busqueda && <p className="sub">Se muestran los primeros {visibles.length}. Usa el buscador para encontrar el resto.</p>}
        </section>

        <section className="columna-lateral ticket" aria-label="Venta en curso" style={{ flexBasis: 340 }}>
          <div className="rejilla">
            <div className="campo-grupo">
              <label htmlFor="empleado">Atiende</label>
              <select id="empleado" className="campo" value={idempleado} onChange={(e) => setIdempleado(e.target.value)}>
                {(empleados.datos || []).map((e) => <option key={e.idempleado} value={e.idempleado}>{e.nombre}</option>)}
              </select>
            </div>
            <div className="campo-grupo">
              <label htmlFor="cliente">Cliente (opcional)</label>
              <select id="cliente" className="campo" value={idcliente} onChange={(e) => setIdcliente(e.target.value)}>
                <option value="">Sin cliente registrado</option>
                {(clientes.datos || []).map((c) => <option key={c.idcliente} value={c.idcliente}>{c.nombre} {c.apellido}, CI {c.ci}</option>)}
              </select>
            </div>
          </div>
          <p className="sub" style={{ marginTop: -8 }}>¿Cliente nuevo? Regístralo en <Link to="/clientes">Clientes</Link>.</p>

          {error && <Aviso titulo="No se registró la venta">{error}</Aviso>}
          {hecho && <Aviso tipo="ok" titulo={`Venta ${hecho.idventa} registrada por ${bs(hecho.total)}`}>El stock de la farmacia ya se actualizó.</Aviso>}

          {!lineas.length ? (
            <p className="suave" style={{ padding: '16px 0' }}>Agrega productos desde la lista para empezar la venta.</p>
          ) : (
            <div>
              {lineas.map((l) => (
                <div className="ticket-linea" key={l.idproducto}>
                  <div style={{ flex: '1 1 140px', minWidth: 0 }}>
                    <div style={{ fontWeight: 500 }}>{l.nombre}</div>
                    <div className="sub num">{bs(l.precioventa)} c/u{l.descuento > 0 ? `, −${bs(l.descuento)}` : ''}</div>
                    {l.excede && <div className="texto-ambar" style={{ fontSize: 13 }}>Supera el stock disponible ({l.stock}).</div>}
                  </div>
                  <div className="cantidad">
                    <button type="button" aria-label={`Una unidad menos de ${l.nombre}`} onClick={() => poner(l.idproducto, l.cantidad - 1)}>−</button>
                    <input className="num" aria-label={`Cantidad de ${l.nombre}`} inputMode="numeric" value={l.cantidad}
                      onChange={(e) => poner(l.idproducto, parseInt(e.target.value.replace(/\D/g, ''), 10) || 0)} />
                    <button type="button" aria-label={`Una unidad más de ${l.nombre}`} onClick={() => poner(l.idproducto, l.cantidad + 1)}>+</button>
                  </div>
                  <div className="num" style={{ minWidth: 84, textAlign: 'right', fontWeight: 600 }}>{bs(l.subtotal)}</div>
                </div>
              ))}
            </div>
          )}

          <div className="total">
            <span className="suave">Total a cobrar</span>
            <strong>{bs(total)}</strong>
          </div>
          <p className="sub num" style={{ textAlign: 'right', marginTop: -8 }}>
            {lineas.length ? `${plural(lineas.length, 'producto', 'productos')}, ${plural(unidades, 'unidad', 'unidades')}${ahorro > 0 ? `, ahorro ${bs(ahorro)}` : ''}` : 'Sin productos'}
          </p>
          <button type="button" className="boton boton-primario" style={{ minHeight: 52, fontSize: 16 }} disabled={!lineas.length || !idempleado || enviando} onClick={registrar}>
            {enviando ? 'Registrando…' : 'Registrar venta'}
          </button>
        </section>
      </div>
    </>
  );
}
