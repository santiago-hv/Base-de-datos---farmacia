/**
 * Pruebas de la API contra una COPIA de la base (DB_NAME=cadena_farmacias_test).
 * Crean y borran datos: nunca las ejecutes sobre la base de la presentación.
 *
 *   createdb cadena_farmacias_test
 *   pg_restore -d cadena_farmacias_test base.dump     (o el script SQL de la base)
 *   DB_NAME=cadena_farmacias_test npm test
 */
import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';

if (!process.env.DB_NAME || !/test/.test(process.env.DB_NAME)) {
  throw new Error('Ejecuta las pruebas con DB_NAME apuntando a una base de prueba (por ejemplo cadena_farmacias_test).');
}

const { app } = await import('../src/index.js');
const { pool } = await import('../src/db.js');

let server;
let base;
const tokens = {};

async function api(metodo, ruta, { token, body } = {}) {
  const res = await fetch(base + ruta, {
    method: metodo,
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  const datos = await res.json().catch(() => null);
  return { status: res.status, datos };
}
const q = async (sql, params) => (await pool.query(sql, params)).rows;

before(async () => {
  server = app.listen(0);
  await new Promise((r) => server.once('listening', r));
  base = `http://127.0.0.1:${server.address().port}/api`;
  for (const [u, p] of [['admin', 'Admin2026*'], ['mantonio', 'mantonio2026'], ['dtorrico', 'dtorrico2026'], ['avillarroel', 'avillarroel2026']]) {
    const r = await api('POST', '/auth/login', { body: { usuario: u, contrasena: p } });
    assert.equal(r.status, 200, `login ${u}`);
    tokens[u] = r.datos.token;
  }
});

after(async () => {
  server.close();
  await pool.end();
});

const admin = () => ({ token: tokens.admin });
const encargado = () => ({ token: tokens.mantonio }); // Encargado, farmacia 1
const cajero = () => ({ token: tokens.dtorrico }); // Cajero, farmacia 1

// ------------------------------------------------------------------ sesión
test('salud y login', async () => {
  assert.equal((await api('GET', '/salud')).datos.ok, true);
  const yo = await api('GET', '/auth/yo', cajero());
  assert.equal(yo.datos.rol, 'cajero');
  assert.equal(yo.datos.idfarmacia, 1);
  assert.equal((await api('POST', '/auth/login', { body: { usuario: 'admin', contrasena: 'mala' } })).status, 401);
  const inactivo = await api('POST', '/auth/login', { body: { usuario: 'nvaca', contrasena: 'nvaca2026' } });
  assert.equal(inactivo.status, 403);
  assert.equal((await api('GET', '/productos')).status, 401);
});

test('catálogos', async () => {
  const r = await api('GET', '/catalogos', cajero());
  assert.equal(r.status, 200);
  assert.equal(r.datos.farmacias.length, 6);
  assert.equal(r.datos.turnos.length, 3);
});

// ------------------------------------------------------------------ módulo 1
test('farmacias: CRUD y restricciones', async () => {
  assert.equal((await api('GET', '/farmacias', cajero())).datos.length, 6);
  assert.equal((await api('POST', '/farmacias', { ...cajero(), body: { nombre: 'X', direccion: 'Y', telefono: '1', idciudad: 1 } })).status, 403);
  const c = await api('POST', '/farmacias', { ...admin(), body: { nombre: 'FarmaVida Prueba', direccion: 'Calle 1', telefono: '4 4000000', idciudad: 1 } });
  assert.equal(c.status, 201);
  const u = await api('PUT', `/farmacias/${c.datos.idfarmacia}`, { ...admin(), body: { nombre: 'FarmaVida Prueba 2', direccion: 'Calle 2', telefono: '4 4000001', idciudad: 2 } });
  assert.equal(u.datos.nombre, 'FarmaVida Prueba 2');
  assert.equal((await api('DELETE', `/farmacias/${c.datos.idfarmacia}`, admin())).status, 200);
  const conEmpleados = await api('DELETE', '/farmacias/1', admin());
  assert.equal(conEmpleados.status, 409);
  assert.match(conEmpleados.datos.error, /registros relacionados/);
});

test('empleados: alcance por farmacia y CRUD', async () => {
  const delCajero = await api('GET', '/empleados?farmacia=3', cajero());
  assert.ok(delCajero.datos.length > 0);
  assert.ok(delCajero.datos.every((e) => e.idfarmacia === 1), 'el cajero solo ve su farmacia aunque pida otra');
  const todos = await api('GET', '/empleados', admin());
  assert.equal(todos.datos.length, 21);
  const body = { nombre: 'Empleado Prueba', direccion: 'Av. Prueba', fechanacimiento: '2000-01-01', telefono: '70000000', titulo: 'Técnico', fechaingreso: '2024-01-15', idfarmacia: 1, idcargo: 2 };
  assert.equal((await api('POST', '/empleados', { ...admin(), body: { ...body, telefono: '12' } })).status, 400);
  const c = await api('POST', '/empleados', { ...admin(), body });
  assert.equal(c.status, 201);
  const u = await api('PUT', `/empleados/${c.datos.idempleado}`, { ...admin(), body: { ...body, nombre: 'Empleado Prueba Editado' } });
  assert.equal(u.datos.nombre, 'Empleado Prueba Editado');
  assert.equal((await api('DELETE', `/empleados/${c.datos.idempleado}`, admin())).status, 200);
  assert.equal((await api('DELETE', '/empleados/4', admin())).status, 409); // tiene ventas
});

test('turnos: consulta por periodo y asignaciones', async () => {
  const sep = await api('GET', '/empleado-turnos?empleado=4&desde=2026-09-01&hasta=2026-09-30', admin());
  assert.deepEqual(sep.datos.map((t) => t.turno).sort(), ['Mañana', 'Noche']);
  assert.equal((await api('GET', '/empleado-turnos', cajero())).status, 403);
  const enc = await api('GET', '/empleado-turnos', encargado());
  assert.ok(enc.datos.every((t) => t.idfarmacia === 1));
  assert.equal((await api('POST', '/empleado-turnos', { ...admin(), body: { idempleado: 5, idturno: 2, fechainicio: '2026-12-10', fechafin: '2026-12-01' } })).status, 400);
  const yaTiene = await api('POST', '/empleado-turnos', { ...admin(), body: { idempleado: 4, idturno: 1, fechainicio: '2026-12-01', fechafin: '2026-12-15' } });
  assert.equal(yaTiene.status, 409);
  assert.match(yaTiene.datos.error, /ya tiene asignado ese turno/);
  const libre = await q(`SELECT e.idempleado, t.idturno FROM empleado e CROSS JOIN turno t
    WHERE NOT EXISTS (SELECT 1 FROM empleado_turno et WHERE et.idempleado = e.idempleado AND et.idturno = t.idturno) LIMIT 1`);
  const { idempleado, idturno } = libre[0];
  assert.equal((await api('POST', '/empleado-turnos', { ...admin(), body: { idempleado, idturno, fechainicio: '2026-12-01', fechafin: '2026-12-15' } })).status, 201);
  const u = await api('PUT', `/empleado-turnos/${idempleado}/${idturno}`, { ...admin(), body: { fechainicio: '2026-12-01', fechafin: '2026-12-31' } });
  assert.equal(u.datos.fechafin, '2026-12-31');
  assert.equal((await api('DELETE', `/empleado-turnos/${idempleado}/${idturno}`, admin())).status, 200);
});

// ------------------------------------------------------------------ módulo 2
test('productos: precio validado por trigger y bitácora de precios', async () => {
  const lista = await api('GET', '/productos?buscar=MED-00', cajero());
  assert.ok(lista.datos.length >= 9);
  assert.equal((await api('POST', '/productos', { ...cajero(), body: {} })).status, 403);
  const body = { codigo: 'TST-001', nombre: 'Producto de prueba', descripcion: 'Prueba', preciocompra: 5, precioventa: 9.5, idcategoria: 2, idpresentacion: 1 };
  const c = await api('POST', '/productos', { ...encargado(), body });
  assert.equal(c.status, 201);
  const cero = await api('PUT', `/productos/${c.datos.idproducto}`, { ...encargado(), body: { ...body, precioventa: 0 } });
  assert.equal(cero.status, 400);
  assert.equal(cero.datos.origen, 'trigger');
  assert.match(cero.datos.error, /debe ser mayor a 0/);
  const sinPrecio = await api('POST', '/productos', { ...encargado(), body: { ...body, codigo: 'TST-002', precioventa: '' } });
  assert.equal(sinPrecio.status, 400);
  assert.equal((await api('PUT', `/productos/${c.datos.idproducto}`, { ...encargado(), body: { ...body, precioventa: 11 } })).status, 200);
  const bit = await q('SELECT * FROM bitacora_precio WHERE idproducto = $1', [c.datos.idproducto]);
  assert.equal(bit.length, 1);
  assert.equal(bit[0].usuario, 'mantonio');
  assert.equal(Number(bit[0].precioanterior), 9.5);
  assert.equal(Number(bit[0].precionuevo), 11);
  assert.equal((await api('DELETE', `/productos/${c.datos.idproducto}`, encargado())).status, 200);
  assert.equal((await api('DELETE', '/productos/20', encargado())).status, 409); // tiene ventas y stock
});

test('medicamentos: producto + medicamento + composición en una transacción', async () => {
  const cat = (await api('GET', '/catalogos', admin())).datos;
  const body = {
    codigo: 'MED-T01', nombre: 'Medicamento de prueba', descripcion: 'Prueba', preciocompra: 10, precioventa: 20,
    idcategoria: 1, idpresentacion: cat.presentaciones[0].idpresentacion,
    accionterapeutica: 'Analgésico', idlaboratorio: cat.laboratorios[0].idlaboratorio,
    monodrogas: [cat.monodrogas[0].idmonodroga, cat.monodrogas[1].idmonodroga],
  };
  assert.equal((await api('POST', '/medicamentos', { ...admin(), body: { ...body, monodrogas: [] } })).status, 400);
  const c = await api('POST', '/medicamentos', { ...admin(), body });
  assert.equal(c.status, 201);
  assert.equal(c.datos.monodrogas.length, 2);
  assert.match(c.datos.composicion, / \+ /);
  const u = await api('PUT', `/medicamentos/${c.datos.idproducto}`, { ...admin(), body: { ...body, monodrogas: [cat.monodrogas[2].idmonodroga] } });
  assert.equal(u.datos.monodrogas.length, 1);
  assert.equal((await api('DELETE', `/medicamentos/${c.datos.idproducto}`, admin())).status, 200);
  assert.equal((await q('SELECT 1 FROM producto WHERE idproducto = $1', [c.datos.idproducto])).length, 0);
  const lista = await api('GET', '/medicamentos', cajero());
  assert.equal(lista.datos.length, 18);
});

test('inventario: alcance, ajuste con bitácora y lotes', async () => {
  const delCajero = await api('GET', '/stock?farmacia=4', cajero());
  assert.ok(delCajero.datos.every((s) => s.idfarmacia === 1));
  assert.equal((await api('GET', '/stock', admin())).status, 400); // el admin debe elegir farmacia
  const lote = delCajero.datos.find((s) => s.idproducto === 33);
  const ruta = `/stock/1/33/${lote.fechavencimiento}`;
  assert.equal((await api('PUT', ruta, { ...cajero(), body: { cantidad: 1, stockminimo: 1 } })).status, 403);
  assert.equal((await api('PUT', `/stock/4/1/2028-06-30`, { ...encargado(), body: { cantidad: 1, stockminimo: 1 } })).status, 403);
  const u = await api('PUT', ruta, { ...encargado(), body: { cantidad: lote.cantidad + 5, stockminimo: lote.stockminimo } });
  assert.equal(u.status, 200);
  const bit = await q('SELECT * FROM bitacora_stock WHERE idfarmacia = 1 AND idproducto = 33 ORDER BY idbitacora DESC LIMIT 1');
  assert.equal(bit[0].usuario, 'mantonio');
  assert.equal(bit[0].cantidadnueva - bit[0].cantidadanterior, 5);
  const nuevo = await api('POST', '/stock', { ...encargado(), body: { idfarmacia: 1, idproducto: 33, fechavencimiento: '2031-01-31', cantidad: 10, stockminimo: 5 } });
  assert.equal(nuevo.status, 201);
  const repetido = await api('POST', '/stock', { ...encargado(), body: { idfarmacia: 1, idproducto: 33, fechavencimiento: '2031-01-31', cantidad: 10, stockminimo: 5 } });
  assert.equal(repetido.status, 409);
  const bajos = await api('GET', '/stock?farmacia=1&bajos=1', admin());
  assert.ok(bajos.datos.every((s) => s.bajominimo));
});

// ------------------------------------------------------------------ módulo 3
test('ventas: registro con triggers, stock por lotes y bitácoras', async () => {
  const prods = await api('GET', '/ventas/productos?buscar=Ibuprofeno 400', cajero());
  const ibu = prods.datos.find((p) => p.idproducto === 2);
  const omep = (await api('GET', '/ventas/productos?buscar=Omeprazol', cajero())).datos[0];
  const lotesAntes = await q('SELECT fechavencimiento, cantidad FROM stock_existencia WHERE idfarmacia = 1 AND idproducto = 2 ORDER BY fechavencimiento');
  const primerLote = lotesAntes[0].cantidad;
  const cant = primerLote + 2; // obliga a vaciar el primer lote y seguir con el siguiente
  const r = await api('POST', '/ventas', { ...cajero(), body: { idcliente: 1, detalles: [{ idproducto: 2, cantidad: cant }, { idproducto: omep.idproducto, cantidad: 1 }] } });
  assert.equal(r.status, 201, JSON.stringify(r.datos));
  const [v] = await q('SELECT idempleado FROM venta WHERE idventa = $1', [r.datos.idventa]);
  assert.equal(v.idempleado, 4, 'atiende el empleado de la cuenta (dtorrico)');
  const esperado = Math.round((ibu.precioventa * cant * (1 - ibu.descuento / 100) + omep.precioventa * (1 - omep.descuento / 100)) * 100) / 100;
  assert.equal(r.datos.total, esperado);
  const lotes = await q('SELECT cantidad FROM stock_existencia WHERE idfarmacia = 1 AND idproducto = 2 ORDER BY fechavencimiento');
  assert.equal(lotes[0].cantidad, 0, 'FEFO: vacía el lote que vence primero');
  assert.equal(lotes[1].cantidad, lotesAntes[1].cantidad - 2);
  const bv = await q('SELECT * FROM bitacora_venta WHERE idventa = $1', [r.datos.idventa]);
  assert.equal(bv[0].usuario, 'dtorrico');
  assert.equal(Number(bv[0].montototal), r.datos.total);
  const bs = await q("SELECT * FROM bitacora_stock WHERE usuario = 'dtorrico' AND idproducto = 2");
  assert.equal(bs.length, 2);
  const det = await api('GET', `/ventas/${r.datos.idventa}`, cajero());
  assert.equal(det.datos.detalles.length, 2);
  assert.equal(det.datos.total, r.datos.total);
  assert.equal(det.datos.cliente, 'María Fernanda Rojas Salazar');
});

test('ventas: stock insuficiente deshace toda la venta', async () => {
  const [antes] = await q('SELECT COUNT(*)::int n FROM venta');
  const stockOmep = await q('SELECT SUM(cantidad)::int s FROM stock_existencia WHERE idfarmacia = 1 AND idproducto = 7');
  const r = await api('POST', '/ventas', { ...cajero(), body: { detalles: [{ idproducto: 7, cantidad: 1 }, { idproducto: 1, cantidad: 100000 }] } });
  assert.equal(r.status, 400);
  assert.match(r.datos.error, /^Paracetamol 500 mg: Stock insuficiente/);
  const [despues] = await q('SELECT COUNT(*)::int n FROM venta');
  assert.equal(despues.n, antes.n);
  const stockOmep2 = await q('SELECT SUM(cantidad)::int s FROM stock_existencia WHERE idfarmacia = 1 AND idproducto = 7');
  assert.equal(stockOmep2[0].s, stockOmep[0].s, 'el omeprazol descontado también se revierte');
});

test('ventas: reglas de farmacia, empleado y descuentos', async () => {
  assert.equal((await api('POST', '/ventas', { ...cajero(), body: { idfarmacia: 3, detalles: [{ idproducto: 7, cantidad: 1 }] } })).status, 403);
  // no se puede elegir quién atiende: se ignora el idempleado enviado y queda el de la cuenta
  const otro = await api('POST', '/ventas', { ...cajero(), body: { idempleado: 7, detalles: [{ idproducto: 7, cantidad: 1 }] } });
  assert.equal(otro.status, 201, JSON.stringify(otro.datos));
  assert.equal((await q('SELECT idempleado FROM venta WHERE idventa = $1', [otro.datos.idventa]))[0].idempleado, 4);
  // el administrador no es un empleado: no registra ventas
  assert.equal((await api('POST', '/ventas', { ...admin(), body: { idfarmacia: 1, detalles: [{ idproducto: 7, cantidad: 1 }] } })).status, 403);
  assert.equal((await api('POST', '/ventas', { ...cajero(), body: { detalles: [] } })).status, 400);
  // un descuento vigente hoy en Cochabamba se aplica solo
  const hoy = (await q('SELECT CURRENT_DATE::text d'))[0].d;
  await api('POST', '/descuentos/2/productos', { ...admin(), body: { idproducto: 33, idciudad: 1, fechainicio: hoy, fechafin: hoy } });
  const p = (await api('GET', '/ventas/productos?buscar=Papel', cajero())).datos[0];
  assert.equal(p.descuento, 10);
  const r = await api('POST', '/ventas', { ...encargado(), body: { detalles: [{ idproducto: 33, cantidad: 2 }] } });
  assert.equal(r.status, 201);
  assert.equal((await q('SELECT idempleado FROM venta WHERE idventa = $1', [r.datos.idventa]))[0].idempleado, 6, 'atiende mantonio');
  const d = await q('SELECT * FROM detalle_venta WHERE idventa = $1', [r.datos.idventa]);
  assert.equal(Number(d[0].descuentoaplicado), Math.round(p.precioventa * 2 * 10) / 100);
  assert.equal((await api('DELETE', `/descuentos/2/productos/33/1/${hoy}`, admin())).status, 200);
  // historial y alcance
  const hist = await api('GET', '/ventas?farmacia=4&limite=5', cajero());
  assert.ok(hist.datos.every((v) => v.idfarmacia === 1));
  const ventaF4 = (await q('SELECT idventa FROM venta WHERE idfarmacia = 4 LIMIT 1'))[0].idventa;
  assert.equal((await api('GET', `/ventas/${ventaF4}`, cajero())).status, 403);
  const porCliente = await api('GET', '/ventas?cliente=1&desde=2026-01-01&hasta=2026-03-31', admin());
  assert.equal(porCliente.datos.length, 16); // dato de la consulta 2 de la fase 2
});

// ------------------------------------------------------------------ módulo 4
test('clientes: CRUD y cliente con compras', async () => {
  const body = { nombre: 'Cliente', apellido: 'De Prueba', telefono: '70000001', direccion: 'Calle 1', ci: '9999999', nit: '' };
  const c = await api('POST', '/clientes', { ...cajero(), body });
  assert.equal(c.status, 201);
  const u = await api('PUT', `/clientes/${c.datos.idcliente}`, { ...cajero(), body: { ...body, apellido: 'Editado' } });
  assert.equal(u.datos.apellido, 'Editado');
  assert.equal((await api('DELETE', `/clientes/${c.datos.idcliente}`, cajero())).status, 403);
  assert.equal((await api('DELETE', `/clientes/${c.datos.idcliente}`, admin())).status, 200);
  const conCompras = await api('DELETE', '/clientes/1', admin());
  assert.equal(conCompras.status, 409);
  assert.equal((await api('GET', '/clientes?buscar=6458721', cajero())).datos[0].compras > 0, true);
});

test('descuentos: CRUD y trigger de fechas', async () => {
  const c = await api('POST', '/descuentos', { ...admin(), body: { descripcion: 'Promo de prueba', porcentaje: 5 } });
  assert.equal(c.status, 201);
  assert.equal((await api('POST', '/descuentos', { ...admin(), body: { descripcion: 'Mal', porcentaje: 150 } })).status, 400);
  const id = c.datos.iddescuento;
  const malo = await api('POST', `/descuentos/${id}/productos`, { ...admin(), body: { idproducto: 1, idciudad: 1, fechainicio: '2026-12-10', fechafin: '2026-12-01' } });
  assert.equal(malo.status, 400);
  assert.equal(malo.datos.origen, 'trigger');
  assert.equal((await api('POST', `/descuentos/${id}/productos`, { ...admin(), body: { idproducto: 1, idciudad: 1, fechainicio: '2026-12-01', fechafin: '2026-12-31' } })).status, 201);
  const maloUpd = await api('PUT', `/descuentos/${id}/productos/1/1/2026-12-01`, { ...admin(), body: { fechafin: '2026-11-01' } });
  assert.equal(maloUpd.status, 400);
  assert.equal((await api('PUT', `/descuentos/${id}/productos/1/1/2026-12-01`, { ...admin(), body: { fechafin: '2026-12-20' } })).status, 200);
  assert.equal((await api('GET', `/descuentos/${id}/productos`, admin())).datos[0].fechafin, '2026-12-20');
  assert.equal((await api('DELETE', `/descuentos/${id}`, admin())).status, 409); // tiene productos
  assert.equal((await api('DELETE', `/descuentos/${id}/productos/1/1/2026-12-01`, admin())).status, 200);
  assert.equal((await api('DELETE', `/descuentos/${id}`, admin())).status, 200);
  assert.equal((await api('POST', '/descuentos', { ...encargado(), body: { descripcion: 'X', porcentaje: 5 } })).status, 403);
});

test('planillas: cálculo de antigüedad y total', async () => {
  assert.equal((await api('GET', '/salarios', encargado())).status, 403);
  // Daniel Torrico ingresó el 2021-03-01: al 2026-11-28 tiene 5 años completos
  const body = { idempleado: 4, periodo: '2026-11', bonos: 100, descuentos: 50, fechaelaboracion: '2026-11-28', fechacobro: '2026-12-01' };
  const c = await api('POST', '/salarios', { ...admin(), body });
  assert.equal(c.status, 201);
  assert.equal(c.datos.sueldobase, 3500);
  assert.equal(c.datos.montoantiguedad, 875);
  assert.equal(c.datos.totalcobrar, 3500 + 875 + 100 - 50);
  assert.equal((await api('POST', '/salarios', { ...admin(), body })).status, 409);
  assert.equal((await api('POST', '/salarios', { ...admin(), body: { ...body, periodo: '11-2026' } })).status, 400);
  const u = await api('PUT', `/salarios/${c.datos.idsalario}`, { ...admin(), body: { ...body, bonos: 0, descuentos: 0 } });
  assert.equal(u.datos.totalcobrar, 4375);
  assert.equal((await api('DELETE', `/salarios/${c.datos.idsalario}`, admin())).status, 200);
  assert.equal((await api('GET', '/salarios?periodo=2026-09', admin())).datos.length, 21);
});

test('usuarios: alta, contraseña SHA-256, desactivación', async () => {
  assert.equal((await api('GET', '/usuarios', encargado())).status, 403);
  const body = { nombreusuario: 'cajero.prueba', contrasena: 'prueba2026', estado: 'ACTIVO', idrol: 3, idempleado: 5 };
  assert.equal((await api('POST', '/usuarios', { ...admin(), body: { ...body, idempleado: null } })).status, 400);
  const c = await api('POST', '/usuarios', { ...admin(), body });
  assert.equal(c.status, 201);
  assert.equal((await api('POST', '/usuarios', { ...admin(), body: { ...body, nombreusuario: 'otro.usuario' } })).status, 409); // un usuario por empleado
  const [{ contrasena }] = await q('SELECT contrasena FROM usuario WHERE idusuario = $1', [c.datos.idusuario]);
  assert.equal(contrasena.length, 64);
  assert.equal((await api('POST', '/auth/login', { body: { usuario: 'cajero.prueba', contrasena: 'prueba2026' } })).status, 200);
  await api('PUT', `/usuarios/${c.datos.idusuario}`, { ...admin(), body: { ...body, contrasena: '', estado: 'INACTIVO' } });
  assert.equal((await api('POST', '/auth/login', { body: { usuario: 'cajero.prueba', contrasena: 'prueba2026' } })).status, 403);
  assert.equal((await api('PUT', '/usuarios/1', { ...admin(), body: { nombreusuario: 'admin', contrasena: '', estado: 'INACTIVO', idrol: 1 } })).status, 400);
  assert.equal((await api('DELETE', `/usuarios/${c.datos.idusuario}`, admin())).status, 200);
  const conAuditoria = await api('DELETE', '/usuarios/2', admin());
  assert.equal(conAuditoria.status, 409);
  assert.match(conAuditoria.datos.error, /inactivo/);
});

test('bitácoras y auditoría: solo el administrador', async () => {
  for (const b of ['ventas', 'precios', 'stock', 'auditoria']) {
    assert.equal((await api('GET', `/bitacoras/${b}`, cajero())).status, 403);
    const r = await api('GET', `/bitacoras/${b}`, admin());
    assert.equal(r.status, 200);
    assert.ok(r.datos.length > 0, `hay registros en ${b}`);
  }
  const aud = await api('GET', '/bitacoras/auditoria?limite=500', admin());
  assert.ok(aud.datos.some((a) => a.usuario === 'dtorrico' && a.tablaafectada === 'venta'));
});
