// functions/index.js
// Cloud Functions para Repara — casas, invitación de miembros y clasificación
// de documentos por IA.
// Deploy: firebase deploy --only functions

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onDocumentCreated, onDocumentWritten } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineSecret } = require('firebase-functions/params');
const { initializeApp, getApps } = require('firebase-admin/app');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');
const { getMessaging } = require('firebase-admin/messaging');
const { getStorage } = require('firebase-admin/storage');
const crypto = require('crypto');
const { sanearSugerenciaDocumento } = require('./sugerencia_documento');
const finTrabajo = require('./finalizar_trabajo');
const origenDocumento = require('./origen_documento');
const limpiezaCuentas = require('./limpieza_cuentas');
const { parsearInstanteCita, formatearFechaCita } = require('./fechas_cita');
const { calcularClaims } = require('./claims');

// Guard idempotente (noviembre 2026): en producción nunca hay una app por
// defecto ya creada, así que esto sigue llamando a initializeApp() exacto
// igual que antes -- el único caso que cambia es functions-tests/, que
// necesita requerir este archivo directamente para probar
// _enviarRecordatoriosParaTests() (no es una Cloud Function invocable por
// HTTP) y ya ha inicializado su propia app por defecto en helpers.js.
if (!getApps().length) initializeApp();
const db = getFirestore();

const REGION = 'europe-west1';
const MAX_MIEMBROS_CASA = 10;

// Coordinación eliminarCuenta <-> joinCasa (auditoría R12, octubre 2026):
// ver el comentario junto a eliminarCuenta para el diseño completo. 2
// minutos es mucho más que cualquier duración real observada para la fase
// destructiva de una sola casa (decenas de ms a ~3s en las pruebas de R10/
// R11, incluso con Storage real de por medio) y lo bastante corto para que
// un intento abandonado no bloquee la casa de forma indefinida.
const TTL_BLOQUEO_ELIMINACION_MS = 2 * 60 * 1000;

function bloqueoEliminacionActivo(casa) {
  if (!casa.eliminandoDesde) return false;
  return Date.now() - casa.eliminandoDesde.toMillis() < TTL_BLOQUEO_ELIMINACION_MS;
}

// M3 (auditoría Firebase 2027-01-01): los triggers que escriben DENTRO de
// una vivienda (historial, resumen/pendientes) no deben hacerlo mientras
// esa vivienda, o el registro, se está borrando: recursiveDelete dispara un
// trigger por documento y lo que escribían volvía a crear datos bajo una
// vivienda ya borrada. eliminarCuenta marca la casa (eliminandoDesde) y
// eliminarRegistro/eliminarElemento marcan sus registros antes de borrar.
async function viviendaEnBorrado(casaId) {
  const snap = await db.collection('casas').doc(casaId).get();
  return !snap.exists || bloqueoEliminacionActivo(snap.data());
}

// Secreto propio de Repara -- nunca se reutiliza el de RiskRunner/Convive,
// aunque los tres proyectos usen el mismo patrón de proxy a Anthropic.
const _anthropicKey = defineSecret('ANTHROPIC_API_KEY');

// Secreto del desplazamiento de privacidad de Cercanos (ver
// buscarProfesionalesCercanos) -- CORRECCIÓN (revisión de seguridad
// automática, noviembre 2026): la primera versión derivaba el
// desplazamiento de sha256(uid) a secas, sin ninguna clave. Un uid de
// profesional NO es secreto -- cualquier propietario para el que haya
// trabajado lo conoce (registro.profesionalUid), así que cualquiera de
// ellos podía recalcular el mismo hash y RESTARLO de la distancia
// devuelta para recuperar la distancia real exacta, anulando la
// protección por completo. Con HMAC-SHA256 y esta clave (solo vive en
// Secret Manager, nunca en el código ni en ninguna respuesta), nadie sin
// acceso al proyecto de Firebase puede reproducir el desplazamiento.
const _cercanosSecreto = defineSecret('CERCANOS_DESPLAZAMIENTO_SECRET');

// El valor guardado en Secret Manager llevaba un BOM (U+FEFF) al principio
// -- invisible al revisarlo, pero fetch() revienta con "Cannot convert
// argument to a ByteString" en CADA llamada porque 65279 no cabe en un
// header HTTP (confirmado en los logs de producción, noviembre 2026: el
// escaneo con IA llevaba fallando el 100% de las veces). trim() quita
// también un posible salto de línea final de cuando se pegó el valor.
function clavesAnthropicLimpia() {
  return _anthropicKey.value().replace(/^﻿/, '').trim();
}

// Sin 0/O/1/I/L -- se confunden fácil al leer un código en voz alta o a mano.
const JOIN_CODE_CHARS = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

// =============================================================================
// LÍMITE DIARIO DE USO DE IA (auditoría de seguridad, octubre 2026) -- App
// Check sigue en modo Monitor (no Enforce) porque las builds actuales son
// sideloaded, no vienen de una tienda, y Enforce las bloquearía a todas.
// Mientras tanto, esto acota el coste real de Anthropic por usuario ante un
// bucle de reintento o un abuso puntual, sin depender de App Check.
// Generoso a propósito: nunca debe notarse en uso normal.
// =============================================================================
const LIMITE_IA_DIARIO = 30;

async function verificarYRegistrarUsoIA(uid) {
  const hoy = new Date().toISOString().slice(0, 10);
  const ref = db.collection('usoIA').doc(`${uid}_${hoy}`);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const actual = snap.exists ? (snap.data().llamadas || 0) : 0;
    if (actual >= LIMITE_IA_DIARIO) {
      throw new HttpsError(
        'resource-exhausted',
        'Has alcanzado el límite diario de análisis con IA. Inténtalo de nuevo mañana.'
      );
    }
    tx.set(ref, { uid, fecha: hoy, llamadas: actual + 1, ultimaLlamada: FieldValue.serverTimestamp() }, { merge: true });
  });
}

// Límite de intentos para endpoints que canjean un código de 6 caracteres
// (joinCasa, canjearCodigoInvitacion) -- auditoría de seguridad, octubre
// 2026. Ninguno de los dos tenía ningún límite: un atacante autenticado
// podía scriptear intentos sin freno. 729M combinaciones hacen la fuerza
// bruta poco práctica hoy, pero "poco práctica" no es lo mismo que
// "protegida" -- esto cuenta TODOS los intentos (válidos o no), así que
// adivinar a ciegas se vuelve inviable mucho antes de acercarse al límite.
const LIMITE_INTENTOS_CODIGO = 20;

async function verificarYRegistrarIntentoCodigo(uid, accion) {
  const hoy = new Date().toISOString().slice(0, 10);
  const ref = db.collection('intentosCodigo').doc(`${uid}_${accion}_${hoy}`);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const actual = snap.exists ? (snap.data().intentos || 0) : 0;
    if (actual >= LIMITE_INTENTOS_CODIGO) {
      throw new HttpsError('resource-exhausted', 'Demasiados intentos. Inténtalo de nuevo mañana.');
    }
    tx.set(ref, { uid, accion, fecha: hoy, intentos: actual + 1 }, { merge: true });
  });
}

// =============================================================================
// CUSTOM CLAIMS (octubre 2026) -- Storage y Firestore están en regiones
// distintas (Firestore en nam5/EE.UU., Storage en europe-west1), y Firebase
// solo permite que storage.rules lea Firestore con firestore.get() cuando
// ambos servicios comparten región. Como no es el caso aquí, storage.rules
// no puede comprobar "¿eres miembro de esta casa?" leyendo Firestore
// directamente -- en su lugar lee un custom claim del token de Auth
// (casaIds/registrosProId), que SÍ viaja con cada petición sin depender de
// la región.
//
// CORRECCIÓN DE SEGURIDAD (P0, noviembre 2026): esta función decía calcular
// las claims "a partir del mismo estado de Firestore que ya es la fuente de
// verdad", pero leía users/{uid}.casaIds/registrosProRefs -- un documento
// que firestore.rules deja escribir libremente a su propio dueño. Un
// cliente podía escribirse a mano el id de una casa o un registro ajenos
// ahí y, llamando a sincronizarClaims (función pública, solo exige estar
// autenticado), conseguir ese id en su token -- y storage.rules, que SOLO
// mira el token (nunca Firestore, por la limitación de región de arriba),
// le daría acceso real a los documentos/fotos de esa casa o registro
// ajenos. Ahora las claims se derivan SIEMPRE de la pertenencia real:
// casas/{cid}.members (nunca escribible por el cliente, solo por
// createCasa/joinCasa/eliminarCuenta) y registros/{rid}.profesionalUid
// (nunca escribible por el cliente, solo por responderInvitacion) --
// users/{uid}.casaIds/registrosProRefs ya no se leen aquí para nada; además
// firestore.rules ahora bloquea que el cliente los toque directamente (ver
// comentario junto a esas reglas), así que esta función es la única fuente
// real de las claims en ambos sentidos.
// =============================================================================
async function sincronizarClaimsUid(uid) {
  const [casasSnap, registrosSnap] = await Promise.all([
    db.collection('casas').where('members', 'array-contains', uid).get(),
    db.collectionGroup('registros').where('profesionalUid', '==', uid).get(),
  ]);
  const casaIds = casasSnap.docs.map((d) => d.id);
  // M2 / MB-16 (auditoría Firebase 2027-01-01): solo trabajos activos, con
  // la casa aparte (casasPro) y recorte si no cabe -- ver claims.js.
  const registrosPro = registrosSnap.docs.map((d) => ({
    casaId: d.ref.parent.parent.parent.parent.id,
    registroId: d.id,
    estado: d.data().estado,
  }));
  const { claims, recortados } = calcularClaims(casaIds, registrosPro);
  if (recortados > 0) {
    console.warn(`sincronizarClaimsUid: ${uid} tiene ${recortados} trabajos activos que no caben en las claims`);
  }
  await getAuth().setCustomUserClaims(uid, claims);
  // Trabajos fantasma en Pro (prueba del CEO, 2026-12-09): limpia las refs
  // que quedaron huérfanas antes de que existiera
  // onRegistroProBorradoQuitaRef. Se reutiliza la consulta de arriba para
  // no leer nada más en el caso normal (sin huérfanas). Un fallo aquí nunca
  // debe romper la sincronización de claims.
  try {
    const vivos = new Set(registrosSnap.docs.map((d) => `${d.ref.parent.parent.parent.parent.id}/${d.id}`));
    await podarRegistrosProRefs(uid, (r) => !vivos.has(`${r.casaId}/${r.registroId}`));
  } catch (e) {
    console.error('sincronizarClaimsUid: no se pudieron podar registrosProRefs', e);
  }
}

// -----------------------------------------------------------------------------
// Limpieza de users/{uid}.registrosProRefs (trabajos fantasma en Pro, prueba
// del CEO 2026-12-09). Las refs se añaden con arrayUnion al aceptar una
// invitación y nunca se quitaban: si el registro (o su elemento, o su casa)
// se borraba, Pro seguía listando un trabajo que ya no podía abrir.
//
// `esCandidata(ref)` preselecciona sin lecturas; dentro de la transacción se
// confirma cada candidata releyendo su registro, y solo se quita si ya no
// existe o ya no es de este profesional. Así una invitación aceptada justo
// entre la consulta y la poda (mismo arrayUnion + profesionalUid en una sola
// transacción, ver responderInvitacion) nunca se borra por error. No se usa
// arrayRemove porque las refs no tienen siempre la misma forma (fotoUrl,
// etc.): se filtra por casaId + registroId.
// -----------------------------------------------------------------------------
async function podarRegistrosProRefs(uid, esCandidata) {
  const userRef = db.collection('users').doc(uid);
  await db.runTransaction(async (tx) => {
    const userSnap = await tx.get(userRef);
    if (!userSnap.exists) return;
    const refs = userSnap.data().registrosProRefs;
    if (!Array.isArray(refs) || refs.length === 0) return;
    const candidatas = refs.filter((r) => r && r.casaId && r.elementoId && r.registroId && esCandidata(r));
    if (candidatas.length === 0) return;
    const snaps = await tx.getAll(...candidatas.map((r) => registroRef(r.casaId, r.elementoId, r.registroId)));
    const quitar = new Set();
    candidatas.forEach((r, i) => {
      const s = snaps[i];
      if (!s.exists || s.data().profesionalUid !== uid) quitar.add(`${r.casaId}/${r.registroId}`);
    });
    if (quitar.size === 0) return;
    tx.update(userRef, {
      registrosProRefs: refs.filter((r) => !(r && quitar.has(`${r.casaId}/${r.registroId}`))),
    });
  });
}

// Llamable por el propio cliente -- backfill para cuentas que ya tenían
// casaIds/registrosProRefs ANTES de que existieran estas claims, y refresco
// general en cada arranque de la app por si acaso.
exports.sincronizarClaims = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  await sincronizarClaimsUid(request.auth.uid);
  return { ok: true };
});

async function generarCodigoUnico() {
  for (let intento = 0; intento < 10; intento++) {
    let code = '';
    for (let i = 0; i < 6; i++) {
      code += JOIN_CODE_CHARS[Math.floor(Math.random() * JOIN_CODE_CHARS.length)];
    }
    // BUG-10 (diciembre 2026): mismo alfabeto que los códigos de
    // invitación -- tampoco puede coincidir con uno de ellos.
    const [existe, esInvitacion, esInvitacionHogar] = await Promise.all([
      db.collection('joinCodes').doc(code).get(),
      db.collection('invitacionesAbiertas').doc(code).get(),
      db.collection('invitacionesHogarAbiertas').doc(code).get(),
    ]);
    if (!existe.exists && !esInvitacion.exists && !esInvitacionHogar.exists) return code;
  }
  throw new HttpsError('internal', 'No se pudo generar un código de casa único.');
}

// =============================================================================
// 1. CREAR CASA
// =============================================================================
exports.createCasa = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const nombre = typeof request.data?.nombre === 'string' ? request.data.nombre.trim() : '';
  if (!nombre || nombre.length > 60) {
    throw new HttpsError('invalid-argument', 'Nombre de casa inválido.');
  }

  const userSnap = await db.collection('users').doc(uid).get();
  const displayName = userSnap.exists ? (userSnap.data().displayName || 'Propietario') : 'Propietario';

  const joinCode = await generarCodigoUnico();
  const casaRef = db.collection('casas').doc();

  await db.runTransaction(async (tx) => {
    tx.set(casaRef, {
      nombre,
      joinCode,
      ownerUid: uid,
      members: [uid],
      memberProfiles: { [uid]: { displayName } },
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.set(db.collection('joinCodes').doc(joinCode), { casaId: casaRef.id });
    tx.set(db.collection('users').doc(uid), {
      activeCasaId: casaRef.id,
      casaIds: FieldValue.arrayUnion(casaRef.id),
    }, { merge: true });
  });
  await sincronizarClaimsUid(uid);

  return { ok: true, casaId: casaRef.id, joinCode };
});

// =============================================================================
// 2. UNIRSE A UNA CASA (para compartir el historial con otro residente)
// =============================================================================
exports.joinCasa = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const raw = typeof request.data?.joinCode === 'string' ? request.data.joinCode : '';
  const joinCode = raw.trim().toUpperCase();
  if (!joinCode) throw new HttpsError('invalid-argument', 'Código inválido.');
  await verificarYRegistrarIntentoCodigo(uid, 'joinCasa');

  const codeSnap = await db.collection('joinCodes').doc(joinCode).get();
  if (!codeSnap.exists) throw new HttpsError('not-found', 'No existe ninguna casa con ese código.');
  const casaId = codeSnap.data().casaId;
  const casaRef = db.collection('casas').doc(casaId);

  const userSnap = await db.collection('users').doc(uid).get();
  const displayName = userSnap.exists ? (userSnap.data().displayName || 'Residente') : 'Residente';

  await db.runTransaction(async (tx) => {
    const casaSnap = await tx.get(casaRef);
    if (!casaSnap.exists) throw new HttpsError('not-found', 'La casa ya no existe.');
    const data = casaSnap.data();
    if (!(data.members || []).includes(uid)) {
      // Coordinación con eliminarCuenta (auditoría R12): si el propietario
      // está borrando esta casa AHORA MISMO (ver marcarCasaParaEliminar),
      // no se incorpora a nadie nuevo -- hacerlo justo entre la relectura
      // de eliminarCuenta y su recursiveDelete() dejaría a este miembro
      // huérfano de una casa que desaparece de todas formas. La detección
      // real de la carrera no depende de este `if`: tx.get() ya puso el
      // documento de la casa en el conjunto de lectura de ESTA transacción,
      // así que si marcarCasaParaEliminar comete su escritura entre este
      // punto y el commit de aquí, Firestore aborta y reintenta esta
      // transacción automáticamente (lo mismo que ya demuestra
      // concurrencia_transacciones.test.js) -- el reintento vuelve a leer
      // el flag ya puesto y lo rechaza aquí, no hay ninguna ventana sin
      // cubrir. bloqueoEliminacionActivo() ignora el flag si es más viejo
      // que TTL_BLOQUEO_ELIMINACION_MS -- un intento abandonado nunca deja
      // la casa bloqueada para unirse de forma permanente.
      if (bloqueoEliminacionActivo(data)) {
        throw new HttpsError(
          'failed-precondition',
          'Esta casa está siendo eliminada por su propietario justo ahora. Inténtalo de nuevo en unos minutos.',
        );
      }
      if ((data.members || []).length >= MAX_MIEMBROS_CASA) {
        throw new HttpsError('failed-precondition', 'Esta casa ya tiene el máximo de miembros.');
      }
      tx.update(casaRef, {
        members: FieldValue.arrayUnion(uid),
        [`memberProfiles.${uid}`]: { displayName },
        // Limpieza oportunista de un flag ya caducado (ver cabecera) -- si
        // seguía ahí de un intento de eliminarCuenta abandonado, no debe
        // quedar colgando confundiendo una lectura futura. delete() sobre
        // un campo que no existe no hace nada.
        eliminandoDesde: FieldValue.delete(),
      });
    }
    tx.set(db.collection('users').doc(uid), {
      activeCasaId: casaId,
      casaIds: FieldValue.arrayUnion(casaId),
    }, { merge: true });
  });
  await sincronizarClaimsUid(uid);

  return { ok: true, casaId };
});

// -----------------------------------------------------------------------------
// 2b. CAMBIAR DE CASA ACTIVA (octubre 2026, feedback de producto: gente con
// más de una propiedad). Pasa por CF (no escritura directa del cliente)
// para no fiarse de que el cliente valide pertenencia, mismo criterio que
// activarModoProfesional.
//
// CORRECCIÓN DE SEGURIDAD (P0, noviembre 2026): comprobaba la pertenencia
// contra users/{uid}.casaIds -- el mismo campo de escritura libre para el
// cliente que motivó la corrección de sincronizarClaimsUid más arriba. Un
// casaId ajeno colado ahí no daba acceso real a los datos de esa casa (
// firestore.rules para casas/{cid} ya comprobaba casas/{cid}.members, nunca
// este campo), pero sí dejaba activeCasaId apuntando a una casa ajena sin
// comprobación real. Ahora se comprueba directamente casas/{casaId}.members,
// la misma fuente de verdad que ya usan firestore.rules y
// sincronizarClaimsUid.
// -----------------------------------------------------------------------------
exports.cambiarCasaActiva = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId } = request.data || {};
  if (!casaId) throw new HttpsError('invalid-argument', 'Falta casaId.');

  const casaSnap = await db.collection('casas').doc(casaId).get();
  if (!casaSnap.exists || !(casaSnap.data().members || []).includes(uid)) {
    throw new HttpsError('permission-denied', 'No perteneces a esa casa.');
  }

  await db.collection('users').doc(uid).update({ activeCasaId: casaId });
  return { ok: true };
});

// -----------------------------------------------------------------------------
// 2b-2. ACTUALIZAR EL NOMBRE DE PERFIL (noviembre 2026, rediseño de registro/
// perfil de Hogar). users/{uid}.displayName ya era editable en directo por
// el propio dueño según firestore.rules, pero createCasa/joinCasa lo COPIAN
// dentro de cada casa (memberProfiles.{uid}.displayName, ver arriba) para que
// storage.rules/el saludo de Inicio/las notificaciones no tengan que leer
// users/{uid} aparte -- un cambio directo del cliente a users/{uid} dejaría
// esas copias desincronizadas en cualquier casa a la que ya perteneciera.
// Por eso pasa por una función: en una sola operación actualiza el original
// y propaga la copia a todas las casas a las que uid pertenece DE VERDAD.
//
// Nunca a partir de users/{uid}.casaIds (auditoría de seguridad, noviembre
// 2026): ese campo lo puede escribir el propio dueño sin pasar por ninguna
// función (ver firestore.rules, /users/{uid} es allow read, write libre para
// isOwner), así que un cliente podría meterse a mano el id de una casa ajena
// ahí y, llamando a esta función, forzar una escritura en memberProfiles de
// esa casa -- un IDOR real. casas/{cid}.members, en cambio, solo lo escriben
// las Cloud Functions (createCasa/joinCasa/eliminarCuenta), nunca el
// cliente, así que consultarlo con array-contains es la fuente de verdad
// correcta de pertenencia.
// -----------------------------------------------------------------------------
exports.actualizarNombrePerfil = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const nombre = typeof request.data?.nombre === 'string' ? request.data.nombre.trim() : '';
  if (!nombre || nombre.length > 60) {
    throw new HttpsError('invalid-argument', 'Nombre inválido.');
  }

  const casasSnap = await db.collection('casas').where('members', 'array-contains', uid).get();

  const batch = db.batch();
  batch.set(db.collection('users').doc(uid), { displayName: nombre }, { merge: true });
  for (const casaDoc of casasSnap.docs) {
    batch.update(casaDoc.ref, {
      [`memberProfiles.${uid}.displayName`]: nombre,
    });
  }
  await batch.commit();

  return { ok: true };
});

// -----------------------------------------------------------------------------
// 2c. MANTENER EL RESUMEN DE "PENDIENTES" (banner de Inicio, octubre 2026,
// fusión Elemento/Trabajo/Evento). Se descartó una consulta
// collectionGroup('registros') directa desde el cliente tras validarla
// contra el emulador: Firestore deniega la consulta ENTERA si no puede
// demostrar que la regla se cumple para toda la colección, no solo para lo
// que el filtro devolvería -- con registros de otras casas de por medio,
// eso nunca iba a ser demostrable. En su lugar, este trigger recalcula un
// único documento (casas/{casaId}/resumen/pendientes) cada vez que se
// escribe un registro; el cliente solo lee ese documento, sin
// collection-group ni reglas nuevas. Admin SDK no pasa por firestore.rules,
// así que SÍ puede hacer la consulta collectionGroup aquí dentro sin
// problema -- la limitación de antes era solo para consultas del cliente.
// -----------------------------------------------------------------------------
exports.onRegistroEstadoCambiado = onDocumentWritten(
  { region: REGION, document: 'casas/{casaId}/elementos/{elementoId}/registros/{registroId}' },
  async (event) => {
    const { casaId } = event.params;
    // M3: no recrear casas/{id}/resumen/pendientes en una vivienda borrada.
    if (await viviendaEnBorrado(casaId)) return;
    const registrosSnap = await db.collectionGroup('registros')
      .where('casaId', '==', casaId)
      .where('esConProfesional', '==', true)
      .get();

    const pendientes = registrosSnap.docs
      .filter((d) => !['terminado', 'archivado'].includes(d.data().estado))
      .map((d) => ({
        elementoId: d.ref.parent.parent.id,
        elementoNombre: d.data().elementoNombre || '',
        registroId: d.id,
        registroTitulo: d.data().titulo || '',
        estado: d.data().estado,
      }));

    await db.doc(`casas/${casaId}/resumen/pendientes`).set({
      registros: pendientes,
      actualizadoEn: FieldValue.serverTimestamp(),
    });
  }
);

// -----------------------------------------------------------------------------
// Trabajos fantasma en Pro (prueba del CEO, 2026-12-09): cuando un registro
// con profesional desaparece (borrado directo, eliminarElemento/
// eliminarCuenta con recursiveDelete, que también dispara este trigger por
// cada documento) o deja de estar asignado a ese profesional, se quita su
// ref de users/{profesionalUid}.registrosProRefs. Ver podarRegistrosProRefs.
// -----------------------------------------------------------------------------
exports.onRegistroProBorradoQuitaRef = onDocumentWritten(
  { region: REGION, document: 'casas/{casaId}/elementos/{elementoId}/registros/{registroId}' },
  async (event) => {
    const antes = event.data?.before?.exists ? event.data.before.data() : null;
    const profesionalUid = antes?.profesionalUid;
    if (!profesionalUid) return;
    const despues = event.data?.after?.exists ? event.data.after.data() : null;
    if (despues && despues.profesionalUid === profesionalUid) return;
    const { casaId, registroId } = event.params;
    await podarRegistrosProRefs(profesionalUid, (r) => r.casaId === casaId && r.registroId === registroId);
    await desvincularLadoPro(profesionalUid, casaId, registroId);
  }
);

// M4 y MB-14 (auditoría Firebase y QA 2027-01-01): cuando el registro
// desaparece (vivienda o cuenta del propietario borradas) o deja de ser de
// este profesional (quitarProfesionalTrabajo, cuenta de Pro borrada):
// - el trabajo privado de Pro que apuntaba a él deja de estar «vinculado»
//   (antes quedaba en solo lectura y no se podía volver a invitar);
// - sus citas compartidas de ese trabajo dejan de estar compartidas (antes
//   seguían con recordatorio sobre un trabajo que ya no existe).
// onCitaEscrita no avisa de esa descompartición: el registro ya no existe
// o ya no es de este profesional (ver M6).
async function desvincularLadoPro(profesionalUid, casaId, registroId) {
  const profRef = db.collection('profesionales').doc(profesionalUid);
  const [trabajosSnap, citasSnap] = await Promise.all([
    profRef.collection('trabajosPro').where('vinculo.registroId', '==', registroId).get(),
    profRef.collection('citas').where('registroId', '==', registroId).get(),
  ]);
  const batch = db.batch();
  let cambios = 0;
  for (const d of trabajosSnap.docs) {
    if (d.data().vinculo?.casaId !== casaId) continue;
    batch.update(d.ref, { vinculo: FieldValue.delete() });
    cambios += 1;
  }
  for (const d of citasSnap.docs) {
    const c = d.data();
    if (c.casaId !== casaId || c.compartida !== true) continue;
    batch.update(d.ref, { compartida: false });
    cambios += 1;
  }
  if (cambios > 0) await batch.commit();
}

// =============================================================================
// REPARA PRO — rol profesional, invitación a un trabajo y aceptación
// =============================================================================

// -----------------------------------------------------------------------------
// 3a. ACTIVAR MODO PROFESIONAL
// Autoservicio (sección 5 del spec: una persona puede tener varios roles) --
// no requiere aprobación, solo crea el perfil si no existe todavía.
// -----------------------------------------------------------------------------
exports.activarModoProfesional = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;

  await db.collection('users').doc(uid).set({ esProfesional: true }, { merge: true });

  const profRef = db.collection('profesionales').doc(uid);
  const profSnap = await profRef.get();
  if (!profSnap.exists) {
    await profRef.set({ createdAt: FieldValue.serverTimestamp() });
  }
  return { ok: true };
});

// -----------------------------------------------------------------------------
// 3b. INVITAR PROFESIONAL A UN TRABAJO
// Si el email corresponde a una cuenta profesional YA existente, funciona
// como siempre (invitación directa). Si NO existe cuenta, en vez de fallar
// se genera un CÓDIGO DE INVITACIÓN ABIERTA (mismo patrón que el código
// para unirse a una casa) que el propietario comparte por su cuenta
// (WhatsApp/SMS) -- la persona invitada lo canjea desde la app una vez
// tiene cuenta (ver canjearCodigoInvitacion). Esto es lo que permite que el
// crecimiento del lado profesional no dependa de que ya exista gente
// registrada -- sigue siendo una invitación 1 a 1 de alguien que ya
// conoces, no un listado público.
// -----------------------------------------------------------------------------
const CODIGO_INVITACION_CHARS = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

// BUG-10 (QA conexión Hogar-Pro, diciembre 2026): antes comprobaba siempre
// invitacionesAbiertas, también cuando el código se guardaba en
// invitacionesHogarAbiertas, y nunca joinCodes (mismo alfabeto y longitud):
// un mismo código podía ser a la vez de casa y de invitación, y el canje lo
// trataría como el que no es. Ahora recibe la colección destino y descarta
// también cualquier código de casa existente.
async function generarCodigoInvitacionUnico(coleccion) {
  for (let intento = 0; intento < 10; intento++) {
    let code = '';
    for (let i = 0; i < 6; i++) {
      code += CODIGO_INVITACION_CHARS[Math.floor(Math.random() * CODIGO_INVITACION_CHARS.length)];
    }
    const [existe, esCodigoCasa] = await Promise.all([
      db.collection(coleccion).doc(code).get(),
      db.collection('joinCodes').doc(code).get(),
    ]);
    if (!existe.exists && !esCodigoCasa.exists) return code;
  }
  throw new HttpsError('internal', 'No se pudo generar un código de invitación único.');
}

