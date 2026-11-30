import { api } from '../lib/api.js';
import { useSesion } from '../lib/sesion.jsx';
import Crud from '../components/Crud.jsx';

export default function Clientes() {
  const { puede } = useSesion();
  return (
    <Crud
      titulo="Clientes" descripcion={(d) => `${d.length} clientes registrados`}
      cargar={() => api.get('/clientes')} clave={(c) => c.idcliente}
      buscarEn={(c) => `${c.nombre} ${c.apellido} ${c.ci} ${c.nit || ''}`} buscarTexto="Nombre, apellido, CI o NIT"
      columnas={[
        { titulo: 'Cliente', valor: (c) => <><div style={{ fontWeight: 500 }}>{c.nombre} {c.apellido}</div><div className="sub">{c.direccion || 'Sin dirección'}</div></> },
        { titulo: 'CI', valor: (c) => <span className="num">{c.ci}</span> },
        { titulo: 'NIT', valor: (c) => <span className="num">{c.nit || '—'}</span> },
        { titulo: 'Teléfono', valor: (c) => <span className="num">{c.telefono || '—'}</span> },
        { titulo: 'Compras', valor: (c) => c.compras, der: true },
      ]}
      campos={[
        { nombre: 'nombre', etiqueta: 'Nombres', requerido: true },
        { nombre: 'apellido', etiqueta: 'Apellidos', requerido: true },
        { nombre: 'ci', etiqueta: 'CI', requerido: true, num: true },
        { nombre: 'nit', etiqueta: 'NIT (opcional)', num: true },
        { nombre: 'telefono', etiqueta: 'Teléfono', num: true, placeholder: '70651234' },
        { nombre: 'direccion', etiqueta: 'Dirección', ancho: true },
      ]}
      vacio={{ nombre: '', apellido: '', ci: '', nit: '', telefono: '', direccion: '' }}
      aFormulario={(c) => ({ nombre: c.nombre, apellido: c.apellido, ci: c.ci, nit: c.nit || '', telefono: c.telefono ? String(c.telefono) : '', direccion: c.direccion || '' })}
      guardar={(d, c) => (c ? api.put(`/clientes/${c.idcliente}`, d) : api.post('/clientes', d))}
      eliminar={puede('admin') ? (c) => api.del(`/clientes/${c.idcliente}`) : undefined}
      nombreItem={(c) => `${c.nombre} ${c.apellido}`} textoNuevo="Nuevo cliente"
    />
  );
}
