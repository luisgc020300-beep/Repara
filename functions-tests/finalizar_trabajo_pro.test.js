// functions-tests/finalizar_trabajo_pro.test.js
//
// finalizarTrabajoPro («Terminar trabajo» de Pro, CEO 2026-12-10) contra el
// Emulator Suite real -- ver helpers.js. Comprueba permisos, el modelo de
// dos pasos (pendienteConfirmacion), lo que se guarda en el registro y que
// en el elemento la garantía solo se alarga y la revisión solo se adelanta.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { db, crearUsuario, llamar, sembrarRegistro, leerRegistro, leerHistorial, leerNotificaciones } = require('./helpers');

function elementoDoc(casaId, elementoId) {
  return db.collection('casas').doc(casaId).collection('elementos').doc(elementoId);
}

function hoyMadridIso() {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Madrid', year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date());
}

async function escenario({ estado = 'enCurso', elemento = {} } = {}) {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const ids = await sembrarRegistro({ ownerUid: owner.uid, estado, profesionalUid: pro.uid });
  await db.collection('profesionales').doc(pro.uid).set({ nombreComercial: 'Fontanería Pérez', telefono: '600111222' });
  if (Object.keys(elemento).length) await elementoDoc(ids.casaId, ids.elementoId).set(elemento, { merge: true });
  return { owner, pro, ...ids };
}

test('finalizarTrabajoPro: solo el profesional asignado puede finalizar', async () => {
  const { owner, casaId, elementoId, registroId } = await escenario();
  const otro = await crearUsuario();
  for (const u of [owner, otro]) {
    const { error } = await llamar('finalizarTrabajoPro', u.idToken, { casaId, elementoId, registroId, garantiaMeses: 12 });
    assert.equal(error?.status, 'PERMISSION_DENIED');
  }
  const r = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(r.estado, 'enCurso');
});

test('finalizarTrabajoPro: sin tocar nada queda pendiente de confirmar, sin garantía ni revisión', async () => {
  const { pro, owner, casaId, elementoId, registroId } = await escenario();
  const { error } = await llamar('finalizarTrabajoPro', pro.idToken, { casaId, elementoId, registroId });
  assert.equal(error, undefined);

  const r = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(r.estado, 'pendienteConfirmacion');
  assert.equal(r.estadoPrevioAPendiente, 'enCurso');
  assert.equal(r.garantiaMeses, 0);
  assert.equal(r.revisionMeses, 0);
  assert.equal(r.garantiaHasta, undefined);
  assert.equal(r.proximaRevision, null);
  assert.deepEqual(r.fotosFinalizacion, []);

  const el = (await elementoDoc(casaId, elementoId).get()).data();
  assert.equal(el.garantiaHasta, undefined);
  assert.equal(el.proximoMantenimiento, undefined);

  const notifs = await leerNotificaciones(owner.uid);
  assert.ok(notifs.some((n) => n.tipo === 'trabajo_pendiente_confirmacion'));
});

test('finalizarTrabajoPro: guarda la garantía declarada en el registro y en el elemento', async () => {
  const { pro, casaId, elementoId, registroId } = await escenario();
  const { error, result } = await llamar('finalizarTrabajoPro', pro.idToken, {
    casaId, elementoId, registroId, garantiaMeses: 12, garantiaAlcance: '  Cambio de grifo ', revisionMeses: 6, fechaFin: hoyMadridIso(),
  });
  assert.equal(error, undefined);

  const r = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(r.garantiaMeses, 12);
  assert.equal(r.garantiaAlcance, 'Cambio de grifo');
  assert.equal(r.revisionMeses, 6);
  assert.equal(r.garantiaHasta.toMillis(), result.garantiaHasta);
  assert.equal(r.proximaRevision.toMillis(), result.proximaRevision);
  // El teléfono de la ficha privada del profesional nunca se copia (CEO,
  // 2026-12-10, decisión 4).
  assert.deepEqual(r.garantiaDeclaradaPor, { uid: pro.uid, nombre: 'Fontanería Pérez' });

  const el = (await elementoDoc(casaId, elementoId).get()).data();
  assert.equal(el.garantiaHasta.toMillis(), result.garantiaHasta);
  assert.equal(el.garantiaDeclaradaPor.nombre, 'Fontanería Pérez');
  assert.equal(el.garantiaDeclaradaPor.registroId, registroId);
  assert.equal(el.garantiaDeclaradaPor.hasta.toMillis(), result.garantiaHasta);
  assert.equal(el.proximoMantenimiento.toMillis(), result.proximaRevision);
  assert.equal(el.revisionRecomendadaPor.telefono, undefined);
  assert.equal(el.garantiaDeclaradaPor.telefono, undefined);
  assert.equal(el.intervaloMantenimientoMeses, 6);

  const historial = await leerHistorial(casaId, elementoId, registroId);
  const h = historial.find((e) => e.accion === 'pendienteConfirmacion');
  assert.equal(h.actorNombre, 'Fontanería Pérez');
  assert.match(h.motivo, /Garantía de 12 meses sobre Cambio de grifo/);
});