exports.invitarProfesional = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const propietarioUid = request.auth.uid;
  const { casaId, elementoId, registroId, emailProfesional, telefonoProfesional, profesionalUidDirecto, contactoId } = request.data || {};
  const email = typeof emailProfesional === 'string' ? emailProfesional.trim().toLowerCase() : '';
  const telefono = typeof telefonoProfesional === 'string' ? telefonoProfesional.trim() : '';
  // contactoId (vinculación de contactos, noviembre 2026): cuando la
  // invitación nace de un contacto concreto de la libreta, se guarda la
  // referencia para que responderInvitacion pueda, en el momento exacto en
  // que alguien ACEPTA de verdad, vincular ese contacto a la cuenta
  // profesional real -- la única forma fiable de saber "este contacto de
  // teléfono es esta cuenta de Repara" sin confiar en una coincidencia de
  // texto (ver contactos/{ctid}.profesionalUidVinculado en firestore.rules).
  // Nunca un id con '/' -- .doc() de Firestore interpreta las barras como
  // segmentos de ruta, así que sin esto un contactoId manipulado podría
  // apuntar a un documento distinto del esperado dentro de este mismo
  // árbol de la casa.
  const contactoIdLimpio = typeof contactoId === 'string' && contactoId.trim() && !contactoId.includes('/')
    ? contactoId.trim()
    : null;
  // uidDirecto (Cercanos, noviembre 2026): cuando la invitación nace de un
  // resultado de búsqueda de profesionales cercanos, el cliente ya conoce un
  // uid de confianza (lo devolvió buscarProfesionalesCercanos, nunca el
  // propio cliente lo inventa) pero no tiene ni email ni teléfono de esa
  // persona -- son datos privados que "Cercanos" nunca expone. Se valida
  // igual de estricto que el camino por email (cuenta real + esProfesional),
  // más abajo.
  const uidDirecto = typeof profesionalUidDirecto === 'string' && profesionalUidDirecto.trim() ? profesionalUidDirecto.trim() : '';
  if (!casaId || !elementoId || !registroId || (!email && !telefono && !uidDirecto)) {
    throw new HttpsError('invalid-argument', 'Faltan datos para la invitación.');
  }

  const casaRef = db.collection('casas').doc(casaId);
  const regRef = registroRef(casaId, elementoId, registroId);
  const elementoRef = db.collection('casas').doc(casaId).collection('elementos').doc(elementoId);
  const [casaSnap, registroSnap, elementoSnap] = await Promise.all([casaRef.get(), regRef.get(), elementoRef.get()]);
  if (!casaSnap.exists || !(casaSnap.data().members || []).includes(propietarioUid)) {
    throw new HttpsError('permission-denied', 'No perteneces a esa casa.');
  }
  // Comprobación del contacto DESPUÉS de confirmar pertenencia a la casa
  // (revisión de seguridad automática, noviembre 2026) -- antes se
  // comprobaba antes, lo que dejaba a alguien ajeno a la casa averiguar si
  // un contactoId concreto existe en ella sin necesitar ser miembro.
  if (contactoIdLimpio) {
    const contactoSnap = await db.collection('casas').doc(casaId).collection('contactos').doc(contactoIdLimpio).get();
    if (!contactoSnap.exists) throw new HttpsError('not-found', 'Ese contacto ya no existe.');
  }
  if (!registroSnap.exists) throw new HttpsError('not-found', 'El registro no existe.');
  const registro = registroSnap.data();
  // Auditoría R7 (octubre 2026): mismo criterio que crearCambioAlcance/
  // crearPresupuesto -- sin esto, se podía invitar a un profesional sobre un
  // registro ya cerrado (o, por construcción, de un elemento ya archivado:
  // archivarElemento exige que TODOS sus registros estén ya terminado/
  // archivado, así que bloquear esto aquí basta para cubrir también ese
  // caso, sin tener que leer el elemento aparte). Antes de esta corrección,
  // la invitación se creaba igual y responderInvitacion llegaba a asignar
  // profesionalUid sobre un trabajo ya cerrado -- no reabría el trabajo
  // (estado sigue protegido aparte), pero sí le daba a un profesional acceso
  // de lectura permanente a un registro que ya no debería poder vincular a
  // nadie nuevo.
  // MB-13 (QA 2027-01-01): también pendientePago -- responderInvitacion ya
  // no deja aceptar en ese estado, así que la invitación nacía muerta.
  if (estadoControlado(registro.estado)) {
    throw new HttpsError('failed-precondition', 'Este evento ya está cerrado. No se puede invitar a un profesional.');
  }
  // Apropiación de trabajos (corrección de seguridad, noviembre 2026): un
  // registro que ya tiene profesional asignado no admite invitar a nadie
  // más -- no existe ningún flujo de "cambiar de profesional", y antes esto
  // dejaba crear una segunda invitación (o un código abierto) cuya
  // aceptación sobrescribía en silencio al profesional ya asignado. La UI
  // ya ocultaba el formulario en este caso (registro_detail_screen.dart,
  // _SeccionInvitarProfesional); esto lo garantiza también en servidor.
  // No es la única barrera: responderInvitacion vuelve a comprobarlo dentro
  // de su transacción, que es lo que cubre las invitaciones ya existentes.
  if (registro.profesionalUid) {
    throw new HttpsError('failed-precondition', 'Este evento ya tiene un profesional asignado.');
  }
  // Igual criterio que registro_detail_screen.dart en el cliente: la foto
  // propia del registro manda, y si no tiene, cae a la del elemento -- así
  // el profesional ve algo reconocible (la vitrocerámica, el calentador...)
  // aunque ese registro en concreto nunca tuviera su propia foto.
  const fotoUrl = registro.fotoUrl || (elementoSnap.exists ? elementoSnap.data().fotoUrl : null) || null;

  let profesionalUid = null;
  if (uidDirecto) {
    // Mismo criterio de validación que el camino por email, nunca se confía
    // ciegamente en el uid que manda el cliente: tiene que ser una cuenta
    // real con esProfesional === true, y no puede ser uno mismo.
    if (uidDirecto === propietarioUid) {
      throw new HttpsError('invalid-argument', 'No puedes invitarte a ti mismo.');
    }
    const userSnap = await db.collection('users').doc(uidDirecto).get();
    if (!userSnap.exists || userSnap.data().esProfesional !== true) {
      throw new HttpsError('not-found', 'Ese profesional ya no está disponible.');
    }
    profesionalUid = uidDirecto;
  } else if (email) {
    try {
      const usuarioAuth = await getAuth().getUserByEmail(email);
      if (usuarioAuth.uid === propietarioUid) {
        throw new HttpsError('invalid-argument', 'No puedes invitarte a ti mismo.');
      }
      const userSnap = await db.collection('users').doc(usuarioAuth.uid).get();
      if (userSnap.exists && userSnap.data().esProfesional === true) {
        profesionalUid = usuarioAuth.uid;
      }
    } catch (e) {
      if (e instanceof HttpsError) throw e;
      // getUserByEmail lanza si no existe cuenta con ese email -- se trata
      // igual que "existe pero no es profesional": cae al código abierto.
    }
  }

  if (profesionalUid) {
    const invitacionRef = db.collection('invitaciones').doc();
    await invitacionRef.set({
      casaId,
      elementoId,
      elementoNombre: registro.elementoNombre || '',
      registroId,
      registroTitulo: registro.titulo || '',
      casaNombre: casaSnap.data().nombre || 'Una casa',
      fotoUrl,
      propietarioUid,
      profesionalUid,
      profesionalEmail: email,
      contactoId: contactoIdLimpio,
      estado: 'pendiente',
      createdAt: FieldValue.serverTimestamp(),
    });
    // BUG-06 (QA conexión Hogar-Pro, diciembre 2026): antes no se avisaba al
    // profesional (solo lo veía en Inicio al abrir la app), a diferencia de
    // invitarClienteAHogar. Sin casaId/elementoId/registroId a propósito:
    // hasta que acepte no tiene acceso al registro -- la app Pro lleva este
    // tipo a Inicio, donde están las invitaciones pendientes.
    await crearNotificacion(profesionalUid, 'invitacion_recibida',
      'Te han invitado a un trabajo',
      `${casaSnap.data().nombre || 'Un cliente'} te invita a "${registro.titulo || 'un trabajo'}" en REPARA.`,
      { invitacionId: invitacionRef.id });
    return { ok: true, tipo: 'directa', invitacionId: invitacionRef.id };
  }

  // Sin cuenta profesional encontrada -- código abierto para compartir a
  // mano. Válido 30 días; pasado ese plazo el propietario puede generar
  // otro sin problema (no hay límite de reintentos, es su propio contacto).
  //
  // MB-07 (QA 2027-01-01): como mucho UN código vivo por trabajo, igual que
  // en la dirección Pro->Hogar (invitarClienteAHogar). Si ya hay uno para
  // el mismo contacto y no ha caducado, se reutiliza (volver a abrir la
  // pantalla no genera otro); si es para otra persona, el anterior se
  // anula -- antes seguía valiendo 30 días y un profesional equivocado
  // podía canjearlo.
  const datosAbierta = {
    casaId,
    elementoId,
    elementoNombre: registro.elementoNombre || '',
    registroId,
    registroTitulo: registro.titulo || '',
    casaNombre: casaSnap.data().nombre || 'Una casa',
    fotoUrl,
    propietarioUid,
    contactoEmail: email || null,
    contactoTelefono: telefono || null,
    contactoId: contactoIdLimpio,
  };
  const vivasSnap = await db.collection('invitacionesAbiertas')
    .where('registroId', '==', registroId)
    .where('estado', '==', 'pendiente_registro')
    .get();
  const vivas = vivasSnap.docs.filter((d) => d.data().casaId === casaId);
  const reutilizable = vivas.find((d) => {
    const v = d.data();
    const expira = v.expiraEn;
    return (!expira || expira.toMillis() > Date.now())
      && (v.contactoEmail || null) === datosAbierta.contactoEmail
      && (v.contactoTelefono || null) === datosAbierta.contactoTelefono
      && (v.contactoId || null) === datosAbierta.contactoId;
  });
  const aAnular = vivas.filter((d) => d !== reutilizable);
  if (aAnular.length > 0) {
    const batch = db.batch();
    for (const d of aAnular) batch.update(d.ref, { estado: 'cancelada', motivoCancelacion: 'nueva_invitacion' });
    await batch.commit();
  }
  if (reutilizable) {
    await reutilizable.ref.update({
      elementoNombre: datosAbierta.elementoNombre,
      registroTitulo: datosAbierta.registroTitulo,
      casaNombre: datosAbierta.casaNombre,
      fotoUrl,
    });
    return { ok: true, tipo: 'abierta', codigo: reutilizable.id, reutilizada: true };
  }

  const codigo = await generarCodigoInvitacionUnico('invitacionesAbiertas');
  await db.collection('invitacionesAbiertas').doc(codigo).set({
    ...datosAbierta,
    estado: 'pendiente_registro',
    createdAt: FieldValue.serverTimestamp(),
    expiraEn: Timestamp.fromMillis(Date.now() + 30 * 24 * 60 * 60 * 1000),
  });
  return { ok: true, tipo: 'abierta', codigo };
});

// -----------------------------------------------------------------------------
// 3b-bis. CANJEAR UN CÓDIGO DE INVITACIÓN ABIERTA
// Lo llama la persona invitada, ya con su propia cuenta de Repara (nueva o
// existente). Activa el modo profesional si no lo tenía, y crea la
// invitación normal en estado "pendiente" -- sigue exigiendo aceptación
// explícita desde Inicio Pro, canjear el código no vincula nada todavía.
// -----------------------------------------------------------------------------
exports.canjearCodigoInvitacion = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const raw = typeof request.data?.codigo === 'string' ? request.data.codigo : '';
  const codigo = raw.trim().toUpperCase();
  if (!codigo) throw new HttpsError('invalid-argument', 'Código inválido.');
  await verificarYRegistrarIntentoCodigo(uid, 'canjearCodigoInvitacion');

  const abiertaRef = db.collection('invitacionesAbiertas').doc(codigo);

  const resultado = await db.runTransaction(async (tx) => {
    const snap = await tx.get(abiertaRef);
    if (!snap.exists) throw new HttpsError('not-found', 'No existe ninguna invitación con ese código.');
    const inv = snap.data();
    if (inv.estado === 'cancelada') {
      // MB-07: el propietario generó otro código para este trabajo.
      throw new HttpsError('failed-precondition', 'Este código ya no es válido. Pide a tu cliente el código más reciente.');
    }
    if (inv.estado !== 'pendiente_registro') {
      throw new HttpsError('failed-precondition', 'Este código ya se ha usado.');
    }
    if (inv.expiraEn && inv.expiraEn.toMillis() < Date.now()) {
      throw new HttpsError('failed-precondition', 'Este código ha caducado. Pide uno nuevo.');
    }
    if (inv.propietarioUid === uid) {
      throw new HttpsError('invalid-argument', 'No puedes canjear tu propia invitación.');
    }

    const invitacionRef = db.collection('invitaciones').doc();
    tx.set(invitacionRef, {
      casaId: inv.casaId,
      elementoId: inv.elementoId,
      elementoNombre: inv.elementoNombre,
      registroId: inv.registroId,
      registroTitulo: inv.registroTitulo,
      casaNombre: inv.casaNombre,
      fotoUrl: inv.fotoUrl || null,
      propietarioUid: inv.propietarioUid,
      profesionalUid: uid,
      profesionalEmail: inv.contactoEmail || '',
      contactoId: inv.contactoId || null,
      estado: 'pendiente',
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.update(abiertaRef, { estado: 'canjeado', profesionalUidCanjeo: uid });
    tx.set(db.collection('users').doc(uid), { esProfesional: true }, { merge: true });

    return { casaNombre: inv.casaNombre, registroTitulo: inv.registroTitulo };
  });

  const profRef = db.collection('profesionales').doc(uid);
  const profSnap = await profRef.get();
  if (!profSnap.exists) await profRef.set({ createdAt: FieldValue.serverTimestamp() });

  return { ok: true, ...resultado };
});

// -----------------------------------------------------------------------------
// 3c. RESPONDER A UNA INVITACIÓN (aceptar/rechazar)
// Al aceptar: vincula profesionalUid en el registro y guarda una copia
// ligera en users/{uid}.registrosProRefs para que "Trabajos"/"Clientes" en
// REPARA Pro no necesiten permiso de lectura sobre la casa entera.
// -----------------------------------------------------------------------------
exports.responderInvitacion = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { invitacionId, aceptar } = request.data || {};
  if (!invitacionId || typeof aceptar !== 'boolean') {
    throw new HttpsError('invalid-argument', 'Faltan datos.');
  }

  const invitacionRef = db.collection('invitaciones').doc(invitacionId);

  const inv = await db.runTransaction(async (tx) => {
    const invSnap = await tx.get(invitacionRef);
    if (!invSnap.exists) throw new HttpsError('not-found', 'La invitación ya no existe.');
    const inv = invSnap.data();
    if (inv.profesionalUid !== uid) {
      throw new HttpsError('permission-denied', 'Esta invitación no es tuya.');
    }
    if (inv.estado !== 'pendiente') {
      throw new HttpsError('failed-precondition', 'Esta invitación ya se respondió.');
    }

    let nombreProfesional = null;
    const regRef = registroRef(inv.casaId, inv.elementoId, inv.registroId);
    if (aceptar) {
      // Auditoría R7 (octubre 2026): el registro puede haberse cerrado (o
      // su elemento haberse archivado) ENTRE que se envió la invitación y
      // que el profesional la acepta -- repetir aquí la misma comprobación
      // de invitarProfesional, no solo al crearla, por la misma razón que
      // responderCambioAlcance/responderPresupuesto vuelven a comprobar el
      // estado del registro en el momento de responder, no solo al crear la
      // solicitud.
      const regSnap = await tx.get(regRef);
      if (!regSnap.exists) throw new HttpsError('not-found', 'El registro ya no existe.');
      const estadoRegistro = regSnap.data().estado;
      if (estadoRegistro === 'terminado' || estadoRegistro === 'archivado' || estadoRegistro === 'pendienteConfirmacion' || estadoRegistro === 'pendientePago') {
        throw new HttpsError('failed-precondition', 'Este evento ya está cerrado. No se puede aceptar la invitación.');
      }
      // Apropiación de trabajos (corrección de seguridad, noviembre 2026):
      // aceptar nunca sustituye a un profesional que ya tiene el registro.
      // Antes, cualquier invitación que volviera a estar 'pendiente' (una
      // cancelada reactivada por escritura directa, un código abierto
      // generado antes de la asignación, o dos invitaciones vivas a la vez)
      // sobrescribía profesionalUid y le quitaba el trabajo al anterior. Va
      // DENTRO de la transacción a propósito: regRef está en su conjunto de
      // lectura, así que si dos aceptaciones concurrentes leen ambas el
      // registro sin profesional, la que confirma segunda se aborta, se
      // reintenta, vuelve a leer el profesionalUid ya escrito y falla aquí.
      // Mismo profesional (p.ej. dos invitaciones al mismo uid) sí se
      // permite: no sustituye a nadie.
      const profesionalActual = regSnap.data().profesionalUid;
      if (profesionalActual && profesionalActual !== uid) {
        throw new HttpsError('failed-precondition', 'Este evento ya tiene otro profesional asignado.');
      }
      const userSnap = await tx.get(db.collection('users').doc(uid));
      nombreProfesional = userSnap.exists ? (userSnap.data().displayName || null) : null;
    }

    tx.update(invitacionRef, { estado: aceptar ? 'aceptada' : 'rechazada' });

    if (aceptar) {
      // esConProfesional: true (CEO, 2027-01-02): desde la ficha de un
      // evento simple también se puede invitar al profesional que lo hizo;
      // al aceptar pasa a ser un trabajo con profesional, con sus mismas
      // protecciones (no se borra, cuenta en pendientes...).
      tx.update(regRef, {
        profesionalUid: uid,
        esConProfesional: true,
        ...(nombreProfesional ? { profesionalNombre: nombreProfesional } : {}),
      });
      tx.set(db.collection('users').doc(uid), {
        registrosProRefs: FieldValue.arrayUnion({
          casaId: inv.casaId,
          elementoId: inv.elementoId,
          elementoNombre: inv.elementoNombre,
          registroId: inv.registroId,
          registroTitulo: inv.registroTitulo,
          casaNombre: inv.casaNombre,
          fotoUrl: inv.fotoUrl || null,
        }),
      }, { merge: true });
      // Vinculación de contactos (noviembre 2026): este es el único momento
      // de todo el sistema en el que se puede afirmar con confianza real
      // "este contacto de la libreta es esta cuenta profesional" -- el
      // propietario eligió este contacto al invitar Y la cuenta que acepta
      // demuestra control real de esa sesión. Nunca se infiere por
      // coincidencia de nombre o teléfono (ver firestore.rules:
      // contactos/{ctid}.profesionalUidVinculado no es escribible por el
      // cliente, solo por esta función).
      if (inv.contactoId) {
        tx.set(
          db.collection('casas').doc(inv.casaId).collection('contactos').doc(inv.contactoId),
          { profesionalUidVinculado: uid },
          { merge: true },
        );
      }
    }
    registrarHistorial(regRef, {
      tx, actorUid: uid, actorNombre: nombreProfesional, entidad: 'invitacion', entidadId: invitacionId,
      accion: aceptar ? 'aceptada' : 'rechazada',
    });
    return inv;
  });
  if (aceptar) await sincronizarClaimsUid(uid);

  if (inv.propietarioUid) {
    await crearNotificacion(inv.propietarioUid, aceptar ? 'invitacion_aceptada' : 'invitacion_rechazada',
      aceptar ? 'Invitación aceptada' : 'Invitación rechazada',
      aceptar
        ? `El profesional ha aceptado tu invitación para "${inv.registroTitulo}".`
        : `El profesional ha rechazado tu invitación para "${inv.registroTitulo}".`,
      { casaId: inv.casaId, elementoId: inv.elementoId, registroId: inv.registroId });
  }

  return { ok: true };
});

// -----------------------------------------------------------------------------
// 3d. CANCELAR UNA INVITACIÓN PENDIENTE (lado propietario) -- auditoría de
// producto, octubre 2026: sin esto, si el profesional invitado nunca
// responde, el propietario se queda sin ninguna vía en la app para
// desbloquear ese trabajo e invitar a otra persona.
// -----------------------------------------------------------------------------
exports.cancelarInvitacion = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { invitacionId } = request.data || {};
  if (!invitacionId) throw new HttpsError('invalid-argument', 'Faltan datos.');

  const ref = db.collection('invitaciones').doc(invitacionId);
  // Transacción (corrección de seguridad, noviembre 2026): antes era un
  // get() + update() sueltos. Si el profesional aceptaba justo entre los
  // dos, la aceptación confirmaba (registro asignado) y después esta
  // función escribía 'cancelada' encima: las dos llamadas devolvían ok y
  // quedaba una invitación "cancelada" con el trabajo asignado. Leer y
  // escribir en la misma transacción que responderInvitacion (que también
  // lee esta invitación dentro de la suya) hace que una de las dos se
  // aborte, se reintente y vea el estado ya cambiado.
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new HttpsError('not-found', 'La invitación ya no existe.');
    const inv = snap.data();
    if (inv.propietarioUid !== uid) throw new HttpsError('permission-denied', 'Solo quien invitó puede cancelarla.');
    if (inv.estado !== 'pendiente') throw new HttpsError('failed-precondition', 'Esta invitación ya se respondió.');
    tx.update(ref, { estado: 'cancelada' });
  });
  return { ok: true };
});

// -----------------------------------------------------------------------------
// 3d-bis. QUITAR AL PROFESIONAL DE UN TRABAJO (CEO, 2027-01-01; MB-09 de la
// matriz QA): un miembro de la casa quita a un profesional que ya aceptó
// (p. ej. se equivocó de persona), SOLO si ese profesional todavía no ha
// enviado ningún presupuesto (ni pendiente ni aceptado). Admin SDK porque
// profesionalUid nunca lo escribe un cliente (ver firestore.rules).
// Efectos: se quita profesionalUid (y el nombre que puso la aceptación),
// se anulan sus borradores y cambios pendientes, queda en el historial, se
// recalculan sus claims (pierde el acceso a archivos) y se le avisa. El
// trigger onRegistroProBorradoQuitaRef quita el trabajo de su lista, el
// vínculo de su trabajo privado y descomparte sus citas de este trabajo.
// -----------------------------------------------------------------------------
const MOTIVO_PROFESIONAL_QUITADO = 'Se ha quitado al profesional del trabajo';

exports.quitarProfesionalTrabajo = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId } = request.data || {};
  if (!casaId || !elementoId || !registroId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');

  const regRef = registroRef(casaId, elementoId, registroId);
  const casaRef = db.collection('casas').doc(casaId);
  const resultado = await db.runTransaction(async (tx) => {
    const [snap, presupuestosSnap, cambiosSnap, casaSnap] = await Promise.all([
      tx.get(regRef),
      tx.get(regRef.collection('presupuestos')),
      tx.get(regRef.collection('cambiosAlcance').where('estado', '==', 'pendiente')),
      tx.get(casaRef),
    ]);
    if (!snap.exists) throw new HttpsError('not-found', 'El registro no existe.');
    const data = snap.data();
    const profesionalUid = data.profesionalUid;
    if (!profesionalUid) throw new HttpsError('failed-precondition', 'Este trabajo no tiene ningún profesional asignado.');
    if (estadoControlado(data.estado)) {
      throw new HttpsError('failed-precondition', 'Este trabajo ya está terminado o pendiente de confirmar. No se puede quitar al profesional.');
    }
    const yaEnvio = data.presupuestoAceptadoId != null || presupuestosSnap.docs.some((d) => {
      const p = d.data();
      return p.estado === 'aceptado' || (p.estado === 'enviado' && p.creadoPorUid === profesionalUid);
    });
    if (yaEnvio) throw new HttpsError('failed-precondition', 'Este profesional ya ha enviado un presupuesto');

    const borradores = { docs: presupuestosSnap.docs.filter((d) => d.data().estado === 'borrador') };
    anularDeProfesional(tx, regRef, borradores, cambiosSnap, profesionalUid, uid, 'profesional_quitado', MOTIVO_PROFESIONAL_QUITADO);
    tx.update(regRef, { profesionalUid: FieldValue.delete(), profesionalNombre: FieldValue.delete() });
    registrarHistorial(regRef, {
      tx, actorUid: uid, actorNombre: nombreActorPropietario(casaSnap.data(), uid), entidad: 'registro', entidadId: registroId,
      accion: 'profesionalQuitado', motivo: MOTIVO_PROFESIONAL_QUITADO,
    });
    return { profesionalUid, titulo: data.titulo || '' };
  });

  try {
    await sincronizarClaimsUid(resultado.profesionalUid);
  } catch (e) {
    // El acceso en Firestore ya se ha cortado (profesionalUid); las claims
    // se recalculan también en su próximo arranque.
    console.error('quitarProfesionalTrabajo: no se pudieron recalcular las claims', e);
  }
  await crearNotificacion(resultado.profesionalUid, 'trabajo_profesional_quitado',
    'Ya no estás en este trabajo',
    `Tu cliente te ha quitado de "${resultado.titulo || 'un trabajo'}" en REPARA.`,
    {});
  return { ok: true };
});

// -----------------------------------------------------------------------------
// 3d-ter. SALIR DE UNA CASA / QUITAR A UN MIEMBRO (CEO, 2027-01-01; MB-10):
// sin esto un propietario con más miembros no podía eliminar su cuenta
// (requisito de Google Play). members solo lo escriben Cloud Functions.
// - salirDeCasa: cualquier miembro que NO sea el propietario.
// - quitarMiembroCasa: solo el propietario, a otro miembro.
// Las dos quitan al miembro de members/memberProfiles, de su casaIds (y
// de activeCasaId si era esa) y recalculan sus claims (deja de ver los
// archivos de la casa). Transacción sobre el documento de la casa, el
// mismo que leen joinCasa y eliminarCuenta.
// -----------------------------------------------------------------------------
async function quitarMiembroDeCasa(casaId, miembroUid, validar) {
  const casaRef = db.collection('casas').doc(casaId);
  const userRef = db.collection('users').doc(miembroUid);
  const casa = await db.runTransaction(async (tx) => {
    const [casaSnap, userSnap] = await Promise.all([tx.get(casaRef), tx.get(userRef)]);
    if (!casaSnap.exists) throw new HttpsError('not-found', 'Esa casa ya no existe.');
    const data = casaSnap.data();
    validar(data);
    tx.update(casaRef, {
      members: FieldValue.arrayRemove(miembroUid),
      [`memberProfiles.${miembroUid}`]: FieldValue.delete(),
    });
    if (userSnap.exists) {
      const restantes = (userSnap.data().casaIds || []).filter((id) => id !== casaId);
      const cambiosUsuario = { casaIds: FieldValue.arrayRemove(casaId) };
      if (userSnap.data().activeCasaId === casaId) {
        cambiosUsuario.activeCasaId = restantes.length > 0 ? restantes[0] : FieldValue.delete();
      }
      tx.update(userRef, cambiosUsuario);
    }
    return data;
  });
  await sincronizarClaimsUid(miembroUid);
  return casa;
}

exports.salirDeCasa = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId } = request.data || {};
  if (!casaId || typeof casaId !== 'string') throw new HttpsError('invalid-argument', 'Falta la casa.');
  await quitarMiembroDeCasa(casaId, uid, (casa) => {
    if (!(casa.members || []).includes(uid)) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');
    if (casa.ownerUid === uid) {
      throw new HttpsError('failed-precondition', 'Eres el propietario de esta casa, así que no puedes salir de ella. Quita antes a los demás miembros si quieres eliminar tu cuenta.');
    }
  });
  return { ok: true };
});

exports.quitarMiembroCasa = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, uid: miembroUid } = request.data || {};
  if (!casaId || typeof casaId !== 'string' || !miembroUid || typeof miembroUid !== 'string') {
    throw new HttpsError('invalid-argument', 'Faltan datos.');
  }
  if (miembroUid === uid) throw new HttpsError('invalid-argument', 'No puedes quitarte a ti mismo de tu casa.');
  const casa = await quitarMiembroDeCasa(casaId, miembroUid, (c) => {
    if (c.ownerUid !== uid) throw new HttpsError('permission-denied', 'Solo el propietario puede quitar miembros.');
    if (!(c.members || []).includes(miembroUid)) throw new HttpsError('not-found', 'Esa persona ya no es miembro de la casa.');
  });
  await crearNotificacion(miembroUid, 'miembro_quitado_casa', 'Ya no eres miembro de una casa',
    `El propietario te ha quitado de "${casa.nombre || 'una casa'}".`, {});
  return { ok: true };
});

// =============================================================================
// VINCULAR UN TRABAJO/CLIENTE PRIVADO DEL PROFESIONAL A UNA CUENTA REAL DE
// REPARA HOGAR (Fase 2, noviembre 2026). Espejo exacto de la invitación de
// arriba (3b/3b-bis/3c/3d) pero invertida: aquí es el PROFESIONAL quien
// invita al PROPIETARIO a vincular un `TrabajoProfesional` suyo (CRM
// privado, sin ninguna relación con cuentas reales hasta ahora -- ver
// lib/models/trabajo_profesional.dart) con su cuenta real de REPARA Hogar.
//
// Al aceptar NO se construye ningún sistema de notificaciones/historial/
// citas paralelo para trabajos privados: se crea un Elemento + Registro
// REAL dentro de la casa del propietario (con profesionalUid ya puesto,
// porque ambas partes ya han dado su consentimiento explícito) y, a partir
// de ahí, se reutiliza el 100% de la infraestructura ya existente
// (crearNotificacion, registrarHistorial, onCitaEscrita, onDocumentoCreado,
// onPagoCreado...). El TrabajoProfesional original se queda como está, solo
// con un campo `vinculo` apuntando al registro real -- deja de ser la
// fuente de verdad, pero no se borra (es el historial propio del
// profesional de cómo empezó ese trabajo).
// =============================================================================

// -----------------------------------------------------------------------------
// 4a. INVITAR a un cliente privado a vincular un trabajo -- la llama el
// profesional desde la ficha de un TrabajoProfesional suyo. Mismo patrón
// que invitarProfesional: si el email corresponde a una cuenta real ya
// existente, invitación directa; si no (o si no se da email), código
// abierto para compartir a mano (motor del bucle viral, ver CLAUDE.md --
// aquí en la dirección que de verdad importa: el profesional trae a SUS
// clientes a la app).
// -----------------------------------------------------------------------------
// Datos del trabajo privado que se refrescan en una invitación reutilizada
// (M-05). Nunca cambia quién invita ni a quién.
function datosActualizables(datosTrabajo) {
  const { clienteId, clienteNombre, titulo, descripcion, tipo, presupuestoEstimado, fechaProgramada, profesionalNombre } = datosTrabajo;
  return { clienteId, clienteNombre, titulo, descripcion, tipo, presupuestoEstimado, fechaProgramada, profesionalNombre };
}

exports.invitarClienteAHogar = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const profesionalUid = request.auth.uid;
  const { trabajoProfesionalId, emailCliente, telefonoCliente } = request.data || {};
  const email = typeof emailCliente === 'string' ? emailCliente.trim().toLowerCase() : '';
  const telefono = typeof telefonoCliente === 'string' ? telefonoCliente.trim() : '';
  // Prueba del CEO (2026-12-05): el correo ya no es obligatorio. Sin correo
  // (ni teléfono) se genera directamente el código abierto para compartirlo
  // por WhatsApp; el correo solo sirve para la invitación directa a quien ya
  // tiene cuenta.
  if (!trabajoProfesionalId) {
    throw new HttpsError('invalid-argument', 'Faltan datos para la invitación.');
  }

  const trabajoRef = db.collection('profesionales').doc(profesionalUid).collection('trabajosPro').doc(trabajoProfesionalId);
  const trabajoSnap = await trabajoRef.get();
  if (!trabajoSnap.exists) throw new HttpsError('not-found', 'El trabajo no existe.');
  const trabajo = trabajoSnap.data();
  if (trabajo.vinculo) {
    throw new HttpsError('failed-precondition', 'Este trabajo ya está vinculado a una cuenta de REPARA Hogar.');
  }

  const profesionalNombre = await nombreActorProfesional(profesionalUid);
  const datosTrabajo = {
    trabajoProfesionalId,
    clienteId: trabajo.clienteId || null,
    clienteNombre: trabajo.clienteNombre || '',
    titulo: trabajo.titulo || '',
    descripcion: trabajo.descripcion || null,
    tipo: trabajo.tipo || 'otro',
    presupuestoEstimado: trabajo.presupuestoEstimado ?? null,
    fechaProgramada: trabajo.fechaProgramada || null,
    profesionalUid,
    profesionalNombre,
  };

  let propietarioUid = null;
  if (email) {
    try {
      const usuarioAuth = await getAuth().getUserByEmail(email);
      if (usuarioAuth.uid === profesionalUid) {
        throw new HttpsError('invalid-argument', 'No puedes invitarte a ti mismo.');
      }
      propietarioUid = usuarioAuth.uid;
    } catch (e) {
      if (e instanceof HttpsError) throw e;
      // getUserByEmail lanza si no existe cuenta con ese email -- se trata
      // igual que "sin cuenta todavía": cae al código abierto.
    }
  }

  // BUG-03 (QA conexión Hogar-Pro, diciembre 2026): el código se pierde al
  // cerrar la hoja y el profesional vuelve a generar otro -- antes cada
  // llamada creaba una invitación nueva sobre el mismo trabajo, y si el
  // cliente aceptaba dos se creaban dos registros. Ahora, como mucho, hay
  // UNA invitación viva por trabajo privado: si la pendiente sirve (mismo
  // propietario, o código abierto sin caducar) se reutiliza tal cual; si
  // no, las pendientes se cancelan antes de crear la nueva. La barrera
  // definitiva sigue siendo responderInvitacionHogar, que dentro de su
  // transacción rechaza aceptar sobre un trabajo ya vinculado.
  const [directasSnap, abiertasSnap] = await Promise.all([
    db.collection('invitacionesHogar')
      .where('profesionalUid', '==', profesionalUid)
      .where('trabajoProfesionalId', '==', trabajoProfesionalId)
      .where('estado', '==', 'pendiente')
      .get(),
    db.collection('invitacionesHogarAbiertas')
      .where('profesionalUid', '==', profesionalUid)
      .where('trabajoProfesionalId', '==', trabajoProfesionalId)
      .where('estado', '==', 'pendiente_registro')
      .get(),
  ]);
  //
  // MB-01 (QA 2027-01-01): la hoja «Vincular» de Pro llama aquí SIN correo
  // nada más abrirse. Si el cliente ya tiene una invitación pendiente de
  // este trabajo (canjeó el código y pulsó «Lo decido luego», o le llegó
  // por correo), eso no es «otra invitación»: se devuelve la suya tal cual
  // (clienteYaLaTiene: true, para que la hoja diga «Tu cliente ya la
  // tiene») y no se cancela nada. Antes se anulaba sin avisar.
  if (!propietarioUid && directasSnap.docs.length > 0) {
    const yaLaTiene = directasSnap.docs[0];
    await yaLaTiene.ref.update(datosActualizables(datosTrabajo));
    return { ok: true, tipo: 'directa', invitacionId: yaLaTiene.id, reutilizada: true, clienteYaLaTiene: true };
  }
  const reutilizable = propietarioUid
    ? directasSnap.docs.find((d) => d.data().propietarioUid === propietarioUid)
    : abiertasSnap.docs.find((d) => {
      const expira = d.data().expiraEn;
      return !expira || expira.toMillis() > Date.now();
    });
  const aCancelar = [...directasSnap.docs, ...abiertasSnap.docs].filter((d) => d !== reutilizable);
  if (aCancelar.length > 0) {
    const batch = db.batch();
    for (const d of aCancelar) {
      batch.update(d.ref, { estado: 'cancelada', motivoCancelacion: 'nueva_invitacion' });
    }
    await batch.commit();
  }
  if (reutilizable) {
    // M-05 (QA 2027-01-01): mismo código, pero con los datos actuales del
    // trabajo -- si el profesional lo editó, el cliente ve lo nuevo.
    await reutilizable.ref.update(datosActualizables(datosTrabajo));
    return propietarioUid
      ? { ok: true, tipo: 'directa', invitacionId: reutilizable.id, reutilizada: true }
      : { ok: true, tipo: 'abierta', codigo: reutilizable.id, reutilizada: true };
  }

  if (propietarioUid) {
    const invitacionRef = db.collection('invitacionesHogar').doc();
    await invitacionRef.set({
      ...datosTrabajo,
      propietarioUid,
      clienteEmail: email,
      estado: 'pendiente',
      createdAt: FieldValue.serverTimestamp(),
    });
    await crearNotificacion(propietarioUid, 'invitacion_hogar_recibida',
      'Un profesional quiere compartir un trabajo contigo',
      `${profesionalNombre || 'Un profesional'} quiere vincular "${datosTrabajo.titulo}" a tu cuenta de REPARA.`,
      { invitacionHogarId: invitacionRef.id });
    return { ok: true, tipo: 'directa', invitacionId: invitacionRef.id };
  }

  const codigo = await generarCodigoInvitacionUnico('invitacionesHogarAbiertas');
  await db.collection('invitacionesHogarAbiertas').doc(codigo).set({
    ...datosTrabajo,
    contactoEmail: email || null,
    contactoTelefono: telefono || null,
    estado: 'pendiente_registro',
    createdAt: FieldValue.serverTimestamp(),
    expiraEn: Timestamp.fromMillis(Date.now() + 30 * 24 * 60 * 60 * 1000),
  });
  return { ok: true, tipo: 'abierta', codigo };
});

