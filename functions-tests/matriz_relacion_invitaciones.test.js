// functions-tests/matriz_relacion_invitaciones.test.js
//
// Auditoría QA 2027-01-01, parte B (relación Pro-Hogar sin dinero):
// invitaciones y códigos en las dos direcciones. Matriz e informe:
// estudio/ideas/repara/2027-01-01-matriz-b-relacion.md.
//
// Los tests marcados «// FALLO conocido: <id>» describen el comportamiento
// esperado y hoy deben fallar.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  db, admin, crearUsuario, llamar, idUnico, sembrarRegistro, crearCasa,
  leerRegistro, leerNotificaciones,
} = require('./helpers');

const { Timestamp } = admin.firestore;
const dormir = (ms) => new Promise((r) => setTimeout(r, ms));

async function ok(nombre, usuario, datos) {
  const r = await llamar(nombre, usuario.idToken, datos);
  assert.equal(r.error, undefined, `${nombre}: ${JSON.stringify(r.error)}`);
  return r.result;
}

async function ko(nombre, usuario, datos, status) {
  const r = await llamar(nombre, usuario.idToken, datos);
  assert.ok(r.error, `${nombre} debía fallar y ha respondido ${JSON.stringify(r.result)}`);
  if (status) assert.equal(r.error.status, status, r.error.message);
  return r.error;
}

async function trabajoPrivado(pro, extra = {}) {
  const ref = db.collection('profesionales').doc(pro.uid).collection('trabajosPro').doc(idUnico('tp'));
  await ref.set({ clienteId: 'c1', clienteNombre: 'Ana', titulo: 'Fuga fregadero', tipo: 'averia', estado: 'abierto', ...extra });
  return ref;
}

async function invitacionHogarPendiente(owner) {
  const s = await db.collection('invitacionesHogar')
    .where('propietarioUid', '==', owner.uid).where('estado', '==', 'pendiente').get();
  return s.docs[0];
}

const estadoDe = async (col, id) => (await db.collection(col).doc(id).get()).data().estado;

// --- Dirección Pro -> Hogar ------------------------------------------------

// FALLO conocido: MB-01
test('MB-01: volver a abrir «Vincular» en Pro no anula la invitación que el cliente ya canjeó («Lo decido luego»)', async () => {
  const pro = await crearUsuario();
  const owner = await crearUsuario();
  const casaId = await crearCasa({ ownerUid: owner.uid, members: [owner.uid] });
  const tp = await trabajoPrivado(pro);
  const { codigo } = await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id });
  await ok('canjearCodigoInvitacionHogar', owner, { codigo });
  const inv = await invitacionHogarPendiente(owner);

  // La hoja de Pro genera el código nada más abrirse (VincularHogarSheet.initState).
  await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id });

  assert.equal(await estadoDe('invitacionesHogar', inv.id), 'pendiente', 'la invitación del cliente se ha cancelado sola');
  await ok('responderInvitacionHogar', owner, { invitacionId: inv.id, aceptar: true, casaId });
});

// FALLO conocido: MB-01
test('MB-01b: volver a abrir «Vincular» tampoco anula la invitación enviada por correo', async () => {
  const pro = await crearUsuario();
  const owner = await crearUsuario();
  const tp = await trabajoPrivado(pro);
  const r = await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id, emailCliente: owner.email });
  await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id });
  assert.equal(await estadoDe('invitacionesHogar', r.invitacionId), 'pendiente');
});

// FALLO conocido: MB-05
test('MB-05: canjear el código avisa al profesional (sin eso no sabe que el cliente ya lo tiene)', async () => {
  const pro = await crearUsuario();
  const owner = await crearUsuario();
  const tp = await trabajoPrivado(pro);
  const { codigo } = await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id });
  await ok('canjearCodigoInvitacionHogar', owner, { codigo });
  assert.ok((await leerNotificaciones(pro.uid)).length > 0, 'el profesional no recibe ningún aviso');
});

// FALLO conocido: M-05 (QA 2027-01-01)
test('M-05: pedir el código otra vez tras editar el trabajo manda los datos nuevos', async () => {
  const pro = await crearUsuario();
  const tp = await trabajoPrivado(pro, { titulo: 'Titulo viejo' });
  const a = await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id });
  await tp.update({ titulo: 'Titulo nuevo' });
  const b = await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id });
  const doc = (await db.collection('invitacionesHogarAbiertas').doc(b.codigo).get()).data();
  assert.equal(b.codigo, a.codigo);
  assert.equal(doc.titulo, 'Titulo nuevo');
});

