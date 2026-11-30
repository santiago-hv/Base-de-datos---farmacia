import { invalido } from './errores.js';

export function texto(v, campo, { requerido = true, max = 200 } = {}) {
  const s = (v ?? '').toString().trim();
  if (!s) {
    if (requerido) throw invalido(`Completa el campo ${campo}.`);
    return null;
  }
  if (s.length > max) throw invalido(`${campo} es demasiado largo.`);
  return s;
}

export function entero(v, campo, { requerido = true, min = null } = {}) {
  if (v === '' || v === null || v === undefined) {
    if (requerido) throw invalido(`Completa el campo ${campo}.`);
    return null;
  }
  const n = Number(v);
  if (!Number.isInteger(n)) throw invalido(`${campo} debe ser un número entero.`);
  if (min !== null && n < min) throw invalido(`${campo} debe ser al menos ${min}.`);
  return n;
}

export function decimal(v, campo, { requerido = true, min = null, max = null } = {}) {
  if (v === '' || v === null || v === undefined) {
    if (requerido) throw invalido(`Completa el campo ${campo}.`);
    return null;
  }
  const n = Number(v);
  if (!Number.isFinite(n)) throw invalido(`${campo} debe ser un número.`);
  if (min !== null && n < min) throw invalido(`${campo} no puede ser menor que ${min}.`);
  if (max !== null && n > max) throw invalido(`${campo} no puede ser mayor que ${max}.`);
  return Math.round(n * 100) / 100;
}

export function fecha(v, campo, { requerido = true } = {}) {
  if (!v) {
    if (requerido) throw invalido(`Completa el campo ${campo}.`);
    return null;
  }
  const s = v.toString().slice(0, 10);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(s) || Number.isNaN(Date.parse(s))) throw invalido(`${campo} no es una fecha válida.`);
  return s;
}

/** Teléfono guardado como INT en el modelo: solo dígitos. */
export function telefono(v, campo = 'Teléfono', { requerido = false } = {}) {
  const s = (v ?? '').toString().replace(/\s+/g, '');
  if (!s) {
    if (requerido) throw invalido(`Completa el campo ${campo}.`);
    return null;
  }
  if (!/^\d{6,9}$/.test(s)) throw invalido(`${campo} debe tener entre 6 y 9 dígitos.`);
  return Number(s);
}