// -----------------------------------------------------------------------------
// 4b. CANJEAR UN CÓDIGO DE INVITACIÓN ABIERTA (lado propietario) -- mismo
// patrón que canjearCodigoInvitacion, en la otra dirección: no exige tener
// cuenta ya "activada" de ningún tipo, cualquier cuenta de Repara sirve.
// -----------------------------------------------------------------------------
exports.canjearCodigoInvitacionHogar = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const raw = typeof request.data?.codigo === 'string' ? request.data.codigo : '';
  const codigo = raw.trim().toUpperCase();
  if (!codigo) throw new HttpsError('invalid-argument', 'Código inválido.');
  await verificarYRegistrarIntentoCodigo(uid, 'canjearCodigoInvitacionHogar');

  const abiertaRef = db.collection('invitacionesHogarAbiertas').doc(codigo);

  const resultado = await db.runTransaction(async (tx) => {
    const snap = await tx.get(abiertaRef);
    if (!snap.exists) throw new HttpsError('not-found', 'No existe ninguna invitación con ese código.');
    const inv = snap.data();
    if (inv.estado === 'cancelada') {
      // BUG-03: el profesional generó otra invitación para este trabajo.
      throw new HttpsError('failed-precondition', 'Este código ya no es válido. Pide al profesional el código más reciente.');
    }
    if (inv.estado !== 'pendiente_registro') {
      throw new HttpsError('failed-precondition', 'Este código ya se ha usado.');
    }
    if (inv.expiraEn && inv.expiraEn.toMillis() < Date.now()) {
      throw new HttpsError('failed-precondition', 'Este código ha caducado. Pide uno nuevo.');
    }
    if (inv.profesionalUid === uid) {
      throw new HttpsError('invalid-argument', 'No puedes canjear tu propia invitación.');
    }

    const invitacionRef = db.collection('invitacionesHogar').doc();
    tx.set(invitacionRef, {
      trabajoProfesionalId: inv.trabajoProfesionalId,
      clienteId: inv.clienteId || null,
      clienteNombre: inv.clienteNombre || '',
      titulo: inv.titulo,
      descripcion: inv.descripcion || null,
      tipo: inv.tipo || 'otro',
      presupuestoEstimado: inv.presupuestoEstimado ?? null,
      fechaProgramada: inv.fechaProgramada || null,
      profesionalUid: inv.profesionalUid,
      profesionalNombre: inv.profesionalNombre || null,
      propietarioUid: uid,
      clienteEmail: inv.contactoEmail || '',
      estado: 'pendiente',
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.update(abiertaRef, { estado: 'canjeado', propietarioUidCanjeo: uid });

    return { titulo: inv.titulo, profesionalNombre: inv.profesionalNombre || null, profesionalUid: inv.profesionalUid, invitacionId: invitacionRef.id };
  });

  // MB-05 (QA 2027-01-01): sin esto el profesional no se enteraba de que el
  // cliente ya tenía el código hasta que aceptaba (y si pulsaba «Lo decido
  // luego», nunca). Tipo propio, para la lista de REPARA Pro.
  await crearNotificacion(resultado.profesionalUid, 'invitacion_hogar_canjeada',
    'Tu cliente ha abierto la invitación',
    `Tu cliente ya tiene "${resultado.titulo || 'el trabajo'}" en REPARA Hogar. Te avisaremos cuando lo guarde.`,
    { invitacionHogarId: resultado.invitacionId });

  return { ok: true, titulo: resultado.titulo, profesionalNombre: resultado.profesionalNombre };
});

// -----------------------------------------------------------------------------
// 4c. RESPONDER (lado propietario). Al aceptar: crea un Registro real
// dentro de un Elemento de la casa que el propietario ya eligió en el
// cliente (uno existente, [elementoId], o uno nuevo con el nombre y la
// habitación que da el propietario, [elementoNombre]/[habitacionId]),
// vincula profesionalUid de inmediato (las dos partes ya han dado su
// consentimiento: el profesional al invitar, el propietario al aceptar) y
// marca el TrabajoProfesional original como vinculado.
// -----------------------------------------------------------------------------
exports.responderInvitacionHogar = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { invitacionId, aceptar, casaId, elementoId, elementoNombre, habitacionId } = request.data || {};
  if (!invitacionId || typeof aceptar !== 'boolean') {
    throw new HttpsError('invalid-argument', 'Faltan datos.');
  }
  if (aceptar && !casaId) throw new HttpsError('invalid-argument', 'Falta la casa donde guardar el trabajo.');
  // Prueba del CEO (2026-12-05): «Crear un elemento nuevo» creaba un
  // elemento llamado como el trabajo («reparación tele»). Ahora el
  // propietario da el nombre del elemento («Tele») y su habitación, y el
  // trabajo queda como evento dentro. Los dos son opcionales para no romper
  // clientes antiguos (sin ellos, se mantiene el comportamiento anterior).
  const nombreNuevoElemento = typeof elementoNombre === 'string' ? elementoNombre.trim().slice(0, 100) : '';
  const habitacionNuevoElemento = typeof habitacionId === 'string' && habitacionId.trim() ? habitacionId.trim() : null;

  const invitacionRef = db.collection('invitacionesHogar').doc(invitacionId);

  const resultado = await db.runTransaction(async (tx) => {
    const invSnap = await tx.get(invitacionRef);
    if (!invSnap.exists) throw new HttpsError('not-found', 'La invitación ya no existe.');
    const inv = invSnap.data();
    if (inv.propietarioUid !== uid) {
      throw new HttpsError('permission-denied', 'Esta invitación no es tuya.');
    }
    if (inv.estado !== 'pendiente') {
      throw new HttpsError('failed-precondition', 'Esta invitación ya se respondió.');
    }

    if (!aceptar) {
      tx.update(invitacionRef, { estado: 'rechazada' });
      return { inv };
    }

    const casaRef = db.collection('casas').doc(casaId);
    const casaSnap = await tx.get(casaRef);
    if (!casaSnap.exists || !(casaSnap.data().members || []).includes(uid)) {
      throw new HttpsError('permission-denied', 'No perteneces a esa casa.');
    }

    // BUG-03 / BUG-08 (QA conexión Hogar-Pro, diciembre 2026): el trabajo
    // privado se lee DENTRO de la transacción (antes de cualquier
    // escritura, como exige Firestore). Así:
    // - si ya tiene `vinculo` (otra invitación del mismo trabajo ya se
    //   aceptó), se falla en vez de crear un segundo registro y pisar el
    //   vínculo; dos aceptaciones concurrentes leen el mismo documento, así
    //   que la segunda se reintenta, ve el vínculo y falla aquí.
    // - si el profesional lo borró mientras la invitación estaba pendiente,
    //   antes el tx.update lanzaba not-found con un error opaco; ahora la
    //   invitación se marca 'cancelada' y se devuelve un error claro fuera.
    let trabajoPrivadoRef = null;
    if (inv.trabajoProfesionalId) {
      trabajoPrivadoRef = db.collection('profesionales').doc(inv.profesionalUid)
        .collection('trabajosPro').doc(inv.trabajoProfesionalId);
      const trabajoSnap = await tx.get(trabajoPrivadoRef);
      if (!trabajoSnap.exists) {
        tx.update(invitacionRef, { estado: 'cancelada', motivoCancelacion: 'trabajo_eliminado' });
        return { inv, trabajoEliminado: true };
      }
      if (trabajoSnap.data().vinculo) {
        throw new HttpsError('failed-precondition', 'Este trabajo ya está vinculado a una vivienda. Pide al profesional que revise sus invitaciones.');
      }
    }

    // [elementoId] (auditoría de uso real, noviembre 2026): el propietario
    // puede elegir un Elemento ya existente (p.ej. "Pérgolas") en vez de
    // que esto cree siempre uno nuevo llamado igual que el trabajo -- antes
    // SIEMPRE creaba un Elemento nuevo, generando duplicados confusos
    // cuando el trabajo era, de hecho, una reparación de algo que el
    // propietario ya tenía registrado. Sin [elementoId], se mantiene el
    // comportamiento anterior (crear uno nuevo) para cuando de verdad no
    // hay ningún Elemento al que pertenezca.
    let elementoRef;
    let elementoNombreFinal;
    if (elementoId) {
      elementoRef = db.collection('casas').doc(casaId).collection('elementos').doc(elementoId);
      const elementoSnap = await tx.get(elementoRef);
      if (!elementoSnap.exists) throw new HttpsError('not-found', 'Ese elemento ya no existe.');
      // X1 (auditoría Firebase 2027-01-01): mismo criterio que la regla de
      // crear registros: un elemento archivado no inicia trabajo nuevo.
      if (elementoSnap.data().archivado === true) {
        throw new HttpsError('failed-precondition', 'Ese elemento está archivado. Restáuralo o elige otro.');
      }
      elementoNombreFinal = elementoSnap.data().nombre || inv.titulo;
    } else {
      // La habitación se lee antes de cualquier escritura de la
      // transacción (requisito de Firestore) y tiene que ser de esta casa.
      if (habitacionNuevoElemento) {
        const habitacionSnap = await tx.get(
          db.collection('casas').doc(casaId).collection('habitaciones').doc(habitacionNuevoElemento));
        if (!habitacionSnap.exists) throw new HttpsError('not-found', 'Esa habitación ya no existe.');
      }
      elementoRef = db.collection('casas').doc(casaId).collection('elementos').doc();
      elementoNombreFinal = nombreNuevoElemento || inv.titulo;
      tx.set(elementoRef, {
        nombre: elementoNombreFinal,
        ...(habitacionNuevoElemento ? { habitacionId: habitacionNuevoElemento } : {}),
        createdAt: FieldValue.serverTimestamp(),
      });
    }

    // BUG-01 (QA conexión Hogar-Pro, diciembre 2026): el importe estimado
    // del trabajo privado lo puso SOLO el profesional, nunca lo aprobó el
    // propietario -- antes se copiaba a `presupuesto` y el registro nacía
    // 'presupuestado', así que responderPresupuesto rechazaba después el
    // presupuesto formal ("ya tiene un presupuesto aceptado") y ese importe
    // sin aprobar pasaba a ser la deuda (montoDebido). Ahora el registro
    // nace siempre 'nuevo', sin `presupuesto`, y el estimado se guarda
    // aparte, solo informativo, en `presupuestoEstimado`.
    const registroRefNuevo = elementoRef.collection('registros').doc();
    tx.set(registroRefNuevo, {
      // X2 (auditoría Firebase 2027-01-01): como los creados desde la app
      // (registro_service.dart); lo usa resumen/pendientes.
      casaId,
      elementoNombre: elementoNombreFinal,
      tipo: inv.tipo || 'otro',
      esConProfesional: true,
      titulo: inv.titulo,
      estado: 'nuevo',
      fecha: inv.fechaProgramada || Timestamp.now(),
      descripcion: inv.descripcion || null,
      profesionalUid: inv.profesionalUid,
      profesionalNombre: inv.profesionalNombre || null,
      presupuesto: null,
      presupuestoEstimado: inv.presupuestoEstimado ?? null,
      createdAt: FieldValue.serverTimestamp(),
      createdBy: uid,
    });

    tx.update(invitacionRef, { estado: 'aceptada' });

    const vinculo = {
      casaId,
      elementoId: elementoRef.id,
      elementoNombre: elementoNombreFinal,
      registroId: registroRefNuevo.id,
      registroTitulo: inv.titulo,
      casaNombre: casaSnap.data().nombre || 'Una casa',
      fotoUrl: null,
    };
    if (trabajoPrivadoRef) {
      tx.update(trabajoPrivadoRef, { vinculo });
    }
    tx.set(db.collection('users').doc(inv.profesionalUid), {
      registrosProRefs: FieldValue.arrayUnion(vinculo),
    }, { merge: true });

    registrarHistorial(registroRefNuevo, {
      tx, actorUid: uid, entidad: 'invitacion', entidadId: invitacionId, accion: 'aceptada',
    });

    return { inv, vinculo };
  });

  if (resultado.trabajoEliminado) {
    throw new HttpsError('failed-precondition', 'El profesional ya ha eliminado este trabajo, así que la invitación ha quedado cancelada.');
  }
  // BUG-04 (QA conexión Hogar-Pro, diciembre 2026): igual que
  // responderInvitacion -- sin esto el custom claim registrosProId del
  // profesional no incluía el registro nuevo y Storage le negaba fotos y
  // documentos hasta que la app volvía a arrancar y sincronizaba.
  if (aceptar) await sincronizarClaimsUid(resultado.inv.profesionalUid);

  await crearNotificacion(resultado.inv.profesionalUid,
    aceptar ? 'invitacion_hogar_aceptada' : 'invitacion_hogar_rechazada',
    aceptar ? 'Invitación aceptada' : 'Invitación rechazada',
    aceptar
      ? `Tu cliente ha aceptado vincular "${resultado.inv.titulo}". Ya puedes gestionarlo como un trabajo normal.`
      : `Tu cliente ha rechazado vincular "${resultado.inv.titulo}".`,
    resultado.vinculo
      ? { casaId: resultado.vinculo.casaId, elementoId: resultado.vinculo.elementoId, registroId: resultado.vinculo.registroId }
      : {});

  return { ok: true, vinculo: resultado.vinculo || null };
});

// -----------------------------------------------------------------------------
// 4d. CANCELAR UNA INVITACIÓN PENDIENTE (lado profesional).
// -----------------------------------------------------------------------------
exports.cancelarInvitacionHogar = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { invitacionId } = request.data || {};
  if (!invitacionId) throw new HttpsError('invalid-argument', 'Faltan datos.');

  const ref = db.collection('invitacionesHogar').doc(invitacionId);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError('not-found', 'La invitación ya no existe.');
  const inv = snap.data();
  if (inv.profesionalUid !== uid) throw new HttpsError('permission-denied', 'Solo quien invitó puede cancelarla.');
  if (inv.estado !== 'pendiente') throw new HttpsError('failed-precondition', 'Esta invitación ya se respondió.');

  await ref.update({ estado: 'cancelada' });
  return { ok: true };
});

// -----------------------------------------------------------------------------
// 3e. ELIMINAR CUENTA -- derecho de supresión (RGPD) + requisito de Apple
// (guideline 5.1.1(v)) y Google Play: si se puede crear cuenta desde la
// app, también hay que poder borrarla desde la app.
//
// Si el usuario es propietario único (único miembro) de una casa, se borra
// esa casa entera -- documento, subcolecciones (elementos y sus registros
// anidados con presupuestos/cambiosAlcance/pagos, documentos, habitaciones,
// contactos) y los archivos de Storage bajo casas/{casaId}/. Si el usuario es
// propietario de una casa con OTROS miembros, se bloquea la eliminación en
// vez de borrar en silencio los datos de esos otros miembros -- todavía no
// hay un flujo de "transferir propiedad" o "expulsar miembro" en la app, y
// construirlo no es parte de este cambio.
//
// Rediseño R10 (octubre 2026, cierre de R9-H1): la versión anterior
// comprobaba "¿eres propietario único?" casa por casa, DENTRO del mismo
// bucle que ya borraba. Si el usuario era propietario único de la primera
// casa de la lista (que se borraba sin problema, de forma irreversible) y
// propietario compartido de la segunda, la función lanzaba el error al
// llegar a la segunda -- dejando la cuenta a medias: una casa ya borrada
// para siempre, la cuenta de Authentication todavía viva, y ningún registro
// de qué había quedado a mitad de camino. No se puede envolver todo esto en
// una única transacción de Firestore (recursiveDelete, Storage y
// Authentication no comparten ninguna transacción entre sí -- no existe esa
// primitiva), así que la solución es un diseño en dos fases más operaciones
// idempotentes, no una transacción imposible:
//
// Fase 0 (solo lectura, SIN ningún efecto secundario): valida TODAS las
// casas antes de borrar NINGUNA. Si alguna bloquea la eliminación, el
// usuario se entera sin haber perdido ningún dato todavía.
//
// Fase 1 (destructiva, pero cada paso es idempotente a propósito): si una
// ejecución se interrumpe a mitad y el cliente vuelve a llamar a esta misma
// función, retomar es seguro -- lo ya borrado se encuentra "ya no existe" y
// se salta sin error (recursiveDelete/deleteFiles/.delete() sobre algo que
// ya no existe no son operaciones destructivas nuevas), y lo que falta se
// completa igual que en el primer intento. Dentro de esta fase se repite la
// misma comprobación de "¿sigues siendo propietario único?" por si alguien
// se unió a una casa justo en la ventana entre la Fase 0 y este punto --
// ese caso nunca borra la casa en disputa, pero tampoco aborta el resto: se
// deja intacta, se sigue con las demás, y se informa al final (ver más
// abajo) en vez de repetir el defecto original con las casas que SÍ se
// llegaron a procesar antes.
//
// Cerrado en R12 (octubre 2026, cierre del riesgo residual documentado en
// R11): la relectura de members.length de la Fase 1 iba seguida de TRES
// operaciones con await real (Storage, joinCode, recursiveDelete) sin
// ninguna protección -- la ventana no era "casi cero", duraba lo que
// tardaran esas tres llamadas de red (cientos de ms a varios segundos en
// las propias pruebas de R10/R11). Si joinCasa añadía un miembro justo en
// esa ventana, recursiveDelete lo borraba igual: no está condicionado a
// ninguna lectura previa, así que nada detectaba el cambio.
//
// La solución (marcarCasaParaEliminarSiEsSeguro, más abajo) NO es un lock
// nuevo por fuera de Firestore -- es una transacción que lee el mismo
// documento que YA lee la transacción de joinCasa. Eso es suficiente:
// Firestore aborta y reintenta automáticamente cualquier transacción cuyo
// conjunto de lectura cambió antes de su commit (lo prueba, para este
// mismo proyecto, concurrencia_transacciones.test.js desde R7). Da igual
// qué transacción "gane" la carrera -- la que pierda se reintenta y, en el
// reintento, ve el estado que la otra ya dejó:
//   - Si marcarCasaParaEliminarSiEsSeguro comete primero (pone
//     eliminandoDesde): el reintento de joinCasa ve el flag y rechaza
//     unirse -- nunca llega a incorporar al miembro.
//   - Si joinCasa comete primero (members.length pasa a 2): el reintento
//     de marcarCasaParaEliminarSiEsSeguro ve members.length>1 y devuelve
//     "compartida" en vez de poner el flag -- eliminarCuenta nunca borra
//     esa casa.
// Ningún entrelazado posible deja la casa borrada con dos miembros, ni deja
// a un miembro nuevo huérfano de una casa que desaparece bajo él.
//
// El flag en sí (eliminandoDesde) caduca solo (TTL_BLOQUEO_ELIMINACION_MS,
// ver cabecera del archivo): si eliminarCuenta pone el flag y luego falla
// de verdad (Storage caído, por ejemplo) y el usuario nunca reintenta, la
// casa NO queda bloqueada para unirse de forma permanente -- joinCasa
// ignora un flag más viejo que el TTL y lo limpia al unir a alguien. Un
// reintento de eliminarCuenta dentro del TTL simplemente refresca el
// mismo flag y sigue -- no hace falta ningún paso explícito de "liberar"
// el bloqueo aparte de que caduque o de que la casa se borre entera.
//
// Endurecido en R11 (octubre 2026, cierre de riesgos residuales de R10):
// R10 ya evitaba el defecto de R9-H1 (casas a medias entre sí), pero DENTRO
// de una misma casa seguía teniendo dos fallos:
//
//   1. El borrado de Storage estaba envuelto en un try/catch que SOLO hacía
//      console.error y seguía adelante como si nada -- un fallo real (red,
//      permisos, bucket mal configurado) se confundía con "ya no había nada
//      que borrar". deleteFiles({prefix}) NUNCA lanza por "cero
//      coincidencias" (eso se resuelve sin error), así que cualquier
//      excepción de esa llamada es un fallo genuino que antes se tragaba en
//      silencio y la función igualmente devolvía { ok: true }.
//
//   2. El orden era recursiveDelete(casa) -> borrar joinCode -> borrar
//      Storage. Si Storage fallaba, el documento de la casa YA no existía
//      -- así que un reintento posterior encontraba casaSnap.exists===false
//      y se saltaba esa casa (`continue`) sin volver a intentar la limpieza
//      de Storage nunca más. La limpieza pendiente quedaba huérfana para
//      siempre, sin ninguna vía de recuperación.
//
// La solución es invertir el orden: Storage y el joinCode se borran ANTES
// de recursiveDelete. recursiveDelete es el único paso de los tres que es
// trivialmente idempotente sin ningún matiz (borrar un subárbol que ya no
// existe no hace nada), así que es el que debe ir último y hacer de
// "marcador" de qué queda pendiente. Si Storage o el joinCode fallan de
// verdad, el documento de la casa se deja intacto a propósito: un
// reintento vuelve a encontrar casaSnap.exists===true y repite los tres
// pasos desde el principio -- sin necesitar ningún registro de progreso
// aparte, y sin que el fallo se oculte: la función ya NO devuelve
// { ok: true } ni borra el perfil/la cuenta de Authentication mientras
// quede alguna casa con limpieza pendiente (ver fallosDeLimpieza más
// abajo) -- si se borrara la cuenta de Authentication en ese momento, el
// usuario perdería la única vía (volver a llamar a esta función
// autenticado) para completar la limpieza.
// -----------------------------------------------------------------------------

// Transacción que lee el MISMO documento que lee joinCasa -- es eso, y no
// ningún mecanismo nuevo, lo que hace segura la coordinación (ver cabecera
// de eliminarCuenta). Devuelve 'ok' (flag puesto, seguro proceder a borrar),
// 'compartida' (hay más de un miembro -- de verdad, no es un flag caducado)
// o 'ya-no-existe' (alguien más ya la borró, por ejemplo en un reintento
// concurrente del propio usuario).
async function marcarCasaParaEliminarSiEsSeguro(casaRef, uid) {
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(casaRef);
    if (!snap.exists) return { resultado: 'ya-no-existe' };
    const casa = snap.data();
    if (casa.ownerUid !== uid) return { resultado: 'ya-no-existe' };
    const members = casa.members || [];
    if (members.length > 1) return { resultado: 'compartida', nombre: casa.nombre };
    tx.update(casaRef, { eliminandoDesde: FieldValue.serverTimestamp() });
    return { resultado: 'ok', casa };
  });
}

// Limpieza de los datos de la cuenta que no viven en una vivienda (perfil
// profesional, fotos de perfil, valoraciones escritas, invitaciones
// enviadas, avisos y contadores técnicos) -- ver limpieza_cuentas.js.
async function limpiarDatosDeCuenta(uid) {
  await limpiezaCuentas.limpiarDatosDeCuenta({ db, bucket: getStorage().bucket(), FieldValue }, uid);
}

// X6: quita profesionalUid de los trabajos ajenos sin terminar (nuevo,
// presupuestado, enCurso) de una cuenta que se borra, anula lo que dejó
// sin responder en ellos (presupuestos y cambios) y cancela las
// invitaciones que tenía pendientes. Idempotente.
const MOTIVO_CUENTA_PRO_ELIMINADA = 'El profesional ha eliminado su cuenta';

async function desasignarProfesionalDeTrabajosEnMarcha(uid) {
  const registrosSnap = await db.collectionGroup('registros').where('profesionalUid', '==', uid).get();
  for (const d of registrosSnap.docs) {
    if (!_ESTADOS_PREVIOS_VALIDOS.includes(d.data().estado)) continue;
    await db.runTransaction(async (tx) => {
      const [snap, presupuestosSnap, cambiosSnap] = await Promise.all([
        tx.get(d.ref),
        tx.get(d.ref.collection('presupuestos').where('estado', 'in', ['enviado', 'borrador'])),
        tx.get(d.ref.collection('cambiosAlcance').where('estado', '==', 'pendiente')),
      ]);
      if (!snap.exists || snap.data().profesionalUid !== uid || !_ESTADOS_PREVIOS_VALIDOS.includes(snap.data().estado)) return;
      anularDeProfesional(tx, d.ref, presupuestosSnap, cambiosSnap, uid, null, 'cuenta_profesional_eliminada', MOTIVO_CUENTA_PRO_ELIMINADA);
      tx.update(d.ref, { profesionalUid: FieldValue.delete() });
      registrarHistorial(d.ref, {
        tx, actorUid: null, entidad: 'registro', entidadId: d.id, accion: 'profesionalCuentaEliminada',
        motivo: MOTIVO_CUENTA_PRO_ELIMINADA,
      });
    });
  }
  const invitacionesSnap = await db.collection('invitaciones')
    .where('profesionalUid', '==', uid).where('estado', '==', 'pendiente').get();
  if (!invitacionesSnap.empty) {
    const batch = db.batch();
    invitacionesSnap.docs.forEach((d) => batch.update(d.ref, { estado: 'cancelada', motivoCancelacion: 'cuenta_eliminada' }));
    await batch.commit();
  }
}

// Anula, dentro de una transacción ya abierta (lecturas hechas antes), los
// presupuestos enviados/borrador y cambios pendientes CREADOS por
// profesionalUid. Lo usan la baja de cuenta de Pro (X6) y
// quitarProfesionalTrabajo.
function anularDeProfesional(tx, regRef, presupuestosSnap, cambiosSnap, profesionalUid, actorUid, codigoMotivo, motivo) {
  const cancelacion = { estado: 'cancelado', motivoCancelacion: codigoMotivo, fechaCancelacion: FieldValue.serverTimestamp() };
  for (const p of presupuestosSnap.docs) {
    if (p.data().creadoPorUid !== profesionalUid) continue;
    tx.update(p.ref, cancelacion);
    registrarHistorial(regRef, {
      tx, actorUid, entidad: 'presupuesto', entidadId: p.id, accion: 'cancelado',
      estadoAnterior: p.data().estado, estadoNuevo: 'cancelado', importe: p.data().total ?? null, motivo,
    });
  }
  for (const c of cambiosSnap.docs) {
    if (c.data().creadoPorUid !== profesionalUid) continue;
    tx.update(c.ref, cancelacion);
    registrarHistorial(regRef, {
      tx, actorUid, entidad: 'cambioAlcance', entidadId: c.id, accion: 'cancelado',
      estadoAnterior: 'pendiente', estadoNuevo: 'cancelado', importe: c.data().importeAdicional ?? null, motivo,
    });
  }
}

exports.eliminarCuenta = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;

  const userRef = db.collection('users').doc(uid);
  const userSnap = await userRef.get();
  const casaIds = userSnap.exists ? (userSnap.data().casaIds || []) : [];

  // Fase 0 -- validación completa antes de tocar nada.
  const casasLeidas = await Promise.all(
    casaIds.map(async (casaId) => ({ casaId, snap: await db.collection('casas').doc(casaId).get() })),
  );
  const bloqueantesDeAntemano = casasLeidas
    .filter(({ snap }) => snap.exists)
    .filter(({ snap }) => snap.data().ownerUid === uid && (snap.data().members || []).length > 1)
    .map(({ snap }) => snap.data().nombre || 'una de tus casas');
  if (bloqueantesDeAntemano.length > 0) {
    throw new HttpsError(
      'failed-precondition',
      `No puedes eliminar tu cuenta mientras seas propietario de estas casas y tengan otros miembros: ${bloqueantesDeAntemano.join(', ')}. Quita antes a los demás miembros de esas casas y vuelve a intentarlo.`,
    );
  }

  // Fase 1 -- destructiva, con defensa en profundidad y pasos idempotentes.
  const bloqueadasEnElMomento = [];
  const fallosDeLimpieza = [];
  for (const casaId of casaIds) {
    const casaRef = db.collection('casas').doc(casaId);
    const casaSnap = await casaRef.get();
    if (!casaSnap.exists) continue;
    const casaPrevia = casaSnap.data();

    if (casaPrevia.ownerUid === uid) {
      // Coordinación R12 con joinCasa -- ver cabecera. La comprobación que
      // de verdad decide si es seguro borrar ya NO es esta lectura plana:
      // es la transacción de marcarCasaParaEliminarSiEsSeguro, que lee el
      // mismo documento que lee joinCasa y por eso Firestore puede
      // serializar ambas de verdad, no solo reducir la ventana.
      const { resultado, nombre, casa } = await marcarCasaParaEliminarSiEsSeguro(casaRef, uid);
      if (resultado === 'ya-no-existe') continue;
      if (resultado === 'compartida') {
        // Hay más de un miembro de verdad (no un flag caducado) -- se unió
        // alguien entre la Fase 0 y este punto, o entre dos reintentos. No
        // se borra, pero tampoco se aborta todo lo demás (ver cabecera).
        bloqueadasEnElMomento.push(nombre || casaId);
        continue;
      }
      try {
        // Orden R11 -- Storage y joinCode ANTES de recursiveDelete (ver
        // cabecera): si cualquiera de estos dos falla de verdad, la casa se
        // queda intacta (con el flag puesto, ver cabecera R12 -- caduca
        // solo) y un reintento repite los tres pasos.
        await getStorage().bucket().deleteFiles({ prefix: `casas/${casaId}/` });
        if (casa.joinCode) await db.collection('joinCodes').doc(casa.joinCode).delete();
        await db.recursiveDelete(casaRef);
      } catch (e) {
        // Fallo real -- NO "ya no existe" (ver cabecera: deleteFiles por
        // prefijo no lanza por cero coincidencias, y Firestore.delete() no
        // lanza sobre un documento que ya no existe). Se documenta y NO se
        // informa de éxito más abajo.
        console.error('eliminarCuenta: fallo al limpiar la casa', casaId, e);
        fallosDeLimpieza.push(casa.nombre || casaId);
        continue;
      }
    } else {
      await casaRef.update({
        members: FieldValue.arrayRemove(uid),
        [`memberProfiles.${uid}`]: FieldValue.delete(),
      });
    }
  }
  if (bloqueadasEnElMomento.length > 0) {
    throw new HttpsError(
      'failed-precondition',
      `Alguien se unió a estas casas justo ahora, así que no se han eliminado: ${bloqueadasEnElMomento.join(', ')}. El resto de tu cuenta ya se ha limpiado. Vuelve a intentarlo cuando lo resuelvas.`,
    );
  }
  if (fallosDeLimpieza.length > 0) {
    // No se borra ni el perfil ni la cuenta de Authentication -- si se
    // hiciera, el usuario perdería la única vía (volver a llamar a esta
    // función autenticado) para completar la limpieza pendiente.
    throw new HttpsError(
      'internal',
      `No se ha podido completar la limpieza de estas casas por un fallo técnico (no por otros miembros): ${fallosDeLimpieza.join(', ')}. Tu cuenta NO se ha eliminado todavía. Vuelve a intentarlo en unos minutos.`,
    );
  }

  // X6 (auditoría Firebase 2027-01-01): si era profesional en trabajos
  // ajenos todavía en marcha, se le desasigna para que el cliente pueda
  // invitar a otro. Lo ya terminado conserva profesionalUid (política de
  // borrado: lo hecho en la vivienda de otro se conserva).
  await desasignarProfesionalDeTrabajosEnMarcha(uid);

  // Perfil profesional (privado con todas sus subcolecciones, y visible),
  // fotos de perfil, valoraciones escritas, invitaciones enviadas, avisos y
  // contadores técnicos -- ver limpiarDatosDeCuenta. Antes se borraban solo
  // profesionales/{uid}, las invitaciones Hogar pendientes y los avisos;
  // el resto quedaba huérfano (2026-12-26).
  await limpiarDatosDeCuenta(uid);

  await userRef.delete();
  // Idempotente a propósito (auditoría R10): si una ejecución anterior ya
  // llegó hasta aquí y solo falló este último paso, un reintento encontraría
  // la cuenta de Authentication ya borrada -- deleteUser() lanzaría
  // "auth/user-not-found" en vez de completar con éxito. Tratarlo como
  // éxito es correcto: el estado final deseado (la cuenta ya no existe) ya
  // se cumple. Este es el ÚNICO punto de toda la función donde "el recurso
  // ya no existe" y "la operación fue un éxito" son legítimamente lo mismo
  // -- en la Fase 1 (ver cabecera, R11) deliberadamente NO lo son.
  try {
    await getAuth().deleteUser(uid);
  } catch (e) {
    if (e.code !== 'auth/user-not-found') throw e;
  }

  return { ok: true };
});

// Fase H de la misión de seguridad local (octubre 2026): "cerrar sesión en
// todos los dispositivos". revokeRefreshTokens invalida los refresh tokens
// emitidos hasta ahora -- el dispositivo que llama a esto debe hacer también
// signOut() local de inmediato (no espera a esto), pero OTROS dispositivos
// con sesión abierta no se desconectan al instante: siguen funcionando con
// su ID token actual hasta que caduque (hasta 1 hora) y entonces el SDK de
// Firebase Auth, al intentar renovarlo, descubre la revocación y cierra
// sesión solo. No hay forma de forzar el cierre instantáneo sin un backend
// que verifique cada ID token con checkRevoked:true, que esta app no tiene.
exports.cerrarSesionesEnTodosLosDispositivos = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  await getAuth().revokeRefreshTokens(request.auth.uid);
  return { ok: true };
});

// =============================================================================
// Helpers compartidos — notificaciones internas.
// Preferencias (sección 6 del encargo de avisos inteligentes, noviembre
// 2026): cada tipo cae en una categoría; el usuario puede apagar una
// categoría entera (ni interna ni push) o solo la push global (sigue
// guardándose la interna). Los tipos de TIPOS_OBLIGATORIOS (seguridad/
// permisos) nunca se silencian, pase lo que pase en users/{uid}.notifPrefs.
// =============================================================================
const CATEGORIA_POR_TIPO = {
  presupuesto_enviado: 'presupuestos',
  presupuesto_aceptado: 'presupuestos',
  presupuesto_rechazado: 'presupuestos',
  presupuesto_sin_respuesta: 'presupuestos',
  cambio_alcance_solicitado: 'cambios',
  cambio_alcance_aprobado: 'cambios',
  cambio_alcance_rechazado: 'cambios',
  cambio_alcance_cancelado: 'cambios',
  trabajo_finalizado: 'cambios',
  trabajo_pendiente_confirmacion: 'cambios',
  trabajo_finalizacion_rechazada: 'cambios',
  // BUG-02 (QA conexión Hogar-Pro, diciembre 2026): aviso PARA el
  // profesional cuando el propietario confirma el trabajo -- tipo propio
  // (como trabajo_saldo_actualizado_profesional) para que salga en su
  // lista de REPARA Pro (ver _tiposParaProfesional en repara_core).
  trabajo_finalizado_profesional: 'cambios',
  elemento_archivado: 'cambios',
  elemento_restaurado: 'cambios',
  pago_registrado: 'pagos',
  cita_creada: 'citas',
  cita_modificada: 'citas',
  cita_cancelada: 'citas',
  recordatorio_cita_cliente: 'citas',
  recordatorio_cita_profesional: 'citas',
  // Respuesta del propietario a una cita (noviembre 2026) -- faltaban en
  // este mapa (hallazgo de esta auditoría de notificaciones): sin entrada
  // aquí, `categoria` salía `undefined` y el chequeo de preferencias de
  // crearNotificacion se saltaba entero, así que apagar "Citas" nunca
  // silenciaba estos cuatro tipos.
  cita_confirmada: 'citas',
  cita_rechazada: 'citas',
  cita_contrapropuesta: 'citas',
  cita_contrapropuesta_rechazada: 'citas',
  // B1: el profesional acepta la contrapropuesta -> aviso a la casa.
  cita_contrapropuesta_aceptada: 'citas',
  // MB-11: valoración nueva -> aviso al profesional.
  valoracion_recibida: 'cambios',
  documento_anadido_cliente: 'documentos',
  documento_anadido_profesional: 'documentos',
  invitacion_aceptada: 'seguridad',
  invitacion_rechazada: 'seguridad',
  invitacion_hogar_recibida: 'seguridad',
  // BUG-06 (diciembre 2026): invitación directa del propietario al
  // profesional (invitarProfesional) -- espejo de invitacion_hogar_recibida.
  invitacion_recibida: 'seguridad',
  invitacion_hogar_aceptada: 'seguridad',
  invitacion_hogar_rechazada: 'seguridad',
  // MB-05 (QA 2027-01-01): el cliente ha canjeado el código del profesional.
  invitacion_hogar_canjeada: 'seguridad',
  // CEO 2027-01-01: quitar al profesional de un trabajo (aviso PARA él) y
  // quitar a un miembro de la casa (aviso para ese miembro).
  trabajo_profesional_quitado: 'seguridad',
  miembro_quitado_casa: 'seguridad',
  // Avisos inteligentes (sistema de notificaciones activas, noviembre
  // 2026): garantías/mantenimiento son categorías nuevas y propias;
  // "trabajo_saldo_actualizado" cae en "pagos" -- es un cambio económico
  // del trabajo, no un cambio de alcance.
  garantia_proxima_vencer: 'garantias',
  mantenimiento_pendiente: 'mantenimiento',
  trabajo_saldo_actualizado: 'pagos',
  trabajo_saldo_actualizado_profesional: 'pagos',
};

