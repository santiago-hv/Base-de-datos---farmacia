export const bs = (n) => `Bs ${Number(n || 0).toFixed(2)}`;

/** '2026-11-30' -> '30/11/2026' */
export const fecha = (s) => {
  if (!s) return '—';
  const [a, m, d] = s.slice(0, 10).split('-');
  return `${d}/${m}/${a}`;
};

/** '2026-11-30 14:05:00' -> '30/11/2026 14:05' */
export const fechaHora = (s) => (s ? `${fecha(s)} ${s.slice(11, 16)}` : '—');

const MESES = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
/** '2026-09' -> 'septiembre 2026' */
export const periodo = (p) => {
  if (!p) return '—';
  const [a, m] = p.split('-');
  return `${MESES.at(Number(m) - 1) || m} ${a}`;
};

export const hoy = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

export const plural = (n, uno, varios) => `${n} ${n === 1 ? uno : varios}`;
