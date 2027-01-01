// functions-tests/matriz_relacion_citas_avisos.test.js
//
// Auditoría QA 2027-01-01, parte B: citas, avisos y valoraciones.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
  db, admin, crearUsuario, llamar, idUnico, sembrarRegistro, leerNotificaciones, esperarA,
} = require('./helpers');
const { _enviarRecordatoriosParaTests } = require('../functions/index.js');

const { Timestamp } = admin.firestore;
const dormir = (ms) => new Promise((r) => setTimeout(r, ms));

async function ok(nombre, usuario, datos) {
  const r = await llamar(nombre, usuario.idToken, datos);
  assert.equal(r.error, undefined, `${nombre}: ${JSON.stringify(r.error)}`);
  return r.result;
}

// Los tipos que REPARA Pro enseña en su campana y su lista, leídos del propio
// código Dart (packages/repara_core/lib/notificacion.dart).
function tiposParaProfesional() {
  const dart = fs.readFileSync(path.resolve(__dirname, '..', 'packages/repara_core/lib/notificacion.dart'), 'utf8');
  const bloque = dart.match(/const _tiposParaProfesional = \{([\s\S]*?)\};/)[1]
    .split('\n').filter((l) => !l.trim().startsWith('//')).join('\n');
  return new Set([...bloque.matchAll(/'([a-z_]+)'/g)].map((m) => m[1]));
}

async function escenario() {
  const owner = await crearUsuario();
  const miembro = await crearUsuario();
  const pro = await crearUsuario();
  const ids = await sembrarRegistro({ ownerUid: owner.uid, profesionalUid: pro.uid });
  await db.collection('casas').doc(ids.casaId).update({ members: [owner.uid, miembro.uid] });
  return { owner, miembro, pro, ids };
}

async function crearCita(pro, ids, extra = {}) {
  const ref = db.collection('profesionales').doc(pro.uid).collection('citas').doc(idUnico('cita'));
  await ref.set({
    titulo: 'Visita', fecha: Timestamp.fromMillis(Date.now() + 5 * 86400000), todoElDia: false,
    compartida: true, completada: false, estado: 'pendienteConfirmacion',
    registroTitulo: 'Registro de prueba', ...ids, ...extra,
  });
  return ref;
}

const avisoTipo = (uid, tipo) => esperarA(async () => (await leerNotificaciones(uid)).find((n) => n.tipo === tipo));

// FALLO conocido: B1 (auditoría Firebase 2027-01-01)
for (const [accion, tipo] of [['confirmar', 'cita_confirmada'], ['rechazar', 'cita_rechazada'], ['contraproponer', 'cita_contrapropuesta']]) {
  test(`B1: Pro ve en su campana la respuesta del cliente a una cita (${accion})`, async () => {
    const { owner, pro, ids } = await escenario();
    const ref = await crearCita(pro, ids);
    const base = { profesionalUid: pro.uid, citaId: ref.id };
    if (accion === 'contraproponer') {
      await ok('proponerOtraFechaCita', owner, { ...base, fecha: new Date(Date.now() + 6 * 86400000).toISOString() });
    } else {
      await ok('responderCitaPropietario', owner, { ...base, respuesta: accion });
    }
    const n = await avisoTipo(pro.uid, tipo);
    assert.ok(tiposParaProfesional().has(n.tipo), `«${n.tipo}» no está en _tiposParaProfesional: Pro no lo ve`);
  });
}

test('resto de avisos que recibe Pro salen en su lista', async () => {
  const lista = tiposParaProfesional();
  for (const tipo of [
    'invitacion_recibida', 'invitacion_hogar_aceptada', 'invitacion_hogar_rechazada',
    'presupuesto_aceptado', 'presupuesto_rechazado', 'cambio_alcance_aprobado', 'cambio_alcance_rechazado',
    'pago_registrado', 'trabajo_saldo_actualizado_profesional', 'trabajo_finalizacion_rechazada',
    'trabajo_finalizado_profesional', 'documento_anadido_profesional', 'recordatorio_cita_profesional',
  ]) assert.ok(lista.has(tipo), tipo);
});

test('responder una cita: extraños, otro profesional y el propio Pro no; otro miembro sí y solo una vez', async () => {
  const { miembro, pro, ids } = await escenario();
  const extrano = await crearUsuario();
  const ref = await crearCita(pro, ids);
  const base = { profesionalUid: pro.uid, citaId: ref.id };
  const fecha = new Date(Date.now() + 86400000).toISOString();
  for (const u of [extrano, pro]) {
    assert.equal((await llamar('responderCitaPropietario', u.idToken, { ...base, respuesta: 'confirmar' })).error?.status, 'PERMISSION_DENIED');
    assert.equal((await llamar('proponerOtraFechaCita', u.idToken, { ...base, fecha })).error?.status, 'PERMISSION_DENIED');
  }
  await ok('responderCitaPropietario', miembro, { ...base, respuesta: 'confirmar' });
  assert.equal((await llamar('proponerOtraFechaCita', miembro.idToken, { ...base, fecha })).error?.status, 'FAILED_PRECONDITION');
});

test('cita privada: el cliente no puede responderla', async () => {
  const { owner, pro, ids } = await escenario();
  const ref = await crearCita(pro, ids, { compartida: false });
  const r = await llamar('responderCitaPropietario', owner.idToken, { profesionalUid: pro.uid, citaId: ref.id, respuesta: 'confirmar' });
  assert.equal(r.error?.status, 'PERMISSION_DENIED');
});

