/** Error con un código HTTP y un mensaje para mostrar al usuario. */
export class ErrorApp extends Error {
  constructor(status, mensaje) {
    super(mensaje);
    this.status = status;
  }
}

export const noEncontrado = (que) => new ErrorApp(404, `${que} no existe.`);
export const prohibido = () => new ErrorApp(403, 'Tu rol no permite hacer esta operación.');
export const invalido = (mensaje) => new ErrorApp(400, mensaje);

// Mensajes propios para restricciones concretas del modelo
const POR_RESTRICCION = {
  pk_empleado_turno: 'Ese empleado ya tiene asignado ese turno. Edita la asignación existente.',
  pk_stock_existencia: 'Ya existe un lote de ese producto con esa fecha de vencimiento en la farmacia.',
  pk_descuento_producto: 'Ese descuento ya está asignado a ese producto y ciudad desde esa fecha.',
  pk_detalle_venta: 'Un producto aparece dos veces en la venta.',
  pk_composicion_medicamento: 'Una monodroga está repetida en el medicamento.',
  uq_usuario_nombreusuario: 'Ya existe un usuario con ese nombre.',
  uq_usuario_idempleado: 'Ese empleado ya tiene un usuario.',
};

/** Convierte errores de PostgreSQL y de la aplicación en una respuesta clara. */
export function manejarErrores(err, req, res, next) {
  if (res.headersSent) return next(err);
  if (err instanceof ErrorApp) {
    return res.status(err.status).json({ error: err.message });
  }
  if (err.type === 'entity.parse.failed') {
    return res.status(400).json({ error: 'La petición no tiene un JSON válido.' });
  }
  switch (err.code) {
    case 'P0001': // RAISE EXCEPTION de un trigger
      return res.status(400).json({ error: err.message, origen: 'trigger' });
    case '23503': // clave foránea
      if (/still referenced/i.test(err.detail || '')) {
        return res.status(409).json({ error: 'No se puede eliminar: tiene registros relacionados.' });
      }
      return res.status(400).json({ error: 'Uno de los datos elegidos no existe.' });
    case '23505': // único / clave primaria
      return res.status(409).json({ error: POR_RESTRICCION[err.constraint] || 'Ya existe un registro con esos datos.' });
    case '23502': // NOT NULL
      return res.status(400).json({ error: `Falta un dato obligatorio (${err.column}).` });
    case '22P02': case '22007': case '22008': case '22003':
      return res.status(400).json({ error: 'Algún dato tiene un formato inválido.' });
    default:
      console.error(err);
      return res.status(500).json({ error: 'Error interno del servidor.' });
  }
}
