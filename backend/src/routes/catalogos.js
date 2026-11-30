import { crearRouter } from '../lib/rutas.js';
import { pool } from '../db.js';

const r = crearRouter();

/** Listas para los selectores de los formularios. */
r.get('/', async (req, res) => {
  const q = (sql) => pool.query(sql).then((x) => x.rows);
  const [ciudades, cargos, categorias, presentaciones, laboratorios, monodrogas, roles, turnos, farmacias] = await Promise.all([
    q('SELECT idciudad, nombre FROM ciudad ORDER BY nombre'),
    q('SELECT idcargo, nombre, sueldobase FROM cargo ORDER BY idcargo'),
    q('SELECT idcategoria, nombre FROM categoria ORDER BY idcategoria'),
    q('SELECT idpresentacion, descripcion FROM presentacion ORDER BY descripcion'),
    q('SELECT idlaboratorio, nombre FROM laboratorio ORDER BY nombre'),
    q('SELECT idmonodroga, nombre FROM monodroga ORDER BY nombre'),
    q('SELECT idrol, nombre FROM rol ORDER BY idrol'),
    q("SELECT idturno, nombre, to_char(horainicio, 'HH24:MI') AS horainicio, to_char(horafin, 'HH24:MI') AS horafin FROM turno ORDER BY idturno"),
    q('SELECT f.idfarmacia, f.nombre, f.idciudad, c.nombre AS ciudad FROM farmacia f JOIN ciudad c ON c.idciudad = f.idciudad ORDER BY f.idfarmacia'),
  ]);
  res.json({ ciudades, cargos, categorias, presentaciones, laboratorios, monodrogas, roles, turnos, farmacias });
});

export default r;
