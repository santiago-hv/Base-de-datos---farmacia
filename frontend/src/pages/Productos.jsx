import { useState } from 'react';
import { api, qs } from '../lib/api.js';
import { useSesion } from '../lib/sesion.jsx';
import { bs } from '../lib/formato.js';
import Crud from '../components/Crud.jsx';

const opciones = (lista, valor, texto) => (lista || []).map((x) => ({ valor: String(x[valor]), texto: x[texto] }));

const camposProducto = (catalogos, { conCategoria = true } = {}) => [
  { nombre: 'codigo', etiqueta: 'Código', requerido: true, placeholder: 'MED-019' },
  ...(conCategoria ? [{ nombre: 'idcategoria', etiqueta: 'Categoría', tipo: 'select', requerido: true, opciones: opciones(catalogos?.categorias, 'idcategoria', 'nombre') }] : []),
  { nombre: 'nombre', etiqueta: 'Nombre', requerido: true, ancho: true },
  { nombre: 'descripcion', etiqueta: 'Descripción', ancho: true },
  { nombre: 'idpresentacion', etiqueta: 'Presentación', tipo: 'select', requerido: true, ancho: true, opciones: opciones(catalogos?.presentaciones, 'idpresentacion', 'descripcion') },
  { nombre: 'preciocompra', etiqueta: 'Precio de compra (Bs)', tipo: 'number', step: '0.01', min: '0', requerido: true, num: true },
  { nombre: 'precioventa', etiqueta: 'Precio de venta (Bs)', tipo: 'number', step: '0.01', requerido: true, num: true },
];

const aForm = (p) => ({
  codigo: p.codigo, idcategoria: String(p.idcategoria), nombre: p.nombre, descripcion: p.descripcion || '',
  idpresentacion: String(p.idpresentacion), preciocompra: String(p.preciocompra), precioventa: String(p.precioventa),
});

const ayudaPrecio = <p className="sub">Si cambias el precio de venta, el cambio queda en la bitácora de precios. Un precio de 0 o menos lo rechaza la base de datos.</p>;

export function Productos() {
  const { catalogos } = useSesion();
  const [categoria, setCategoria] = useState('');
  return (
    <Crud
      titulo="Productos" descripcion={(d) => `${d.length} productos en el catálogo de la cadena`}
      cargar={() => api.get(`/productos${qs({ categoria })}`)} deps={[categoria]} clave={(p) => p.idproducto}
      buscarEn={(p) => `${p.codigo} ${p.nombre}`} buscarTexto="Nombre o código"
      filtros={(
        <div className="campo-grupo">
          <label htmlFor="p-categoria">Categoría</label>
          <select id="p-categoria" className="campo" value={categoria} onChange={(e) => setCategoria(e.target.value)}>
            <option value="">Todas</option>
            {(catalogos?.categorias || []).map((c) => <option key={c.idcategoria} value={c.idcategoria}>{c.nombre}</option>)}
          </select>
        </div>
      )}
      columnas={[
        { titulo: 'Producto', valor: (p) => <><div style={{ fontWeight: 500 }}>{p.nombre}</div><div className="sub">{p.codigo}, {p.presentacion}</div></> },
        { titulo: 'Categoría', valor: (p) => <>{p.categoria}{p.esmedicamento && <div><span className="etiqueta-chip">Medicamento</span></div>}</> },
        { titulo: 'Compra', valor: (p) => bs(p.preciocompra), der: true },
        { titulo: 'Venta', valor: (p) => <strong>{bs(p.precioventa)}</strong>, der: true },
      ]}
      campos={camposProducto(catalogos)}
      vacio={{ codigo: '', idcategoria: categoria, nombre: '', descripcion: '', idpresentacion: '', preciocompra: '', precioventa: '' }}
      aFormulario={aForm}
      guardar={(d, p) => (p ? api.put(`/productos/${p.idproducto}`, d) : api.post('/productos', d))}
      eliminar={(p) => api.del(`/productos/${p.idproducto}`)}
      puedeEliminar={(p) => !p.esmedicamento}
      extraFormulario={() => ayudaPrecio}
      nombreItem={(p) => p.nombre} textoNuevo="Nuevo producto"
      ayudaPanel="Elige Editar en un producto para cambiar sus datos o su precio. Los medicamentos se registran y eliminan desde Medicamentos."
    />
  );
}

export function Medicamentos() {
  const { catalogos } = useSesion();
  return (
    <Crud
      titulo="Medicamentos" descripcion={(d) => `${d.length} medicamentos con su laboratorio, acción terapéutica y monodrogas`}
      cargar={() => api.get('/medicamentos')} clave={(m) => m.idproducto}
      buscarEn={(m) => `${m.codigo} ${m.nombre} ${m.accionterapeutica} ${m.composicion} ${m.laboratorio}`} buscarTexto="Nombre, monodroga o acción"
      columnas={[
        { titulo: 'Medicamento', valor: (m) => <><div style={{ fontWeight: 500 }}>{m.nombre}</div><div className="sub">{m.codigo}, {m.presentacion}</div></> },
        { titulo: 'Composición', valor: (m) => m.composicion },
        { titulo: 'Acción', valor: (m) => m.accionterapeutica },
        { titulo: 'Laboratorio', valor: (m) => m.laboratorio },
        { titulo: 'Venta', valor: (m) => bs(m.precioventa), der: true },
      ]}
      campos={[
        ...camposProducto(catalogos, { conCategoria: false }),
        { nombre: 'accionterapeutica', etiqueta: 'Acción terapéutica', requerido: true, placeholder: 'Analgésico' },
        { nombre: 'idlaboratorio', etiqueta: 'Laboratorio', tipo: 'select', requerido: true, opciones: opciones(catalogos?.laboratorios, 'idlaboratorio', 'nombre') },
        { nombre: 'monodrogas', etiqueta: 'Monodrogas que lo componen', tipo: 'casillas', ancho: true, opciones: opciones(catalogos?.monodrogas, 'idmonodroga', 'nombre') },
      ]}
      vacio={{ codigo: '', idcategoria: '1', nombre: '', descripcion: '', idpresentacion: '', preciocompra: '', precioventa: '', accionterapeutica: '', idlaboratorio: '', monodrogas: [] }}
      aFormulario={(m) => ({ ...aForm(m), accionterapeutica: m.accionterapeutica, idlaboratorio: String(m.idlaboratorio), monodrogas: m.monodrogas.map(String) })}
      guardar={(d, m) => (m ? api.put(`/medicamentos/${m.idproducto}`, d) : api.post('/medicamentos', d))}
      eliminar={(m) => api.del(`/medicamentos/${m.idproducto}`)}
      extraFormulario={() => ayudaPrecio}
      nombreItem={(m) => m.nombre} textoNuevo="Nuevo medicamento"
    />
  );
}