test('código Pro->Hogar: caducado, inexistente, propio y dos canjes a la vez', async () => {
  const pro = await crearUsuario();
  const a = await crearUsuario();
  const b = await crearUsuario();
  const tp = await trabajoPrivado(pro);
  const { codigo } = await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id });

  await ko('canjearCodigoInvitacionHogar', a, { codigo: 'ZZZZZZ' }, 'NOT_FOUND');
  await ko('canjearCodigoInvitacionHogar', a, { codigo: '' }, 'INVALID_ARGUMENT');
  await ko('canjearCodigoInvitacionHogar', pro, { codigo }, 'INVALID_ARGUMENT');

  const [x, y] = await Promise.all([
    llamar('canjearCodigoInvitacionHogar', a.idToken, { codigo }),
    llamar('canjearCodigoInvitacionHogar', b.idToken, { codigo }),
  ]);
  assert.equal([x, y].filter((r) => !r.error).length, 1, 'solo uno puede quedarse el código');

  const tp2 = await trabajoPrivado(pro);
  const c2 = await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp2.id });
  await db.collection('invitacionesHogarAbiertas').doc(c2.codigo).update({ expiraEn: Timestamp.fromMillis(Date.now() - 1000) });
  await ko('canjearCodigoInvitacionHogar', a, { codigo: c2.codigo }, 'FAILED_PRECONDITION');
});

test('responder/cancelar invitación Hogar: solo quien corresponde', async () => {
  const pro = await crearUsuario();
  const otroPro = await crearUsuario();
  const owner = await crearUsuario();
  const miembro = await crearUsuario();
  const extrano = await crearUsuario();
  const casaId = await crearCasa({ ownerUid: owner.uid, members: [owner.uid, miembro.uid] });
  const casaAjena = await crearCasa({ ownerUid: extrano.uid, members: [extrano.uid] });
  const tp = await trabajoPrivado(pro);
  const { invitacionId } = await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id, emailCliente: owner.email });

  for (const u of [miembro, extrano, pro, otroPro]) {
    await ko('responderInvitacionHogar', u, { invitacionId, aceptar: true, casaId }, 'PERMISSION_DENIED');
  }
  for (const u of [owner, miembro, extrano, otroPro]) {
    await ko('cancelarInvitacionHogar', u, { invitacionId }, 'PERMISSION_DENIED');
  }
  await ko('responderInvitacionHogar', owner, { invitacionId, aceptar: true, casaId: casaAjena }, 'PERMISSION_DENIED');

  // Habitación y elemento de otra vivienda.
  const hab = db.collection('casas').doc(casaAjena).collection('habitaciones').doc(idUnico('hab'));
  await hab.set({ nombre: 'Ajena' });
  const el = db.collection('casas').doc(casaAjena).collection('elementos').doc(idUnico('el'));
  await el.set({ nombre: 'Ajeno' });
  await ko('responderInvitacionHogar', owner, { invitacionId, aceptar: true, casaId, habitacionId: hab.id }, 'NOT_FOUND');
  await ko('responderInvitacionHogar', owner, { invitacionId, aceptar: true, casaId, elementoId: el.id }, 'NOT_FOUND');
});

// FALLO conocido: X1 (auditoría Firebase 2027-01-01)
test('X1: un trabajo recibido no puede colocarse en un elemento archivado', async () => {
  const pro = await crearUsuario();
  const owner = await crearUsuario();
  const casaId = await crearCasa({ ownerUid: owner.uid, members: [owner.uid] });
  const el = db.collection('casas').doc(casaId).collection('elementos').doc(idUnico('el'));
  await el.set({ nombre: 'Caldera vieja', archivado: true });
  const tp = await trabajoPrivado(pro);
  const { invitacionId } = await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id, emailCliente: owner.email });
  await ko('responderInvitacionHogar', owner, { invitacionId, aceptar: true, casaId, elementoId: el.id }, 'FAILED_PRECONDITION');
});

// FALLO conocido: X2 (auditoría Firebase 2027-01-01)
test('X2: el evento creado al aceptar un código lleva casaId', async () => {
  const pro = await crearUsuario();
  const owner = await crearUsuario();
  const casaId = await crearCasa({ ownerUid: owner.uid, members: [owner.uid] });
  const tp = await trabajoPrivado(pro);
  const { invitacionId } = await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id, emailCliente: owner.email });
  const { vinculo } = await ok('responderInvitacionHogar', owner, { invitacionId, aceptar: true, casaId });
  assert.equal((await leerRegistro(casaId, vinculo.elementoId, vinculo.registroId)).casaId, casaId);
});

// --- Dirección Hogar -> Pro ------------------------------------------------