test('finalizarTrabajoPro: no acorta una garantía más larga ni retrasa una revisión más cercana del elemento', async () => {
  const lejos = Date.now() + 5 * 365 * 24 * 3600 * 1000;
  const pronto = Date.now() + 20 * 24 * 3600 * 1000;
  const { Timestamp } = require('firebase-admin/firestore');
  const { pro, casaId, elementoId, registroId } = await escenario({
    elemento: { garantiaHasta: Timestamp.fromMillis(lejos), proximoMantenimiento: Timestamp.fromMillis(pronto), intervaloMantenimientoMeses: 24 },
  });
  const { error } = await llamar('finalizarTrabajoPro', pro.idToken, { casaId, elementoId, registroId, garantiaMeses: 12, revisionMeses: 12 });
  assert.equal(error, undefined);

  const el = (await elementoDoc(casaId, elementoId).get()).data();
  assert.equal(el.garantiaHasta.toMillis(), lejos);
  assert.equal(el.proximoMantenimiento.toMillis(), pronto);
  assert.equal(el.intervaloMantenimientoMeses, 24);
  assert.equal(el.garantiaDeclaradaPor, undefined);
});

test('finalizarTrabajoPro: valida meses, fecha y fotos', async () => {
  const { pro, casaId, elementoId, registroId } = await escenario();
  for (const extra of [
    { garantiaMeses: 121 }, { garantiaMeses: -1 }, { garantiaMeses: 1.5 }, { revisionMeses: 'mucho' },
    { fechaFin: '2010-01-01' }, { fechaFin: 'ayer' },
    { fotos: ['https://evil.example/x.jpg?alt=media'] },
    { fotos: [1, 2, 3, 4] },
  ]) {
    const { error } = await llamar('finalizarTrabajoPro', pro.idToken, { casaId, elementoId, registroId, ...extra });
    assert.equal(error?.status, 'INVALID_ARGUMENT', JSON.stringify(extra));
  }
  const r = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(r.estado, 'enCurso');
});

test('finalizarTrabajoPro: acepta fotos de la carpeta del registro', async () => {
  const { pro, casaId, elementoId, registroId } = await escenario();
  const ruta = encodeURIComponent(`casas/${casaId}/documentos/porRegistro/${elementoId}/${registroId}/1_fin.jpg`);
  const url = `https://firebasestorage.googleapis.com/v0/b/repara-test.appspot.com/o/${ruta}?alt=media&token=t`;
  const { error } = await llamar('finalizarTrabajoPro', pro.idToken, { casaId, elementoId, registroId, fotos: [url] });
  assert.equal(error, undefined);
  const r = await leerRegistro(casaId, elementoId, registroId);
  assert.deepEqual(r.fotosFinalizacion, [url]);
});

test('finalizarTrabajoPro: no se puede finalizar dos veces', async () => {
  const { pro, casaId, elementoId, registroId } = await escenario();
  await llamar('finalizarTrabajoPro', pro.idToken, { casaId, elementoId, registroId });
  const { error } = await llamar('finalizarTrabajoPro', pro.idToken, { casaId, elementoId, registroId });
  assert.equal(error?.status, 'FAILED_PRECONDITION');
});

test('finalizarTrabajoPro: el propietario sigue confirmando como siempre', async () => {
  const { pro, owner, casaId, elementoId, registroId } = await escenario();
  await llamar('finalizarTrabajoPro', pro.idToken, { casaId, elementoId, registroId, garantiaMeses: 24 });
  const { error } = await llamar('finalizarTrabajoPropietario', owner.idToken, { casaId, elementoId, registroId });
  assert.equal(error, undefined);
  const r = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(r.estado, 'terminado');
  assert.equal(r.garantiaMeses, 24);
});