// Seguridad/permisos -- la sección 6 del encargo pide explícitamente que
// estos "no se confundan con recordatorios opcionales": siempre se crean y
// siempre se empujan, sin mirar ninguna preferencia.
const TIPOS_OBLIGATORIOS = new Set([
  'invitacion_aceptada', 'invitacion_rechazada', 'invitacion_recibida',
  'invitacion_hogar_recibida', 'invitacion_hogar_aceptada', 'invitacion_hogar_rechazada',
  'trabajo_profesional_quitado', 'miembro_quitado_casa',
]);

async function crearNotificacion(uid, tipo, titulo, cuerpo, extra) {
  const obligatoria = TIPOS_OBLIGATORIOS.has(tipo);
  const userSnap = obligatoria ? null : await db.collection('users').doc(uid).get();
  const prefs = userSnap?.data()?.notifPrefs || {};
  const categoria = CATEGORIA_POR_TIPO[tipo];
  if (!obligatoria && categoria && prefs[categoria] === false) return; // categoría apagada -- ni interna ni push

  await db.collection('notificaciones').add({
    uid,
    tipo,
    titulo,
    cuerpo,
    leida: false,
    createdAt: FieldValue.serverTimestamp(),
    ...(extra || {}),
  });
  if (!obligatoria && prefs.pushHabilitado === false) return; // solo push desactivada -- la interna ya quedó guardada
  await enviarPush(uid, tipo, titulo, cuerpo, extra);
}

// Push complementaria a la notificación interna (nunca la sustituye -- si
// el usuario no tiene ningún token o falla el envío, la notificación ya
// quedó guardada arriba). El payload de datos de FCM solo admite strings,
// por eso se filtra extra() a solo sus valores string (casaId/elementoId/
// registroId/pagoId/etc, nunca algo numérico o anidado).
async function enviarPush(uid, tipo, titulo, cuerpo, extra) {
  const userSnap = await db.collection('users').doc(uid).get();
  const tokens = userSnap.data()?.fcmTokens;
  if (!Array.isArray(tokens) || tokens.length === 0) return;

  const data = { tipo };
  for (const [k, v] of Object.entries(extra || {})) {
    if (typeof v === 'string') data[k] = v;
  }

  try {
    const resp = await getMessaging().sendEachForMulticast({
      tokens,
      notification: { title: titulo, body: cuerpo },
      data,
    });
    const tokensInvalidos = [];
    resp.responses.forEach((r, i) => {
      const code = r.error?.code || '';
      if (!r.success && (code.includes('registration-token-not-registered') || code.includes('invalid-argument'))) {
        tokensInvalidos.push(tokens[i]);
      }
    });
    if (tokensInvalidos.length > 0) {
      await db.collection('users').doc(uid).update({ fcmTokens: FieldValue.arrayRemove(...tokensInvalidos) });
    }
  } catch (e) {
    // Un fallo de FCM nunca debe reventar la Cloud Function que llamó a
    // crearNotificacion -- la notificación interna ya se guardó.
    console.error('enviarPush', e);
  }
}

function redondear2(n) {
  return Math.round((Number(n) || 0) * 100) / 100;
}

// Idempotencia por clientRequestId (segunda auditoría de integridad
// económica, octubre 2026): la primera versión de este fix trataba
// "already-exists" al crear como éxito idempotente sin más -- eso permitía
// un falso éxito si alguien reutilizaba el mismo clientRequestId con datos
// DISTINTOS (p.ej. reintentar tras un timeout habiendo cambiado el importe
// en el formulario): el servidor respondía "ok" pero lo guardado seguía
// siendo lo viejo, y el cliente nunca se enteraba del desajuste. Ahora se
// compara el documento ya existente contra la petición actual, campo a
// campo, DENTRO de la misma transacción que decidiría crear uno nuevo (ver
// registrarPago/crearCambioAlcance) -- nunca fuera, para no abrir una
// carrera entre "comprobar" y "crear". Coincide -> éxito idempotente de
// verdad. No coincide -> error explícito, nunca un "ok" silencioso.
function datosCoinciden(existente, nuevo, campos) {
  return campos.every((campo) => {
    const a = existente[campo] ?? null;
    const b = nuevo[campo] ?? null;
    if (a instanceof Timestamp || b instanceof Timestamp) {
      return (a && a.toMillis ? a.toMillis() : null) === (b && b.toMillis ? b.toMillis() : null);
    }
    if (Array.isArray(a) || Array.isArray(b)) {
      return JSON.stringify(a || []) === JSON.stringify(b || []);
    }
    return a === b;
  });
}

function validarLineas(lineas) {
  if (!Array.isArray(lineas) || lineas.length === 0) {
    throw new HttpsError('invalid-argument', 'El presupuesto necesita al menos una línea.');
  }
  if (lineas.length > 50) {
    throw new HttpsError('invalid-argument', 'Demasiadas líneas en el presupuesto (máximo 50).');
  }
  return lineas.map((l) => {
    const descripcion = typeof l.descripcion === 'string' ? l.descripcion.trim().slice(0, 200) : '';
    const cantidad = Number(l.cantidad);
    const precioUnitario = Number(l.precioUnitario);
    const ivaPorcentaje = l.ivaPorcentaje == null ? 21 : Number(l.ivaPorcentaje);
    if (!descripcion) throw new HttpsError('invalid-argument', 'Cada línea necesita una descripción.');
    // Topes de cordura (auditoría de seguridad, octubre 2026): sin esto, un
    // profesional podía escribir una cantidad o precio absurdos (p.ej.
    // 10^15) en su propio borrador -- no roba nada ni mueve dinero real de
    // otro, pero sí puede producir un total sin sentido mostrado al
    // propietario.
    if (!Number.isFinite(cantidad) || cantidad <= 0 || cantidad > 100000) throw new HttpsError('invalid-argument', 'Cantidad inválida en una línea.');
    if (!Number.isFinite(precioUnitario) || precioUnitario < 0 || precioUnitario > 1000000) throw new HttpsError('invalid-argument', 'Precio inválido en una línea.');
    if (!Number.isFinite(ivaPorcentaje) || ivaPorcentaje < 0 || ivaPorcentaje > 100) throw new HttpsError('invalid-argument', 'IVA inválido en una línea.');
    return { descripcion, cantidad, precioUnitario, ivaPorcentaje };
  });
}

// Nunca se confía en subtotal/iva/total que pudiera mandar el cliente
// (sección 16 del spec: "no confiar únicamente en cálculos del cliente") --
// se recalculan siempre aquí a partir de las líneas ya validadas.
function calcularTotales(lineas) {
  let subtotal = 0;
  let iva = 0;
  for (const l of lineas) {
    const importeLinea = l.cantidad * l.precioUnitario;
    subtotal += importeLinea;
    iva += importeLinea * (l.ivaPorcentaje / 100);
  }
  return { subtotal: redondear2(subtotal), iva: redondear2(iva), total: redondear2(subtotal + iva) };
}

function registroRef(casaId, elementoId, registroId) {
  return db.collection('casas').doc(casaId).collection('elementos').doc(elementoId).collection('registros').doc(registroId);
}

// Mismo conjunto que estadoControlado() en firestore.rules -- hasta ahora
// cada Cloud Function de cambios de alcance repetía su propia lista a mano
// (||/=== encadenados) y habían divergido en dos direcciones distintas
// (auditoría funcional, noviembre 2026): crearCambioAlcance no bloqueaba
// pendientePago, mientras que responderCambioAlcance/cancelarCambioAlcance
// no bloqueaban pendienteConfirmacion. Un solo punto de verdad evita que
// vuelvan a desincronizarse.
function estadoControlado(estado) {
  return estado === 'terminado' || estado === 'archivado' || estado === 'pendienteConfirmacion' || estado === 'pendientePago';
}

// =============================================================================
// HISTORIAL append-only — casas/{cid}/elementos/{eid}/registros/{rid}/historial
// Incremento de octubre 2026: antes no existía ningún evento separado del
// propio documento (presupuesto/cambioAlcance/pago) que cambiaba de estado --
// si alguien manipulaba o se perdía ese documento, no había nada de donde
// reconstruir qué pasó. Nunca escribible por el cliente (ver firestore.rules);
// solo lo escriben las Cloud Functions de aquí abajo y el trigger de pagos.
// `tx` es opcional -- si se pasa (dentro de una transacción ya abierta en
// responderPresupuesto/responderCambioAlcance), el registro de historial se
// confirma atómicamente junto con el resto de la escritura; si no, se añade
// aparte con un .add() normal.
function registrarHistorial(regRef, { tx, actorUid, actorNombre, entidad, entidadId, accion, estadoAnterior, estadoNuevo, importe, version, motivo }) {
  const ref = regRef.collection('historial').doc();
  const datos = {
    actorUid: actorUid || null,
    actorNombre: actorNombre || null,
    entidad,
    entidadId,
    accion,
    estadoAnterior: estadoAnterior ?? null,
    estadoNuevo: estadoNuevo ?? null,
    importe: importe ?? null,
    version: version ?? null,
    motivo: motivo ?? null,
    timestamp: FieldValue.serverTimestamp(),
  };
  if (tx) {
    tx.set(ref, datos);
    return;
  }
  return ref.set(datos);
}

// Resuelve un nombre para mostrar en el historial (sección 3.3 del encargo:
// "Nombre o identidad que debe mostrarse") -- nunca se guarda el uid a
// secas como texto visible. casaData ya debe venir leída (evita una lectura
// extra cuando la función que llama ya tiene la casa en memoria).
function nombreActorPropietario(casaData, uid) {
  return casaData?.memberProfiles?.[uid]?.displayName || null;
}

async function nombreActorProfesional(uid) {
  const [userSnap, profSnap] = await Promise.all([
    db.collection('users').doc(uid).get(),
    db.collection('profesionales').doc(uid).get(),
  ]);
  return (profSnap.exists && profSnap.data().nombreComercial) || (userSnap.exists && userSnap.data().displayName) || null;
}

async function getRegistroOThrow(casaId, elementoId, registroId) {
  const ref = registroRef(casaId, elementoId, registroId);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError('not-found', 'El registro no existe.');
  return { ref, snap, data: snap.data() };
}

async function esMiembroCasa(casaId, uid) {
  const snap = await db.collection('casas').doc(casaId).get();
  return snap.exists && (snap.data().members || []).includes(uid);
}

// =============================================================================
// PRESUPUESTOS — casas/{cid}/elementos/{eid}/registros/{rid}/presupuestos/{pid}
// Todas las escrituras pasan por aquí (las reglas de Firestore deniegan
// escritura directa del cliente) para que subtotal/IVA/total nunca dependan
// de lo que mande la app, y para impedir que el profesional se autoapruebe.
// =============================================================================

// Sugerencia de la IA (classifyDocument) cuando el presupuesto o el cambio
// se crea desde un documento (CEO, 2026-12-10): meses de garantía y de
// próxima revisión, enteros 1-120 o null. Solo sirven para pre-seleccionar
// un botón en «Terminar trabajo»; nunca se aplican sin que el profesional
// pulse Confirmar.
function sugerenciasFinalizacion(data) {
  return {
    garantiaMesesSugerida: finTrabajo.sanearMesesSugeridos(data?.garantiaMesesSugerida),
    revisionMesesSugerida: finTrabajo.sanearMesesSugeridos(data?.revisionMesesSugerida),
  };
}

exports.crearPresupuesto = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, notas } = request.data || {};
  if (!casaId || !elementoId || !registroId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  const lineas = validarLineas(request.data?.lineas);

  const { ref: regRef, data: registro } = await getRegistroOThrow(casaId, elementoId, registroId);
  const esProfesionalAsignado = registro.profesionalUid === uid;
  if (!esProfesionalAsignado && !(await esMiembroCasa(casaId, uid))) {
    throw new HttpsError('permission-denied', 'No tienes acceso a este registro.');
  }
  // Auditoría R7 (octubre 2026): mismo criterio que crearCambioAlcance --
  // sin esto se podía crear (y, peor, enviar -- ver enviarPresupuesto) un
  // presupuesto nuevo sobre un registro ya cerrado, o de un elemento ya
  // archivado (que exige tener todos sus registros ya terminado/archivado
  // para poder archivarse, así que bloquear esto aquí ya cubre ese caso).
  // D-07 (auditoría QA dinero 2027-01-01): también pendientePago -- antes se
  // creaba el borrador y luego enviarPresupuesto lo rechazaba siempre.
  if (estadoControlado(registro.estado)) {
    throw new HttpsError('failed-precondition', 'Este evento ya está finalizado o pendiente de confirmación, no se pueden crear presupuestos nuevos.');
  }

  const totales = calcularTotales(lineas);
  const presupuestosCol = regRef.collection('presupuestos');
  const existentesSnap = await presupuestosCol.get();
  // Si ya hay uno aceptado, no se crea otro desde cero (auditoría de
  // seguridad, octubre 2026) -- responderPresupuesto sobrescribe
  // registro.presupuesto por completo al aceptar, así que un segundo
  // presupuesto aceptado borraría en silencio cualquier incremento que ya
  // hubiera aplicado un cambio de alcance aprobado sobre el primero.
  if (existentesSnap.docs.some((d) => d.data().estado === 'aceptado')) {
    throw new HttpsError('failed-precondition', 'Este registro ya tiene un presupuesto aceptado.');
  }
  const numero = existentesSnap.docs.filter((d) => !d.data().presupuestoAnteriorId).length + 1;

  const ref = await presupuestosCol.add({
    numero,
    version: 1,
    estado: 'borrador',
    lineas,
    notas: typeof notas === 'string' ? notas.trim().slice(0, 1000) : null,
    presupuestoAnteriorId: null,
    ...totales,
    ...sugerenciasFinalizacion(request.data),
    creadoPorUid: uid,
    fechaCreacion: FieldValue.serverTimestamp(),
    fechaEnvio: null,
    fechaRespuesta: null,
  });
  await registrarHistorial(regRef, {
    actorUid: uid, entidad: 'presupuesto', entidadId: ref.id, accion: 'creado',
    estadoNuevo: 'borrador', importe: totales.total, version: 1,
  });

  return { ok: true, presupuestoId: ref.id, ...totales };
});

exports.actualizarLineasPresupuesto = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, presupuestoId, notas } = request.data || {};
  if (!casaId || !elementoId || !registroId || !presupuestoId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  const lineas = validarLineas(request.data?.lineas);

  const regRef = registroRef(casaId, elementoId, registroId);
  const ref = regRef.collection('presupuestos').doc(presupuestoId);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError('not-found', 'El presupuesto no existe.');
  const p = snap.data();
  if (p.creadoPorUid !== uid) throw new HttpsError('permission-denied', 'Solo quien lo creó puede editarlo.');
  if (p.estado !== 'borrador') throw new HttpsError('failed-precondition', 'Solo se puede editar un presupuesto en borrador.');

  const totales = calcularTotales(lineas);
  await ref.update({ lineas, notas: typeof notas === 'string' ? notas.trim().slice(0, 1000) : p.notas, ...totales });
  await registrarHistorial(regRef, {
    actorUid: uid, entidad: 'presupuesto', entidadId: presupuestoId, accion: 'editado',
    estadoAnterior: 'borrador', estadoNuevo: 'borrador', importe: totales.total, version: p.version,
  });
  return { ok: true, ...totales };
});

exports.enviarPresupuesto = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, presupuestoId } = request.data || {};
  if (!casaId || !elementoId || !registroId || !presupuestoId) throw new HttpsError('invalid-argument', 'Faltan datos.');

  const regRef = registroRef(casaId, elementoId, registroId);
  const ref = regRef.collection('presupuestos').doc(presupuestoId);
  const [snap, registroSnap] = await Promise.all([ref.get(), regRef.get()]);
  if (!snap.exists || !registroSnap.exists) throw new HttpsError('not-found', 'No encontrado.');
  const p = snap.data();
  if (p.creadoPorUid !== uid) throw new HttpsError('permission-denied', 'Solo quien lo creó puede enviarlo.');
  if (p.estado !== 'borrador') throw new HttpsError('failed-precondition', 'Este presupuesto ya se envió.');
  // Auditoría R7 (octubre 2026): el registro puede haberse cerrado DESPUÉS
  // de crear el borrador (crearPresupuesto ya lo comprueba al crear, no al
  // enviar) -- mismo motivo que responderInvitacion vuelve a comprobar el
  // estado en el momento de aceptar, no solo al invitar.
  const estadoRegistro = registroSnap.data().estado;
  if (estadoRegistro === 'terminado' || estadoRegistro === 'archivado' || estadoRegistro === 'pendienteConfirmacion' || estadoRegistro === 'pendientePago') {
    throw new HttpsError('failed-precondition', 'Este evento ya está finalizado o pendiente de confirmación, no se puede enviar el presupuesto.');
  }

  // D-02 (auditoría QA dinero 2027-01-01): nunca dos presupuestos esperando
  // respuesta a la vez (p. ej. «+ Documento» → «Enviar al cliente» con otro
  // ya enviado), ni uno nuevo si ya hay uno aceptado. Transacción: el
  // estado de los demás se comprueba en la misma operación que envía, así
  // que dos envíos simultáneos no pasan los dos.
  await db.runTransaction(async (tx) => {
    const [actualSnap, otrosSnap] = await Promise.all([
      tx.get(ref),
      tx.get(regRef.collection('presupuestos').where('estado', 'in', ['enviado', 'aceptado'])),
    ]);
    if (!actualSnap.exists || actualSnap.data().estado !== 'borrador') {
      throw new HttpsError('failed-precondition', 'Este presupuesto ya se envió.');
    }
    const otros = otrosSnap.docs.filter((d) => d.id !== presupuestoId);
    if (otros.some((d) => d.data().estado === 'aceptado')) {
      throw new HttpsError('failed-precondition', 'Este trabajo ya tiene un presupuesto aceptado. Si cambia el precio, envía un cambio de presupuesto.');
    }
    if (otros.length > 0) {
      throw new HttpsError('failed-precondition', 'Tu cliente todavía tiene que responder al presupuesto anterior.');
    }
    tx.update(ref, { estado: 'enviado', fechaEnvio: FieldValue.serverTimestamp() });
    registrarHistorial(regRef, {
      tx, actorUid: uid, entidad: 'presupuesto', entidadId: presupuestoId, accion: 'enviado',
      estadoAnterior: 'borrador', estadoNuevo: 'enviado', importe: p.total, version: p.version,
    });
  });

  const registro = registroSnap.data();
  const casaSnap = await db.collection('casas').doc(casaId).get();
  for (const memberUid of casaSnap.data().members || []) {
    await crearNotificacion(memberUid, 'presupuesto_enviado',
      'Nuevo presupuesto', `Has recibido un presupuesto de ${p.total.toFixed(2)} € para "${registro.titulo}".`,
      { casaId, elementoId, registroId, presupuestoId });
  }
  return { ok: true };
});

exports.responderPresupuesto = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, presupuestoId, aceptar } = request.data || {};
  if (!casaId || !elementoId || !registroId || !presupuestoId || typeof aceptar !== 'boolean') {
    throw new HttpsError('invalid-argument', 'Faltan datos.');
  }
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');

  const regRef = registroRef(casaId, elementoId, registroId);
  const ref = regRef.collection('presupuestos').doc(presupuestoId);

  // Transacción (auditoría de seguridad, octubre 2026): sin esto, dos
  // respuestas simultáneas al mismo presupuesto (doble toque, o dos
  // miembros de la misma casa a la vez) podían pasar ambas la comprobación
  // de estado antes de que ninguna hubiera escrito todavía, duplicando la
  // actualización. Todas las lecturas van antes que las escrituras (regla
  // de las transacciones de Firestore).
  const p = await db.runTransaction(async (tx) => {
    const [registroSnap, snap, aceptadosSnap, pagosSnap] = await Promise.all([
      tx.get(regRef),
      tx.get(ref),
      aceptar
        ? tx.get(regRef.collection('presupuestos').where('estado', '==', 'aceptado').limit(1))
        : Promise.resolve(null),
      aceptar ? tx.get(regRef.collection('pagos')) : Promise.resolve(null),
    ]);
    if (!registroSnap.exists) throw new HttpsError('not-found', 'El registro no existe.');
    // Un registro ya cerrado no debe poder "reabrirse" en silencio al
    // aceptar un presupuesto -- si no se bloquea aquí, el estado pasa a
    // 'presupuestado' y el botón de Finalizar del propietario reaparece.
    const estadoRegistro = registroSnap.data().estado;
    if (estadoRegistro === 'terminado' || estadoRegistro === 'archivado' || estadoRegistro === 'pendientePago') {
      throw new HttpsError('failed-precondition', 'Este registro ya está finalizado, no se pueden responder presupuestos.');
    }
    // DATA-3 (auditoría de integridad económica, octubre 2026): dos
    // presupuestos distintos para el mismo registro pueden estar ambos en
    // estado 'enviado' a la vez (crearPresupuesto solo bloqueaba crear uno
    // NUEVO cuando ya había uno aceptado, no aceptar un segundo que ya
    // existía de antes). Sin este bloqueo, aceptar el segundo sobrescribía
    // en silencio regRef.presupuesto y dejaba dos presupuestos en estado
    // 'aceptado' para el mismo registro.
    //
    // Segunda auditoría (octubre 2026): comprobar solo "estado ===
    // 'presupuestado'" no basta -- "estado" es un campo que el propio
    // propietario/profesional puede cambiar a mano en cualquier momento
    // (ver "_estadosEditables" en la UI, un picker legítimo para marcar
    // progreso), así que un miembro podía resetear "estado" a 'nuevo' y
    // colarse por aquí para aceptar un segundo presupuesto. La señal real
    // es "presupuestoAceptadoId": lo fija ESTA función y firestore.rules
    // impide que cualquier cliente lo toque, directa o indirectamente (ver
    // match /registros/{rid} -- ni siquiera puede borrarlo).
    //
    // QA 2026-12-21 (M-4): "estado" tampoco sirve como señal en el otro
    // sentido -- si el profesional o el propietario ponían a mano
    // 'presupuestado' con el desplegable, el presupuesto formal ya no se
    // podía aceptar. Para los registros aceptados antes de que existiera
    // "presupuestoAceptadoId" (datos antiguos sin migrar) se mira el hecho
    // real -- un presupuesto en estado 'aceptado' en la subcolección --,
    // nunca el campo editable "estado".
    const yaHayAceptado = registroSnap.data().presupuestoAceptadoId != null
      || (aceptadosSnap != null && !aceptadosSnap.empty);
    if (aceptar && yaHayAceptado) {
      throw new HttpsError('failed-precondition', 'Este registro ya tiene un presupuesto aceptado.');
    }
    if (!snap.exists) throw new HttpsError('not-found', 'El presupuesto no existe.');
    const presupuesto = snap.data();
    // Nunca se permite que quien creó el presupuesto sea también quien lo
    // aprueba (sección 18 del spec: "No permitir que el profesional se
    // autoapruebe un presupuesto").
    if (presupuesto.creadoPorUid === uid) throw new HttpsError('permission-denied', 'No puedes aprobar tu propio presupuesto.');
    if (presupuesto.estado !== 'enviado') throw new HttpsError('failed-precondition', 'Este presupuesto no está pendiente de respuesta.');
    // D-03 (auditoría QA dinero 2027-01-01): mismo control que las rebajas
    // (comprobarRebajaPresupuesto) -- aceptar un presupuesto menor que lo
    // ya adelantado dejaba un saldo negativo oculto y bloqueaba editar pagos.
    if (aceptar) {
      const totalPagado = redondear2(pagosSnap.docs.reduce((acc, d) => acc + (Number(d.data().importe) || 0), 0));
      if (redondear2(presupuesto.total) + 0.01 < totalPagado) {
        throw new HttpsError('failed-precondition', `Este presupuesto (${presupuesto.total.toFixed(2)} €) es menor que lo que ya has pagado (${totalPagado.toFixed(2)} €). Pide al profesional que lo revise.`);
      }
    }

    tx.update(ref, {
      estado: aceptar ? 'aceptado' : 'rechazado',
      fechaRespuesta: FieldValue.serverTimestamp(),
      respondidoPorUid: uid,
    });
    if (aceptar) {
      // M1 (auditoría Firebase 2027-01-01): si el profesional ya ha dado el
      // trabajo por terminado (pendienteConfirmacion), aceptar fija el
      // importe pero NO toca el estado -- antes lo devolvía a
      // 'presupuestado' y borraba en silencio su «Confirmar / Todavía no».
      const cambiosRegistro = { presupuesto: presupuesto.total, presupuestoAceptadoId: presupuestoId };
      if (estadoRegistro !== 'pendienteConfirmacion') cambiosRegistro.estado = 'presupuestado';
      tx.update(regRef, cambiosRegistro);
    }
    registrarHistorial(regRef, {
      tx, actorUid: uid, entidad: 'presupuesto', entidadId: presupuestoId,
      accion: aceptar ? 'aceptado' : 'rechazado',
      estadoAnterior: 'enviado', estadoNuevo: aceptar ? 'aceptado' : 'rechazado',
      importe: presupuesto.total, version: presupuesto.version,
    });
    return presupuesto;
  });

  if (p.creadoPorUid) {
    await crearNotificacion(p.creadoPorUid, aceptar ? 'presupuesto_aceptado' : 'presupuesto_rechazado',
      aceptar ? 'Presupuesto aceptado' : 'Presupuesto rechazado',
      aceptar ? `Te han aceptado el presupuesto de ${p.total.toFixed(2)} €.` : 'Te han rechazado un presupuesto.',
      { casaId, elementoId, registroId, presupuestoId });
  }
  return { ok: true };
});

exports.crearNuevaVersionPresupuesto = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, presupuestoAnteriorId, notas } = request.data || {};
  if (!casaId || !elementoId || !registroId || !presupuestoAnteriorId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  const lineas = validarLineas(request.data?.lineas);

  const regRef = registroRef(casaId, elementoId, registroId);
  const anteriorRef = regRef.collection('presupuestos').doc(presupuestoAnteriorId);
  const anteriorSnap = await anteriorRef.get();
  if (!anteriorSnap.exists) throw new HttpsError('not-found', 'El presupuesto anterior no existe.');
  const anterior = anteriorSnap.data();
  if (anterior.creadoPorUid !== uid) throw new HttpsError('permission-denied', 'Solo quien creó el presupuesto puede revisarlo.');
  // Solo se versiona un presupuesto ya cerrado (rechazado) -- nunca se
  // reescribe uno enviado o aceptado (sección 17: "no debe sobrescribirse
  // destructivamente después de haber sido enviado").
  if (anterior.estado !== 'rechazado') throw new HttpsError('failed-precondition', 'Solo se puede crear una nueva versión de un presupuesto rechazado.');
  // Auditoría R7 (octubre 2026): mismo criterio que crearPresupuesto/
  // enviarPresupuesto, por consistencia -- sin esto, esta era la única de
  // las cuatro funciones de presupuestos que no comprobaba si el registro
  // ya se había cerrado entre tanto.
  const registroSnap = await regRef.get();
  if (!registroSnap.exists) throw new HttpsError('not-found', 'El registro no existe.');
  const estadoRegistro = registroSnap.data().estado;
  if (estadoRegistro === 'terminado' || estadoRegistro === 'archivado' || estadoRegistro === 'pendienteConfirmacion' || estadoRegistro === 'pendientePago') {
    throw new HttpsError('failed-precondition', 'Este evento ya está finalizado o pendiente de confirmación, no se pueden crear presupuestos nuevos.');
  }

  const totales = calcularTotales(lineas);
  const ref = await regRef.collection('presupuestos').add({
    numero: anterior.numero,
    version: anterior.version + 1,
    estado: 'borrador',
    lineas,
    notas: typeof notas === 'string' ? notas.trim().slice(0, 1000) : null,
    presupuestoAnteriorId,
    ...totales,
    ...sugerenciasFinalizacion(request.data),
    creadoPorUid: uid,
    fechaCreacion: FieldValue.serverTimestamp(),
    fechaEnvio: null,
    fechaRespuesta: null,
  });
  await registrarHistorial(regRef, {
    actorUid: uid, entidad: 'presupuesto', entidadId: ref.id, accion: 'nueva_version',
    estadoAnterior: 'rechazado', estadoNuevo: 'borrador', importe: totales.total, version: anterior.version + 1,
  });

  return { ok: true, presupuestoId: ref.id, ...totales };
});

// =============================================================================
// SCOPEGUARD — cambios de alcance, casas/{cid}/elementos/{eid}/registros/{rid}/cambiosAlcance
// =============================================================================

exports.crearCambioAlcance = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, titulo, descripcion, motivo, importeAdicional, tiempoAdicionalHoras, fotos, presupuestoId, clientRequestId } = request.data || {};
  if (!casaId || !elementoId || !registroId || typeof titulo !== 'string' || !titulo.trim()) {
    throw new HttpsError('invalid-argument', 'Faltan datos.');
  }
  const { ref: regRef, data: registro } = await getRegistroOThrow(casaId, elementoId, registroId);
  if (registro.profesionalUid !== uid) {
    throw new HttpsError('permission-denied', 'Solo el profesional asignado puede solicitar un cambio de alcance.');
  }
  // Un registro ya cerrado no admite nuevas solicitudes (auditoría de
  // seguridad, octubre 2026) -- mismo criterio que responderPresupuesto.
  // Tampoco mientras está pendiente de confirmación (modelo de dos pasos):
  // no tiene sentido pedir más alcance sobre algo que el propio profesional
  // acaba de decir que ha terminado.
  if (estadoControlado(registro.estado)) {
    throw new HttpsError('failed-precondition', 'Este registro ya está finalizado o pendiente de confirmación, no se pueden solicitar cambios de alcance.');
  }
  const importeBruto = importeAdicional == null ? null : Number(importeAdicional);
  if (importeBruto != null && (!Number.isFinite(importeBruto) || importeBruto < -1000000 || importeBruto > 1000000)) {
    throw new HttpsError('invalid-argument', 'Importe adicional inválido.');
  }
  // Redondeado ya al crearlo -- responderCambioAlcance usa
  // FieldValue.increment() con este valor tal cual, así que debe llegar
  // limpio a 2 decimales para no acumular deriva de coma flotante.
  const importe = importeBruto == null ? null : redondear2(importeBruto);
  if (importe != null && importe < 0) {
    await comprobarRebajaPresupuesto(null, regRef, registro, importe);
  }

  const motivoLimpio = typeof motivo === 'string' ? motivo.trim().slice(0, 1000) : null;
  const datos = {
    titulo: titulo.trim().slice(0, 120),
    descripcion: typeof descripcion === 'string' ? descripcion.trim().slice(0, 1000) : null,
    motivo: motivoLimpio,
    fotos: Array.isArray(fotos) ? fotos.slice(0, 10) : [],
    importeAdicional: importe,
    tiempoAdicionalHoras: tiempoAdicionalHoras == null ? null : Number(tiempoAdicionalHoras),
    presupuestoId: typeof presupuestoId === 'string' ? presupuestoId : null,
    ...sugerenciasFinalizacion(request.data),
    estado: 'pendiente',
    creadoPorUid: uid,
    createdAt: FieldValue.serverTimestamp(),
  };

  // DATA-6 (auditoría de integridad económica, octubre 2026): un reintento
  // de red del mismo intento lógico (mismo clientRequestId, generado una
  // sola vez en el cliente -- ver cambio_alcance_section.dart) reutiliza el
  // mismo id de documento. Clientes antiguos que no manden clientRequestId
  // caen al id aleatorio de siempre, sin protección de idempotencia (igual
  // que antes de este fix).
  //
  // Segunda auditoría (octubre 2026, ver datosCoinciden): no basta con
  // tratar "already-exists" como éxito -- si el documento ya existente
  // tiene datos distintos a los de esta petición (p.ej. el profesional
  // reintentó habiendo cambiado el importe adicional en el formulario),
  // devolver éxito sería mentirle al cliente. La comprobación va dentro de
  // una transacción, antes de decidir si crear, para no abrir una carrera
  // entre "comprobar" y "crear".
  const cambiosCol = regRef.collection('cambiosAlcance');
  const tieneClientRequestId = typeof clientRequestId === 'string' && clientRequestId;
  const ref = tieneClientRequestId ? cambiosCol.doc(clientRequestId) : cambiosCol.doc();

  const resultado = await db.runTransaction(async (tx) => {
    const existenteSnap = tieneClientRequestId ? await tx.get(ref) : null;
    if (existenteSnap && existenteSnap.exists) {
      const existente = existenteSnap.data();
      const nuevo = { ...datos, creadoPorUid: uid };
      const camposAComparar = ['titulo', 'descripcion', 'motivo', 'importeAdicional', 'tiempoAdicionalHoras', 'presupuestoId', 'fotos', 'creadoPorUid'];
      if (datosCoinciden(existente, nuevo, camposAComparar)) {
        return { ok: true, cambioAlcanceId: ref.id, yaExistia: true };
      }
      throw new HttpsError('already-exists', 'Ya se creó una solicitud distinta con este identificador. Recarga la pantalla antes de reintentar.');
    }
    tx.create(ref, datos);
    return { ok: true, cambioAlcanceId: ref.id, yaExistia: false };
  });

  if (!resultado.yaExistia) {
    await registrarHistorial(regRef, {
      actorUid: uid, entidad: 'cambioAlcance', entidadId: ref.id, accion: 'creado',
      estadoNuevo: 'pendiente', importe, motivo: motivoLimpio,
    });

    const casaSnap = await db.collection('casas').doc(casaId).get();
    for (const memberUid of casaSnap.data().members || []) {
      await crearNotificacion(memberUid, 'cambio_alcance_solicitado',
        'Cambio de alcance solicitado', `Se ha solicitado un cambio en "${registro.titulo}": ${titulo.trim()}`,
        { casaId, elementoId, registroId, cambioAlcanceId: ref.id });
    }
  }
  return { ok: true, cambioAlcanceId: ref.id, yaExistia: resultado.yaExistia };
});

