// functions-tests/matriz_relacion_bajas.test.js
//
// Auditoría QA 2027-01-01, parte B: borrados, cuentas eliminadas, claims e IA.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  db, admin, crearUsuario, llamar, idUnico, sembrarRegistro, crearCasa, fijarCasaIds,
} = require('./helpers');

const dormir = (ms) => new Promise((r) => setTimeout(r, ms));

async function ok(nombre, usuario, datos) {
  const r = await llamar(nombre, usuario.idToken, datos);
  assert.equal(r.error, undefined, `${nombre}: ${JSON.stringify(r.error)}`);
  return r.result;
}

async function vinculado() {
  const pro = await crearUsuario();
  const owner = await crearUsuario();
  const casaId = await crearCasa({ ownerUid: owner.uid, members: [owner.uid] });
  await fijarCasaIds(owner.uid, [casaId]);
  const tp = db.collection('profesionales').doc(pro.uid).collection('trabajosPro').doc(idUnico('tp'));
  await tp.set({ clienteId: 'c1', titulo: 'Fuga', tipo: 'averia', estado: 'abierto' });
  const { invitacionId } = await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id, emailCliente: owner.email });
  const { vinculo } = await ok('responderInvitacionHogar', owner, { invitacionId, aceptar: true, casaId });
  return { pro, owner, casaId, tp, vinculo };
}

// FALLO conocido: M4 / M-06 (informes 2027-01-01)
test('M4: al borrar la cuenta del cliente, el trabajo de Pro deja de estar vinculado a nada', async () => {
  const { owner, tp } = await vinculado();
  await ok('eliminarCuenta', owner, {});
  await dormir(8000);
  assert.equal((await tp.get()).data().vinculo ?? null, null);
});

// FALLO conocido: MB-14
test('MB-14: al borrar la cuenta del cliente, sus citas compartidas no quedan apuntando a una casa borrada', async () => {
  const { pro, owner, casaId, vinculo } = await vinculado();
  const cita = db.collection('profesionales').doc(pro.uid).collection('citas').doc(idUnico('cita'));
  await cita.set({
    titulo: 'Visita', fecha: admin.firestore.Timestamp.fromMillis(Date.now() + 86400000), compartida: true,
    casaId, elementoId: vinculo.elementoId, registroId: vinculo.registroId, estado: 'confirmada',
  });
  await dormir(6000);
  await ok('eliminarCuenta', owner, {});
  await dormir(8000);
  const s = await cita.get();
  assert.ok(!s.exists || s.data().compartida === false, 'la cita sigue compartida con una vivienda que no existe');
});

// FALLO conocido: M3 (auditoría Firebase 2027-01-01)
test('M3: borrar la cuenta no vuelve a crear documentos bajo la vivienda borrada', async () => {
  const { owner, casaId, vinculo } = await vinculado();
  const reg = db.collection('casas').doc(casaId).collection('elementos').doc(vinculo.elementoId)
    .collection('registros').doc(vinculo.registroId);
  await reg.collection('pagos').doc('p1').set({ importe: 50, createdBy: owner.uid });
  await dormir(6000);
  await ok('eliminarCuenta', owner, {});
  await dormir(10000);
  assert.equal((await reg.collection('historial').get()).size, 0, 'historial recreado');
  assert.equal((await db.doc(`casas/${casaId}/resumen/pendientes`).get()).exists, false, 'resumen recreado');
});

// FALLO conocido: X6 (auditoría Firebase 2027-01-01)
test('X6: si el profesional borra su cuenta, el cliente puede invitar a otro', async () => {
  const { pro, owner, casaId, vinculo } = await vinculado();
  await ok('eliminarCuenta', pro, {});
  await ok('invitarProfesional', owner, {
    casaId, elementoId: vinculo.elementoId, registroId: vinculo.registroId, telefonoProfesional: '600000004',
  });
});

test('eliminar evento/elemento con profesional: nadie; sin profesional: solo miembros', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const extrano = await crearUsuario();
  const con = await sembrarRegistro({ ownerUid: owner.uid, profesionalUid: pro.uid });
  await db.collection('casas').doc(con.casaId).collection('elementos').doc(con.elementoId)
    .collection('registros').doc(con.registroId).update({ esConProfesional: true });
  for (const u of [owner, pro, extrano]) {
    assert.ok((await llamar('eliminarRegistro', u.idToken, con)).error);
    assert.ok((await llamar('eliminarElemento', u.idToken, con)).error);
  }
  const sin = await sembrarRegistro({ ownerUid: owner.uid });
  for (const u of [pro, extrano]) {
    assert.equal((await llamar('eliminarElemento', u.idToken, sin)).error?.status, 'PERMISSION_DENIED');
  }
  await ok('eliminarElemento', owner, sin);
});

test('un miembro que no es propietario puede borrar su cuenta y la vivienda sigue', async () => {
  const owner = await crearUsuario();
  const miembro = await crearUsuario();
  const casaId = await crearCasa({ ownerUid: owner.uid, members: [owner.uid, miembro.uid] });
  await fijarCasaIds(owner.uid, [casaId]);
  await fijarCasaIds(miembro.uid, [casaId]);
  assert.equal((await llamar('eliminarCuenta', owner.idToken, {})).error?.status, 'FAILED_PRECONDITION');
  await ok('eliminarCuenta', miembro, {});
  assert.deepEqual((await db.collection('casas').doc(casaId).get()).data().members, [owner.uid]);
});

// FALLO conocido: M2 (auditoría Firebase 2027-01-01)
test('M2: un profesional con 60 trabajos puede sincronizar sus claims', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const casaId = await crearCasa({ ownerUid: owner.uid, members: [owner.uid] });
  const el = db.collection('casas').doc(casaId).collection('elementos').doc();
  await el.set({ nombre: 'E' });
  const batch = db.batch();
  for (let i = 0; i < 60; i++) {
    batch.set(el.collection('registros').doc(), { titulo: `T${i}`, estado: 'terminado', profesionalUid: pro.uid });
  }
  await batch.commit();
  await ok('sincronizarClaims', pro, {});
});

test('límite diario de IA: la llamada 31 se rechaza en escaneo y en mantenimiento', async () => {
  const u = await crearUsuario();
  const hoy = new Date().toISOString().slice(0, 10);
  await db.collection('usoIA').doc(`${u.uid}_${hoy}`).set({ uid: u.uid, fecha: hoy, llamadas: 30 });
  const a = await llamar('classifyDocument', u.idToken, { paginas: [{ data: 'aGk=', mediaType: 'image/jpeg' }] });
  assert.equal(a.error?.status, 'RESOURCE_EXHAUSTED');
  const b = await llamar('sugerirIntervaloMantenimiento', u.idToken, { nombre: 'Caldera' });
  assert.equal(b.error?.status, 'RESOURCE_EXHAUSTED');
});
