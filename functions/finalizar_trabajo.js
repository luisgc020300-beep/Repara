// functions/finalizar_trabajo.js
//
// «Terminar trabajo» de Pro (CEO, 2026-12-10): al finalizar, el profesional
// declara la garantía que da, la próxima revisión que recomienda y, si
// quiere, sube fotos del trabajo terminado. Aquí vive solo la lógica pura
// (saneado, fechas, qué se escribe en el elemento) para poder probarla con
// `node --test` sin emulador (functions-tests/finalizar_trabajo.test.js);
// la Cloud Function finalizarTrabajoPro (index.js) la usa dentro de su
// transacción.
//
// La garantía la DECLARA el profesional; Repara no la emite ni la valida.

const MESES_MAX = 120;
const MAX_FOTOS_FINALIZACION = 3;
const ALCANCE_MAX_LEN = 120;
const MS_DIA = 24 * 60 * 60 * 1000;

/**
 * Meses enteros entre 0 y 120. `undefined`/`null`/'' valen 0 ("sin
 * garantía", "ninguna revisión"). Cualquier otra cosa (decimales, negativos,
 * texto) devuelve null: quien llama decide si es un error.
 */
function sanearMeses(valor) {
  if (valor === undefined || valor === null || valor === '') return 0;
  const n = typeof valor === 'string' ? Number(valor.trim()) : valor;
  if (typeof n !== 'number' || !Number.isInteger(n) || n < 0 || n > MESES_MAX) return null;
  return n;
}

/**
 * Lo que la IA lee de un presupuesto (classifyDocument): entero 1–120 o
 * null. Más permisivo que [sanearMeses] (redondea "12.0" o "12"), porque es
 * solo una sugerencia que el profesional revisa antes de confirmar.
 */
function sanearMesesSugeridos(valor) {
  if (valor === undefined || valor === null || valor === '') return null;
  const n = typeof valor === 'string' ? Number(valor.trim().replace(',', '.')) : valor;
  if (typeof n !== 'number' || !Number.isFinite(n)) return null;
  const r = Math.round(n);
  return r >= 1 && r <= MESES_MAX ? r : null;
}

/** Texto de "Sobre qué" (alcance de la garantía), recortado; null si vacío. */
function sanearAlcance(valor) {
  if (typeof valor !== 'string') return null;
  const limpio = valor.trim();
  return limpio ? limpio.slice(0, ALCANCE_MAX_LEN) : null;
}

/**
 * 'YYYY-MM-DD' -> { y, m (1-12), d } o null si no es una fecha real.
 */
function parsearFechaDia(texto) {
  if (typeof texto !== 'string') return null;
  const m = texto.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!m) return null;
  const y = Number(m[1]);
  const mes = Number(m[2]);
  const d = Number(m[3]);
  const fecha = new Date(Date.UTC(y, mes - 1, d));
  if (fecha.getUTCFullYear() !== y || fecha.getUTCMonth() !== mes - 1 || fecha.getUTCDate() !== d) return null;
  return { y, m: mes, d };
}

/**
 * Las fechas de día se guardan a las 12:00 UTC: así se ven el mismo día en
 * cualquier huso horario de España (00:00 local en Dart sería el día
 * anterior en UTC y podría cruzar de día al formatearla).
 */
function msDia({ y, m, d }) {
  return Date.UTC(y, m - 1, d, 12);
}

/** Día de hoy en Madrid, a partir de [ahoraMs]. */
function hoyMadrid(ahoraMs) {
  const partes = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Europe/Madrid', year: 'numeric', month: '2-digit', day: '2-digit',
  }).format(new Date(ahoraMs));
  return parsearFechaDia(partes);
}

/**
 * Suma [meses] a un día, recortando al último día del mes si hace falta
 * (31 de enero + 1 mes = 28/29 de febrero, nunca 3 de marzo).
 */
function sumarMeses({ y, m, d }, meses) {
  const total = (y * 12 + (m - 1)) + meses;
  const ny = Math.floor(total / 12);
  const nm = (total % 12) + 1;
  const ultimo = new Date(Date.UTC(ny, nm, 0)).getUTCDate();
  return { y: ny, m: nm, d: Math.min(d, ultimo) };
}

/**
 * Fecha de finalización ("Desde") validada: por defecto hoy (Madrid); no se
 * admite más de 2 años atrás ni más de 31 días en el futuro. null si es
 * inválida.
 */