// =============================================================================
// PAGOS — casas/{cid}/elementos/{eid}/registros/{rid}/pagos/{pgid}
// DATA-1 (auditoría de integridad económica, octubre 2026): antes se
// escribían directo desde el cliente (ver pago_service.dart histórico); el
// propio cliente comprobaba el total pagado contra el presupuesto ANTES de
// escribir, sin que esa lectura y esa escritura formaran una operación
// atómica. Dos pagos simultáneos (dos pestañas, dos dispositivos, o un
// cliente manipulado que se saltara la comprobación de la UI) podían sumar
// entre los dos más que el presupuesto, porque firestore.rules solo
// validaba el rango del importe individual, nunca la suma acumulada.
// Ahora toda escritura que pueda superar el presupuesto pasa por aquí, con
// la comprobación y la escritura dentro de la misma transacción -- igual
// que ya hacían presupuestos/cambiosAlcance. tx.get(pagosCol) (lectura de
// colección completa dentro de la transacción, no solo de documentos
// sueltos) es lo que hace posible que Firestore detecte el conflicto entre
// dos transacciones concurrentes que leen la misma colección y una de ellas
// la modifica -- sin esto, dos transacciones podrían leer el mismo total
// "viejo" y ninguna se enteraría de la otra.
// =============================================================================

// "Terminado" significa el proceso entero -- trabajo hecho Y cobrado, no
// solo el trabajo (CEO, octubre 2026). Importe del que depende: el
// presupuesto cuando el registro va con profesional, el coste cuando es
// simple -- mismo criterio que montoDebidoRegistro() en registro.dart (lado
// cliente).
function montoDebido(registroData) {
  return registroData.presupuesto ?? registroData.coste ?? null;
}

// Decide si, tras un cambio en los pagos de un registro, su estado debe
// pasar de 'terminado' a 'pendientePago' (se ha dejado un saldo real) o de
// 'pendientePago' a 'terminado' (el pago acaba de cubrirlo) -- en ambos
// sentidos, automático, sin que nadie tenga que volver a tocar el botón
// "Finalizar". Nunca toca ningún otro estado (nuevo/enCurso/...): mientras
// el trabajo en sí no se ha confirmado terminado, cambiar un pago no debe
// cerrar nada por su cuenta. Devuelve null si no hace falta escribir nada.
function estadoTrasCambioDePago(estadoActual, deuda, totalPagado) {
  if (estadoActual !== 'terminado' && estadoActual !== 'pendientePago') return null;
  if (deuda == null) return null;
  const cubierto = redondear2(deuda - totalPagado) <= 0.01;
  const nuevoEstado = cubierto ? 'terminado' : 'pendientePago';
  return nuevoEstado === estadoActual ? null : nuevoEstado;
}

// Avisa de un cambio de saldo real en el trabajo (sistema de notificaciones
// activas, noviembre 2026) -- solo se llama cuando estadoTrasCambioDePago ya
// devolvió un nuevo estado de verdad, nunca por el simple hecho de que siga
// existiendo un saldo pendiente (eso lo pide explícitamente el encargo).
// Avisa a los demás miembros de la casa (nunca a quien acaba de pagar) y al
// profesional del registro, si lo hay -- dos tipos distintos
// (trabajo_saldo_actualizado/_profesional), igual que ya hace este archivo
// con recordatorio_cita_cliente/profesional y documento_anadido_cliente/
// profesional: un mismo "tipo" para las dos audiencias haría que
// tipoEsParaProfesional (repara_core/notificacion.dart) clasificase mal la
// mitad de los avisos en la pantalla de notificaciones de uno de los dos
// lados.
async function notificarCambioDeSaldo({ casaId, elementoId, registroId, actorUid, regData, nuevoEstado }) {
  const titulo = regData.titulo || 'un trabajo';
  const cuerpo = nuevoEstado === 'terminado'
    ? `El pago completa el presupuesto de "${titulo}"; el trabajo queda terminado.`
    : `Una edición del pago deja saldo pendiente en "${titulo}".`;
  const casaSnap = await db.collection('casas').doc(casaId).get();
  for (const memberUid of casaSnap.data()?.members || []) {
    if (memberUid === actorUid) continue;
    await crearNotificacion(memberUid, 'trabajo_saldo_actualizado', 'Saldo del trabajo actualizado', cuerpo,
      { casaId, elementoId, registroId });
  }
  if (regData.profesionalUid && regData.profesionalUid !== actorUid) {
    await crearNotificacion(regData.profesionalUid, 'trabajo_saldo_actualizado_profesional', 'Saldo del trabajo actualizado', cuerpo,
      { casaId, elementoId, registroId });
  }
}

const CAMPOS_OPCIONALES_PAGO = ['concepto', 'descripcion', 'metodo', 'comprobante'];

function validarDatosPago(data) {
  const importe = redondear2(Number(data?.importe));
  if (!Number.isFinite(importe) || importe <= 0 || importe > 1000000) {
    throw new HttpsError('invalid-argument', 'Importe de pago inválido.');
  }
  const fechaMillis = Number(data?.fecha);
  if (!Number.isFinite(fechaMillis)) throw new HttpsError('invalid-argument', 'Fecha de pago inválida.');
  const opcionales = {};
  if (typeof data?.concepto === 'string' && data.concepto.trim()) opcionales.concepto = data.concepto.trim().slice(0, 200);
  if (typeof data?.descripcion === 'string' && data.descripcion.trim()) opcionales.descripcion = data.descripcion.trim().slice(0, 1000);
  if (typeof data?.metodo === 'string' && data.metodo) opcionales.metodo = data.metodo;
  if (typeof data?.comprobante === 'string' && data.comprobante.trim()) opcionales.comprobante = data.comprobante.trim().slice(0, 2000);
  // D-05 (auditoría QA dinero 2027-01-01): al EDITAR, un campo que llega
  // presente pero vacío (null o "") es que el usuario lo ha borrado --
  // antes se omitía y update() dejaba el valor antiguo. Un campo que no
  // llega en la petición sigue sin tocarse.
  const vaciados = CAMPOS_OPCIONALES_PAGO.filter((campo) => data && Object.prototype.hasOwnProperty.call(data, campo)
    && !(campo in opcionales));
  return { importe, fecha: Timestamp.fromMillis(fechaMillis), opcionales, vaciados };
}

exports.registrarPago = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, clientRequestId } = request.data || {};
  if (!casaId || !elementoId || !registroId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');
  const { importe, fecha, opcionales } = validarDatosPago(request.data);

  const regRef = registroRef(casaId, elementoId, registroId);
  const pagosCol = regRef.collection('pagos');
  // Idempotencia (ver crearCambioAlcance más arriba, mismo criterio):
  // clientRequestId estable por intento lógico -> id determinista -> un
  // reintento de red no duplica el pago.
  const tieneClientRequestId = typeof clientRequestId === 'string' && clientRequestId;
  const pagoRef = tieneClientRequestId ? pagosCol.doc(clientRequestId) : pagosCol.doc();

  const resultado = await db.runTransaction(async (tx) => {
    const [registroSnap, existentesSnap, pagoExistenteSnap] = await Promise.all([
      tx.get(regRef),
      tx.get(pagosCol),
      tieneClientRequestId ? tx.get(pagoRef) : Promise.resolve(null),
    ]);
    if (!registroSnap.exists) throw new HttpsError('not-found', 'El registro no existe.');

    // Segunda auditoría (octubre 2026, ver datosCoinciden): la comprobación
    // de "¿ya existe?" va DENTRO de la transacción, antes de decidir si
    // crear -- nunca un try/catch después de intentar tx.create(), que
    // dejaba pasar un falso éxito si el contenido no coincidía.
    if (pagoExistenteSnap && pagoExistenteSnap.exists) {
      const existente = pagoExistenteSnap.data();
      const nuevo = { fecha, importe, ...opcionales, createdBy: uid };
      const coincide = datosCoinciden(existente, nuevo, ['fecha', 'importe', 'concepto', 'descripcion', 'metodo', 'comprobante', 'createdBy']);
      if (coincide) return { ok: true, pagoId: pagoRef.id, yaExistia: true };
      throw new HttpsError('already-exists', 'Ya se registró un pago distinto con este identificador de solicitud. Recarga la pantalla antes de reintentar.');
    }

    const regData = registroSnap.data();
    const totalActual = existentesSnap.docs.reduce((acc, d) => acc + (Number(d.data().importe) || 0), 0);
    // D-06 (auditoría QA dinero 2027-01-01): el tope es lo que se debe
    // (presupuesto, o el coste si no hay profesional), no solo el
    // presupuesto -- sin profesional se podía pagar 1.000 € de un coste de 100.
    const tope = montoDebido(regData);
    if (tope != null) {
      if (redondear2(totalActual + importe) > tope + 0.01) {
        throw new HttpsError('failed-precondition', regData.presupuesto != null
          ? 'Ese importe supera el presupuesto disponible para este registro.'
          : 'Ese importe supera el coste de este registro.');
      }
    }
    tx.create(pagoRef, { fecha, importe, ...opcionales, createdAt: FieldValue.serverTimestamp(), createdBy: uid });
    // Solo puede completar un pago pendiente (sumar nunca baja el total) --
    // ver estadoTrasCambioDePago.
    const nuevoEstado = estadoTrasCambioDePago(regData.estado, montoDebido(regData), redondear2(totalActual + importe));
    if (nuevoEstado) tx.update(regRef, { estado: nuevoEstado });
    return { ok: true, pagoId: pagoRef.id, yaExistia: false, nuevoEstado, regData };
  });

  // Avisa solo si de verdad hubo una transición de estado por este pago
  // (nunca en un reintento idempotente ni si el trabajo seguía igual) --
  // ver notificarCambioDeSaldo, mismo criterio que actualizarPago.
  if (resultado.nuevoEstado) {
    await notificarCambioDeSaldo({ casaId, elementoId, registroId, actorUid: uid, regData: resultado.regData, nuevoEstado: resultado.nuevoEstado });
  }
  return { ok: resultado.ok, pagoId: resultado.pagoId, yaExistia: resultado.yaExistia };
});

exports.actualizarPago = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, pagoId } = request.data || {};
  if (!casaId || !elementoId || !registroId || !pagoId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');
  const { importe, fecha, opcionales, vaciados } = validarDatosPago(request.data);

  const regRef = registroRef(casaId, elementoId, registroId);
  const pagosCol = regRef.collection('pagos');
  const pagoRef = pagosCol.doc(pagoId);
  const elRef = elementoRef(casaId, elementoId);

  const resultado = await db.runTransaction(async (tx) => {
    const [registroSnap, pagoSnap, existentesSnap, elSnap] = await Promise.all([
      tx.get(regRef), tx.get(pagoRef), tx.get(pagosCol), tx.get(elRef),
    ]);
    if (!registroSnap.exists) throw new HttpsError('not-found', 'El registro no existe.');
    if (!pagoSnap.exists) throw new HttpsError('not-found', 'El pago no existe.');
    // Solo quien lo creó puede editarlo -- mismo criterio que ya aplican
    // firestore.rules para update/delete directo (auditoría de seguridad,
    // octubre 2026); se repite aquí porque esta ruta ahora pasa por Admin
    // SDK, que no pasa por firestore.rules.
    if (pagoSnap.data().createdBy !== uid) throw new HttpsError('permission-denied', 'Solo quien registró el pago puede editarlo.');

    const regData = registroSnap.data();
    const totalSinEste = existentesSnap.docs.reduce((acc, d) => (d.id === pagoId ? acc : acc + (Number(d.data().importe) || 0)), 0);
    const nuevoTotal = redondear2(totalSinEste + importe);
    // D-06: mismo tope que registrarPago (presupuesto o, sin él, coste).
    const presupuesto = montoDebido(regData);
    if (presupuesto != null) {
      if (nuevoTotal > presupuesto + 0.01) {
        throw new HttpsError('failed-precondition', regData.presupuesto != null
          ? 'Ese importe supera el presupuesto disponible para este registro.'
          : 'Ese importe supera el coste de este registro.');
      }
      // Auditoría R8 (octubre 2026, H4): archivar un elemento exige que su
      // saldo esté cubierto EN ESE MOMENTO (ver tieneSaldoPendiente) -- sin
      // esto, reducir el importe de un pago después podía deshacer esa
      // garantía en silencio, dejando un elemento archivado con deuda. No
      // desarchiva nada ni toca el resto de pagos -- solo bloquea ESTA
      // edición concreta si dejaría un saldo pendiente real.
      if (elSnap.exists && elSnap.data().archivado === true && redondear2(presupuesto - nuevoTotal) > 0.01) {
        throw new HttpsError('failed-precondition', 'Este elemento está archivado: esta edición dejaría un saldo pendiente de pago.');
      }
    }
    const borrados = Object.fromEntries(vaciados.map((campo) => [campo, FieldValue.delete()]));
    tx.update(pagoRef, { fecha, importe, ...opcionales, ...borrados });
    // Reabre a pendientePago si esta edición deja un saldo real, o cierra a
    // terminado si lo acaba de cubrir (CEO, octubre 2026: "si falla una de
    // las dos, el trabajo no está terminado" -- ver estadoTrasCambioDePago).
    const nuevoEstado = estadoTrasCambioDePago(regData.estado, montoDebido(regData), nuevoTotal);
    if (nuevoEstado) tx.update(regRef, { estado: nuevoEstado });
    return { nuevoEstado, regData };
  });

  if (resultado.nuevoEstado) {
    await notificarCambioDeSaldo({ casaId, elementoId, registroId, actorUid: uid, regData: resultado.regData, nuevoEstado: resultado.nuevoEstado });
  }
  return { ok: true };
});

// D-01 (auditoría QA dinero 2027-01-01): el estado terminado/pendientePago
// solo se recalculaba al tocar pagos. Si el propietario corrige o quita el
// coste de un evento sin profesional (escritura directa permitida por
// firestore.rules, editar_registro_sheet.dart), el trabajo se quedaba
// «pendiente de pago» para siempre -- sin coste, ni un pago lo cerraba. Este
// trigger recalcula con la misma regla que finalizarTrabajoPropietario
// (sin deuda o deuda cubierta -> terminado; si no, pendientePago) y solo
// cuando cambia `coste` sin presupuesto formal (con presupuesto manda él,
// y coste no cuenta -- ver montoDebido).
exports.onRegistroCosteCambiado = onDocumentWritten(
  { region: REGION, document: 'casas/{casaId}/elementos/{elementoId}/registros/{registroId}' },
  async (event) => {
    const antes = event.data?.before?.exists ? event.data.before.data() : null;
    const despues = event.data?.after?.exists ? event.data.after.data() : null;
    if (!antes || !despues) return;
    if ((antes.coste ?? null) === (despues.coste ?? null)) return;
    if (despues.presupuesto != null) return;
    if (despues.estado !== 'terminado' && despues.estado !== 'pendientePago') return;
    const regRef = event.data.after.ref;
    const resultado = await db.runTransaction(async (tx) => {
      const [snap, pagosSnap] = await Promise.all([tx.get(regRef), tx.get(regRef.collection('pagos'))]);
      if (!snap.exists) return null;
      const data = snap.data();
      if (data.estado !== 'terminado' && data.estado !== 'pendientePago') return null;
      // Un terminado SIN ningún pago (p. ej. una compra registrada con su
      // coste al crear el elemento) no se reabre al corregir el coste: ahí
      // nadie está llevando los pagos en la app.
      if (data.estado === 'terminado' && pagosSnap.empty) return null;
      const deuda = montoDebido(data);
      const totalPagado = redondear2(pagosSnap.docs.reduce((acc, d) => acc + (Number(d.data().importe) || 0), 0));
      const cubierto = deuda == null || redondear2(deuda - totalPagado) <= 0.01;
      const nuevoEstado = cubierto ? 'terminado' : 'pendientePago';
      if (nuevoEstado === data.estado) return null;
      tx.update(regRef, { estado: nuevoEstado });
      registrarHistorial(regRef, {
        tx, actorUid: null, entidad: 'registro', entidadId: regRef.id, accion: 'costeCorregido',
        estadoAnterior: data.estado, estadoNuevo: nuevoEstado, importe: deuda,
      });
      return nuevoEstado;
    });
    if (resultado) console.log(`onRegistroCosteCambiado: ${regRef.path} -> ${resultado}`);
  }
);

// Auditoría R8 (octubre 2026, H4): antes de esto, borrar un pago era una
// escritura directa del cliente (firestore.rules: allow delete: if
// resource.data.createdBy == uid) -- correcto mientras el supuesto de
// partida fuera cierto ("borrar un pago nunca puede hacer que la suma
// supere el presupuesto", comentario original de pago_service.dart), pero
// ese supuesto deja de cumplirse para un elemento ARCHIVADO: archivar exige
// que el saldo esté cubierto en ese momento, y borrar un pago después puede
// deshacer esa garantía en silencio. Decidir "¿se puede borrar esto?" exige
// conocer el presupuesto del registro, la suma del resto de pagos y si el
// elemento está archivado -- tres lecturas que firestore.rules no puede
// combinar (solo lee documentos concretos, nunca agrega una colección),
// mismo motivo por el que registrarPago/actualizarPago ya son Cloud
// Functions. Mantiene el mismo criterio de autorización que la regla
// directa sustituida (solo quien creó el pago puede borrarlo).
exports.eliminarPago = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, pagoId } = request.data || {};
  if (!casaId || !elementoId || !registroId || !pagoId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');

  const regRef = registroRef(casaId, elementoId, registroId);
  const pagosCol = regRef.collection('pagos');
  const pagoRef = pagosCol.doc(pagoId);
  const elRef = elementoRef(casaId, elementoId);

  await db.runTransaction(async (tx) => {
    const [pagoSnap, registroSnap, elSnap, existentesSnap] = await Promise.all([
      tx.get(pagoRef), tx.get(regRef), tx.get(elRef), tx.get(pagosCol),
    ]);
    if (!pagoSnap.exists) throw new HttpsError('not-found', 'El pago no existe.');
    if (pagoSnap.data().createdBy !== uid) throw new HttpsError('permission-denied', 'Solo quien registró el pago puede borrarlo.');

    const regData = registroSnap.exists ? registroSnap.data() : null;
    const presupuesto = regData ? regData.presupuesto : null;
    const totalSinEste = existentesSnap.docs.reduce((acc, d) => (d.id === pagoId ? acc : acc + (Number(d.data().importe) || 0)), 0);
    if (elSnap.exists && elSnap.data().archivado === true && presupuesto != null) {
      if (redondear2(presupuesto - totalSinEste) > 0.01) {
        throw new HttpsError('failed-precondition', 'Este elemento está archivado: borrar este pago dejaría un saldo pendiente de pago.');
      }
    }
    tx.delete(pagoRef);
    // Borrar un pago solo puede bajar el total -- puede reabrir a
    // pendientePago, nunca cerrar a terminado (CEO, octubre 2026).
    if (regData) {
      const nuevoEstado = estadoTrasCambioDePago(regData.estado, montoDebido(regData), totalSinEste);
      if (nuevoEstado) tx.update(regRef, { estado: nuevoEstado });
    }
  });

  return { ok: true };
});

// BUG-09: suelo del presupuesto tras una rebaja (importe negativo). Con
// [tx] lee los pagos dentro de la transacción; sin ella, fuera (solo para
// avisar pronto al crear la solicitud -- la barrera real es la de
// responderCambioAlcance).
async function comprobarRebajaPresupuesto(tx, regRef, registroData, importe) {
  const pagosRef = regRef.collection('pagos');
  const pagosSnap = tx ? await tx.get(pagosRef) : await pagosRef.get();
  const totalPagado = redondear2(pagosSnap.docs.reduce((acc, p) => acc + (Number(p.data().importe) || 0), 0));
  const nuevoPresupuesto = redondear2((Number(registroData.presupuesto) || 0) + importe);
  if (nuevoPresupuesto < 0) {
    throw new HttpsError('failed-precondition', 'Este cambio dejaría el presupuesto en negativo.');
  }
  if (nuevoPresupuesto + 0.01 < totalPagado) {
    throw new HttpsError('failed-precondition', `Este cambio dejaría el presupuesto (${nuevoPresupuesto.toFixed(2)} €) por debajo de lo ya pagado (${totalPagado.toFixed(2)} €).`);
  }
}

exports.responderCambioAlcance = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, cambioAlcanceId, aprobar } = request.data || {};
  if (!casaId || !elementoId || !registroId || !cambioAlcanceId || typeof aprobar !== 'boolean') {
    throw new HttpsError('invalid-argument', 'Faltan datos.');
  }
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');

  const regRef = registroRef(casaId, elementoId, registroId);
  const ref = regRef.collection('cambiosAlcance').doc(cambioAlcanceId);

  // Transacción + FieldValue.increment (auditoría de seguridad, octubre
  // 2026): antes, dos cambios de alcance aprobados casi a la vez podían
  // leer el mismo presupuesto de partida y uno de los dos incrementos se
  // perdía (el último en escribir "ganaba" sin sumar el del otro).
  // increment() es atómico en servidor, no depende de leer primero -- y la
  // comprobación de estado va en la misma transacción que la escritura,
  // para que una doble respuesta simultánea no duplique nada.
  const c = await db.runTransaction(async (tx) => {
    const [registroSnap, snap] = await Promise.all([tx.get(regRef), tx.get(ref)]);
    // Mismo criterio que responderPresupuesto: sin esto, un cambio de
    // alcance pendiente se podía aprobar sobre un registro ya cerrado,
    // incrementando `presupuesto` vía FieldValue.increment() después de
    // cerrado -- desincronizando el importe mostrado.
    const estadoRegistro = registroSnap.exists ? registroSnap.data().estado : null;
    if (estadoControlado(estadoRegistro)) {
      throw new HttpsError('failed-precondition', 'Este registro ya está finalizado, no se pueden responder cambios de alcance.');
    }
    if (!snap.exists) throw new HttpsError('not-found', 'El cambio de alcance no existe.');
    const cambio = snap.data();
    // El profesional NO puede aprobarse a sí mismo el cambio que él mismo
    // solicitó (sección 20: "El profesional NO debe poder convertir
    // unilateralmente el cambio en aprobado").
    if (cambio.creadoPorUid === uid) throw new HttpsError('permission-denied', 'No puedes aprobar tu propia solicitud.');
    if (cambio.estado !== 'pendiente') throw new HttpsError('failed-precondition', 'Esta solicitud ya se respondió.');
    // BUG-09 (QA conexión Hogar-Pro, diciembre 2026): un cambio con importe
    // negativo (rebaja) no puede dejar el presupuesto por debajo de lo ya
    // pagado ni en negativo. Se comprueba aquí, en la misma transacción que
    // el increment, leyendo los pagos (registrarPago también los lee en
    // transacción, así que un pago concurrente fuerza el reintento).
    if (aprobar && cambio.importeAdicional < 0) {
      await comprobarRebajaPresupuesto(tx, regRef, registroSnap.data(), cambio.importeAdicional);
    }

    tx.update(ref, aprobar
      ? { estado: 'aprobado', aprobadoPorUid: uid, aprobadoAt: FieldValue.serverTimestamp() }
      : { estado: 'rechazado', rechazadoPorUid: uid, rechazadoAt: FieldValue.serverTimestamp() });

    if (aprobar && cambio.importeAdicional) {
      tx.update(regRef, { presupuesto: FieldValue.increment(cambio.importeAdicional) });
    }
    registrarHistorial(regRef, {
      tx, actorUid: uid, entidad: 'cambioAlcance', entidadId: cambioAlcanceId,
      accion: aprobar ? 'aprobado' : 'rechazado',
      estadoAnterior: 'pendiente', estadoNuevo: aprobar ? 'aprobado' : 'rechazado',
      importe: cambio.importeAdicional, motivo: cambio.motivo,
    });
    return cambio;
  });

  await crearNotificacion(c.creadoPorUid, aprobar ? 'cambio_alcance_aprobado' : 'cambio_alcance_rechazado',
    aprobar ? 'Cambio de alcance aprobado' : 'Cambio de alcance rechazado',
    `Tu solicitud "${c.titulo}" ha sido ${aprobar ? 'aprobada' : 'rechazada'}.`,
    { casaId, elementoId, registroId, cambioAlcanceId });

  return { ok: true };
});

exports.cancelarCambioAlcance = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, cambioAlcanceId } = request.data || {};
  if (!casaId || !elementoId || !registroId || !cambioAlcanceId) throw new HttpsError('invalid-argument', 'Faltan datos.');

  const regRef = registroRef(casaId, elementoId, registroId);
  const ref = regRef.collection('cambiosAlcance').doc(cambioAlcanceId);

  // Transacción (auditoría R3, octubre 2026): antes esto era un get() +
  // update() sueltos, a diferencia de responderCambioAlcance (unas líneas
  // más arriba), que sí comprueba el estado dentro de la misma transacción
  // que escribe. Sin eso, cancelar podía ganarle la carrera a una
  // aprobación/rechazo simultáneo del propietario (o a otra cancelación
  // duplicada desde dos dispositivos): ambos leían 'pendiente' antes de que
  // ninguno hubiera escrito, y el documento podía acabar en 'cancelado'
  // aunque el presupuesto ya se hubiera incrementado por la aprobación que
  // "perdió" la carrera. También faltaba el mismo bloqueo de registro
  // cerrado que responderCambioAlcance ya aplica -- sin él, se podía
  // cancelar una solicitud pendiente sobre un registro ya finalizado (la UI
  // ya lo evita con registroCerrado, pero el servidor no lo exigía).
  const cambio = await db.runTransaction(async (tx) => {
    const [registroSnap, snap] = await Promise.all([tx.get(regRef), tx.get(ref)]);
    const estadoRegistro = registroSnap.exists ? registroSnap.data().estado : null;
    if (estadoControlado(estadoRegistro)) {
      throw new HttpsError('failed-precondition', 'Este registro ya está finalizado, no se puede cancelar la solicitud.');
    }
    if (!snap.exists) throw new HttpsError('not-found', 'No existe.');
    const cambio = snap.data();
    if (cambio.creadoPorUid !== uid) throw new HttpsError('permission-denied', 'Solo quien lo creó puede cancelarlo.');
    if (cambio.estado !== 'pendiente') throw new HttpsError('failed-precondition', 'Ya se respondió a esta solicitud.');
    tx.update(ref, { estado: 'cancelado' });
    registrarHistorial(regRef, {
      tx, actorUid: uid, entidad: 'cambioAlcance', entidadId: cambioAlcanceId, accion: 'cancelado',
      estadoAnterior: 'pendiente', estadoNuevo: 'cancelado', importe: cambio.importeAdicional,
    });
    return cambio;
  });

  const casaSnap = await db.collection('casas').doc(casaId).get();
  for (const memberUid of casaSnap.data()?.members || []) {
    if (memberUid === uid) continue;
    await crearNotificacion(memberUid, 'cambio_alcance_cancelado',
      'Cambio de alcance cancelado', `"${cambio.titulo}" se ha cancelado antes de responderse.`,
      { casaId, elementoId, registroId, cambioAlcanceId });
  }
  return { ok: true };
});

// =============================================================================
// ARCHIVAR / RESTAURAR ELEMENTO (auditoría R5, octubre 2026). Archivar NO es
// eliminar: el elemento, sus registros, pagos, presupuestos, documentos e
// historial siguen existiendo exactamente igual -- solo deja de aparecer en
// los listados de activos (ver ElementoService.streamElementos). Server-side
// porque "¿tiene este elemento algún trabajo profesional activo?" exige
// recorrer su subcolección de registros, algo que firestore.rules no puede
// comprobar (solo lee documentos concretos por ruta, nunca colecciones
// enteras) -- mismo motivo por el que registrarPago ya es Cloud Function.
// =============================================================================
function elementoRef(casaId, elementoId) {
  return db.collection('casas').doc(casaId).collection('elementos').doc(elementoId);
}

// Mismo criterio que elementosConTrabajoPendiente() en registro_service.dart
// (lado cliente, ya usado hoy para el aviso de Inicio): un registro con
// profesional asignado que todavía no está terminado ni archivado es
// "trabajo activo". Repetido aquí porque la decisión de bloquear el
// archivado tiene que tomarse en servidor, no solo confiar en la UI.
// pendientePago cuenta como activo sin importar esConProfesional -- trabajo
// hecho pero sin cobrar del todo sigue siendo trabajo pendiente de cerrar
// (CEO, octubre 2026).
function tieneTrabajoActivo(registrosSnap) {
  return registrosSnap.docs.some((d) => {
    const r = d.data();
    return r.estado === 'pendientePago' ||
      (r.esConProfesional !== true && r.estado === 'enCurso') ||
      (r.esConProfesional === true && r.estado !== 'terminado' && r.estado !== 'archivado');
  });
}

// Saldo pendiente (auditoría R6, octubre 2026): un registro con presupuesto
// fijado cuya suma de pagos todavía no lo cubre. MISMA fórmula y MISMA
// tolerancia (0.01) que ya usan registrarPago/actualizarPago para decidir si
// un pago nuevo cabe en el presupuesto restante (ver más arriba) -- no se
// inventa un segundo criterio que pudiera divergir de ese. presupuesto ==
// null significa "sin seguimiento de presupuesto para este registro" (el
// propio registrarPago ya trata ese caso como "se deja pagar libremente",
// test 6 de payments.test.js); nunca cuenta como saldo pendiente. Se
// comprueba en TODOS los registros, no solo los no terminados -- un trabajo
// ya terminado con un saldo sin cobrar sigue siendo una deuda real.
//
// [tx] opcional, mismo motivo que registrarHistorial: si se pasa (desde
// archivarElemento), las lecturas de "pagos" quedan dentro de la misma
// transacción -- así, si alguien registra un pago nuevo justo durante el
// archivado, Firestore detecta el conflicto de lectura en ESA subcolección
// concreta y reintenta la transacción, igual que ya hace con la de
// registros.
async function tieneSaldoPendiente(registrosSnap, tx) {
  const pendientes = await Promise.all(
    registrosSnap.docs.map(async (d) => {
      const presupuesto = d.data().presupuesto;
      if (presupuesto == null) return false;
      const pagosRef = d.ref.collection('pagos');
      const pagosSnap = tx ? await tx.get(pagosRef) : await pagosRef.get();
      const totalPagado = pagosSnap.docs.reduce((acc, p) => acc + (Number(p.data().importe) || 0), 0);
      return redondear2(presupuesto - totalPagado) > 0.01;
    }),
  );
  return pendientes.some(Boolean);
}

exports.archivarElemento = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId } = request.data || {};
  if (!casaId || !elementoId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');

  const elRef = elementoRef(casaId, elementoId);
  // Transacción (mismo patrón que registrarPago/responderCambioAlcance):
  // tx.get() sobre TODA la subcolección de registros (y, ahora, sobre cada
  // una de sus subcolecciones de pagos con saldo que comprobar) hace que, si
  // alguien crea un registro con profesional o registra un pago justo
  // durante este archivado, Firestore detecte el conflicto de lectura y
  // reintente la transacción en vez de dejar pasar las dos operaciones a la
  // vez.
  await db.runTransaction(async (tx) => {
    const [elSnap, registrosSnap] = await Promise.all([
      tx.get(elRef),
      tx.get(elRef.collection('registros')),
    ]);
    if (!elSnap.exists) throw new HttpsError('not-found', 'El elemento no existe.');
    if (elSnap.data().archivado === true) throw new HttpsError('failed-precondition', 'Este elemento ya está archivado.');
    if (tieneTrabajoActivo(registrosSnap)) {
      throw new HttpsError('failed-precondition', 'Este elemento tiene un trabajo activo o pendiente de pago. No se puede archivar todavía.');
    }
    if (await tieneSaldoPendiente(registrosSnap, tx)) {
      throw new HttpsError('failed-precondition', 'Este elemento tiene un saldo pendiente de pago. No se puede archivar todavía.');
    }
    tx.update(elRef, { archivado: true, archivadoAt: FieldValue.serverTimestamp(), archivadoPorUid: uid });
    // El historial vive bajo cada registro, no bajo el elemento -- una
    // entrada por registro para que la cronología de cada trabajo concreto
    // refleje que se archivó junto con el resto (antes no quedaba ningún
    // rastro de esta acción).
    for (const d of registrosSnap.docs) {
      registrarHistorial(d.ref, {
        tx, actorUid: uid, entidad: 'registro', entidadId: d.id, accion: 'elementoArchivado',
      });
    }
  });
  // Un único aviso por el elemento entero (no uno por cada registro que
  // contenga) -- evita que archivar un elemento con varios trabajos sature
  // de notificaciones casi idénticas al resto de la casa.
  const elSnap = await elRef.get();
  const casaSnap = await db.collection('casas').doc(casaId).get();
  for (const memberUid of casaSnap.data()?.members || []) {
    if (memberUid === uid) continue;
    await crearNotificacion(memberUid, 'elemento_archivado',
      'Elemento archivado', `"${elSnap.data()?.nombre || 'Un elemento'}" se ha archivado.`,
      { casaId, elementoId });
  }
  return { ok: true };
});

