// Cliente de la API: agrega el token de la sesión y convierte los errores en mensajes claros.
const CLAVE = 'farmavida.token';

export const token = {
  leer: () => localStorage.getItem(CLAVE),
  guardar: (t) => localStorage.setItem(CLAVE, t),
  borrar: () => localStorage.removeItem(CLAVE),
};

let alExpirar = () => {};
export const onSesionExpirada = (fn) => { alExpirar = fn; };

async function pedir(metodo, ruta, body) {
  const t = token.leer();
  let res;
  try {
    res = await fetch(`/api${ruta}`, {
      method: metodo,
      headers: { 'Content-Type': 'application/json', ...(t ? { Authorization: `Bearer ${t}` } : {}) },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
  } catch {
    throw new Error('No hay conexión con el servidor. Revisa que el backend esté encendido.');
  }
  const datos = await res.json().catch(() => null);
  if (!res.ok) {
    if (res.status === 401 && ruta !== '/auth/login') alExpirar();
    const e = new Error(datos?.error || `Error ${res.status}`);
    e.status = res.status;
    e.origen = datos?.origen;
    throw e;
  }
  return datos;
}

/** Arma ?a=1&b=2 sin los valores vacíos. */
export function qs(params) {
  const p = new URLSearchParams();
  for (const [k, v] of Object.entries(params)) if (v !== '' && v !== null && v !== undefined) p.set(k, v);
  const s = p.toString();
  return s ? `?${s}` : '';
}

export const api = {
  get: (r) => pedir('GET', r),
  post: (r, b) => pedir('POST', r, b ?? {}),
  put: (r, b) => pedir('PUT', r, b ?? {}),
  del: (r) => pedir('DELETE', r),
};
