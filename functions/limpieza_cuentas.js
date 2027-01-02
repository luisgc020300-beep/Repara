// functions/limpieza_cuentas.js
//
// Limpieza de los datos de una cuenta que NO viven dentro de una vivienda
// (política de borrado de cuenta publicada el 2026-12-25:
// docs/legal/borrado-cuenta.html): perfil profesional privado y visible,
// fotos de perfil, valoraciones que escribió, invitaciones que envió,
// avisos y contadores técnicos (usoIA, intentosCodigo).
//
// - limpiarDatosDeCuenta(uid): la usa eliminarCuenta al borrar desde la app.
// - limpiarCuentasHuerfanas(): la usa la limpieza programada semanal
//   (limpiezaCuentasBorradas, index.js) para las cuentas que ya no existen
//   en Authentication -- p. ej. borradas desde la consola de Firebase. Antes
//   había un trigger v1 de Auth, pero Gen1 no admite el runtime nodejs24 del
//   proyecto (despliegue del 2026-12-26).
//
// Las dos son idempotentes y toleran que nada exista. NUNCA tocan
// viviendas: ni las propias (borrarlas a ciegas podría llevarse datos de
// otros miembros; se resuelve a mano, «Casos especiales» de la política) ni
// lo hecho como profesional en viviendas ajenas, que la política conserva.
//
// Módulo aparte, con las dependencias inyectadas (db, auth, bucket y
// FieldValue del mismo firebase-admin que db), para poder probarlo
// llamándolo directamente desde functions-tests contra los emuladores.

// Colecciones con datos de una cuenta y el campo que guarda su uid
// (null = el id del documento es el uid).
const COLECCIONES_POR_UID = [
  ['profesionales', null],
  ['profesionalesPublico', null],
  ['valoraciones', 'propietarioUid'],
  ['invitaciones', 'propietarioUid'],
  ['invitacionesAbiertas', 'propietarioUid'],
  ['invitacionesHogar', 'profesionalUid'],
  ['invitacionesHogarAbiertas', 'profesionalUid'],
  ['notificaciones', 'uid'],
  ['usoIA', 'uid'],
  ['intentosCodigo', 'uid'],
];

async function borrarEnLotesPorQuery(db, query, pageSize = 400) {
  while (true) {
    const snap = await query.limit(pageSize).get();
    if (snap.empty) return;
    const batch = db.batch();
    snap.docs.forEach((d) => batch.delete(d.ref));
    await batch.commit();
    if (snap.size < pageSize) return;
  }
}

async function limpiarDatosDeCuenta({ db, bucket, FieldValue }, uid) {
  if (!uid) return;
  // Perfil profesional privado: profesionales/{uid} con todas sus
  // subcolecciones (trabajosPro, clientesPro, citas...).
  await db.recursiveDelete(db.collection('profesionales').doc(uid));
  // Perfil profesional visible (nombre comercial, especialidad,
  // descripción, foto y valoración media).
  await db.collection('profesionalesPublico').doc(uid).delete();

  // Fotos de perfil: users/{uid}/avatar/... (Hogar) y profesionales/{uid}/foto
  // (Pro). deleteFiles por prefijo no lanza si no hay nada.
  await bucket.deleteFiles({ prefix: `users/${uid}/avatar` });
  await bucket.deleteFiles({ prefix: `profesionales/${uid}/foto` });

  // Valoraciones que escribió: se borran y se descuentan de la media del
  // profesional valorado (si su perfil visible sigue existiendo). Una
  // transacción por valoración: si se repite, la ya borrada no se descuenta
  // dos veces.
  const valoraciones = await db.collection('valoraciones').where('propietarioUid', '==', uid).get();
  for (const d of valoraciones.docs) {
    await db.runTransaction(async (tx) => {
      const val = await tx.get(d.ref);
      if (!val.exists) return;
      const { profesionalUid, puntuacion } = val.data();
      const pubRef = profesionalUid ? db.collection('profesionalesPublico').doc(profesionalUid) : null;
      const pub = pubRef ? await tx.get(pubRef) : null;
      tx.delete(d.ref);
      if (pub && pub.exists && Number.isFinite(puntuacion)) {
        tx.update(pubRef, {
          sumaPuntuaciones: FieldValue.increment(-puntuacion),
          numValoraciones: FieldValue.increment(-1),
        });
      }
    });
  }

  // Invitaciones que envió (con el email o el teléfono de la persona
  // invitada), en cualquier estado. El trabajo ya vinculado no depende de
  // la invitación: vive en el registro de la vivienda.
  await borrarEnLotesPorQuery(db, db.collection('invitaciones').where('propietarioUid', '==', uid));
  await borrarEnLotesPorQuery(db, db.collection('invitacionesAbiertas').where('propietarioUid', '==', uid));
  await borrarEnLotesPorQuery(db, db.collection('invitacionesHogar').where('profesionalUid', '==', uid));
  await borrarEnLotesPorQuery(db, db.collection('invitacionesHogarAbiertas').where('profesionalUid', '==', uid));

  // Avisos y notificaciones.
  await borrarEnLotesPorQuery(db, db.collection('notificaciones').where('uid', '==', uid));

  // Contadores técnicos de uso y seguridad.
  await borrarEnLotesPorQuery(db, db.collection('usoIA').where('uid', '==', uid));
  await borrarEnLotesPorQuery(db, db.collection('intentosCodigo').where('uid', '==', uid));

  // Compra «Fundador» (2027-01-02): la confirmación de la compra se
  // conserva por obligaciones fiscales (política de borrado de cuenta),
  // pero se desvincula de la cuenta borrada. Si la misma persona vuelve con
  // otra cuenta y restaura la compra, se le reasigna sin gastar otra plaza.
  const compras = await db.collection('comprasFundador').where('uid', '==', uid).get();
  for (const d of compras.docs) {
    await d.ref.update({ uid: null, liberadaEn: FieldValue.serverTimestamp() });
  }
}