exports.restaurarElemento = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId } = request.data || {};
  if (!casaId || !elementoId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');

  const elRef = elementoRef(casaId, elementoId);
  const elSnap = await elRef.get();
  if (!elSnap.exists) throw new HttpsError('not-found', 'El elemento no existe.');
  if (elSnap.data().archivado !== true) throw new HttpsError('failed-precondition', 'Este elemento no está archivado.');
  await elRef.update({
    archivado: false,
    archivadoAt: FieldValue.delete(),
    archivadoPorUid: FieldValue.delete(),
  });
  const registrosSnap = await elRef.collection('registros').get();
  for (const d of registrosSnap.docs) {
    await registrarHistorial(d.ref, {
      actorUid: uid, entidad: 'registro', entidadId: d.id, accion: 'elementoRestaurado',
    });
  }
  const casaSnap = await db.collection('casas').doc(casaId).get();
  for (const memberUid of casaSnap.data()?.members || []) {
    if (memberUid === uid) continue;
    await crearNotificacion(memberUid, 'elemento_restaurado',
      'Elemento restaurado', `"${elSnap.data()?.nombre || 'Un elemento'}" ha vuelto a estar activo.`,
      { casaId, elementoId });
  }
  return { ok: true };
});

// =============================================================================
// BORRAR REGISTRO / ELEMENTO (auditoría R7/R8, octubre 2026): el borrado
// directo del cliente (RegistroService.eliminar()/ElementoService.eliminar(),
// desactivados en la app) solo borraba el documento de Firestore, nunca su
// propia foto en Storage ni los "documentos" (facturas/fotos escaneadas) que
// lo referencian -- quedaban huérfanos en Storage para siempre, sin ninguna
// vía de limpieza. Estas dos funciones son el reemplazo real: hacen la
// limpieza completa en servidor con Admin SDK, el único sitio con permiso
// para ello -- firestore.rules sigue bloqueando el `delete` directo del
// cliente sobre elementos/registros a propósito, así que esta es la única
// vía legítima de borrado.
//
// Decisión de producto (CEO, octubre 2026): un registro "con profesional"
// (presupuesto/pagos/invitación de por medio) NUNCA se puede borrar por esta
// vía, ni directamente ni como parte de borrar su elemento -- aunque ya esté
// terminado. Protege el historial de trabajos contratados/pagos. Para
// quitarlo de los listados activos ya existe archivar.
//
// Mismo orden que eliminarCuenta (ver su cabecera para el porqué): lo
// reintentable primero (Storage, documentos), recursiveDelete el último --
// si algo falla de verdad a mitad, el documento se queda intacto y un
// reintento repite la limpieza desde el principio en vez de perderla a
// medias.

// Las URL de descarga de Firebase Storage tienen la forma
// ".../o/<ruta-codificada>?alt=media&token=..." -- la ruta real del objeto
// en el bucket es justo ese segmento, URL-decodificado.
function urlStorageAPath(url) {
  const match = url.match(/\/o\/([^?]+)/);
  return match ? decodeURIComponent(match[1]) : null;
}

async function borrarArchivoDeUrl(url) {
  const path = urlStorageAPath(url);
  if (!path) return;
  await getStorage().bucket().file(path).delete({ ignoreNotFound: true });
}

// Borra, para un filtro dado (registroId o elementoId), todos los
// "documentos" que lo referencian -- su(s) archivo(s) en Storage primero
// (url + archivosAdicionales, un documento multipágina sube varios),
// después su propio documento de Firestore.
async function borrarDocumentosDe(casaId, campo, valor) {
  const snap = await db.collection('casas').doc(casaId).collection('documentos').where(campo, '==', valor).get();
  for (const doc of snap.docs) {
    const d = doc.data();
    const urls = [d.url, ...(d.archivosAdicionales || [])].filter(Boolean);
    for (const url of urls) {
      await borrarArchivoDeUrl(url);
    }
    await doc.ref.delete();
  }
}

// Citas propias del propietario (casas/{cid}/citas) de un registro o de un
// elemento que se borra: sin esto seguirían saliendo en Inicio y mandando
// recordatorios de un trabajo que ya no existe.
async function borrarCitasPropiasDe(casaId, campo, valor) {
  const snap = await db.collection('casas').doc(casaId).collection('citas').where(campo, '==', valor).get();
  for (const doc of snap.docs) {
    await doc.ref.delete();
  }
}

function tieneRegistroConProfesional(registrosSnap) {
  return registrosSnap.docs.some((d) => d.data().esConProfesional === true);
}

exports.eliminarRegistro = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId } = request.data || {};
  if (!casaId || !elementoId || !registroId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');

  const regRef = registroRef(casaId, elementoId, registroId);
  const regSnap = await regRef.get();
  if (!regSnap.exists) return { ok: true }; // idempotente -- ya no existe.
  if (regSnap.data().esConProfesional === true) {
    throw new HttpsError('failed-precondition', 'Un evento con profesional no se puede eliminar, solo archivar el elemento.');
  }

  // M3: marca para que los triggers de sus pagos no recreen historial.
  await regRef.update({ eliminandoDesde: FieldValue.serverTimestamp() });
  await borrarDocumentosDe(casaId, 'registroId', registroId);
  await borrarCitasPropiasDe(casaId, 'registroId', registroId);
  await getStorage().bucket().deleteFiles({ prefix: `casas/${casaId}/elementos/${elementoId}/registros/${registroId}/` });
  await getStorage().bucket().deleteFiles({ prefix: `casas/${casaId}/documentos/porRegistro/${elementoId}/${registroId}/` });
  await db.recursiveDelete(regRef);
  return { ok: true };
});

exports.eliminarElemento = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId } = request.data || {};
  if (!casaId || !elementoId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');

  const elRef = elementoRef(casaId, elementoId);
  const elSnap = await elRef.get();
  if (!elSnap.exists) return { ok: true }; // idempotente -- ya no existe.

  const registrosSnap = await elRef.collection('registros').get();
  if (tieneRegistroConProfesional(registrosSnap)) {
    throw new HttpsError('failed-precondition', 'Este elemento tiene algún evento con profesional. No se puede eliminar, solo archivar.');
  }

  // Un documento puede estar ligado solo al elemento (elementoId, sin
  // registroId -- p.ej. garantía adjunta directamente) o a uno de sus
  // registros (ambos campos) -- el propio Documento guarda elementoId en
  // los dos casos (ver nuevo_documento_flow.dart), así que este único
  // filtro los cubre todos sin recorrer los registros uno a uno.
  // M3: marca sus registros para que los triggers de pagos no recreen nada.
  if (!registrosSnap.empty) {
    const marca = db.batch();
    registrosSnap.docs.forEach((d) => marca.update(d.ref, { eliminandoDesde: FieldValue.serverTimestamp() }));
    await marca.commit();
  }
  await borrarDocumentosDe(casaId, 'elementoId', elementoId);
  await borrarCitasPropiasDe(casaId, 'elementoId', elementoId);
  await getStorage().bucket().deleteFiles({ prefix: `casas/${casaId}/elementos/${elementoId}/` });
  // Se borra el elemento ENTERO, no un registro concreto -- a diferencia de
  // eliminarRegistro (arriba), aquí no hay un registroId sobre el que
  // acotar el prefijo: hace falta cubrir los comprobantes de pago de TODOS
  // los registros de este elemento de una vez.
  await getStorage().bucket().deleteFiles({ prefix: `casas/${casaId}/documentos/porRegistro/${elementoId}/` });
  await db.recursiveDelete(elRef);
  return { ok: true };
});

// =============================================================================
// FINALIZAR REGISTRO (lado propietario) -- auditoría de seguridad, octubre
// 2026. Antes esto era una escritura directa del cliente; las reglas de
// Firestore ya bloquean esa escritura directa (ver match /registros/{rid}),
// así que hace falta esta función para que el botón "Finalizar" del
// propietario siga funcionando. El propio registro (con su estado y fecha)
// es ya el historial -- no hace falta crear un evento aparte.
// =============================================================================
// -----------------------------------------------------------------------------
// B-02 (auditoría QA 2027-01-01): regla única de «cerrar con cosas de dinero
// sin responder». Antes, finalizar con un presupuesto enviado o un cambio de
// alcance pendiente los dejaba en «Revisar» para siempre: responder daba
// error (trabajo cerrado) y el profesional tampoco podía cancelarlos.
//
// Regla: CERRAR el trabajo (el propietario lo finaliza directamente o
// confirma el «Terminar trabajo» del profesional) ANULA lo que siga sin
// responder -- presupuestos enviados o en borrador y cambios pendientes
// pasan a 'cancelado' (estado que ya conocen las dos apps) con
// motivoCancelacion 'trabajo_cerrado', con su evento en el historial, y el
// aviso de cierre lo dice. Igual para los dos lados: el «Terminar» del
// profesional no cierra nada por sí solo (deja pendienteConfirmacion);
// mientras tanto el propietario aún puede responder al presupuesto (M1:
// fija el importe sin deshacer la finalización) o pulsar «Todavía no». Los
// cambios de alcance ya estaban bloqueados en pendienteConfirmacion.
// Se eligió anular y no bloquear el cierre porque bloquear dejaría al
// propietario sin poder cerrar un trabajo hecho por culpa de un papel que
// solo el profesional puede retirar.
// -----------------------------------------------------------------------------
// Texto visible: la ficha lo enseña como subtítulo del evento del historial.
const MOTIVO_ANULADO_AL_CERRAR = 'Anulado al cerrar el trabajo';

function leerPendientesDeDinero(tx, regRef) {
  return Promise.all([
    tx.get(regRef.collection('presupuestos').where('estado', 'in', ['enviado', 'borrador'])),
    tx.get(regRef.collection('cambiosAlcance').where('estado', '==', 'pendiente')),
  ]);
}

function anularPendientesAlCerrar(tx, regRef, [presupuestosSnap, cambiosSnap], actorUid) {
  const cancelacion = { estado: 'cancelado', motivoCancelacion: 'trabajo_cerrado', fechaCancelacion: FieldValue.serverTimestamp() };
  let presupuestos = 0;
  for (const d of presupuestosSnap.docs) {
    const p = d.data();
    tx.update(d.ref, cancelacion);
    registrarHistorial(regRef, {
      tx, actorUid, entidad: 'presupuesto', entidadId: d.id, accion: 'cancelado',
      estadoAnterior: p.estado, estadoNuevo: 'cancelado', importe: p.total ?? null, version: p.version ?? null,
      motivo: MOTIVO_ANULADO_AL_CERRAR,
    });
    if (p.estado === 'enviado') presupuestos += 1;
  }
  for (const d of cambiosSnap.docs) {
    const c = d.data();
    tx.update(d.ref, cancelacion);
    registrarHistorial(regRef, {
      tx, actorUid, entidad: 'cambioAlcance', entidadId: d.id, accion: 'cancelado',
      estadoAnterior: 'pendiente', estadoNuevo: 'cancelado', importe: c.importeAdicional ?? null, motivo: MOTIVO_ANULADO_AL_CERRAR,
    });
  }
  return { presupuestos, cambios: cambiosSnap.size };
}

function textoPendientesAnulados(anulados) {
  const partes = [];
  if (anulados?.presupuestos) partes.push(anulados.presupuestos === 1 ? '1 presupuesto' : `${anulados.presupuestos} presupuestos`);
  if (anulados?.cambios) partes.push(anulados.cambios === 1 ? '1 cambio de presupuesto' : `${anulados.cambios} cambios de presupuesto`);
  if (partes.length === 0) return '';
  const total = (anulados.presupuestos || 0) + (anulados.cambios || 0);
  return ` Al cerrarlo se ${total === 1 ? 'ha anulado' : 'han anulado'} ${partes.join(' y ')} sin responder.`;
}

exports.finalizarTrabajoPropietario = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId } = request.data || {};
  if (!casaId || !elementoId || !registroId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');

  const regRef = registroRef(casaId, elementoId, registroId);
  // Transacción (auditoría de seguridad, octubre 2026): sin esto, pulsar
  // "Finalizar" dos veces seguidas muy rápido (o desde dos dispositivos)
  // podía pasar la comprobación de estado las dos veces antes de que
  // ninguna hubiera escrito.
  const registro = await db.runTransaction(async (tx) => {
    const [snap, pagosSnap, pendientesSnaps] = await Promise.all([
      tx.get(regRef), tx.get(regRef.collection('pagos')), leerPendientesDeDinero(tx, regRef),
    ]);
    if (!snap.exists) throw new HttpsError('not-found', 'El registro no existe.');
    const data = snap.data();
    if (data.estado === 'terminado' || data.estado === 'archivado' || data.estado === 'pendientePago') {
      throw new HttpsError('failed-precondition', 'Este registro ya estaba finalizado.');
    }
    // B-02 (auditoría QA 2027-01-01): cerrar el trabajo anula lo que siga
    // sin responder -- ver anularPendientesAlCerrar.
    const anulados = anularPendientesAlCerrar(tx, regRef, pendientesSnaps, uid);
    // Confirma tanto si el propietario lo cierra directamente como si está
    // confirmando que el profesional de verdad ha terminado (modelo de dos
    // pasos). "Terminado" exige además que coste/presupuesto esté cubierto
    // por los pagos ya registrados (CEO, octubre 2026) -- si no, el trabajo
    // queda confirmado pero el registro pasa a pendientePago en vez de
    // terminado, para que siga contando como activo hasta que se cobre.
    const deuda = montoDebido(data);
    const totalPagado = pagosSnap.docs.reduce((acc, p) => acc + (Number(p.data().importe) || 0), 0);
    const cubierto = deuda == null || redondear2(deuda - totalPagado) <= 0.01;
    tx.update(regRef, {
      estado: cubierto ? 'terminado' : 'pendientePago',
      estadoPrevioAPendiente: FieldValue.delete(),
      // Confirmado: la declaración del profesional ya es definitiva.
      deshacerFinalizacion: FieldValue.delete(),
    });
    registrarHistorial(regRef, {
      tx, actorUid: uid, entidad: 'registro', entidadId: registroId, accion: 'confirmado',
      estadoAnterior: data.estado, estadoNuevo: cubierto ? 'terminado' : 'pendientePago',
    });
    return { ...data, cubierto, anulados };
  });
  const textoAnulados = textoPendientesAnulados(registro.anulados);

  // Avisa al resto de la casa (si hay más de un miembro), nunca a quien
  // acaba de finalizarlo.
  const casaSnap = await db.collection('casas').doc(casaId).get();
  const mensaje = (registro.cubierto
    ? `"${registro.titulo}" se ha marcado como terminado.`
    : `"${registro.titulo}" está confirmado, pero todavía falta cobrarlo del todo.`) + textoAnulados;
  for (const memberUid of casaSnap.data().members || []) {
    if (memberUid === uid) continue;
    await crearNotificacion(memberUid, 'trabajo_finalizado',
      'Registro finalizado', mensaje,
      { casaId, elementoId, registroId });
  }
  // BUG-02 (QA conexión Hogar-Pro, diciembre 2026): el profesional nunca es
  // miembro de la casa, así que el bucle de arriba nunca le avisaba -- solo
  // se enteraba de que el cliente había confirmado cuando llegaba un pago.
  if (registro.profesionalUid && registro.profesionalUid !== uid) {
    await crearNotificacion(registro.profesionalUid, 'trabajo_finalizado_profesional',
      'Trabajo confirmado por el cliente',
      (registro.cubierto
        ? `Tu cliente ha confirmado "${registro.titulo}" como terminado.`
        : `Tu cliente ha confirmado "${registro.titulo}". Queda pendiente el cobro.`) + textoAnulados,
      { casaId, elementoId, registroId });
  }
  return { ok: true };
});

// =============================================================================
// FINALIZAR REGISTRO (lado profesional) -- modelo de DOS PASOS (auditoría de
// producto, octubre 2026): antes, el profesional podía cerrar el registro
// exactamente igual que el propietario, sin que este último tuviera que
// estar de acuerdo en que de verdad estaba terminado -- y una vez cerrado,
// no había forma de reabrirlo. Ahora, "marcar como finalizado" del
// profesional solo deja el registro pendiente de confirmación; el
// propietario es quien de verdad lo cierra (finalizarTrabajoPropietario,
// que ya acepta este estado como punto de partida) o lo rechaza
// (rechazarFinalizacionProfesional), devolviéndolo a como estaba.
// =============================================================================
const _ESTADOS_PREVIOS_VALIDOS = ['nuevo', 'presupuestado', 'enCurso'];

exports.marcarTrabajoFinalizadoProfesional = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId } = request.data || {};
  if (!casaId || !elementoId || !registroId) throw new HttpsError('invalid-argument', 'Faltan datos.');

  const regRef = registroRef(casaId, elementoId, registroId);
  const registro = await db.runTransaction(async (tx) => {
    const snap = await tx.get(regRef);
    if (!snap.exists) throw new HttpsError('not-found', 'El registro no existe.');
    const data = snap.data();
    if (data.profesionalUid !== uid) throw new HttpsError('permission-denied', 'No eres el profesional de este registro.');
    if (!_ESTADOS_PREVIOS_VALIDOS.includes(data.estado)) {
      throw new HttpsError('failed-precondition', 'Este registro ya está pendiente de confirmación o finalizado.');
    }
    tx.update(regRef, { estado: 'pendienteConfirmacion', estadoPrevioAPendiente: data.estado });
    registrarHistorial(regRef, {
      tx, actorUid: uid, entidad: 'registro', entidadId: registroId, accion: 'pendienteConfirmacion',
      estadoAnterior: data.estado, estadoNuevo: 'pendienteConfirmacion',
    });
    return data;
  });

  const casaSnap = await db.collection('casas').doc(casaId).get();
  for (const memberUid of casaSnap.data().members || []) {
    await crearNotificacion(memberUid, 'trabajo_pendiente_confirmacion',
      'Pendiente de confirmar', `El profesional dice que ha terminado "${registro.titulo}". Confirma si está completo.`,
      { casaId, elementoId, registroId });
  }
  return { ok: true };
});

// =============================================================================
// «TERMINAR TRABAJO» DE PRO (CEO, 2026-12-10) -- sustituye en la app a
// marcarTrabajoFinalizadoProfesional (que se conserva para builds antiguas).
// Mismo modelo de DOS PASOS: el registro queda en pendienteConfirmacion y el
// propietario lo confirma o rechaza igual que siempre. Además guarda lo que
// DECLARA el profesional (garantía, próxima revisión recomendada, fotos del
// final) en el registro y, en el ELEMENTO, garantiaHasta/proximoMantenimiento
// sin pisar lo de otros profesionales (ver cambiosElemento). Todo por Admin
// SDK: firestore.rules sigue sin dejar al profesional tocar nada del
// registro salvo `estado`, ni nada del elemento.
// =============================================================================
exports.finalizarTrabajoPro = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, fechaFin, garantiaAlcance, fotos } = request.data || {};
  if (!casaId || !elementoId || !registroId) throw new HttpsError('invalid-argument', 'Faltan datos.');

  const garantiaMeses = finTrabajo.sanearMeses(request.data?.garantiaMeses);
  const revisionMeses = finTrabajo.sanearMeses(request.data?.revisionMeses);
  if (garantiaMeses == null) throw new HttpsError('invalid-argument', 'Los meses de garantía deben ser un número entero entre 0 y 120.');
  if (revisionMeses == null) throw new HttpsError('invalid-argument', 'Los meses de la próxima revisión deben ser un número entero entre 0 y 120.');
  const fin = finTrabajo.resolverFechaFin(fechaFin, Date.now());
  if (!fin) throw new HttpsError('invalid-argument', 'La fecha de finalización no es válida.');
  if (fotos != null && !Array.isArray(fotos)) throw new HttpsError('invalid-argument', 'Fotos inválidas.');
  const listaFotos = Array.isArray(fotos) ? fotos : [];
  if (listaFotos.length > finTrabajo.MAX_FOTOS_FINALIZACION) {
    throw new HttpsError('invalid-argument', `Como mucho ${finTrabajo.MAX_FOTOS_FINALIZACION} fotos.`);
  }
  const bucket = getStorage().bucket().name;
  if (!listaFotos.every((u) => finTrabajo.urlFotoFinalizacionValida(u, { bucket, casaId, elementoId, registroId }))) {
    throw new HttpsError('invalid-argument', 'Alguna foto no es válida.');
  }

  // Solo el nombre, para que Hogar muestre «Declarada por …». El teléfono
  // de la ficha privada (profesionales/{uid}) NO se copia (CEO, 2026-12-10,
  // decisión 4): el botón «Contactar» de Hogar usa el teléfono que el
  // propietario ya tiene guardado en los contactos de su casa.
  const nombre = await nombreActorProfesional(uid);
  const declaradaPor = { uid, nombre: nombre || null };

  const finMs = finTrabajo.msDia(fin);
  const garantiaHastaMs = garantiaMeses > 0 ? finTrabajo.msDia(finTrabajo.sumarMeses(fin, garantiaMeses)) : null;
  const proximaRevisionMs = revisionMeses > 0 ? finTrabajo.msDia(finTrabajo.sumarMeses(fin, revisionMeses)) : null;

  const regRef = registroRef(casaId, elementoId, registroId);
  const elRef = elementoRef(casaId, elementoId);
  const registro = await db.runTransaction(async (tx) => {
    const [snap, elSnap] = await Promise.all([tx.get(regRef), tx.get(elRef)]);
    if (!snap.exists) throw new HttpsError('not-found', 'El registro no existe.');
    const data = snap.data();
    if (data.profesionalUid !== uid) throw new HttpsError('permission-denied', 'No eres el profesional de este registro.');
    if (!_ESTADOS_PREVIOS_VALIDOS.includes(data.estado)) {
      throw new HttpsError('failed-precondition', 'Este registro ya está pendiente de confirmación o finalizado.');
    }
    const alcance = garantiaMeses > 0 ? (finTrabajo.sanearAlcance(garantiaAlcance) || finTrabajo.sanearAlcance(data.titulo)) : null;

    // Lo que había antes en el elemento, para poder devolverlo si el
    // propietario RECHAZA la finalización (CEO, 2026-12-10, decisión 5; ver
    // rechazarFinalizacionProfesional). Solo los campos que se cambian.
    const deshacer = {
      registroGarantiaHastaAnterior: garantiaHastaMs != null ? (data.garantiaHasta ?? null) : null,
    };
    const elUpdate = {};
    if (elSnap.exists) {
      const el = elSnap.data();
      const cambios = finTrabajo.cambiosElemento({
        garantiaActualMs: el.garantiaHasta?.toMillis?.() ?? null,
        proximoActualMs: el.proximoMantenimiento?.toMillis?.() ?? null,
        garantiaNuevaMs: garantiaHastaMs,
        proximoNuevoMs: proximaRevisionMs,
        finMs,
      });
      if (cambios.garantiaHastaMs != null) {
        elUpdate.garantiaHasta = Timestamp.fromMillis(cambios.garantiaHastaMs);
        // `hasta` repite la fecha: si el propietario la edita luego en Hogar,
        // deja de coincidir y Hogar ya no muestra «Declarada por».
        elUpdate.garantiaDeclaradaPor = { ...declaradaPor, registroId, alcance, hasta: elUpdate.garantiaHasta };
        deshacer.garantia = {
          puesta: elUpdate.garantiaHasta,
          anterior: el.garantiaHasta ?? null,
          declaradaPorAnterior: el.garantiaDeclaradaPor ?? null,
        };
      }
      if (cambios.proximoMantenimientoMs != null) {
        elUpdate.proximoMantenimiento = Timestamp.fromMillis(cambios.proximoMantenimientoMs);
        elUpdate.revisionRecomendadaPor = { ...declaradaPor, registroId, fecha: elUpdate.proximoMantenimiento };
        // Para que «Marcar hecha» de Hogar funcione; nunca pisa el intervalo
        // que ya hubiera elegido el propietario.
        if (el.intervaloMantenimientoMeses == null) elUpdate.intervaloMantenimientoMeses = revisionMeses;
        deshacer.revision = {
          puesta: elUpdate.proximoMantenimiento,
          anterior: el.proximoMantenimiento ?? null,
          recomendadaPorAnterior: el.revisionRecomendadaPor ?? null,
          intervaloPuesto: elUpdate.intervaloMantenimientoMeses ?? null,
        };
      }
    }

    tx.update(regRef, {
      estado: 'pendienteConfirmacion',
      estadoPrevioAPendiente: data.estado,
      fechaFinalizacionPro: Timestamp.fromMillis(finMs),
      garantiaMeses,
      garantiaAlcance: alcance,
      // Sin garantía no se toca un garantiaHasta que ya tuviera el registro
      // (p. ej. el que puso el propietario al crearlo).
      ...(garantiaHastaMs != null ? { garantiaHasta: Timestamp.fromMillis(garantiaHastaMs) } : {}),
      revisionMeses,
      proximaRevision: proximaRevisionMs != null ? Timestamp.fromMillis(proximaRevisionMs) : null,
      garantiaDeclaradaPor: declaradaPor,
      fotosFinalizacion: listaFotos,
      deshacerFinalizacion: deshacer,
    });
    if (Object.keys(elUpdate).length) tx.update(elRef, elUpdate);

    registrarHistorial(regRef, {
      tx, actorUid: uid, actorNombre: nombre, entidad: 'registro', entidadId: registroId, accion: 'pendienteConfirmacion',
      estadoAnterior: data.estado, estadoNuevo: 'pendienteConfirmacion',
      motivo: finTrabajo.resumenFinalizacion({ garantiaMeses, garantiaAlcance: alcance, revisionMeses }),
    });
    return data;
  });

  const casaSnap = await db.collection('casas').doc(casaId).get();
  const extraGarantia = garantiaMeses > 0 ? ` Te da ${garantiaMeses} ${garantiaMeses === 1 ? 'mes' : 'meses'} de garantía.` : '';
  for (const memberUid of casaSnap.data()?.members || []) {
    await crearNotificacion(memberUid, 'trabajo_pendiente_confirmacion',
      'Pendiente de confirmar', `El profesional dice que ha terminado "${registro.titulo}". Confirma si está completo.${extraGarantia}`,
      { casaId, elementoId, registroId });
  }
  return { ok: true, garantiaHasta: garantiaHastaMs, proximaRevision: proximaRevisionMs };
});

exports.rechazarFinalizacionProfesional = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId } = request.data || {};
  if (!casaId || !elementoId || !registroId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');

  const regRef = registroRef(casaId, elementoId, registroId);
  const elRef = elementoRef(casaId, elementoId);
  const registro = await db.runTransaction(async (tx) => {
    const [snap, elSnap] = await Promise.all([tx.get(regRef), tx.get(elRef)]);
    if (!snap.exists) throw new HttpsError('not-found', 'El registro no existe.');
    const data = snap.data();
    if (data.estado !== 'pendienteConfirmacion') {
      throw new HttpsError('failed-precondition', 'Este registro no está pendiente de confirmación.');
    }
    // Nunca se confía ciegamente en estadoPrevioAPendiente -- un valor fuera
    // de esta lista (manipulado o corrupto) no debe poder colar un estado
    // controlado (p.ej. "terminado") por esta vía.
    const vuelveA = _ESTADOS_PREVIOS_VALIDOS.includes(data.estadoPrevioAPendiente) ? data.estadoPrevioAPendiente : 'enCurso';
    const regUpdate = { estado: vuelveA, estadoPrevioAPendiente: FieldValue.delete() };

    // «Terminar trabajo» de Pro rechazado (CEO, 2026-12-10, decisión 5): la
    // garantía y la revisión que declaró el profesional se escribieron en el
    // elemento al declarar, así que se quitan y vuelve lo que había antes
    // -- salvo que el propietario (u otro trabajo) las haya cambiado
    // después. El registro deja de mostrar la declaración rechazada; las
    // fotos del final se conservan (son del trabajo real).
    const deshacer = data.deshacerFinalizacion;
    if (deshacer) {
      Object.assign(regUpdate, {
        fechaFinalizacionPro: FieldValue.delete(),
        garantiaMeses: FieldValue.delete(),
        garantiaAlcance: FieldValue.delete(),
        revisionMeses: FieldValue.delete(),
        proximaRevision: FieldValue.delete(),
        garantiaDeclaradaPor: FieldValue.delete(),
        deshacerFinalizacion: FieldValue.delete(),
      });
      if ((data.garantiaMeses ?? 0) > 0) {
        regUpdate.garantiaHasta = deshacer.registroGarantiaHastaAnterior ?? FieldValue.delete();
      }
      if (elSnap.exists) {
        const el = elSnap.data();
        const que = finTrabajo.restauracionElemento({
          previo: {
            garantia: deshacer.garantia ? { puestaMs: deshacer.garantia.puesta?.toMillis?.() ?? null } : null,
            revision: deshacer.revision
              ? { puestaMs: deshacer.revision.puesta?.toMillis?.() ?? null, intervaloPuesto: deshacer.revision.intervaloPuesto ?? null }
              : null,
          },
          actual: {
            garantiaMs: el.garantiaHasta?.toMillis?.() ?? null,
            garantiaRegistroId: el.garantiaDeclaradaPor?.registroId ?? null,
            proximoMs: el.proximoMantenimiento?.toMillis?.() ?? null,
            revisionRegistroId: el.revisionRecomendadaPor?.registroId ?? null,
            intervalo: el.intervaloMantenimientoMeses ?? null,
          },
          registroId,
        });
        const elUpdate = {};
        if (que.garantia) {
          elUpdate.garantiaHasta = deshacer.garantia.anterior ?? FieldValue.delete();
          elUpdate.garantiaDeclaradaPor = deshacer.garantia.declaradaPorAnterior ?? FieldValue.delete();
        }
        if (que.revision) {
          elUpdate.proximoMantenimiento = deshacer.revision.anterior ?? FieldValue.delete();
          elUpdate.revisionRecomendadaPor = deshacer.revision.recomendadaPorAnterior ?? FieldValue.delete();
        }
        if (que.intervalo) elUpdate.intervaloMantenimientoMeses = FieldValue.delete();
        if (Object.keys(elUpdate).length) tx.update(elRef, elUpdate);
      }
    }
    tx.update(regRef, regUpdate);
    registrarHistorial(regRef, {
      tx, actorUid: uid, entidad: 'registro', entidadId: registroId, accion: 'finalizacionRechazada',
      estadoAnterior: 'pendienteConfirmacion', estadoNuevo: vuelveA,
    });
    return data;
  });

  if (registro.profesionalUid) {
    await crearNotificacion(registro.profesionalUid, 'trabajo_finalizacion_rechazada',
      'Todavía no está terminado', `El propietario no ha confirmado que "${registro.titulo}" esté terminado. Revísalo.`,
      { casaId, elementoId, registroId });
  }
  return { ok: true };
});

// =============================================================================
// PERFIL PÚBLICO DEL PROFESIONAL — valoraciones + trabajos terminados
// (mejora de perfiles profesionales, noviembre 2026). profesionales/{uid} es
// de lectura exclusiva del propio profesional (ver firestore.rules) -- nunca
// se abre esa lectura al cliente. En su lugar, profesionalesPublico/{uid} es
// una copia de solo lo que SÍ puede verse (nombre comercial, especialidad,
// nº de trabajos terminados -- desglosado por tipo --, valoración media,
// fecha de alta), mantenida aquí por Admin SDK y nunca por escritura directa
// del cliente -- mismo criterio que resumen/pendientes. Las valoraciones
// individuales (con el comentario, si lo hay) NO son públicas: solo las lee
// quien la escribió o el propio profesional valorado (ver firestore.rules);
// el perfil solo muestra la cifra agregada, nunca la lista de comentarios
// ni a qué vivienda pertenecen -- así nunca se puede deducir en qué casa
// trabajó. El desglose por tipo (historial profesional, punto 7, noviembre
// 2026) es por la misma razón solo una categoría cerrada (TipoRegistro) y
// un contador, nunca el título del trabajo ni el nombre del elemento.
// =============================================================================

// fotoUrl (mejora de perfiles, noviembre 2026) -- ProfesionalService.
// actualizarFoto() es una escritura DIRECTA del cliente a profesionales/{uid}
// (firestore.rules solo exige isOwner, sin validar el contenido), así que
// nada impide que ahí dentro llegue cualquier cadena, no necesariamente la
// URL de descarga real de SU propia foto en Storage. Como este trigger
// copia el valor a profesionalesPublico/{uid}, que CUALQUIER propietario
// autenticado puede leer (Cercanos, perfil_profesional_screen.dart) y cuyo
// cliente la renderiza directamente con NetworkImage(fotoUrl) -- una URL
// ajena ahí sería una forma de rastreo/fuga de IP contra cualquiera que
// mire ese perfil, nunca solo contra el propio profesional (hallazgo de
// revisión automática de seguridad). Se exige que la URL sea exactamente
// la de descarga de ESE uid concreto en el propio bucket de Storage del
// proyecto en marcha (nunca un dominio ajeno ni la foto de otro uid);
// cualquier otra cosa se descarta en vez de propagarse.
function urlFotoProfesionalEsValida(url, uid) {
  if (typeof url !== 'string') return false;
  const bucket = getStorage().bucket().name;
  const prefijo = `https://firebasestorage.googleapis.com/v0/b/${bucket}/o/profesionales%2F${uid}%2Ffoto?`;
  return url.startsWith(prefijo) && url.includes('alt=media');
}