// FALLO conocido: MB-03
test('MB-03: no hay recordatorio de una cita que el cliente ha rechazado (ni de una ya completada)', async () => {
  const { owner, pro, ids } = await escenario();
  const ahora = Date.now() + 200 * 86400000;
  const fecha = Timestamp.fromMillis(ahora + 3600000);
  await crearCita(pro, ids, { fecha, estado: 'rechazada' });
  await crearCita(pro, ids, { fecha, estado: 'confirmada', completada: true });
  await _enviarRecordatoriosParaTests(ahora);
  const n = await leerNotificaciones(owner.uid);
  assert.equal(n.filter((x) => x.tipo === 'recordatorio_cita_cliente').length, 0);
});

// FALLO conocido: MB-04
test('MB-04: si Pro edita la fecha teniendo una contrapropuesta, el cliente recibe la fecha nueva, no «no ha aceptado»', async () => {
  const { owner, pro, ids } = await escenario();
  const ref = await crearCita(pro, ids, {
    estado: 'contrapropuestaPropietario', fechaPropuesta: Timestamp.fromMillis(Date.now() + 7 * 86400000),
  });
  await avisoTipo(owner.uid, 'cita_creada');
  // Lo que escribe el editor de Pro al guardar otra fecha.
  await ref.update({ fecha: Timestamp.fromMillis(Date.now() + 9 * 86400000), estado: 'pendienteConfirmacion' });
  await esperarA(async () => (await leerNotificaciones(owner.uid)).length > 1);
  const tipos = (await leerNotificaciones(owner.uid)).map((n) => n.tipo);
  assert.ok(tipos.includes('cita_modificada'), `avisos recibidos: ${tipos}`);
});

// FALLO conocido: M6 (auditoría Firebase 2027-01-01)
test('M6: una cita escrita por quien no es el profesional del trabajo no avisa a esa casa', async () => {
  const { owner, pro, ids } = await escenario();
  const intruso = await crearUsuario();
  await crearCita(intruso, ids, { titulo: 'Falsa', registroTitulo: 'MENSAJE-INTRUSO' });
  await dormir(6000);
  await crearCita(pro, ids);
  await esperarA(async () => (await leerNotificaciones(owner.uid)).find((n) => n.cuerpo.includes('Registro de prueba')));
  const n = await leerNotificaciones(owner.uid);
  assert.equal(n.filter((x) => x.cuerpo.includes('MENSAJE-INTRUSO')).length, 0);
});

// --- Valoraciones -------------------------------------------------------

async function terminado() {
  const e = await escenario();
  await db.collection('casas').doc(e.ids.casaId).collection('elementos').doc(e.ids.elementoId)
    .collection('registros').doc(e.ids.registroId).update({ estado: 'terminado' });
  return e;
}

test('valorar: solo terminado, solo miembros, una vez por persona', async () => {
  const { owner, pro, ids } = await escenario();
  const extrano = await crearUsuario();
  const reg = db.collection('casas').doc(ids.casaId).collection('elementos').doc(ids.elementoId)
    .collection('registros').doc(ids.registroId);
  for (const estado of ['nuevo', 'enCurso', 'pendienteConfirmacion', 'pendientePago']) {
    await reg.update({ estado });
    assert.equal((await llamar('crearValoracion', owner.idToken, { ...ids, puntuacion: 5 })).error?.status, 'FAILED_PRECONDITION', estado);
  }
  await reg.update({ estado: 'terminado' });
  for (const u of [pro, extrano]) {
    assert.equal((await llamar('crearValoracion', u.idToken, { ...ids, puntuacion: 5 })).error?.status, 'PERMISSION_DENIED');
  }
  for (const puntuacion of [0, 6, 4.5, 'x', -1]) {
    assert.equal((await llamar('crearValoracion', owner.idToken, { ...ids, puntuacion })).error?.status, 'INVALID_ARGUMENT', String(puntuacion));
  }
  const dos = await Promise.all([1, 2].map(() => llamar('crearValoracion', owner.idToken, { ...ids, puntuacion: 4 })));
  assert.equal(dos.filter((r) => !r.error).length, 1);
  await esperarA(async () => (await db.collection('profesionalesPublico').doc(pro.uid).get()).data()?.numValoraciones === 1);
});

// FALLO conocido: MB-11
test('MB-11: el profesional recibe aviso de una valoración nueva', async () => {
  const { owner, pro, ids } = await terminado();
  await ok('crearValoracion', owner, { ...ids, puntuacion: 5 });
  assert.ok((await leerNotificaciones(pro.uid)).length > 0);
});

test('editar título y fecha de un trabajo terminado no cuenta dos veces en trabajosPorTipo', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const ids = await sembrarRegistro({ ownerUid: owner.uid, profesionalUid: pro.uid, estado: 'enCurso', tipo: 'averia' });
  const reg = db.collection('casas').doc(ids.casaId).collection('elementos').doc(ids.elementoId)
    .collection('registros').doc(ids.registroId);
  const pub = async () => (await db.collection('profesionalesPublico').doc(pro.uid).get()).data();
  await reg.update({ estado: 'terminado' });
  await esperarA(async () => (await pub())?.trabajosTerminados === 1);
  await reg.update({ titulo: 'Otro', fecha: Timestamp.now() });
  await dormir(4000);
  assert.equal((await pub()).trabajosTerminados, 1);
  assert.equal((await pub()).trabajosPorTipo.averia, 1);
});
