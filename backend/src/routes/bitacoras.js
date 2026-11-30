import { crearRouter } from '../lib/rutas.js';
import { pool } from '../db.js';
import { entero } from '../lib/validar.js';

const r = crearRouter();

const limite = (req) => Math.min(entero(req.query.limite || 200, 'Límite', { min: 1 }), 1000);

// Las tres bitácoras las llenan los triggers; aquí solo se consultan, la más reciente primero.
r.get('/ventas', async (req, res) => {
  const { rows } = await pool.query(
    `SELECT b.idbitacora, b.usuario, to_char(b.fechahora, 'YYYY-MM-DD HH24:MI:SS') AS fechahora, b.accion, b.idventa, b.montototal,
            f.nombre AS farmacia
       FROM bitacora_venta b
       LEFT JOIN venta v ON v.idventa = b.idventa
       LEFT JOIN farmacia f ON f.idfarmacia = v.idfarmacia
      ORDER BY b.fechahora DESC, b.idbitacora DESC LIMIT $1`,
    [limite(req)],
  );
  res.json(rows);
});

r.get('/precios', async (req, res) => {
  const { rows } = await pool.query(
    `SELECT idbitacora, idproducto, nombreproducto, precioanterior, precionuevo,
            to_char(fechahora, 'YYYY-MM-DD HH24:MI:SS') AS fechahora, usuario
       FROM bitacora_precio ORDER BY fechahora DESC, idbitacora DESC LIMIT $1`,
    [limite(req)],
  );
  res.json(rows);
});

r.get('/stock', async (req, res) => {
  const { rows } = await pool.query(
    `SELECT b.idbitacora, b.idfarmacia, f.nombre AS farmacia, b.idproducto, b.nombreproducto,
            b.cantidadanterior, b.cantidadnueva, (b.cantidadnueva - b.cantidadanterior) AS diferencia,
            to_char(b.fechahora, 'YYYY-MM-DD HH24:MI:SS') AS fechahora, b.usuario
       FROM bitacora_stock b LEFT JOIN farmacia f ON f.idfarmacia = b.idfarmacia
      ORDER BY b.fechahora DESC, b.idbitacora DESC LIMIT $1`,
    [limite(req)],
  );
  res.json(rows);
});

r.get('/auditoria', async (req, res) => {
  const { rows } = await pool.query(
    `SELECT a.idauditoria, u.nombreusuario AS usuario, a.tablaafectada, a.operacion, a.idregistroafectado,
            to_char(a.fechahora, 'YYYY-MM-DD HH24:MI:SS') AS fechahora, a.detalle
       FROM auditoria_sistema a JOIN usuario u ON u.idusuario = a.idusuario
      ORDER BY a.fechahora DESC, a.idauditoria DESC LIMIT $1`,
    [limite(req)],
  );
  res.json(rows);
});

export default r;