// Igual criterio que el comentario de una valoración (crearValoracion) --
// nunca se confía en el tamaño que el cliente decida mandar.
const DESCRIPCION_PROFESIONAL_MAX_LEN = 500;

// Historial profesional visible antes de contactar (mejora de perfiles,
// noviembre 2026, punto 7): además del total de trabajosTerminados, se
// desglosa por tipo (TipoRegistro en registro.dart) para que un propietario
// vea en qué clase de trabajos tiene experiencia real el profesional --
// nunca títulos ni nombres de elemento (son texto libre del propietario,
// podrían contener cualquier cosa) y nunca la vivienda en la que trabajó.
// 'tipo' lo escribe el propio propietario en su registro sin que
// firestore.rules valide su contenido (no hay por qué: dentro de su propia
// casa puede poner lo que quiera) -- pero como este trigger SÍ propaga el
// valor a un documento público, hace falta la misma lista cerrada que usa
// el modelo Dart antes de usarlo como clave de un mapa público, igual
// criterio que urlFotoProfesionalEsValida con fotoUrl.
const TIPOS_REGISTRO_VALIDOS = new Set([
  'compra', 'averia', 'reparacion', 'mantenimiento',
  'instalacion', 'reforma', 'sustitucion', 'nota',
]);

// Nombre/especialidad visibles en el perfil público, sincronizados cada vez
// que el profesional edita su propia ficha -- nunca al revés.
exports.onProfesionalEscritoActualizaPerfilPublico = onDocumentWritten(
  { region: REGION, document: 'profesionales/{uid}' },
  async (event) => {
    const after = event.data?.after?.exists ? event.data.after.data() : null;
    if (!after) return; // ficha borrada -- nada que sincronizar aquí
    const { uid } = event.params;
    const descripcion = typeof after.descripcion === 'string'
      ? after.descripcion.trim().slice(0, DESCRIPCION_PROFESIONAL_MAX_LEN) || null
      : null;
    await db.collection('profesionalesPublico').doc(uid).set({
      nombreComercial: after.nombreComercial || null,
      especialidad: after.especialidad || null,
      // Foto y descripción (mejora de perfiles, noviembre 2026) -- mismo
      // criterio que nombreComercial/especialidad: solo lo que el propio
      // profesional ha decidido hacer público, nunca nada de una vivienda.
      // fotoUrl, validada arriba -- nunca se copia tal cual.
      fotoUrl: urlFotoProfesionalEsValida(after.fotoUrl, uid) ? after.fotoUrl : null,
      descripcion,
      // "Profesional en Repara desde..." (historial profesional, punto 7,
      // noviembre 2026) -- fecha real de alta, no inventada; ya existía en
      // profesionales/{uid} pero nunca se había copiado al perfil público.
      desde: after.createdAt || null,
    }, { merge: true });
  }
);

// Cuenta de trabajos terminados del perfil público -- contador simple
// (FieldValue.increment), no un recálculo completo como resumen/pendientes,
// porque aquí basta con reaccionar a la transición de estado concreta hacia
// o desde "terminado" con profesional asignado.
exports.onRegistroTerminadoActualizaPerfilPublico = onDocumentWritten(
  { region: REGION, document: 'casas/{casaId}/elementos/{elementoId}/registros/{registroId}' },
  async (event) => {
    const before = event.data?.before?.exists ? event.data.before.data() : null;
    const after = event.data?.after?.exists ? event.data.after.data() : null;
    const estabaTerminado = before?.estado === 'terminado' && !!before?.profesionalUid;
    const estaTerminado = after?.estado === 'terminado' && !!after?.profesionalUid;
    if (estabaTerminado === estaTerminado) return;
    if (estaTerminado) {
      const campos = { trabajosTerminados: FieldValue.increment(1) };
      // Objeto anidado de verdad, no una clave con un punto literal -- set()
      // con merge:true (a diferencia de update()) NO interpreta "a.b" como
      // ruta: crearía un campo llamado "trabajosPorTipo.reparacion" en vez
      // de trabajosPorTipo.reparacion anidado. merge:true sí fusiona mapas
      // anidados campo a campo, así que esto no pisa otras categorías ya
      // guardadas.
      if (TIPOS_REGISTRO_VALIDOS.has(after.tipo)) {
        campos.trabajosPorTipo = { [after.tipo]: FieldValue.increment(1) };
      }
      await db.collection('profesionalesPublico').doc(after.profesionalUid).set(campos, { merge: true });
    } else {
      const campos = { trabajosTerminados: FieldValue.increment(-1) };
      if (TIPOS_REGISTRO_VALIDOS.has(before.tipo)) {
        campos.trabajosPorTipo = { [before.tipo]: FieldValue.increment(-1) };
      }
      await db.collection('profesionalesPublico').doc(before.profesionalUid).set(campos, { merge: true });
    }
  }
);

// -----------------------------------------------------------------------------
// VALORAR UN TRABAJO TERMINADO -- solo un miembro de la casa, solo sobre un
// registro realmente terminado y con profesional vinculado, y solo una vez
// por (registro, propietario): el id determinista del documento
// ("{registroId}_{uid}") hace que un segundo intento choque con el primero
// dentro de la misma transacción, sin necesitar una consulta aparte.
// -----------------------------------------------------------------------------
exports.crearValoracion = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { casaId, elementoId, registroId, comentario } = request.data || {};
  const puntuacion = Number(request.data?.puntuacion);
  if (!casaId || !elementoId || !registroId) throw new HttpsError('invalid-argument', 'Faltan datos.');
  if (!Number.isInteger(puntuacion) || puntuacion < 1 || puntuacion > 5) {
    throw new HttpsError('invalid-argument', 'La puntuación debe ser un número entero de 1 a 5.');
  }
  if (!(await esMiembroCasa(casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');

  const comentarioLimpio = typeof comentario === 'string' && comentario.trim() ? comentario.trim().slice(0, 500) : null;
  const valRef = db.collection('valoraciones').doc(`${registroId}_${uid}`);

  const valorado = await db.runTransaction(async (tx) => {
    const [valSnap, regSnap] = await Promise.all([tx.get(valRef), tx.get(registroRef(casaId, elementoId, registroId))]);
    if (valSnap.exists) throw new HttpsError('already-exists', 'Ya has valorado este trabajo.');
    if (!regSnap.exists) throw new HttpsError('not-found', 'El registro ya no existe.');
    const registro = regSnap.data();
    if (registro.estado !== 'terminado') {
      throw new HttpsError('failed-precondition', 'Solo puedes valorar trabajos ya terminados.');
    }
    const profesionalUid = registro.profesionalUid;
    if (!profesionalUid) {
      throw new HttpsError('failed-precondition', 'Este trabajo no tiene ningún profesional vinculado.');
    }
    if (profesionalUid === uid) {
      // Un profesional puede ser también miembro de la casa donde trabaja
      // (p.ej. comparte vivienda con el propietario) -- esMiembroCasa arriba
      // no distingue ese caso, así que sin esto podría valorarse a sí mismo.
      throw new HttpsError('permission-denied', 'No puedes valorar tu propio trabajo.');
    }
    tx.set(valRef, {
      casaId, elementoId, registroId,
      profesionalUid,
      propietarioUid: uid,
      puntuacion,
      comentario: comentarioLimpio,
      // Referencia al trabajo (noviembre 2026, reputación de REPARA Pro) --
      // el profesional ya tiene acceso de lectura a este mismo registro
      // (profesionalUid == su uid, ver firestore.rules), así que el título
      // no es un dato nuevo para él; se denormaliza aquí para que su
      // pantalla de valoraciones no necesite leer cada registro aparte.
      // Nunca se guarda nada de la vivienda ni del propietario.
      registroTitulo: registro.titulo || '',
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.set(db.collection('profesionalesPublico').doc(profesionalUid), {
      sumaPuntuaciones: FieldValue.increment(puntuacion),
      numValoraciones: FieldValue.increment(1),
    }, { merge: true });
    return { profesionalUid, titulo: registro.titulo || '' };
  });

  // MB-11 (QA 2027-01-01): el profesional no se enteraba de una valoración
  // nueva. Sin el comentario ni datos de la vivienda: solo el trabajo, que
  // ya conoce, y la puntuación (la ve igual en «Mi reputación»).
  await crearNotificacion(valorado.profesionalUid, 'valoracion_recibida', 'Nueva valoración',
    `Te han valorado "${valorado.titulo}" con ${puntuacion} ${puntuacion === 1 ? 'estrella' : 'estrellas'}.`,
    { casaId, elementoId, registroId });

  return { ok: true };
});

// =============================================================================
// PROFESIONALES CERCANOS (Hogar, noviembre 2026)
//
// Decisión del CEO, explícita y documentada: esto SÍ es el "buscador de
// gente nueva" que las dos tareas anteriores (Contactos, perfil profesional)
// habían descartado a propósito -- aquí se construye adrede, para cuando el
// propietario no tiene disponible a ninguno de sus profesionales habituales.
//
// Diseño de privacidad (requisito explícito: "no confiar en filtros hechos
// solo en Flutter", "no mostrar ubicación exacta de ningún profesional"):
//   - profesionales/{uid}.lat/lng son PRIVADOS (firestore.rules: solo el
//     propio profesional lee/escribe su ficha, sin cambios) -- nunca se leen
//     desde el cliente, ni siquiera el del propio profesional para esto.
//   - Esta función es la ÚNICA que lee esas coordenadas, y nunca las
//     devuelve: calcula la distancia en el servidor y solo manda de vuelta
//     un número de kilómetros redondeado (más basto cuanto más lejos), igual
//     que profesionalesPublico nunca expone en qué vivienda ha trabajado
//     nadie. Sin esto, alguien podría repetir la búsqueda desde varios
//     puntos y triangular la posición exacta de un profesional a partir de
//     distancias demasiado precisas.
//   - Sin coordenadas propias del propietario guardadas en ningún sitio: las
//     manda en cada llamada y se usan solo en memoria para este cálculo.
//   - CORRECCIÓN (revisión de seguridad automática, noviembre 2026):
//     redondear la distancia no basta -- con solo 3-4 búsquedas desde
//     puntos distintos conocidos, alguien podía triangular la posición real
//     de un profesional a partir de varias distancias de 100 m/1 km de
//     precisión. La defensa real es desplazar la posición DEL PROFESIONAL
//     (nunca la suya) un poco antes de calcular nada, con un desplazamiento
//     FIJO y determinista por profesional (nunca aleatorio en cada
//     llamada): un ruido que cambiara en cada consulta se anularía
//     promediando muchas consultas desde el mismo punto, mientras que uno
//     fijo pone un suelo real de imprecisión que ninguna repetición reduce.
//     Se deriva con HMAC-SHA256 y una clave en Secret Manager (ver
//     _cercanosSecreto arriba) -- nunca de sha256(uid) a secas, porque el
//     uid de un profesional no es secreto (lo conoce cualquiera que haya
//     trabajado con él) y sin clave cualquiera podría recalcular el mismo
//     desplazamiento y restarlo de la distancia para recuperar la real.
//     Nunca se guarda en Firestore -- se recalcula en cada llamada, siempre
//     igual para el mismo profesional mientras la clave no cambie.
// =============================================================================
const RADIO_MAXIMO_CERCANOS_KM = 50;
const MAX_RESULTADOS_CERCANOS = 20;
// ~1.3 km de radio máximo de desplazamiento -- suficiente para que ninguna
// combinación de búsquedas reconstruya la posición real con precisión de
// vivienda, sin desvirtuar "cerca de ti" (la cifra que se enseña es un
// bucket de como mínimo 2 km, ver distanciaAproximadaKm).
const RADIO_DESPLAZAMIENTO_GRADOS = 0.012;

function desplazamientoDeterminista(uid, secreto) {
  const hash = crypto.createHmac('sha256', secreto).update(uid).digest();
  const a = hash.readUInt32BE(0) / 0xffffffff;
  const b = hash.readUInt32BE(4) / 0xffffffff;
  const angulo = a * 2 * Math.PI;
  // sqrt(b) -- para que el punto quede uniformemente distribuido DENTRO
  // del círculo, no amontonado cerca del centro.
  const radio = Math.sqrt(b) * RADIO_DESPLAZAMIENTO_GRADOS;
  return { dLat: radio * Math.cos(angulo), dLng: radio * Math.sin(angulo) };
}

function distanciaKm(lat1, lng1, lat2, lng2) {
  const R = 6371;
  const radianes = Math.PI / 180;
  const dLat = (lat2 - lat1) * radianes;
  const dLng = (lng2 - lng1) * radianes;
  const a = Math.sin(dLat / 2) ** 2 +
    Math.cos(lat1 * radianes) * Math.cos(lat2 * radianes) * Math.sin(dLng / 2) ** 2;
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

// Redondeo deliberadamente basto -- "aproximada", nunca una cifra que
// permita afinar más la posición real de quien se encontró. Suelo de 2 km
// (nunca "0.1 km" ni similar) -- coherente con el desplazamiento de arriba:
// de nada serviría desplazar al profesional ~1.3 km y luego enseñar la
// distancia con un decimal.
function distanciaAproximadaKm(km) {
  if (km < 2) return 2;
  if (km < 10) return Math.round(km);
  return Math.round(km / 5) * 5;
}

exports.buscarProfesionalesCercanos = onCall({ region: REGION, secrets: [_cercanosSecreto] }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const lat = Number(request.data?.lat);
  const lng = Number(request.data?.lng);
  if (!Number.isFinite(lat) || lat < -90 || lat > 90 || !Number.isFinite(lng) || lng < -180 || lng > 180) {
    throw new HttpsError('invalid-argument', 'Ubicación inválida.');
  }
  // Mismo límite diario que canjearCodigoInvitacion/joinCasa -- aquí no
  // protege contra fuerza bruta de un código, sino contra repetir la
  // búsqueda muchas veces para triangular la posición de un profesional.
  await verificarYRegistrarIntentoCodigo(uid, 'buscarProfesionalesCercanos');
  const secreto = _cercanosSecreto.value();

  const snap = await db.collection('profesionales').where('visibleCercano', '==', true).get();
  const candidatos = [];
  for (const doc of snap.docs) {
    if (doc.id === uid) continue; // un profesional no se encuentra a sí mismo
    const d = doc.data();
    if (typeof d.lat !== 'number' || typeof d.lng !== 'number') continue;
    const { dLat, dLng } = desplazamientoDeterminista(doc.id, secreto);
    const km = distanciaKm(lat, lng, d.lat + dLat, d.lng + dLng);
    if (km > RADIO_MAXIMO_CERCANOS_KM) continue;
    candidatos.push({ uid: doc.id, km });
  }
  candidatos.sort((a, b) => a.km - b.km);
  const top = candidatos.slice(0, MAX_RESULTADOS_CERCANOS);
  if (top.length === 0) return { resultados: [] };

  const pubSnaps = await db.getAll(...top.map((c) => db.collection('profesionalesPublico').doc(c.uid)));
  const resultados = top.map((c, i) => {
    const pub = pubSnaps[i].exists ? pubSnaps[i].data() : {};
    const numValoraciones = pub.numValoraciones || 0;
    return {
      uid: c.uid,
      nombreComercial: pub.nombreComercial || null,
      especialidad: pub.especialidad || null,
      // Foto de perfil (mejora de perfiles, noviembre 2026) -- mismo dato
      // público que ya se lee aquí para numValoraciones/trabajosTerminados,
      // sin ninguna consulta nueva.
      fotoUrl: pub.fotoUrl || null,
      trabajosTerminados: pub.trabajosTerminados || 0,
      valoracionMedia: numValoraciones > 0 ? pub.sumaPuntuaciones / numValoraciones : null,
      numValoraciones,
      distanciaAproxKm: distanciaAproximadaKm(c.km),
    };
  });
  return { resultados };
});

// =============================================================================
// NOTIFICAR AL PROFESIONAL CUANDO SE LE REGISTRA UN PAGO
// Los pagos se escriben directo desde el cliente (ver PagoService -- aquí no
// hay ninguna aprobación entre dos partes que proteger, a diferencia de
// presupuestos/cambiosAlcance), pero crear una notificación sí necesita
// Admin SDK porque firestore.rules deniega su escritura directa. Por eso
// esto es un trigger sobre la propia escritura, no una Cloud Function que
// llame el cliente.
// =============================================================================
exports.onPagoCreado = onDocumentCreated(
  { region: REGION, document: 'casas/{casaId}/elementos/{elementoId}/registros/{registroId}/pagos/{pagoId}' },
  async (event) => {
    const pago = event.data?.data();
    if (!pago) return;
    const { casaId, elementoId, registroId, pagoId } = event.params;

    const registroSnap = await registroRef(casaId, elementoId, registroId).get();
    if (!registroSnap.exists) return;
    const registro = registroSnap.data();
    if (!registro.profesionalUid) return; // sin profesional en la app, nadie a quien avisar

    await crearNotificacion(registro.profesionalUid, 'pago_registrado',
      'Nuevo pago registrado', `Te han registrado un pago de ${pago.importe.toFixed(2)} € en "${registro.titulo}".`,
      { casaId, elementoId, registroId, pagoId });
  }
);

// Los pagos no pasan por una Cloud Function (ver arriba), así que es este
// trigger -- no una llamada directa como en presupuestos/cambiosAlcance --
// quien deja constancia en el historial de que se creó, editó o borró uno.
// onDocumentWritten cubre los tres casos con un único listener.
exports.onPagoEscritoHistorial = onDocumentWritten(
  { region: REGION, document: 'casas/{casaId}/elementos/{elementoId}/registros/{registroId}/pagos/{pagoId}' },
  async (event) => {
    const { casaId, elementoId, registroId, pagoId } = event.params;
    const before = event.data?.before?.exists ? event.data.before.data() : null;
    const after = event.data?.after?.exists ? event.data.after.data() : null;
    if (!before && !after) return;
    const accion = !before ? 'creado' : !after ? 'eliminado' : 'editado';
    // M3: un pago borrado por el borrado de su trabajo, elemento o vivienda
    // no deja historial (lo recrearía bajo un registro que desaparece).
    if (accion === 'eliminado') {
      if (await viviendaEnBorrado(casaId)) return;
      const regSnap = await registroRef(casaId, elementoId, registroId).get();
      if (!regSnap.exists || regSnap.data().eliminandoDesde) return;
    }
    // El pago solo lo puede crear/editar/borrar quien lo creó (createdBy,
    // ver firestore.rules) -- así que createdBy es siempre el actor real de
    // cualquiera de los tres casos, no solo de la creación.
    const actorUid = (after || before).createdBy || null;
    const importe = (after || before).importe ?? null;
    await registrarHistorial(registroRef(casaId, elementoId, registroId), {
      actorUid, entidad: 'pago', entidadId: pagoId, accion, importe,
    });
  }
);

// Documentos/fotos se escriben directo desde el cliente (firestore.rules
// permite create tanto a miembros como al profesional de ese registro
// concreto) -- igual que con los pagos, dejar rastro en el historial y
// avisar al lado que no lo subió necesita Admin SDK, así que es un trigger,
// no una Cloud Function que llame el cliente. Solo actúa si el documento
// cuelga de un registro concreto (uno suelto de la casa/elemento, sin
// registroId, no tiene "al otro lado" a quien avisar) y ese registro tiene
// un profesional vinculado -- documento añadido (noviembre 2026).
async function adjuntoDeAccionQueYaAvisa(regRef, registro, doc) {
  const origen = origenDocumento.sanearOrigen(doc.origen);
  if (origen === 'manual') return false;
  let entidad = null;
  const coleccion = origenDocumento.coleccionDeOrigen(origen);
  if (coleccion) {
    const origenId = doc.origenId;
    // Un id de documento válido: nada de rutas ni valores raros.
    if (typeof origenId !== 'string' || !origenId || origenId.length > 200 || origenId.includes('/')) return false;
    const snap = await regRef.collection(coleccion).doc(origenId).get();
    entidad = snap.exists ? snap.data() : null;
  }
  return origenDocumento.accionYaAvisa({ doc, registro, entidad, ahoraMs: Date.now() });
}

exports.onDocumentoCreado = onDocumentCreated(
  { region: REGION, document: 'casas/{casaId}/documentos/{did}' },
  async (event) => {
    const doc = event.data?.data();
    if (!doc) return;
    const { casaId, did } = event.params;
    if (!doc.registroId || !doc.elementoId) return;

    const regRef = registroRef(casaId, doc.elementoId, doc.registroId);
    const registroSnap = await regRef.get();
    if (!registroSnap.exists) return;
    const registro = registroSnap.data();
    if (!registro.profesionalUid) return;

    await registrarHistorial(regRef, {
      actorUid: doc.createdBy || null, entidad: 'documento', entidadId: did, accion: 'añadido',
    });

    // Un solo aviso por acción (CEO, 2026-12-10): el adjunto de un cambio,
    // presupuesto, fin de trabajo o pago no avisa otra vez -- esa acción ya
    // avisó. `origen` lo escribe el cliente, así que se comprueba contra la
    // acción real (ver origen_documento.js); si no cuadra, avisa como
    // siempre.
    if (await adjuntoDeAccionQueYaAvisa(regRef, registro, doc)) return;

    if (doc.createdBy === registro.profesionalUid) {
      // Tipo distinto del de la rama de abajo (aunque el texto sea
      // parecido) -- misma razón que recordatorio_cita_cliente/profesional:
      // esParaProfesional clasifica por TIPO, no por destinatario, y esta
      // misma cuenta puede ser propietaria de una casa y profesional en
      // otra a la vez (ver notificacion.dart).
      const casaSnap = await db.collection('casas').doc(casaId).get();
      for (const memberUid of casaSnap.data()?.members || []) {
        await crearNotificacion(memberUid, 'documento_anadido_cliente',
          'Nuevo documento', `El profesional ha añadido "${doc.nombreArchivo}" a "${registro.titulo}".`,
          { casaId, elementoId: doc.elementoId, registroId: doc.registroId });
      }
    } else {
      await crearNotificacion(registro.profesionalUid, 'documento_anadido_profesional',
        'Nuevo documento', `Se ha añadido "${doc.nombreArchivo}" a "${registro.titulo}".`,
        { casaId, elementoId: doc.elementoId, registroId: doc.registroId });
    }
  }
);

// =============================================================================
// CITAS COMPARTIDAS (noviembre 2026, "avisos inteligentes + registro de
// actividad compartido"): la agenda (profesionales/{uid}/citas) se sigue
// escribiendo directo desde el cliente -- sigue siendo puramente personal
// del profesional, él decide qué comparte -- pero avisar al propietario y
// dejar constancia en SU historial exige Admin SDK (firestore.rules
// deniega directamente la escritura de notificaciones/historial desde
// cualquier cliente), así que, igual que con pagos y documentos, es un
// trigger sobre la propia escritura, no una Cloud Function que llame el
// profesional. Solo actúa cuando la cita enlaza un trabajo Y está marcada
// compartida=true en algún momento de la transición -- una cita puramente
// privada nunca pasa por aquí de forma visible (before/after con
// compartida=false en los dos lados no genera nada).
//
// RESPUESTA DEL PROPIETARIO (CEO, noviembre 2026: "que pueda responder de
// verdad, no solo aceptar la fecha que ponga el profesional") -- esto SÍ
// deja de ser "nunca afecta a otro usuario": el propietario confirma,
// rechaza o propone otra fecha sobre un documento que no es suyo, así que
// esas tres acciones son Cloud Functions con Admin SDK
// (`responderCitaPropietario`, `proponerOtraFechaCita`), nunca una
// escritura directa -- mismo principio que `responderCambioAlcance`. No
// hace falta ninguna regla nueva en firestore.rules: el propietario sigue
// sin tener ningún `allow write` sobre `citas`, las Cloud Functions ya la
// saltan con Admin SDK. Cuando el profesional acepta la contrapropuesta
// del propietario, sigue siendo su propio documento -- eso es
// `CitaService.responderContrapropuesta`, escritura directa, sin Cloud
// Function (ver cita_service.dart). `onCitaEscrita`, más abajo, reacciona
// a los cambios de `estado` que produce cualquiera de los dos caminos,
// igual que ya reaccionaba a `compartida`/`fecha`/`horaFin`/`titulo`.
// =============================================================================
// M6 (auditoría Firebase 2027-01-01): una cita solo vale para la casa si la
// escribió el profesional asignado a ese trabajo -- si no, es una cita
// escrita con ids ajenos y el propietario no debe poder «responderla».
async function comprobarCitaDelProfesionalDelTrabajo(tx, cita, profesionalUid) {
  const regSnap = await tx.get(registroRef(cita.casaId, cita.elementoId, cita.registroId));
  if (!regSnap.exists || regSnap.data().profesionalUid !== profesionalUid) {
    throw new HttpsError('permission-denied', 'Esta cita no está compartida contigo.');
  }
}

exports.responderCitaPropietario = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { profesionalUid, citaId, respuesta } = request.data || {};
  if (!profesionalUid || !citaId || !['confirmar', 'rechazar'].includes(respuesta)) {
    throw new HttpsError('invalid-argument', 'Faltan datos.');
  }

  const ref = db.collection('profesionales').doc(profesionalUid).collection('citas').doc(citaId);
  const cita = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new HttpsError('not-found', 'La cita no existe.');
    const c = snap.data();
    if (!c.compartida || !c.casaId || !c.elementoId || !c.registroId) {
      throw new HttpsError('permission-denied', 'Esta cita no está compartida contigo.');
    }
    if (!(await esMiembroCasa(c.casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');
    await comprobarCitaDelProfesionalDelTrabajo(tx, c, profesionalUid);
    const estadoActual = c.estado || 'confirmada';
    if (estadoActual !== 'pendienteConfirmacion') throw new HttpsError('failed-precondition', 'Esta cita ya se respondió.');
    const nuevoEstado = respuesta === 'confirmar' ? 'confirmada' : 'rechazada';
    tx.update(ref, { estado: nuevoEstado });
    // Historial/notificación se registran aquí mismo, con el uid real de
    // quien responde -- el trigger onCitaEscrita (más abajo) no sabría
    // atribuir esta escritura al propietario (solo conoce profesionalUid,
    // el dueño de la ruta), así que atribuiría mal el evento si se dejara
    // en sus manos.
    registrarHistorial(registroRef(c.casaId, c.elementoId, c.registroId), {
      tx, actorUid: uid, entidad: 'cita', entidadId: citaId, accion: nuevoEstado,
    });
    return c;
  });

  await crearNotificacion(profesionalUid,
    respuesta === 'confirmar' ? 'cita_confirmada' : 'cita_rechazada',
    respuesta === 'confirmar' ? 'Cita confirmada' : 'Cita rechazada',
    `El propietario ha ${respuesta === 'confirmar' ? 'confirmado' : 'rechazado'} la visita para "${cita.registroTitulo || ''}".`,
    { casaId: cita.casaId, elementoId: cita.elementoId, registroId: cita.registroId });

  return { ok: true };
});

exports.proponerOtraFechaCita = onCall({ region: REGION }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
  const uid = request.auth.uid;
  const { profesionalUid, citaId, fecha, horaFin } = request.data || {};
  if (!profesionalUid || !citaId || !fecha) throw new HttpsError('invalid-argument', 'Faltan datos.');
  // Instante absoluto (ISO con zona o milisegundos); un ISO sin zona de una
  // app antigua se lee como hora de España (auditoría 2026-12-21, B2).
  const fechaDate = parsearInstanteCita(fecha);
  if (!fechaDate) throw new HttpsError('invalid-argument', 'Fecha inválida.');
  let horaFinDate = null;
  if (horaFin) {
    horaFinDate = parsearInstanteCita(horaFin);
    if (!horaFinDate) throw new HttpsError('invalid-argument', 'Hora de fin inválida.');
  }

  const ref = db.collection('profesionales').doc(profesionalUid).collection('citas').doc(citaId);
  const cita = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new HttpsError('not-found', 'La cita no existe.');
    const c = snap.data();
    if (!c.compartida || !c.casaId || !c.elementoId || !c.registroId) {
      throw new HttpsError('permission-denied', 'Esta cita no está compartida contigo.');
    }
    if (!(await esMiembroCasa(c.casaId, uid))) throw new HttpsError('permission-denied', 'No perteneces a esa casa.');
    await comprobarCitaDelProfesionalDelTrabajo(tx, c, profesionalUid);
    const estadoActual = c.estado || 'confirmada';
    if (estadoActual !== 'pendienteConfirmacion') throw new HttpsError('failed-precondition', 'Esta cita ya se respondió, o ya hay una contrapropuesta esperando respuesta.');
    tx.update(ref, {
      estado: 'contrapropuestaPropietario',
      fechaPropuesta: Timestamp.fromDate(fechaDate),
      horaFinPropuesta: horaFinDate ? Timestamp.fromDate(horaFinDate) : FieldValue.delete(),
    });
    registrarHistorial(registroRef(c.casaId, c.elementoId, c.registroId), {
      tx, actorUid: uid, entidad: 'cita', entidadId: citaId, accion: 'contrapropuesta',
    });
    return c;
  });

  await crearNotificacion(profesionalUid, 'cita_contrapropuesta', 'Propuesta de nueva fecha',
    `El propietario ha propuesto otra fecha para la visita de "${cita.registroTitulo || ''}".`,
    { casaId: cita.casaId, elementoId: cita.elementoId, registroId: cita.registroId });

  return { ok: true };
});

exports.onCitaEscrita = onDocumentWritten(
  { region: REGION, document: 'profesionales/{profesionalUid}/citas/{citaId}' },
  async (event) => {
    const { profesionalUid, citaId } = event.params;
    const before = event.data?.before?.exists ? event.data.before.data() : null;
    const after = event.data?.after?.exists ? event.data.after.data() : null;

    const enlazaTrabajo = (c) => c && c.casaId && c.elementoId && c.registroId;
    const compartidaAntes = before?.compartida === true && enlazaTrabajo(before);
    const compartidaAhora = after?.compartida === true && enlazaTrabajo(after);
    if (!compartidaAntes && !compartidaAhora) return; // nunca fue visible para el propietario

    // Prioridad sobre el resto de comprobaciones de más abajo: el
    // profesional respondiendo a la contrapropuesta del propietario
    // (CitaService.responderContrapropuesta, escritura directa) también
    // cambia fecha/horaFin si acepta -- sin esta comprobación primero, se
    // etiquetaría igual que un simple 'modificada' en vez de reflejar que
    // fue una respuesta a la contrapropuesta. Las transiciones que SÍ
    // arrancan en pendienteConfirmacion (el propietario confirma/rechaza/
    // contrapropone) no se detectan aquí -- esas las registra cada Cloud
    // Function (responderCitaPropietario/proponerOtraFechaCita) ella
    // misma, porque solo ellas conocen el uid real de quien actuó; este
    // trigger solo conoce profesionalUid (el dueño de la ruta), así que
    // atribuiría mal el evento si intentara reportarlas también.
    let accion;
    const estadoAntes = before?.estado || 'confirmada';
    const estadoAhora = after?.estado || 'confirmada';
    const mismaFechaYTitulo = (a, b) => a && b
      && (a.fecha?.toMillis?.() ?? null) === (b.fecha?.toMillis?.() ?? null)
      && (a.horaFin?.toMillis?.() ?? null) === (b.horaFin?.toMillis?.() ?? null)
      && a.titulo === b.titulo;
    if (compartidaAntes && compartidaAhora && estadoAntes === 'contrapropuestaPropietario' && estadoAhora === 'confirmada') {
      accion = 'confirmada';
    } else if (compartidaAntes && compartidaAhora && estadoAntes === 'contrapropuestaPropietario' && estadoAhora === 'pendienteConfirmacion'
        && mismaFechaYTitulo(before, after)) {
      // MB-04 (QA 2027-01-01): solo es «no ha aceptado tu propuesta» si el
      // profesional no ha cambiado la fecha ni el título; si los cambia
      // (editor de Pro), es una cita modificada y el cliente debe ver la
      // fecha nueva (rama de abajo).
      accion = 'contrapropuestaRechazada';
    } else if (!compartidaAntes && compartidaAhora) accion = 'creada';
    else if (compartidaAntes && !compartidaAhora) accion = 'cancelada';
    else {
      // Las dos versiones estaban compartidas -- solo es un evento nuevo si
      // cambió algo que el propietario ya vio (fecha/hora/título), nunca por
      // marcar completada o editar la descripción interna.
      const fechaAntes = before.fecha?.toMillis?.() ?? null;
      const fechaAhora = after.fecha?.toMillis?.() ?? null;
      const horaFinAntes = before.horaFin?.toMillis?.() ?? null;
      const horaFinAhora = after.horaFin?.toMillis?.() ?? null;
      if (fechaAntes === fechaAhora && horaFinAntes === horaFinAhora && before.titulo === after.titulo) {
        return;
      }
      accion = 'modificada';
    }

    const datos = compartidaAhora ? after : before;
    const regRef = registroRef(datos.casaId, datos.elementoId, datos.registroId);
    // M6 (auditoría Firebase 2027-01-01): la agenda es de escritura libre
    // para su dueño, así que cualquiera podía crear una cita con los ids de
    // una casa ajena y mandar avisos (con su texto) e historial a esa casa.
    // Solo actúa si quien escribe es el profesional asignado a ese trabajo.
    // También corta si el trabajo o la vivienda ya no existen (MB-14/M3: al
    // descompartir citas de una vivienda borrada no se recrea nada).
    const regSnap = await regRef.get();
    if (!regSnap.exists || regSnap.data().profesionalUid !== profesionalUid) return;
    const actorNombre = await nombreActorProfesional(profesionalUid);
    await registrarHistorial(regRef, {
      actorUid: profesionalUid, actorNombre, entidad: 'cita', entidadId: citaId, accion,
    });

    const casaSnap = await db.collection('casas').doc(datos.casaId).get();
    const fechaTexto = accion !== 'cancelada' && after?.fecha
      ? formatearFechaCita(after.fecha.toDate())
      : null;
    const mensaje = mensajeCitaCompartida(accion, datos.registroTitulo, fechaTexto);
    const tipoNotificacion = {
      creada: 'cita_creada',
      modificada: 'cita_modificada',
      cancelada: 'cita_cancelada',
      // B1 (auditoría Firebase 2027-01-01): cita_confirmada es ya el aviso
      // AL PROFESIONAL (el cliente confirma); cuando es el profesional quien
      // acepta la contrapropuesta, el aviso a la casa lleva tipo propio para
      // que notificacion.dart no lo clasifique como de Pro.
      confirmada: 'cita_contrapropuesta_aceptada',
      contrapropuestaRechazada: 'cita_contrapropuesta_rechazada',
    }[accion];
    for (const memberUid of casaSnap.data()?.members || []) {
      await crearNotificacion(memberUid, tipoNotificacion, 'Visita programada', mensaje,
        { casaId: datos.casaId, elementoId: datos.elementoId, registroId: datos.registroId });
    }
  }
);

