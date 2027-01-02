// functions-tests/citas_propias.test.js
//
// Citas propias del propietario (CEO, 2027-01-02): las apunta él mismo en
// un trabajo sin profesional de Repara (casas/{cid}/citas, propia: true).
// enviarRecordatorios avisa a los miembros de la casa con la misma ventana
// y la misma deduplicación que las citas del profesional; borrar el
// trabajo (o su elemento) borra también sus citas propias.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { db, crearUsuario, llamar, sembrarRegistro, leerNotificaciones } = require('./helpers');
const { _enviarRecordatoriosParaTests } = require('../functions/index.js');

function citaPropiaRef(casaId, citaId) {
  return db.collection('casas').doc(casaId).collection('citas').doc(citaId);
}

function citaPropia({ casaId, elementoId, registroId, fecha, uid, extra = {} }) {
  return {
    titulo: 'El fontanero viene a revisar',
    fecha,
    todoElDia: false,
    casaId,
    elementoId,
    registroId,
    registroTitulo: 'Fuga en el baño',
    completada: false,
    propia: true,
    creadaPor: uid,
    ...extra,
  };
}

function avisosDe(notis, casaId) {
  return notis.filter((n) => n.tipo === 'recordatorio_cita_cliente' && n.casaId === casaId);
}

test('1. una cita propia dentro de la ventana avisa a todos los miembros de la casa, con la nota', async () => {
  const owner = await crearUsuario();
  const miembro = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'enCurso' });
  await db.collection('casas').doc(casaId).update({ members: [owner.uid, miembro.uid] });
  const ahoraMs = Date.now();
  await citaPropiaRef(casaId, 'propia-1').set(citaPropia({
    casaId, elementoId, registroId, uid: owner.uid, fecha: new Date(ahoraMs + 60 * 60 * 1000),
  }));

  await _enviarRecordatoriosParaTests(ahoraMs);

  for (const uid of [owner.uid, miembro.uid]) {
    const avisos = avisosDe(await leerNotificaciones(uid), casaId);
    assert.equal(avisos.length, 1, `un aviso para ${uid}`);
    assert.match(avisos[0].cuerpo, /Fuga en el baño/);
    assert.match(avisos[0].cuerpo, /El fontanero viene a revisar/);
    assert.equal(avisos[0].registroId, registroId);
  }
});

test('2. dos pasadas no duplican el aviso; cambiar la hora permite uno nuevo', async () => {
  const owner = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'enCurso' });
  const ahoraMs = Date.now();
  await citaPropiaRef(casaId, 'propia-1').set(citaPropia({
    casaId, elementoId, registroId, uid: owner.uid, fecha: new Date(ahoraMs + 60 * 60 * 1000),
  }));

  await _enviarRecordatoriosParaTests(ahoraMs);
  await _enviarRecordatoriosParaTests(ahoraMs + 60_000);
  assert.equal(avisosDe(await leerNotificaciones(owner.uid), casaId).length, 1);

  await citaPropiaRef(casaId, 'propia-1').update({ fecha: new Date(ahoraMs + 90 * 60 * 1000) });
  await _enviarRecordatoriosParaTests(ahoraMs + 120_000);
  assert.equal(avisosDe(await leerNotificaciones(owner.uid), casaId).length, 2);
});

test('3. fuera de la ventana, completada o de un trabajo que ya no existe: sin aviso', async () => {
  const owner = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'enCurso' });
  const ahoraMs = Date.now();
  await citaPropiaRef(casaId, 'lejana').set(citaPropia({
    casaId, elementoId, registroId, uid: owner.uid, fecha: new Date(ahoraMs + 5 * 60 * 60 * 1000),
  }));
  await citaPropiaRef(casaId, 'hecha').set(citaPropia({
    casaId, elementoId, registroId, uid: owner.uid, fecha: new Date(ahoraMs + 30 * 60 * 1000),
    extra: { completada: true },
  }));
  await citaPropiaRef(casaId, 'huerfana').set(citaPropia({
    casaId, elementoId, registroId: 'no-existe', uid: owner.uid, fecha: new Date(ahoraMs + 30 * 60 * 1000),
  }));

  await _enviarRecordatoriosParaTests(ahoraMs);

  assert.equal(avisosDe(await leerNotificaciones(owner.uid), casaId).length, 0);
});

test('4. la cita de la agenda de un profesional marcada propia no avisa como si fuera de una casa', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'enCurso' });
  const ahoraMs = Date.now();
  await db.collection('profesionales').doc(pro.uid).collection('citas').doc('falsa').set(citaPropia({
    casaId, elementoId, registroId, uid: pro.uid, fecha: new Date(ahoraMs + 30 * 60 * 1000),
  }));

  await _enviarRecordatoriosParaTests(ahoraMs);

  assert.equal(avisosDe(await leerNotificaciones(owner.uid), casaId).length, 0);
});

test('5. eliminar el trabajo (simple) borra sus citas propias, no las de otros trabajos', async () => {
  const owner = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'enCurso' });
  await db.collection('casas').doc(casaId).collection('elementos').doc(elementoId)
    .collection('registros').doc(registroId).update({ esConProfesional: false });
  const fecha = new Date(Date.now() + 3 * 24 * 60 * 60 * 1000);
  await citaPropiaRef(casaId, 'de-este').set(citaPropia({ casaId, elementoId, registroId, uid: owner.uid, fecha }));
  await citaPropiaRef(casaId, 'de-otro').set(citaPropia({ casaId, elementoId, registroId: 'otro', uid: owner.uid, fecha }));

  const { error } = await llamar('eliminarRegistro', owner.idToken, { casaId, elementoId, registroId });
  assert.equal(error, undefined, JSON.stringify(error));

  assert.equal((await citaPropiaRef(casaId, 'de-este').get()).exists, false);
  assert.equal((await citaPropiaRef(casaId, 'de-otro').get()).exists, true);
});