function resolverFechaFin(texto, ahoraMs) {
  const hoy = hoyMadrid(ahoraMs);
  if (texto === undefined || texto === null || texto === '') return hoy;
  const dia = parsearFechaDia(texto);
  if (!dia) return null;
  const ms = msDia(dia);
  const hoyMs = msDia(hoy);
  if (ms < hoyMs - 2 * 366 * MS_DIA || ms > hoyMs + 31 * MS_DIA) return null;
  return dia;
}

/**
 * URL de descarga de una foto subida por el profesional a la carpeta de
 * ESTE registro (la única donde storage.rules le deja escribir:
 * casas/{cid}/documentos/porRegistro/{eid}/{rid}/). Nunca un dominio ajeno
 * ni otra carpeta -- mismo criterio que urlFotoProfesionalEsValida.
 */
function urlFotoFinalizacionValida(url, { bucket, casaId, elementoId, registroId }) {
  if (typeof url !== 'string' || url.length > 2000) return false;
  const carpeta = encodeURIComponent(`casas/${casaId}/documentos/porRegistro/${elementoId}/${registroId}/`);
  const prefijo = `https://firebasestorage.googleapis.com/v0/b/${bucket}/o/${carpeta}`;
  return url.startsWith(prefijo) && url.includes('alt=media');
}

/**
 * Qué cambia en el ELEMENTO al finalizar (varios profesionales sobre el
 * mismo elemento no se pisan):
 * - garantiaHasta: solo si la nueva es más lejana que la que ya hay.
 * - proximoMantenimiento: si no hay, si la nueva es más cercana, o si la
 *   que había ya vencía antes de este trabajo (se acaba de hacer la
 *   revisión: dejarla "atrasada" sería un aviso falso).
 * Recibe y devuelve milisegundos; devuelve null en cada campo que no cambia.
 */
function cambiosElemento({ garantiaActualMs, proximoActualMs, garantiaNuevaMs, proximoNuevoMs, finMs }) {
  const garantia = garantiaNuevaMs != null && (garantiaActualMs == null || garantiaNuevaMs > garantiaActualMs)
    ? garantiaNuevaMs
    : null;
  const proximo = proximoNuevoMs != null &&
    (proximoActualMs == null || proximoNuevoMs < proximoActualMs || proximoActualMs < finMs)
    ? proximoNuevoMs
    : null;
  return { garantiaHastaMs: garantia, proximoMantenimientoMs: proximo };
}

/**
 * Rechazo de la finalización (CEO, 2026-12-10, decisión 5): qué campos del
 * ELEMENTO hay que devolver a como estaban antes de la declaración.
 * [previo] es lo que finalizarTrabajoPro guardó en el registro
 * (deshacerFinalizacion), en milisegundos: { garantia?: { puestaMs },
 * revision?: { puestaMs, intervaloPuesto } }. [actual] es el elemento hoy.
 * Solo se restaura un campo si sigue teniendo EXACTAMENTE lo que puso esta
 * declaración (misma fecha y mismo registroId en la atribución): si el
 * propietario lo cambió a mano, u otro trabajo lo pisó después, no se toca.
 */
function restauracionElemento({ previo, actual, registroId }) {
  const g = previo?.garantia;
  const r = previo?.revision;
  const garantia = g != null && g.puestaMs != null &&
    actual.garantiaMs === g.puestaMs && actual.garantiaRegistroId === registroId;
  const revision = r != null && r.puestaMs != null &&
    actual.proximoMs === r.puestaMs && actual.revisionRegistroId === registroId;
  const intervalo = revision && r.intervaloPuesto != null && actual.intervalo === r.intervaloPuesto;
  return { garantia, revision, intervalo };
}

/** Texto para el historial: "Garantía de 12 meses sobre X · Revisión en 6 meses". */
function resumenFinalizacion({ garantiaMeses, garantiaAlcance, revisionMeses }) {
  const partes = [];
  if (garantiaMeses > 0) {
    partes.push(`Garantía de ${garantiaMeses} ${garantiaMeses === 1 ? 'mes' : 'meses'}${garantiaAlcance ? ` sobre ${garantiaAlcance}` : ''}`);
  }
  if (revisionMeses > 0) {
    partes.push(`Próxima revisión en ${revisionMeses} ${revisionMeses === 1 ? 'mes' : 'meses'}`);
  }
  return partes.length ? partes.join(' · ') : null;
}

module.exports = {
  MESES_MAX,
  MAX_FOTOS_FINALIZACION,
  sanearMeses,
  sanearMesesSugeridos,
  sanearAlcance,
  parsearFechaDia,
  msDia,
  hoyMadrid,
  sumarMeses,
  resolverFechaFin,
  urlFotoFinalizacionValida,
  cambiosElemento,
  restauracionElemento,
  resumenFinalizacion,
};