function mensajeCitaCompartida(accion, registroTitulo, fechaTexto) {
  if (accion === 'cancelada') return `Se ha cancelado la visita programada para "${registroTitulo}".`;
  if (accion === 'modificada') return `La visita para "${registroTitulo}" ahora es el ${fechaTexto}.`;
  if (accion === 'confirmada') return `El profesional ha aceptado tu propuesta: la visita para "${registroTitulo}" es el ${fechaTexto}.`;
  if (accion === 'contrapropuestaRechazada') return `El profesional no ha aceptado tu propuesta de fecha para "${registroTitulo}". Revisa la pestaña Cita.`;
  return `Visita programada para "${registroTitulo}" el ${fechaTexto}.`;
}

// =============================================================================
// RECORDATORIOS PROGRAMADOS (noviembre 2026, "avisos inteligentes"). Primera
// Cloud Function de este proyecto disparada por reloj (Cloud Scheduler) en
// vez de por una acción de usuario o una escritura -- hasta ahora no existía
// ninguna infraestructura de este tipo. Cada sub-tarea es "auto-sanadora":
// si el dato deja de cumplir la condición (se respondió el presupuesto, se
// canceló la cita) sencillamente deja de aparecer en la siguiente consulta,
// sin que haga falta ningún job de cancelación aparte. La deduplicación usa
// un marcador en el propio documento -- nunca se manda el mismo aviso dos
// veces para el mismo dato, y cambiar ese dato (p.ej. la fecha de una cita)
// invalida el marcador anterior sin ningún paso manual.
//
// LIMITACIÓN DECLARADA (sección 16/informe final): esta sesión no despliega
// Cloud Functions, así que esto solo se ha podido probar invocando
// enviarRecordatoriosParaTests() directamente contra el emulador con una
// fecha inyectada -- nunca contra el paso real del tiempo ni el scheduler
// real de Cloud Scheduler. La fiabilidad en producción exige desplegar y
// vigilar los primeros ciclos reales, igual que ya está pendiente con las
// claves APNs de FCM.
// =============================================================================
const VENTANA_RECORDATORIO_CITA_MIN = 120;
const DIAS_PRESUPUESTO_SIN_RESPUESTA = 3;

async function recordarCitasProximas(ahoraMs) {
  const limite = Timestamp.fromMillis(ahoraMs + VENTANA_RECORDATORIO_CITA_MIN * 60 * 1000);
  const snap = await db.collectionGroup('citas')
    .where('compartida', '==', true)
    .where('fecha', '>=', Timestamp.fromMillis(ahoraMs))
    .where('fecha', '<=', limite)
    .get();
  for (const d of snap.docs) {
    const cita = d.data();
    if (!cita.casaId || !cita.elementoId || !cita.registroId) continue;
    // MB-03 (QA 2027-01-01): nada de «visita en breve» de una cita que el
    // cliente rechazó o que ya está hecha.
    if (cita.estado === 'rechazada' || cita.completada === true) continue;
    const marcaFecha = cita.fecha.toMillis();
    if (cita.recordatorioEnviadoPara === marcaFecha) continue;
    const profesionalUid = d.ref.parent.parent.id;
    // M6: solo citas del profesional asignado a ese trabajo.
    const regSnap = await registroRef(cita.casaId, cita.elementoId, cita.registroId).get();
    if (!regSnap.exists || regSnap.data().profesionalUid !== profesionalUid) continue;
    await d.ref.update({ recordatorioEnviadoPara: marcaFecha });

    // Con la fecha aún sin confirmar se dice (MB-03).
    const sinConfirmar = cita.estado === 'pendienteConfirmacion' || cita.estado === 'contrapropuestaPropietario';
    const coletilla = sinConfirmar ? ' La fecha aún no está confirmada.' : '';
    const casaSnap = await db.collection('casas').doc(cita.casaId).get();
    for (const memberUid of casaSnap.data()?.members || []) {
      await crearNotificacion(memberUid, 'recordatorio_cita_cliente',
        'Visita próxima', `Tienes una visita programada para "${cita.registroTitulo || 'tu vivienda'}" en breve.${coletilla}`,
        { casaId: cita.casaId, elementoId: cita.elementoId, registroId: cita.registroId });
    }
    await crearNotificacion(profesionalUid, 'recordatorio_cita_profesional',
      'Visita próxima', `Tienes una visita programada para "${cita.registroTitulo || 'un trabajo'}" en breve.${coletilla}`,
      { casaId: cita.casaId, elementoId: cita.elementoId, registroId: cita.registroId });
  }
}

// Citas propias del propietario (CEO, 2027-01-02): las que apunta él mismo
// en un trabajo sin profesional de Repara (casas/{cid}/citas, propia ==
// true). Mismo aviso, misma ventana y misma deduplicación que las citas del
// profesional; solo avisa a los miembros de la casa. La casa sale de la
// RUTA (nunca del campo casaId) y el trabajo tiene que seguir existiendo.
async function recordarCitasPropias(ahoraMs) {
  const limite = Timestamp.fromMillis(ahoraMs + VENTANA_RECORDATORIO_CITA_MIN * 60 * 1000);
  const snap = await db.collectionGroup('citas')
    .where('propia', '==', true)
    .where('fecha', '>=', Timestamp.fromMillis(ahoraMs))
    .where('fecha', '<=', limite)
    .get();
  for (const d of snap.docs) {
    const cita = d.data();
    const casaRef = d.ref.parent.parent;
    if (!casaRef || casaRef.parent.id !== 'casas') continue;
    if (cita.completada === true) continue;
    if (!cita.elementoId || !cita.registroId) continue;
    const marcaFecha = cita.fecha.toMillis();
    if (cita.recordatorioEnviadoPara === marcaFecha) continue;
    const casaId = casaRef.id;
    const regSnap = await registroRef(casaId, cita.elementoId, cita.registroId).get();
    if (!regSnap.exists) continue;
    await d.ref.update({ recordatorioEnviadoPara: marcaFecha });

    const trabajo = cita.registroTitulo || regSnap.data().titulo || 'tu vivienda';
    const nota = typeof cita.titulo === 'string' ? cita.titulo.trim() : '';
    const cuerpo = `Tienes una cita para "${trabajo}" en breve.${nota ? ` ${nota}` : ''}`;
    const casaSnap = await casaRef.get();
    for (const memberUid of casaSnap.data()?.members || []) {
      await crearNotificacion(memberUid, 'recordatorio_cita_cliente', 'Cita próxima', cuerpo,
        { casaId, elementoId: cita.elementoId, registroId: cita.registroId });
    }
  }
}

async function recordarPresupuestosSinRespuesta(ahoraMs) {
  const limite = Timestamp.fromMillis(ahoraMs - DIAS_PRESUPUESTO_SIN_RESPUESTA * 24 * 60 * 60 * 1000);
  const snap = await db.collectionGroup('presupuestos')
    .where('estado', '==', 'enviado')
    .where('fechaEnvio', '<=', limite)
    .get();
  for (const d of snap.docs) {
    const p = d.data();
    if (p.recordatorioSinRespuestaEnviado === true) continue;
    await d.ref.update({ recordatorioSinRespuestaEnviado: true });

    // Ruta: casas/{cid}/elementos/{eid}/registros/{rid}/presupuestos/{pid}.
    // Cada .parent sube un nivel (doc -> su colección -> el doc padre de esa
    // colección); subir dos niveles desde el propio documento da su padre.
    const regRefObj = d.ref.parent.parent; // registros/{rid}
    const registroSnap = await regRefObj.get();
    if (!registroSnap.exists) continue;
    const elementoRefObj = regRefObj.parent.parent; // elementos/{eid}
    const casaRefObj = elementoRefObj.parent.parent; // casas/{cid}
    const casaId = casaRefObj.id;
    const elementoId = elementoRefObj.id;
    const casaSnap = await db.collection('casas').doc(casaId).get();
    for (const memberUid of casaSnap.data()?.members || []) {
      await crearNotificacion(memberUid, 'presupuesto_sin_respuesta',
        'Presupuesto pendiente', `Todavía no has respondido al presupuesto de "${registroSnap.data().titulo}".`,
        { casaId, elementoId, registroId: regRefObj.id, presupuestoId: d.id });
    }
  }
}

const MS_DIA = 24 * 60 * 60 * 1000;

// Ventana de la consulta acotada a propósito, igual en garantías y
// mantenimiento (sistema de notificaciones activas, noviembre 2026): una
// garantía o revisión que ya estaba muy atrasada ANTES de desplegar esto no
// debe generar de golpe un aviso retroactivo de "ha caducado hace meses" --
// solo se avisa de lo que entra en la ventana a partir de ahora.
async function recordarGarantiasProximas(ahoraMs) {
  const snap = await db.collectionGroup('elementos')
    .where('garantiaHasta', '>=', Timestamp.fromMillis(ahoraMs - MS_DIA))
    .where('garantiaHasta', '<=', Timestamp.fromMillis(ahoraMs + 31 * MS_DIA))
    .get();
  for (const d of snap.docs) {
    const el = d.data();
    if (el.archivado === true) continue; // conserva su historial, pero ya no es "activo"
    const diasRestantes = Math.floor((el.garantiaHasta.toMillis() - ahoraMs) / MS_DIA);
    const umbral = diasRestantes <= 0 ? 0 : diasRestantes <= 7 ? 7 : 30;

    // Dedupe por el propio documento: si la fecha no coincide con la del
    // último aviso, se trata como si nunca se hubiera avisado (la garantía
    // cambió -- se autoinvalida solo, sin ningún paso manual). Si coincide,
    // solo se avisa de un umbral MÁS cercano al vencimiento que el último.
    const fechaMarcada = el.avisoGarantiaFecha?.isEqual?.(el.garantiaHasta);
    if (fechaMarcada && el.avisoGarantiaUmbral <= umbral) continue;
    await d.ref.update({ avisoGarantiaFecha: el.garantiaHasta, avisoGarantiaUmbral: umbral });

    const casaId = d.ref.parent.parent.id;
    const elementoId = d.id;
    const nombre = el.nombre || 'Un elemento';
    const cuerpo = umbral === 0
      ? `La garantía de "${nombre}" caduca hoy.`
      : `La garantía de "${nombre}" caduca en ${umbral} días.`;
    const casaSnap = await db.collection('casas').doc(casaId).get();
    for (const memberUid of casaSnap.data()?.members || []) {
      await crearNotificacion(memberUid, 'garantia_proxima_vencer', 'Garantía próxima a caducar', cuerpo,
        { casaId, elementoId });
    }
  }
}

async function recordarMantenimientoPendiente(ahoraMs) {
  const snap = await db.collectionGroup('elementos')
    .where('proximoMantenimiento', '>=', Timestamp.fromMillis(ahoraMs - 14 * MS_DIA))
    .where('proximoMantenimiento', '<=', Timestamp.fromMillis(ahoraMs + 8 * MS_DIA))
    .get();
  for (const d of snap.docs) {
    const el = d.data();
    if (el.archivado === true) continue;
    const diasRestantes = Math.floor((el.proximoMantenimiento.toMillis() - ahoraMs) / MS_DIA);
    // -1 = vencida y sigue pendiente, 0 = hoy, 7 = próxima.
    const umbral = diasRestantes <= -1 ? -1 : diasRestantes <= 0 ? 0 : 7;

    const fechaMarcada = el.avisoMantenimientoFecha?.isEqual?.(el.proximoMantenimiento);
    if (fechaMarcada && el.avisoMantenimientoUmbral <= umbral) continue;
    await d.ref.update({ avisoMantenimientoFecha: el.proximoMantenimiento, avisoMantenimientoUmbral: umbral });

    const casaId = d.ref.parent.parent.id;
    const elementoId = d.id;
    const nombre = el.nombre || 'Un elemento';
    // «Terminar trabajo» de Pro (CEO, 2026-12-10): si esta revisión la
    // recomendó un profesional (y el propietario no ha cambiado la fecha
    // después), se dice quién -- la pantalla que abre el aviso (ficha del
    // elemento) tiene el botón para llamarle o escribirle por WhatsApp.
    const recomendadaPor = el.revisionRecomendadaPor?.fecha?.isEqual?.(el.proximoMantenimiento)
      ? (typeof el.revisionRecomendadaPor.nombre === 'string' ? el.revisionRecomendadaPor.nombre.trim() : '')
      : '';
    const base = umbral === -1
      ? `La revisión de "${nombre}" está pendiente desde hace días.`
      : umbral === 0
        ? `Toca revisar el mantenimiento de "${nombre}".`
        : `El mantenimiento de "${nombre}" está próximo.`;
    const cuerpo = recomendadaPor ? `${base} Te la recomendó ${recomendadaPor}.` : base;
    const casaSnap = await db.collection('casas').doc(casaId).get();
    for (const memberUid of casaSnap.data()?.members || []) {
      await crearNotificacion(memberUid, 'mantenimiento_pendiente', 'Mantenimiento pendiente', cuerpo,
        { casaId, elementoId });
    }
  }
}

// Limpieza semanal de las cuentas borradas fuera de la app (p. ej. desde la
// consola de Firebase), 2026-12-26: los datos de la cuenta que no viven en
// una vivienda se borran igual que con eliminarCuenta. Sustituye al
// trigger v1 de Auth onDelete (Gen1 no admite el runtime nodejs24). Busca
// los uid de esas colecciones que ya no existen en Authentication
// (getUsers en lotes de 100) y limpia como mucho 200 por ejecución. Nunca
// toca viviendas (ver limpieza_cuentas.js).
exports.limpiezaCuentasBorradas = onSchedule(
  { region: REGION, schedule: 'every sunday 04:00', timeZone: 'Europe/Madrid' },
  async () => {
    const { revisados, limpiados } = await limpiezaCuentas.limpiarCuentasHuerfanas(
      { db, auth: getAuth(), bucket: getStorage().bucket(), FieldValue },
      { maxCuentas: 200 },
    );
    console.log(`limpiezaCuentasBorradas: ${revisados} cuentas revisadas, ${limpiados.length} limpiadas`);
  },
);

exports.enviarRecordatorios = onSchedule({ region: REGION, schedule: 'every 30 minutes' }, async () => {
  const ahoraMs = Date.now();
  await Promise.all([
    recordarCitasProximas(ahoraMs),
    // Sin el índice (propia, fecha) desplegado, la consulta falla: que no
    // tumbe el resto de recordatorios.
    recordarCitasPropias(ahoraMs).catch((e) => console.error('recordarCitasPropias', e)),
    recordarPresupuestosSinRespuesta(ahoraMs),
    recordarGarantiasProximas(ahoraMs),
    recordarMantenimientoPendiente(ahoraMs),
  ]);
});

// Punto de entrada de solo test (ver limitación declarada arriba) -- nunca
// se expone como Cloud Function propia, solo lo llaman directamente los
// tests de functions-tests/ contra el emulador con un ahoraMs inyectado,
// para no depender del paso real del tiempo.
exports._enviarRecordatoriosParaTests = async (ahoraMs) => {
  await Promise.all([
    recordarCitasProximas(ahoraMs),
    // Sin el índice (propia, fecha) desplegado, la consulta falla: que no
    // tumbe el resto de recordatorios.
    recordarCitasPropias(ahoraMs).catch((e) => console.error('recordarCitasPropias', e)),
    recordarPresupuestosSinRespuesta(ahoraMs),
    recordarGarantiasProximas(ahoraMs),
    recordarMantenimientoPendiente(ahoraMs),
  ]);
};

// =============================================================================
// 3. CLASIFICAR DOCUMENTO CON IA
// Recibe una o varias páginas (base64, imagen o PDF) de una factura/
// presupuesto/garantía y devuelve una sugerencia estructurada de datos.
// NUNCA escribe directamente en Firestore -- el cliente siempre pide
// confirmación al propietario antes de guardar nada (sección 61 del spec:
// la IA ayuda, nunca decide sola).
// =============================================================================
const TIPOS_MEDIA_VALIDOS = ['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'application/pdf'];

exports.classifyDocument = onCall(
  { region: REGION, secrets: [_anthropicKey], timeoutSeconds: 60 },
  async (request) => {
    if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
    // Trazas de diagnóstico (noviembre 2026): varias llamadas reales no
    // dejaban NINGÚN log -- ni éxito, ni error, ni siquiera el aviso de
    // timeout de 45s contra Anthropic -- lo que apunta a que el cuelgue
    // puede estar ANTES del fetch (p.ej. la transacción de
    // verificarYRegistrarUsoIA). Estas líneas, fuera de cualquier catch,
    // se ven pase lo que pase y acotan en qué paso se queda.
    console.log('classifyDocument: invocado');

    // [paginas] es la forma nueva (varias páginas de un mismo documento);
    // se mantiene el nombre antiguo imageBase64/mediaType como fallback para
    // no romper si algo sigue llamando a la forma vieja.
    const { paginas, imageBase64, mediaType, elementosDisponibles, contactosDisponibles } = request.data || {};
    const listaPaginas = Array.isArray(paginas) && paginas.length
        ? paginas
        : (typeof imageBase64 === 'string' && imageBase64 ? [{ data: imageBase64, mediaType: mediaType || 'image/jpeg' }] : []);

    if (!listaPaginas.length) {
      throw new HttpsError('invalid-argument', 'Falta el documento a analizar.');
    }
    if (listaPaginas.length > 10) {
      throw new HttpsError('invalid-argument', 'Demasiadas páginas en un mismo documento (máximo 10).');
    }
    for (const p of listaPaginas) {
      if (typeof p.data !== 'string' || !p.data) {
        throw new HttpsError('invalid-argument', 'Página de documento inválida.');
      }
      if (!TIPOS_MEDIA_VALIDOS.includes(p.mediaType)) {
        throw new HttpsError('invalid-argument', `Formato no admitido: ${p.mediaType}`);
      }
    }
    console.log(`classifyDocument: validando uso diario (${listaPaginas.length} página/s)`);
    await verificarYRegistrarUsoIA(request.auth.uid);
    console.log('classifyDocument: uso diario OK, preparando llamada a Anthropic');

    // Nombres de elementos existentes en la casa para que la IA pueda
    // sugerir con cuál se relaciona el documento, sin inventar uno que no
    // existe -- el cliente decide si acepta la sugerencia o elige otro/crea
    // uno nuevo. Ya no hay un "trabajo" por separado que sugerir (octubre
    // 2026, fusión Elemento/Trabajo): un servicio contratado es ahora
    // también un elemento.
    const listaElementos = Array.isArray(elementosDisponibles) ? elementosDisponibles.slice(0, 50) : [];

    // Integración de Contactos en el escaneo documental (CEO, noviembre
    // 2026): solo nombres, nunca teléfono/especialidad/notas -- la IA solo
    // necesita el nombre para poder reconocer, con pequeñas diferencias de
    // escritura, si el proveedor que lee en el documento es uno de los
    // contactos ya guardados. El cliente decide si confirma la sugerencia,
    // elige otro contacto o mantiene el proveedor como texto libre.
    const listaContactos = Array.isArray(contactosDisponibles) ? contactosDisponibles.slice(0, 50) : [];

    const apiKey = clavesAnthropicLimpia();
    if (!apiKey) throw new HttpsError('internal', 'API key no configurada en el servidor.');

    const systemPrompt = `Eres un asistente que extrae información de documentos del hogar (facturas, presupuestos, garantías, manuales, contratos) a partir de una o varias fotos/páginas escaneadas del MISMO documento.
Devuelve EXCLUSIVAMENTE un objeto JSON con esta forma exacta, sin texto adicional ni markdown:
{
  "tipo": "factura|presupuesto|garantia|manual|contrato|otro",
  "fecha": "YYYY-MM-DD o null",
  "fechaVencimiento": "YYYY-MM-DD o null",
  "proveedor": "nombre del profesional o empresa emisora, o null",
  "nifCif": "identificador fiscal del emisor, o null",
  "numeroReferencia": "número de factura/presupuesto, o null",
  "importe": numero total o null,
  "baseImponible": numero o null,
  "impuestos": numero (importe de impuestos, no porcentaje) o null,
  "moneda": "EUR u otra, o null",
  "descripcionTrabajo": "descripción breve del servicio/reparación en 1-2 frases, o null",
  "garantiaTexto": "texto literal sobre garantía si aparece, o null",
  "observaciones": "cualquier detalle relevante que no encaje en los campos anteriores, o null",
  "elementoSugerido": "uno de los nombres EXACTOS de la lista de elementos, o null",
  "elementoNuevo": {"nombre": "nombre corto del aparato o producto, p. ej. Altavoz", "marca": "marca o null", "modelo": "modelo o null"} o null,
  "proveedorSugerido": "uno de los nombres EXACTOS de la lista de contactos, o null",
  "confianza": "alta|media|baja",
  "titulo": "título breve (máximo 8 palabras) del trabajo o del cambio que describe el documento, o null",
  "descripcion": "resumen en 1-3 frases de lo que se presupuesta, se cambia o se factura, o null",
  "notas": "condiciones o notas del documento (validez, plazos, forma de pago, exclusiones), o null",
  "lineas": [{"descripcion": "texto de la partida", "cantidad": numero, "precioUnitario": numero SIN IVA, "ivaPorcentaje": 0|4|10|21 o null}] o null,
  "garantiaMeses": numero entero de meses de garantía que ofrece el emisor sobre su trabajo, o null,
  "revisionMeses": numero entero de meses hasta la próxima revisión o mantenimiento que recomienda el documento, o null
}
Reglas estrictas:
- Nunca inventes un dato que no puedas leer en el documento: si no se ve o no aparece, usa null.
- "importe" es el total final del documento, no un subtotal.
- La fecha es la del documento (emisión/factura), nunca la de hoy.
- "elementoSugerido" debe ser EXACTAMENTE uno de los nombres de la lista de abajo, o null si ninguno encaja -- nunca inventes un nombre nuevo aquí.
- "elementoNuevo" solo si el documento es una factura, ticket, garantía o manual de un aparato, mueble o producto concreto que NO está en la lista de elementos: su nombre corto en español (p. ej. "Altavoz", "Lavadora"), y marca y modelo solo si se leen. Si el documento no describe un producto concreto (luz, agua, seguro, contrato, un servicio sin aparato) o el producto ya está en la lista (entonces va en "elementoSugerido"), "elementoNuevo" es null.
- "proveedorSugerido" debe ser EXACTAMENTE uno de los nombres de la lista de contactos de abajo, o null si ninguno encaja razonablemente o la lista está vacía -- nunca inventes un nombre nuevo aquí. Tolera diferencias pequeñas de mayúsculas, espacios o errores de OCR entre el "proveedor" que extraes del documento y el nombre del contacto, pero si dudas entre varios contactos o el parecido es solo superficial, usa null en vez de arriesgar una coincidencia equivocada -- "proveedor" (el texto libre) nunca depende de este campo, ya lo rellenas igual.
- "confianza" baja significa que la imagen es difícil de leer o el documento es ambiguo.
- "garantiaMeses" y "revisionMeses" solo si el documento los dice expresamente (p. ej. "garantía de 2 años" = 24, "revisión anual" = 12); si no aparecen, null.
- "lineas" solo si el documento enumera partidas con su precio (máximo 50, en el orden del documento). "precioUnitario" es el precio de UNA unidad sin IVA; si solo aparece el importe de la partida, cantidad 1 y ese importe. "ivaPorcentaje" solo si el documento lo indica (0, 4, 10 o 21); si no, null. Si el documento solo trae un total sin partidas, "lineas" es null -- nunca repartas el total en partidas inventadas.
Elementos existentes en esta casa: ${listaElementos.length ? listaElementos.join(', ') : '(ninguno todavía)'}
Contactos ya guardados en esta casa: ${listaContactos.length ? listaContactos.join(', ') : '(ninguno todavía)'}`;

    const contenido = listaPaginas.map((p) => ({
      type: p.mediaType === 'application/pdf' ? 'document' : 'image',
      source: { type: 'base64', media_type: p.mediaType, data: p.data },
    }));
    contenido.push({
      type: 'text',
      text: listaPaginas.length > 1
          ? `Estas ${listaPaginas.length} imágenes son páginas del MISMO documento. Analízalas juntas y devuelve solo el JSON pedido.`
          : 'Analiza este documento y devuelve solo el JSON pedido.',
    });

    console.log('classifyDocument: llamando a fetch() contra Anthropic');
    let res;
    try {
      res = await fetch('https://api.anthropic.com/v1/messages', {
        method: 'POST',
        headers: {
          'x-api-key': apiKey,
          'anthropic-version': '2023-06-01',
          'content-type': 'application/json',
        },
        body: JSON.stringify({
          model: 'claude-haiku-4-5-20251001',
          // 3072 (antes 1536): con las partidas de un presupuesto largo la
          // respuesta crece, y un JSON cortado a medias no se puede parsear
          // (se perdería TODA la sugerencia, no solo las líneas).
          max_tokens: 3072,
          system: systemPrompt,
          messages: [{ role: 'user', content: contenido }],
        }),
        // fetch() no tiene timeout propio -- sin esto, si la conexión a
        // Anthropic se cuelga (sin error, sin respuesta), la función se
        // queda esperando hasta el límite de la propia Cloud Function
        // (timeoutSeconds: 60) sin que este catch llegue a ejecutarse ni a
        // dejar ningún log (confirmado en producción, noviembre 2026: una
        // llamada sin ningún rastro de fin ni siquiera 75s después). 45s
        // deja margen bajo esos 60s para que SÍ se registre el motivo real.
        signal: AbortSignal.timeout(45_000),
      });
    } catch (e) {
      const esTimeout = e.name === 'TimeoutError' || e.name === 'AbortError';
      console.error(
        `classifyDocument fetch error (timeout=${esTimeout}):`,
        esTimeout ? e.name : e
      );
      throw new HttpsError(
        'unavailable',
        esTimeout
          ? 'El servicio de IA tardó demasiado en responder. Puedes rellenar los datos a mano.'
          : 'No se pudo contactar con el servicio de IA.'
      );
    }
    console.log(`classifyDocument: respuesta de Anthropic recibida, status=${res.status}`);

    if (!res.ok) {
      const body = await res.text().catch(() => '');
      // Nunca se registra el contenido del documento -- solo el estado del
      // fallo, para no dejar datos de facturas de usuarios en los logs.
      console.error(`classifyDocument Anthropic error ${res.status}:`, body.slice(0, 300));
      throw new HttpsError('internal', `Error del servicio de IA: ${res.status}`);
    }

    const data = await res.json();
    const textoRespuesta = data.content?.[0]?.text || '{}';
    const parsed = _parsearJsonDeRespuestaIA(textoRespuesta);
    // Solo se sanean los campos nuevos (lineas/titulo/descripcion/notas,
    // garantiaMeses/revisionMeses);
    // el resto llega igual que siempre (ver sugerencia_documento.js).
    if (parsed) {
      return { ok: true, sugerencia: sanearSugerenciaDocumento(parsed, { elementos: listaElementos }) };
    }

    // Si el modelo no devuelve JSON válido, no se revienta la función -- el
    // cliente cae al flujo de clasificación manual (ver estadoIA en
    // lib/models/documento.dart). Nunca se afirma que el documento se
    // procesó correctamente cuando esto pasa. Se registra stop_reason y
    // longitud (nunca el contenido) para poder diagnosticar sin exponer
    // datos de la factura del usuario en los logs.
    console.error(
      `classifyDocument: respuesta no parseable como JSON (stop_reason=${data.stop_reason}, longitud=${textoRespuesta.length})`
    );
    return { ok: true, sugerencia: null };
  }
);

// Claude a veces no devuelve JSON puro pese a que el prompt lo exige
// explícitamente: lo envuelve en un bloque ```json...``` de markdown, o le
// antepone una frase ("No he podido leer bien la fecha, pero esto es lo que
// veo:") cuando el documento es difícil de leer. Se intenta en orden: JSON
// directo, JSON sin el fence de markdown, y por último el primer objeto
// balanceado `{...}` dentro del texto -- null si ninguno parsea.
function _parsearJsonDeRespuestaIA(texto) {
  const candidatos = [texto.trim()];

  const fence = texto.trim().match(/^```(?:json)?\s*([\s\S]*?)\s*```$/);
  if (fence) candidatos.push(fence[1].trim());

  const inicio = texto.indexOf('{');
  const fin = texto.lastIndexOf('}');
  if (inicio !== -1 && fin > inicio) candidatos.push(texto.slice(inicio, fin + 1));

  for (const candidato of candidatos) {
    try {
      return JSON.parse(candidato);
    } catch (e) {
      // se prueba el siguiente candidato
    }
  }
  return null;
}

// =============================================================================
// 4. SUGERIR INTERVALO DE MANTENIMIENTO (calendario autogenerado por tipo de
// elemento, para no depender de que el propietario se acuerde solo). La IA
// solo SUGIERE un número de meses típico para ese tipo de aparato; el
// propietario lo ve y puede cambiarlo o dejarlo en blanco antes de guardar,
// igual que con classifyDocument -- nunca escribe nada directamente.
// =============================================================================
exports.sugerirIntervaloMantenimiento = onCall(
  { region: REGION, secrets: [_anthropicKey], timeoutSeconds: 30 },
  async (request) => {
    if (!request.auth) throw new HttpsError('unauthenticated', 'Debes estar autenticado.');
    const { nombre, marca, modelo } = request.data || {};
    if (typeof nombre !== 'string' || !nombre.trim()) {
      throw new HttpsError('invalid-argument', 'Falta el nombre del elemento.');
    }
    // Tope de longitud (auditoría de seguridad, octubre 2026): sin esto, un
    // texto enorme en nombre/marca/modelo infla el coste de la llamada a
    // Anthropic sin ningún límite.
    if (nombre.length > 200 || (marca && String(marca).length > 200) || (modelo && String(modelo).length > 200)) {
      throw new HttpsError('invalid-argument', 'Texto demasiado largo.');
    }
    await verificarYRegistrarUsoIA(request.auth.uid);

    const apiKey = clavesAnthropicLimpia();
    if (!apiKey) throw new HttpsError('internal', 'API key no configurada en el servidor.');

    const systemPrompt = `Eres un asistente que sugiere cada cuántos meses conviene revisar o hacer mantenimiento a un aparato o instalación del hogar, a partir de su nombre, marca y modelo.
Devuelve EXCLUSIVAMENTE un objeto JSON con esta forma exacta, sin texto adicional ni markdown:
{
  "intervaloMeses": numero entero entre 1 y 60, o null,
  "motivo": "una frase breve en español explicando por qué ese intervalo, o por qué no aplica"
}
Reglas estrictas:
- Usa el intervalo típico recomendado habitualmente para ese TIPO de aparato (p.ej. caldera de gas ~12 meses, aire acondicionado ~12 meses, extintor ~12 meses, termo eléctrico ~24 meses, filtro de agua ~6 meses).
- Si el nombre no corresponde a nada con mantenimiento periódico conocido (p.ej. una mesa, un sofá, una lámpara decorativa), devuelve intervaloMeses: null y explica brevemente por qué en "motivo".
- Nunca afirmes conocer el manual exacto de ese modelo concreto -- da siempre el intervalo típico general para ese tipo de aparato, nunca un dato inventado como si viniera del fabricante exacto.`;

    const detalle = [
      `Nombre: ${nombre.trim()}`,
      marca ? `Marca: ${String(marca).trim()}` : null,
      modelo ? `Modelo: ${String(modelo).trim()}` : null,
    ].filter(Boolean).join('\n');

    let res;
    try {
      res = await fetch('https://api.anthropic.com/v1/messages', {
        method: 'POST',
        headers: {
          'x-api-key': apiKey,
          'anthropic-version': '2023-06-01',
          'content-type': 'application/json',
        },
        body: JSON.stringify({
          model: 'claude-haiku-4-5-20251001',
          max_tokens: 300,
          system: systemPrompt,
          messages: [{ role: 'user', content: detalle }],
        }),
      });
    } catch (e) {
      console.error('sugerirIntervaloMantenimiento fetch error:', e);
      throw new HttpsError('unavailable', 'No se pudo contactar con el servicio de IA.');
    }

    if (!res.ok) {
      const body = await res.text().catch(() => '');
      console.error(`sugerirIntervaloMantenimiento Anthropic error ${res.status}:`, body.slice(0, 300));
      throw new HttpsError('internal', `Error del servicio de IA: ${res.status}`);
    }

    const data = await res.json();
    const textoRespuesta = data.content?.[0]?.text || '{}';
    try {
      const parsed = JSON.parse(textoRespuesta);
      const bruto = Number(parsed.intervaloMeses);
      const intervalo = Number.isFinite(bruto) ? Math.max(1, Math.min(60, Math.round(bruto))) : null;
      return { ok: true, intervaloMeses: intervalo, motivo: typeof parsed.motivo === 'string' ? parsed.motivo : null };
    } catch (e) {
      console.error('sugerirIntervaloMantenimiento: respuesta no parseable como JSON');
      return { ok: true, intervaloMeses: null, motivo: null };
    }
  }
);
