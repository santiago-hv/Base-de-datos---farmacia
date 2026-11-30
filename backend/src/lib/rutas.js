import { Router } from 'express';

/** Router de Express que pasa los errores de funciones async al manejador de errores. */
export function crearRouter() {
  const r = Router();
  for (const metodo of ['get', 'post', 'put', 'delete']) {
    const original = r[metodo].bind(r);
    r[metodo] = (ruta, ...handlers) =>
      original(ruta, ...handlers.map((h) => (req, res, next) => {
        try {
          const p = h(req, res, next);
          if (p && typeof p.catch === 'function') p.catch(next);
        } catch (e) {
          next(e);
        }
      }));
  }
  return r;
}
