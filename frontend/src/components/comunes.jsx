import { useEffect, useState } from 'react';
import { useSesion } from '../lib/sesion.jsx';

export function Cabecera({ titulo, descripcion, children }) {
  return (
    <header className="cabecera">
      <div>
        <h1>{titulo}</h1>
        {descripcion && <p className="num">{descripcion}</p>}
      </div>
      {children}
    </header>
  );
}

export function Aviso({ tipo = 'error', titulo, children }) {
  if (!children && !titulo) return null;
  return (
    <div className={`aviso aviso-${tipo}`} role={tipo === 'error' ? 'alert' : 'status'}>
      {titulo && <strong>{titulo}</strong>}
      {children}
    </div>
  );
}

/** Campo de formulario: text, number, date, password, select o casillas (varias opciones). */
export function Campo({ c, valor, onChange, deshabilitado }) {
  const id = `campo-${c.nombre}`;
  const comun = { id, className: `campo${c.num ? ' num' : ''}`, disabled: deshabilitado, required: c.requerido };
  let control;
  if (c.tipo === 'select') {
    control = (
      <select {...comun} value={valor ?? ''} onChange={(e) => onChange(e.target.value)}>
        <option value="">{c.vacio || 'Elegir…'}</option>
        {(c.opciones || []).map((o) => <option key={o.valor} value={o.valor}>{o.texto}</option>)}
      </select>
    );
  } else if (c.tipo === 'casillas') {
    const lista = Array.isArray(valor) ? valor.map(String) : [];
    control = (
      <div className="casillas" id={id} role="group" aria-labelledby={`${id}-et`}>
        {(c.opciones || []).map((o) => (
          <label key={o.valor}>
            <input type="checkbox" disabled={deshabilitado} checked={lista.includes(String(o.valor))}
              onChange={(e) => onChange(e.target.checked ? [...lista, String(o.valor)] : lista.filter((x) => x !== String(o.valor)))} />
            {o.texto}
          </label>
        ))}
      </div>
    );
  } else {
    control = (
      <input {...comun} type={c.tipo || 'text'} value={valor ?? ''} step={c.step} min={c.min} placeholder={c.placeholder}
        autoComplete={c.tipo === 'password' ? 'new-password' : 'off'} onChange={(e) => onChange(e.target.value)} />
    );
  }
  return (
    <div className={`campo-grupo${c.ancho ? ' ancho' : ''}`}>
      {c.tipo === 'casillas'
        ? <span className="etiqueta" id={`${id}-et`}>{c.etiqueta}</span>
        : <label htmlFor={id}>{c.etiqueta}</label>}
      {control}
      {c.ayuda && <span className="sub">{c.ayuda}</span>}
    </div>
  );
}

/** Eliminar en dos pasos: el primer clic pide confirmación en el mismo lugar. */
export function BotonEliminar({ onEliminar, etiqueta }) {
  const [confirmar, setConfirmar] = useState(false);
  useEffect(() => {
    if (!confirmar) return undefined;
    const t = setTimeout(() => setConfirmar(false), 4000);
    return () => clearTimeout(t);
  }, [confirmar]);
  return (
    <button type="button" aria-label={confirmar ? `Confirmar: ${etiqueta}` : etiqueta}
      className={`boton boton-chico boton-peligro${confirmar ? ' confirmar' : ''}`}
      onClick={() => (confirmar ? (setConfirmar(false), onEliminar()) : setConfirmar(true))}>
      {confirmar ? 'Confirmar' : 'Eliminar'}
    </button>
  );
}

/** Selector de farmacia: solo el administrador puede cambiarla; los demás ven la suya fija. */
export function SelectorFarmacia({ valor, onChange, todas = false, id = 'farmacia' }) {
  const { usuario, catalogos } = useSesion();
  if (usuario.rol !== 'admin') {
    return (
      <div className="campo-grupo">
        <span className="etiqueta">Farmacia</span>
        <span style={{ minHeight: 44, display: 'flex', alignItems: 'center', fontWeight: 600 }}>{usuario.farmacia}</span>
      </div>
    );
  }
  return (
    <div className="campo-grupo">
      <label htmlFor={id}>Farmacia</label>
      <select id={id} className="campo" style={{ minWidth: 240 }} value={valor ?? ''} onChange={(e) => onChange(e.target.value)}>
        {todas && <option value="">Todas las farmacias</option>}
        {(catalogos?.farmacias || []).map((f) => <option key={f.idfarmacia} value={f.idfarmacia}>{f.nombre}, {f.ciudad}</option>)}
      </select>
    </div>
  );
}
