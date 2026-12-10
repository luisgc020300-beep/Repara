// functions/origen_documento.js
//
// Un solo aviso por acción (CEO, 2026-12-10). Desde esa fecha, todo
// adjunto de un evento crea también un Documento: las fotos y el PDF de un
// cambio de alcance, los de un presupuesto, las fotos de «Terminar trabajo»
// y el justificante de un pago. Cada una de esas acciones YA avisa por su
// cuenta:
//   - cambio      -> crearCambioAlcance ('cambio_alcance_solicitado')
//   - presupuesto -> enviarPresupuesto ('presupuesto_enviado'). Un borrador
//                    no avisa a nadie a propósito: no está enviado.
//   - finTrabajo  -> finalizarTrabajoPro ('trabajo_pendiente_confirmacion')
//   - pago        -> onPagoCreado ('pago_registrado'), al crear el pago
// así que onDocumentoCreado NO debe avisar otra vez por cada Documento
// (antes, un cambio con fotos y PDF generaba 3 avisos).
//
// El cliente escribe `origen` y `origenId` en el Documento. Como lo escribe
// el cliente, el servidor no se fía: solo se omite el aviso si la acción de
// origen existe de verdad, la hizo la MISMA persona que sube el documento y
// encaja con él (reciente, o el archivo es el mismo). Si no cuadra, el
// documento se trata como uno normal ('manual') y avisa como siempre. Así
// nadie puede silenciar un documento cualquiera inventándose un origen: como
// mucho, silencia el adjunto de una acción suya que ya avisó.
//
// Lógica pura, probada con `node --test` sin emulador
// (functions-tests/origen_documento.test.js).

const ORIGENES = ['manual', 'cambio', 'presupuesto', 'finTrabajo', 'pago'];

/** Ventana en la que el adjunto se considera parte de la acción. */
const VENTANA_ORIGEN_MS = 60 * 60 * 1000;

/** `origen` conocido, o 'manual' para cualquier otra cosa. */
function sanearOrigen(valor) {
  return typeof valor === 'string' && ORIGENES.includes(valor) ? valor : 'manual';
}

/** Milisegundos de un Timestamp de Firestore, Date o número; null si no. */
function msDe(valor) {
  if (valor == null) return null;
  if (typeof valor === 'number') return Number.isFinite(valor) ? valor : null;
  if (valor instanceof Date) return valor.getTime();
  if (typeof valor.toMillis === 'function') return valor.toMillis();
  return null;
}

function esReciente(valor, ahoraMs) {
  const ms = msDe(valor);
  return ms != null && Math.abs(ahoraMs - ms) <= VENTANA_ORIGEN_MS;
}

/**
 * Colección (dentro del registro) donde vive la entidad de origen, o null
 * si no hay que leer ninguna ('manual', 'finTrabajo' -- este se comprueba
 * con el propio registro).
 */
function coleccionDeOrigen(origen) {
  switch (origen) {
    case 'cambio': return 'cambiosAlcance';
    case 'presupuesto': return 'presupuestos';
    case 'pago': return 'pagos';
    default: return null;
  }
}

/**
 * true si la acción de origen ya avisó (o avisará) por su cuenta y, por
 * tanto, onDocumentoCreado no debe avisar.
 *
 * @param {object} p
 * @param {object} p.doc       datos del Documento recién creado
 * @param {object} p.registro  datos del registro al que pertenece
 * @param {object|null} p.entidad datos de la entidad de origen (cambio,
 *   presupuesto o pago con id `doc.origenId`), o null si no existe
 * @param {number} p.ahoraMs
 */
function accionYaAvisa({ doc, registro, entidad, ahoraMs }) {
  const origen = sanearOrigen(doc?.origen);
  const autor = doc?.createdBy;
  if (origen === 'manual' || typeof autor !== 'string' || !autor) return false;

  switch (origen) {
    case 'finTrabajo': {
      // Las fotos del final ya están en el registro (finalizarTrabajoPro):
      // la URL del documento tiene que ser una de ellas.
      const fotos = Array.isArray(registro?.fotosFinalizacion) ? registro.fotosFinalizacion : [];
      return registro?.profesionalUid === autor && typeof doc.url === 'string' && fotos.includes(doc.url);
    }
    case 'cambio':
      return !!entidad && entidad.creadoPorUid === autor && esReciente(entidad.createdAt, ahoraMs);
    case 'presupuesto':
      return !!entidad && entidad.creadoPorUid === autor && esReciente(entidad.fechaCreacion, ahoraMs);
    case 'pago':
      // El justificante del pago es exactamente el archivo del documento, y
      // el pago es reciente: onPagoCreado avisa al crearlo. Un comprobante
      // añadido mucho después (actualizarPago no avisa) sí avisa aquí.
      return !!entidad && entidad.createdBy === autor && esReciente(entidad.createdAt, ahoraMs) &&
        typeof doc.url === 'string' && doc.url !== '' && entidad.comprobante === doc.url;
    default:
      return false;
  }
}

module.exports = {
  ORIGENES,
  VENTANA_ORIGEN_MS,
  sanearOrigen,
  coleccionDeOrigen,
  accionYaAvisa,
};