// uids que aparecen en las colecciones de COLECCIONES_POR_UID, leyendo como
// mucho [maxDocsPorColeccion] documentos de cada una (solo el campo del uid).
async function uidsConDatos(db, maxDocsPorColeccion) {
  const uids = new Set();
  for (const [coleccion, campo] of COLECCIONES_POR_UID) {
    const base = campo ? db.collection(coleccion).select(campo) : db.collection(coleccion).select();
    let ultimo = null;
    let leidos = 0;
    while (leidos < maxDocsPorColeccion) {
      const pagina = Math.min(500, maxDocsPorColeccion - leidos);
      let q = base.orderBy('__name__').limit(pagina);
      if (ultimo) q = q.startAfter(ultimo);
      const snap = await q.get();
      if (snap.empty) break;
      for (const d of snap.docs) {
        const uid = campo ? d.get(campo) : d.id;
        if (typeof uid === 'string' && uid) uids.add(uid);
      }
      leidos += snap.size;
      ultimo = snap.docs[snap.docs.length - 1];
      if (snap.size < pagina) break;
    }
  }
  return [...uids];
}

// Limpia los datos de las cuentas que ya no existen en Authentication.
// Comprueba los uid con auth.getUsers en lotes de 100 y limpia como mucho
// [maxCuentas] cuentas por ejecución (el resto, en la siguiente).
// Devuelve { revisados, limpiados } (uids limpiados).
async function limpiarCuentasHuerfanas(
  { db, auth, bucket, FieldValue },
  { maxCuentas = 200, maxDocsPorColeccion = 5000 } = {},
) {
  const uids = await uidsConDatos(db, maxDocsPorColeccion);
  const limpiados = [];
  for (let i = 0; i < uids.length && limpiados.length < maxCuentas; i += 100) {
    const lote = uids.slice(i, i + 100);
    const { notFound } = await auth.getUsers(lote.map((uid) => ({ uid })));
    for (const id of notFound) {
      if (limpiados.length >= maxCuentas) break;
      try {
        await limpiarDatosDeCuenta({ db, bucket, FieldValue }, id.uid);
        limpiados.push(id.uid);
      } catch (e) {
        // Una cuenta que falla no frena a las demás; se reintenta la
        // semana siguiente.
        console.error('limpiarCuentasHuerfanas: fallo con', id.uid, e);
      }
    }
  }
  return { revisados: uids.length, limpiados };
}

module.exports = {
  COLECCIONES_POR_UID,
  limpiarDatosDeCuenta,
  limpiarCuentasHuerfanas,
};
