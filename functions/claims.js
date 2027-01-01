// functions/claims.js
//
// Cálculo de las custom claims que usa storage.rules (auditoría Firebase
// 2027-01-01, M2 y MB-16). Módulo puro, sin firebase-admin, para poder
// probarlo con `node --test` sin emulador (functions-tests/claims.test.js).
//
// Por qué existe:
// - M2: firebase-admin rechaza claims de más de 1000 caracteres
//   (MAX_CLAIMS_PAYLOAD_SIZE). Antes se metían TODOS los registros en los que
//   el profesional había trabajado, terminados incluidos: con unos 42
//   trabajos, setCustomUserClaims fallaba después de guardar la aceptación y
//   el profesional ya no podía subir nada a trabajos nuevos.
// - MB-16: storage.rules solo miraba el id del registro, no la casa; el
//   permiso de un trabajo valía para la misma carpeta en otra vivienda.
//
// Diseño elegido:
// - Solo entran los trabajos ACTIVOS (ni terminado ni archivado). Son los
//   únicos donde el profesional sube algo; las lecturas de archivos de la
//   app van por la URL de descarga (con token), que no pasa por las reglas.
// - `casasPro`: casas donde el profesional tiene algún trabajo activo.
//   storage.rules exige registroId ∈ registrosProId Y casaId ∈ casasPro.
//   Se descartó guardar pares «casa/registro» porque duplican el tamaño por
//   trabajo (~44 bytes frente a ~23 + 23 por casa distinta).
// - Si aun así no cabe (un profesional con muchísimos trabajos activos a la
//   vez), se recorta por prioridad (primero los que están en marcha) y se
//   avisa en el log: nunca se lanza, para no romper la llamada que lo pidió
//   (aceptar una invitación ya guardada, por ejemplo).
// - No se usa firestore.get() en storage.rules: Firestore (nam5) y Storage
//   (europe-west1) están en regiones distintas y Firebase no lo permite.

const MAX_CLAIMS_BYTES = 1000;
// Margen por si firebase-admin cuenta distinto algún carácter.
const PRESUPUESTO_CLAIMS_BYTES = 950;

const ESTADOS_CERRADOS = new Set(['terminado', 'archivado']);

// Orden de prioridad si hay que recortar: primero lo que está en marcha
// (donde de verdad se suben fotos y documentos).
const PRIORIDAD_ESTADO = {
  enCurso: 0,
  presupuestado: 1,
  nuevo: 2,
  pendienteConfirmacion: 3,
  pendientePago: 4,
};

function esActivo(estado) {
  return !ESTADOS_CERRADOS.has(estado);
}

function tamano(claims) {
  return Buffer.byteLength(JSON.stringify(claims), 'utf8');
}

// casaIds: casas de las que es miembro.
// registrosPro: [{ casaId, registroId, estado }] donde es profesionalUid.
// Devuelve { claims, recortados } (recortados = nº de trabajos activos que
// no han cabido).
function calcularClaims(casaIds, registrosPro) {
  const casas = [...new Set((casaIds || []).filter(Boolean))];
  const activos = (registrosPro || [])
    .filter((r) => r && r.registroId && r.casaId && esActivo(r.estado))
    .sort((a, b) => (PRIORIDAD_ESTADO[a.estado] ?? 9) - (PRIORIDAD_ESTADO[b.estado] ?? 9));

  const construir = (lista) => ({
    casaIds: casas,
    registrosProId: [...new Set(lista.map((r) => r.registroId))],
    casasPro: [...new Set(lista.map((r) => r.casaId))],
  });

  let incluidos = activos;
  let claims = construir(incluidos);
  while (incluidos.length > 0 && tamano(claims) > PRESUPUESTO_CLAIMS_BYTES) {
    incluidos = incluidos.slice(0, -1);
    claims = construir(incluidos);
  }
  return { claims, recortados: activos.length - incluidos.length };
}

module.exports = {
  MAX_CLAIMS_BYTES,
  PRESUPUESTO_CLAIMS_BYTES,
  esActivo,
  tamano,
  calcularClaims,
};
