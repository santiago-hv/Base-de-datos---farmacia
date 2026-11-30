import { crearRouter } from '../lib/rutas.js';
import { pool, transaccion, siguienteId, auditar } from '../db.js';
import { permitir } from '../lib/auth.js';
import { noEncontrado, invalido } from '../lib/errores.js';
import { texto, entero } from '../lib/validar.js';
import { datosProducto } from './productos.js';

const r = crearRouter();

const datosMedicamento = (b) => {
  const monodrogas = [...new Set((b.monodrogas || []).map((x) => entero(x, 'Monodroga')))];
  if (!monodrogas.length) throw invalido('Elige al menos una monodroga.');
  return {
    accionterapeutica: texto(b.accionterapeutica, 'Acción terapéutica', { max: 100 }),
    idlaboratorio: entero(b.idlaboratorio, 'Laboratorio'),
    monodrogas,
  };
};

const SELECT = `
  SELECT p.idproducto, p.codigo, p.nombre, p.descripcion, p.preciocompra, p.precioventa,
         p.idcategoria, p.idpresentacion, pr.descripcion AS presentacion,
         m.accionterapeutica, m.idlaboratorio, l.nombre AS laboratorio,
         COALESCE(array_agg(cm.idmonodroga ORDER BY mo.nombre) FILTER (WHERE cm.idmonodroga IS NOT NULL), '{}') AS monodrogas,
         COALESCE(string_agg(mo.nombre, ' + ' ORDER BY mo.nombre), '') AS composicion
    FROM medicamento m
    JOIN producto p ON p.idproducto = m.idproducto
    JOIN presentacion pr ON pr.idpresentacion = p.idpresentacion
    JOIN laboratorio l ON l.idlaboratorio = m.idlaboratorio
    LEFT JOIN composicion_medicamento cm ON cm.idproducto = m.idproducto
    LEFT JOIN monodroga mo ON mo.idmonodroga = cm.idmonodroga`;
const GROUP = ' GROUP BY p.idproducto, pr.descripcion, m.idproducto, l.nombre';

r.get('/', async (req, res) => {
  const buscar = `%${(req.query.buscar || '').trim()}%`;
  const { rows } = await pool.query(
    `${SELECT} WHERE p.nombre ILIKE $1 OR p.codigo ILIKE $1 OR m.accionterapeutica ILIKE $1 ${GROUP} ORDER BY p.codigo`,
    [buscar],
  );
  res.json(rows);
});

async function guardarComposicion(c, id, monodrogas) {
  await c.query('DELETE FROM composicion_medicamento WHERE idproducto = $1', [id]);
  for (const idm of monodrogas) {
    await c.query('INSERT INTO composicion_medicamento (idproducto, idmonodroga) VALUES ($1, $2)', [id, idm]);
  }
}

// Un medicamento es un producto + su fila en medicamento + su composición: se guardan juntos en una transacción.
r.post('/', permitir('admin', 'encargado'), async (req, res) => {
  const p = datosProducto(req.body);
  const m = datosMedicamento(req.body);
  const id = await transaccion(req.usuario, async (c) => {
    const nuevo = await siguienteId(c, 'producto');
    await c.query(
      `INSERT INTO producto (idproducto, codigo, nombre, descripcion, preciocompra, precioventa, idcategoria, idpresentacion)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`,
      [nuevo, p.codigo, p.nombre, p.descripcion, p.preciocompra, p.precioventa, p.idcategoria, p.idpresentacion],
    );
    await c.query('INSERT INTO medicamento (idproducto, accionterapeutica, idlaboratorio) VALUES ($1, $2, $3)', [nuevo, m.accionterapeutica, m.idlaboratorio]);
    await guardarComposicion(c, nuevo, m.monodrogas);
    await auditar(c, req.usuario, 'medicamento', 'INSERT', nuevo, `Registro del medicamento ${p.nombre}`);
    return nuevo;
  });
  const { rows } = await pool.query(`${SELECT} WHERE p.idproducto = $1 ${GROUP}`, [id]);
  res.status(201).json(rows[0]);
});

r.put('/:id', permitir('admin', 'encargado'), async (req, res) => {
  const id = entero(req.params.id, 'ID');
  const p = datosProducto(req.body);
  const m = datosMedicamento(req.body);
  await transaccion(req.usuario, async (c) => {
    const { rowCount } = await c.query(
      'UPDATE medicamento SET accionterapeutica = $2, idlaboratorio = $3 WHERE idproducto = $1',
      [id, m.accionterapeutica, m.idlaboratorio],
    );
    if (!rowCount) throw noEncontrado('El medicamento');
    await c.query(
      `UPDATE producto SET codigo = $2, nombre = $3, descripcion = $4, preciocompra = $5, precioventa = $6,
              idcategoria = $7, idpresentacion = $8 WHERE idproducto = $1`,
      [id, p.codigo, p.nombre, p.descripcion, p.preciocompra, p.precioventa, p.idcategoria, p.idpresentacion],
    );
    await guardarComposicion(c, id, m.monodrogas);
    await auditar(c, req.usuario, 'medicamento', 'UPDATE', id, `Actualización del medicamento ${p.nombre}`);
  });
  const { rows } = await pool.query(`${SELECT} WHERE p.idproducto = $1 ${GROUP}`, [id]);
  res.json(rows[0]);
});

r.delete('/:id', permitir('admin', 'encargado'), async (req, res) => {
  const id = entero(req.params.id, 'ID');
  await transaccion(req.usuario, async (c) => {
    await c.query('DELETE FROM composicion_medicamento WHERE idproducto = $1', [id]);
    const { rowCount } = await c.query('DELETE FROM medicamento WHERE idproducto = $1', [id]);
    if (!rowCount) throw noEncontrado('El medicamento');
    await c.query('DELETE FROM producto WHERE idproducto = $1', [id]);
    await auditar(c, req.usuario, 'medicamento', 'DELETE', id, 'Eliminación de un medicamento');
  });
  res.json({ ok: true });
});

export default r;
