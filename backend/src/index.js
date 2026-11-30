import 'dotenv/config';
import express from 'express';
import cors from 'cors';
import path from 'node:path';
import fs from 'node:fs';
import { fileURLToPath } from 'node:url';
import { pool } from './db.js';
import { autenticar, permitir } from './lib/auth.js';
import { manejarErrores } from './lib/errores.js';

import auth from './routes/auth.js';
import catalogos from './routes/catalogos.js';
import farmacias from './routes/farmacias.js';
import empleados from './routes/empleados.js';
import turnos from './routes/turnos.js';
import productos from './routes/productos.js';
import medicamentos from './routes/medicamentos.js';
import stock from './routes/stock.js';
import ventas from './routes/ventas.js';
import clientes from './routes/clientes.js';
import descuentos from './routes/descuentos.js';
import salarios from './routes/salarios.js';
import usuarios from './routes/usuarios.js';
import bitacoras from './routes/bitacoras.js';

export const app = express();
app.use(cors());
app.use(express.json());

app.get('/api/salud', async (req, res) => {
  try {
    await pool.query('SELECT 1');
    res.json({ ok: true, base: process.env.DB_NAME || 'cadena_farmacias' });
  } catch {
    res.status(503).json({ ok: false, error: 'No se pudo conectar a PostgreSQL. Revisa el archivo .env.' });
  }
});

app.use('/api/auth', auth);

// Desde aquí todas las rutas exigen haber iniciado sesión
const api = express.Router();
api.use(autenticar);
api.use('/catalogos', catalogos);
api.use('/farmacias', farmacias);
api.use('/empleados', empleados);
api.use('/empleado-turnos', turnos);
api.use('/productos', productos);
api.use('/medicamentos', medicamentos);
api.use('/stock', stock);
api.use('/ventas', ventas);
api.use('/clientes', clientes);
api.use('/descuentos', descuentos);
api.use('/salarios', permitir('admin'), salarios);
api.use('/usuarios', permitir('admin'), usuarios);
api.use('/bitacoras', permitir('admin'), bitacoras);
app.use('/api', api);
app.use('/api', (req, res) => res.status(404).json({ error: 'Ruta no encontrada.' }));

// En producción, el mismo servidor entrega el frontend compilado (frontend/dist)
const dist = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../frontend/dist');
if (fs.existsSync(dist)) {
  app.use(express.static(dist));
  app.get('*', (req, res) => res.sendFile(path.join(dist, 'index.html')));
}

app.use(manejarErrores);
