import { useMemo, useState } from 'react';
import { useDatos } from '../lib/sesion.jsx';
import { Aviso, BotonEliminar, Cabecera, Campo } from './comunes.jsx';

/**
 * Pantalla de registro, consulta, modificación y eliminación:
 * tabla a la izquierda y formulario a la derecha, como en el prototipo.
 *
 * props principales:
 *   cargar()            -> promesa con la lista de filas (se recarga cuando cambian deps)
 *   columnas            -> [{ titulo, valor: (fila) => contenido, der?: true }]
 *   campos              -> [{ nombre, etiqueta, tipo, opciones, requerido, ancho, soloAlCrear }]
 *   clave(fila)         -> identificador único de la fila
 *   aFormulario(fila)   -> valores del formulario al editar
 *   guardar(datos, fila)-> crea (fila = null) o actualiza
 *   eliminar(fila)      -> opcional
 */
export default function Crud({
  titulo, descripcion, cargar, deps = [], columnas, campos, clave, vacio, aFormulario,
  guardar, eliminar, puedeCrear = true, puedeEditar = () => true, puedeEliminar = () => true,
  buscarEn, buscarTexto = 'Buscar', filtros, nombreItem = () => 'el registro', textoNuevo = 'Nuevo',
  tituloForm = (fila) => (fila ? 'Editar' : textoNuevo), extraFormulario, ayudaPanel, claseFila, soloLectura = false,
}) {
  const { datos, error, recargar } = useDatos(cargar, deps);
  const [busqueda, setBusqueda] = useState('');
  const [editando, setEditando] = useState(null); // null = cerrado, 'nuevo' o la fila
  const [form, setForm] = useState({});
  const [errorForm, setErrorForm] = useState('');
  const [mensaje, setMensaje] = useState(null);
  const [guardando, setGuardando] = useState(false);

  const filas = useMemo(() => {
    const q = busqueda.trim().toLowerCase();
    if (!datos) return [];
    if (!q || !buscarEn) return datos;
    return datos.filter((f) => buscarEn(f).toLowerCase().includes(q));
  }, [datos, busqueda, buscarEn]);

  const abrir = (fila) => {
    setEditando(fila || 'nuevo');
    setForm(fila ? aFormulario(fila) : { ...vacio });
    setErrorForm('');
    setMensaje(null);
  };
  const cerrar = () => { setEditando(null); setErrorForm(''); };
  const filaEditada = editando && editando !== 'nuevo' ? editando : null;

  const enviar = async (e) => {
    e.preventDefault();
    setGuardando(true);
    setErrorForm('');
    try {
      await guardar(form, filaEditada);
      setMensaje({ tipo: 'ok', texto: filaEditada ? 'Cambios guardados.' : 'Registro creado.' });
      setEditando(null);
      recargar();
    } catch (err) {
      setErrorForm(err.message);
    } finally {
      setGuardando(false);
    }
  };

  const borrar = async (fila) => {
    setMensaje(null);
    try {
      await eliminar(fila);
      setMensaje({ tipo: 'ok', texto: `Se eliminó ${nombreItem(fila)}.` });
      if (filaEditada && clave(filaEditada) === clave(fila)) setEditando(null);
      recargar();
    } catch (err) {
      setMensaje({ tipo: 'error', texto: err.message });
    }
  };

  const hayAcciones = !soloLectura && columnasAcciones(puedeEditar, eliminar, puedeEliminar, datos);

  return (
    <>
      <Cabecera titulo={titulo} descripcion={typeof descripcion === 'function' ? (datos ? descripcion(datos) : '') : descripcion}>
        {puedeCrear && !soloLectura && <button type="button" className="boton boton-primario" onClick={() => abrir(null)}>{textoNuevo}</button>}
      </Cabecera>

      {(buscarEn || filtros) && (
        <div className="filtros">
          {buscarEn && (
            <div className="campo-grupo" style={{ flex: '0 1 360px' }}>
              <label htmlFor="buscar">Buscar</label>
              <input id="buscar" type="search" className="campo" placeholder={buscarTexto} value={busqueda} onChange={(e) => setBusqueda(e.target.value)} />
            </div>
          )}
          {filtros}
        </div>
      )}

      {ayudaPanel && !editando && <p className="sub">{ayudaPanel}</p>}
      {mensaje && <Aviso tipo={mensaje.tipo}>{mensaje.texto}</Aviso>}
      {error && <Aviso>{error}</Aviso>}

      <div className="columnas">
        <div className="columna-principal">
          <div className="tabla-caja">
            <table>
              <thead>
                <tr>
                  {columnas.map((c) => <th key={c.titulo} className={c.der ? 'der' : undefined} scope="col">{c.titulo}</th>)}
                  {hayAcciones && <th scope="col"><span className="oculto">Acciones</span></th>}
                </tr>
              </thead>
              <tbody>
                {filas.map((f) => {
                  const elegida = filaEditada && clave(filaEditada) === clave(f);
                  return (
                    <tr key={clave(f)} className={elegida ? 'elegida' : claseFila?.(f)}>
                      {columnas.map((c, i) => <td key={c.titulo} className={c.der ? 'der num' : undefined} style={i === 0 ? { minWidth: 190 } : undefined}>{c.valor(f)}</td>)}
                      {hayAcciones && (
                        <td className="acciones">
                          {puedeEditar(f) && <button type="button" className="boton boton-chico" onClick={() => abrir(f)} aria-label={`Editar ${nombreItem(f)}`}>Editar</button>}{' '}
                          {eliminar && puedeEliminar(f) && <BotonEliminar etiqueta={`Eliminar ${nombreItem(f)}`} onEliminar={() => borrar(f)} />}
                        </td>
                      )}
                    </tr>
                  );
                })}
              </tbody>
            </table>
            {datos && !filas.length && <p className="vacio">{busqueda ? 'Nada coincide con la búsqueda.' : 'Todavía no hay registros.'}</p>}
            {!datos && !error && <p className="vacio">Cargando…</p>}
          </div>
          {datos && <p className="sub num">{filas.length === datos.length ? `${datos.length} registros` : `${filas.length} de ${datos.length} registros`}</p>}
        </div>

        {!soloLectura && editando && (
          <aside className="columna-lateral" aria-label="Formulario">
            <form className="panel" onSubmit={enviar} noValidate>
              <h2>{tituloForm(filaEditada)}</h2>
              <div className="rejilla">
                {campos.map((c) => (
                  <Campo key={c.nombre} c={c} valor={form[c.nombre]} deshabilitado={!!(filaEditada && c.soloAlCrear)}
                    onChange={(v) => setForm((f) => ({ ...f, [c.nombre]: v }))} />
                ))}
              </div>
              {extraFormulario?.(form, filaEditada)}
              {errorForm && <Aviso>{errorForm}</Aviso>}
              <div className="botones">
                <button type="submit" className="boton boton-primario" disabled={guardando}>{guardando ? 'Guardando…' : 'Guardar'}</button>
                <button type="button" className="boton" onClick={cerrar}>Cancelar</button>
              </div>
            </form>
          </aside>
        )}
      </div>
    </>
  );
}

function columnasAcciones(puedeEditar, eliminar, puedeEliminar, datos) {
  if (!datos || !datos.length) return true;
  return datos.some((f) => puedeEditar(f) || (eliminar && puedeEliminar(f)));
}