test('Hogar->Pro: invitar, responder y cancelar solo quien corresponde', async () => {
  const owner = await crearUsuario();
  const miembro = await crearUsuario();
  const pro = await crearUsuario();
  const otroPro = await crearUsuario();
  const extrano = await crearUsuario();
  const ids = await sembrarRegistro({ ownerUid: owner.uid });
  await db.collection('casas').doc(ids.casaId).update({ members: [owner.uid, miembro.uid] });
  await db.collection('users').doc(pro.uid).set({ esProfesional: true }, { merge: true });

  await ko('invitarProfesional', extrano, { ...ids, emailProfesional: pro.email }, 'PERMISSION_DENIED');
  await ko('invitarProfesional', pro, { ...ids, emailProfesional: otroPro.email }, 'PERMISSION_DENIED');
  await ko('invitarProfesional', owner, { ...ids, emailProfesional: owner.email });
  const { invitacionId } = await ok('invitarProfesional', owner, { ...ids, emailProfesional: pro.email });

  for (const u of [owner, miembro, otroPro, extrano]) {
    await ko('responderInvitacion', u, { invitacionId, aceptar: true }, 'PERMISSION_DENIED');
  }
  for (const u of [miembro, pro, extrano]) {
    await ko('cancelarInvitacion', u, { invitacionId }, 'PERMISSION_DENIED');
  }
});

test('código Hogar->Pro (contacto sin la app): dos profesionales a la vez y caducado', async () => {
  const owner = await crearUsuario();
  const a = await crearUsuario();
  const b = await crearUsuario();
  const ids = await sembrarRegistro({ ownerUid: owner.uid });
  const { codigo } = await ok('invitarProfesional', owner, { ...ids, telefonoProfesional: '600000001' });
  await ko('canjearCodigoInvitacion', owner, { codigo }, 'INVALID_ARGUMENT');
  const [x, y] = await Promise.all([
    llamar('canjearCodigoInvitacion', a.idToken, { codigo }),
    llamar('canjearCodigoInvitacion', b.idToken, { codigo }),
  ]);
  assert.equal([x, y].filter((r) => !r.error).length, 1);

  const ids2 = await sembrarRegistro({ ownerUid: owner.uid });
  const c2 = await ok('invitarProfesional', owner, { ...ids2, telefonoProfesional: '600000001' });
  await db.collection('invitacionesAbiertas').doc(c2.codigo).update({ expiraEn: Timestamp.fromMillis(Date.now() - 1000) });
  await ko('canjearCodigoInvitacion', a, { codigo: c2.codigo }, 'FAILED_PRECONDITION');
});

// FALLO conocido: MB-07
test('MB-07: al generar un código para otra persona, el anterior deja de valer', async () => {
  const owner = await crearUsuario();
  const equivocado = await crearUsuario();
  const ids = await sembrarRegistro({ ownerUid: owner.uid });
  const viejo = await ok('invitarProfesional', owner, { ...ids, telefonoProfesional: '600000001' });
  await ok('invitarProfesional', owner, { ...ids, telefonoProfesional: '600000002' });
  await ko('canjearCodigoInvitacion', equivocado, { codigo: viejo.codigo }, 'FAILED_PRECONDITION');
});

// FALLO conocido: MB-13
test('MB-13: no se envía una invitación que luego no se puede aceptar (trabajo pendiente de pago)', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  await db.collection('users').doc(pro.uid).set({ esProfesional: true }, { merge: true });
  const ids = await sembrarRegistro({ ownerUid: owner.uid, estado: 'pendientePago' });
  await ko('invitarProfesional', owner, { ...ids, emailProfesional: pro.email }, 'FAILED_PRECONDITION');
});

test('con un profesional ya asignado no entra otro (ni con un código generado antes)', async () => {
  const owner = await crearUsuario();
  const a = await crearUsuario();
  const b = await crearUsuario();
  await db.collection('users').doc(a.uid).set({ esProfesional: true }, { merge: true });
  const ids = await sembrarRegistro({ ownerUid: owner.uid });
  const { codigo } = await ok('invitarProfesional', owner, { ...ids, telefonoProfesional: '600000003' });
  const { invitacionId } = await ok('invitarProfesional', owner, { ...ids, emailProfesional: a.email });
  await ok('responderInvitacion', a, { invitacionId, aceptar: true });
  await dormir(500);
  await ok('canjearCodigoInvitacion', b, { codigo });
  const s = await db.collection('invitaciones')
    .where('profesionalUid', '==', b.uid).where('estado', '==', 'pendiente').get();
  await ko('responderInvitacion', b, { invitacionId: s.docs[0].id, aceptar: true }, 'FAILED_PRECONDITION');
  assert.equal((await leerRegistro(ids.casaId, ids.elementoId, ids.registroId)).profesionalUid, a.uid);
});