// Rechazo de la finalización (CEO, 2026-12-10, decisión 5): la garantía y la
// revisión se escriben en el elemento al DECLARAR (no al confirmar), así que
// rechazar tiene que devolver el elemento a como estaba.
test('rechazar la finalización devuelve el elemento a como estaba antes de la declaración', async () => {
  const { Timestamp } = require('firebase-admin/firestore');
  const garantiaVieja = Date.now() + 30 * 24 * 3600 * 1000;
  const revisionVencida = Date.now() - 10 * 24 * 3600 * 1000;
  const otraDeclaracion = { uid: 'otro', nombre: 'Clima Sur', registroId: 'rx', hasta: Timestamp.fromMillis(garantiaVieja) };
  const { pro, owner, casaId, elementoId, registroId } = await escenario({
    elemento: {
      garantiaHasta: Timestamp.fromMillis(garantiaVieja),
      garantiaDeclaradaPor: otraDeclaracion,
      proximoMantenimiento: Timestamp.fromMillis(revisionVencida),
    },
  });
  await llamar('finalizarTrabajoPro', pro.idToken, { casaId, elementoId, registroId, garantiaMeses: 24, revisionMeses: 6 });
  let el = (await elementoDoc(casaId, elementoId).get()).data();
  assert.equal(el.garantiaDeclaradaPor.registroId, registroId);
  assert.equal(el.intervaloMantenimientoMeses, 6);

  const { error } = await llamar('rechazarFinalizacionProfesional', owner.idToken, { casaId, elementoId, registroId });
  assert.equal(error, undefined);

  el = (await elementoDoc(casaId, elementoId).get()).data();
  assert.equal(el.garantiaHasta.toMillis(), garantiaVieja);
  assert.equal(el.garantiaDeclaradaPor.registroId, 'rx');
  assert.equal(el.proximoMantenimiento.toMillis(), revisionVencida);
  assert.equal(el.revisionRecomendadaPor, undefined);
  assert.equal(el.intervaloMantenimientoMeses, undefined);

  const r = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(r.estado, 'enCurso');
  assert.equal(r.garantiaMeses, undefined);
  assert.equal(r.garantiaHasta, undefined);
  assert.equal(r.proximaRevision, undefined);
  assert.equal(r.garantiaDeclaradaPor, undefined);
  assert.equal(r.deshacerFinalizacion, undefined);
});

test('rechazar sin nada previo en el elemento lo deja vacío', async () => {
  const { pro, owner, casaId, elementoId, registroId } = await escenario();
  await llamar('finalizarTrabajoPro', pro.idToken, { casaId, elementoId, registroId, garantiaMeses: 12, revisionMeses: 12 });
  await llamar('rechazarFinalizacionProfesional', owner.idToken, { casaId, elementoId, registroId });
  const el = (await elementoDoc(casaId, elementoId).get()).data();
  assert.equal(el.garantiaHasta, undefined);
  assert.equal(el.garantiaDeclaradaPor, undefined);
  assert.equal(el.proximoMantenimiento, undefined);
  assert.equal(el.revisionRecomendadaPor, undefined);
  assert.equal(el.intervaloMantenimientoMeses, undefined);
});

test('rechazar no toca lo que el propietario cambió a mano después de la declaración', async () => {
  const { Timestamp } = require('firebase-admin/firestore');
  const { pro, owner, casaId, elementoId, registroId } = await escenario();
  await llamar('finalizarTrabajoPro', pro.idToken, { casaId, elementoId, registroId, garantiaMeses: 12, revisionMeses: 12 });
  const aMano = Date.now() + 100 * 24 * 3600 * 1000;
  await elementoDoc(casaId, elementoId).update({
    garantiaHasta: Timestamp.fromMillis(aMano), proximoMantenimiento: Timestamp.fromMillis(aMano), intervaloMantenimientoMeses: 3,
  });
  await llamar('rechazarFinalizacionProfesional', owner.idToken, { casaId, elementoId, registroId });
  const el = (await elementoDoc(casaId, elementoId).get()).data();
  assert.equal(el.garantiaHasta.toMillis(), aMano);
  assert.equal(el.proximoMantenimiento.toMillis(), aMano);
  assert.equal(el.intervaloMantenimientoMeses, 3);
});

test('confirmar deja la declaración en el elemento y limpia la copia para deshacer', async () => {
  const { pro, owner, casaId, elementoId, registroId } = await escenario();
  const { result } = await llamar('finalizarTrabajoPro', pro.idToken, { casaId, elementoId, registroId, garantiaMeses: 12 });
  await llamar('finalizarTrabajoPropietario', owner.idToken, { casaId, elementoId, registroId });
  const el = (await elementoDoc(casaId, elementoId).get()).data();
  assert.equal(el.garantiaHasta.toMillis(), result.garantiaHasta);
  const r = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(r.deshacerFinalizacion, undefined);
});
