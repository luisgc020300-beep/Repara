// functions-tests/auditoria_servidor.test.js
//
// Arreglos de servidor de la auditoría QA 2027-01-01 (rama
// fix/auditoria-servidor) y las tres funciones que aprobó el CEO ese día:
// - quitarProfesionalTrabajo (quitar al profesional si aún no ha enviado
//   presupuesto),
// - salirDeCasa / quitarMiembroCasa (y eliminarCuenta después),
// - regla B-02 (cerrar anula lo pendiente) y M1, claims (M2/MB-16), D-02.
// Contra el Emulator Suite (ver helpers.js).
const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  admin, db, crearUsuario, llamar, idUnico, sembrarRegistro, crearCasa, fijarCasaIds,
  leerRegistro, leerHistorial, leerNotificaciones, esperarA,
} = require('./helpers');
const { escenario, regRef, presupuesto, cambio, leerDoc } = require('./matriz_dinero_comun');

async function ok(nombre, usuario, datos) {
  const r = await llamar(nombre, usuario.idToken, datos);
  assert.equal(r.error, undefined, `${nombre}: ${JSON.stringify(r.error)}`);
  return r.result;
}

const claimsDe = async (uid) => (await admin.auth().getUser(uid)).customClaims || {};
const leer = (ids) => leerRegistro(ids.casaId, ids.elementoId, ids.registroId);

// ---------------------------------------------------------------------------
// quitarProfesionalTrabajo
// ---------------------------------------------------------------------------

test('quitarProfesionalTrabajo: sin presupuesto enviado, un miembro quita al profesional; queda historial, aviso y sin acceso', async () => {
  const { owner, miembro, pro, ids } = await escenario({ estado: 'enCurso' });
  const borrador = await presupuesto(ids, pro, 80, { enviar: false });
  await ok('sincronizarClaims', pro, {});
  assert.ok((await claimsDe(pro.uid)).registrosProId.includes(ids.registroId));

  await ok('quitarProfesionalTrabajo', miembro, ids);

  const r = await leer(ids);
  assert.equal(r.profesionalUid, undefined);
  assert.equal(r.estado, 'enCurso');
  assert.equal((await leerDoc(ids, 'presupuestos', borrador)).estado, 'cancelado');
  const h = await leerHistorial(ids.casaId, ids.elementoId, ids.registroId);
  assert.ok(h.some((e) => e.entidad === 'registro' && e.accion === 'profesionalQuitado' && e.actorUid === miembro.uid));
  assert.ok((await leerNotificaciones(pro.uid)).some((n) => n.tipo === 'trabajo_profesional_quitado'));
  assert.equal((await claimsDe(pro.uid)).registrosProId.includes(ids.registroId), false);
  // Y el cliente puede invitar a otro.
  await ok('invitarProfesional', owner, { ...ids, telefonoProfesional: '600000010' });
});

for (const [caso, preparar] of [
  ['presupuesto enviado', async ({ ids, pro }) => presupuesto(ids, pro, 100)],
  ['presupuesto aceptado', async ({ ids, pro, owner }) => {
    const id = await presupuesto(ids, pro, 100);
    await ok('responderPresupuesto', owner, { ...ids, presupuestoId: id, aceptar: true });
  }],
]) {
  test(`quitarProfesionalTrabajo: con ${caso} no se puede`, async () => {
    const e = await escenario({ estado: 'enCurso' });
    await preparar(e);
    const r = await llamar('quitarProfesionalTrabajo', e.owner.idToken, e.ids);
    assert.equal(r.error?.status, 'FAILED_PRECONDITION');
    assert.equal(r.error?.message, 'Este profesional ya ha enviado un presupuesto');
    assert.equal((await leer(e.ids)).profesionalUid, e.pro.uid);
  });
}

test('quitarProfesionalTrabajo: un presupuesto rechazado no lo impide', async () => {
  const { owner, pro, ids } = await escenario({ estado: 'enCurso' });
  const id = await presupuesto(ids, pro, 100);
  await ok('responderPresupuesto', owner, { ...ids, presupuestoId: id, aceptar: false });
  await ok('quitarProfesionalTrabajo', owner, ids);
  assert.equal((await leer(ids)).profesionalUid, undefined);
});

test('quitarProfesionalTrabajo: ni el profesional, ni otro profesional, ni un extraño; sin profesional o cerrado, tampoco', async () => {
  const { pro, otroPro, extrano, owner, ids } = await escenario({ estado: 'enCurso' });
  for (const u of [pro, otroPro, extrano]) {
    assert.equal((await llamar('quitarProfesionalTrabajo', u.idToken, ids)).error?.status, 'PERMISSION_DENIED');
  }
  const sinPro = await escenario({ conProfesional: false });
  assert.equal((await llamar('quitarProfesionalTrabajo', sinPro.owner.idToken, sinPro.ids)).error?.status, 'FAILED_PRECONDITION');
  await regRef(ids).update({ estado: 'pendienteConfirmacion' });
  assert.equal((await llamar('quitarProfesionalTrabajo', owner.idToken, ids)).error?.status, 'FAILED_PRECONDITION');
  assert.equal((await llamar('quitarProfesionalTrabajo', owner.idToken, {})).error?.status, 'INVALID_ARGUMENT');
});

test('quitarProfesionalTrabajo: el trabajo privado de Pro deja de estar vinculado y sus citas de ese trabajo se descomparten', async () => {
  const pro = await crearUsuario();
  const owner = await crearUsuario();
  const casaId = await crearCasa({ ownerUid: owner.uid, members: [owner.uid] });
  const tp = db.collection('profesionales').doc(pro.uid).collection('trabajosPro').doc(idUnico('tp'));
  await tp.set({ clienteId: 'c1', titulo: 'Fuga', tipo: 'averia', estado: 'abierto' });
  const { invitacionId } = await ok('invitarClienteAHogar', pro, { trabajoProfesionalId: tp.id, emailCliente: owner.email });
  const { vinculo } = await ok('responderInvitacionHogar', owner, { invitacionId, aceptar: true, casaId });
  const cita = db.collection('profesionales').doc(pro.uid).collection('citas').doc(idUnico('cita'));
  await cita.set({
    titulo: 'Visita', fecha: admin.firestore.Timestamp.fromMillis(Date.now() + 86400000), compartida: true,
    casaId, elementoId: vinculo.elementoId, registroId: vinculo.registroId, estado: 'pendienteConfirmacion',
  });

  await ok('quitarProfesionalTrabajo', owner, { casaId, elementoId: vinculo.elementoId, registroId: vinculo.registroId });

  await esperarA(async () => (await tp.get()).data().vinculo == null);
  await esperarA(async () => (await cita.get()).data().compartida === false);
  await esperarA(async () => {
    const refs = (await db.collection('users').doc(pro.uid).get()).data()?.registrosProRefs || [];
    return !refs.some((r) => r.registroId === vinculo.registroId);
  });
});

// ---------------------------------------------------------------------------
// salirDeCasa / quitarMiembroCasa / eliminarCuenta
// ---------------------------------------------------------------------------

async function casaConMiembro() {
  const owner = await crearUsuario();
  const miembro = await crearUsuario();
  const casaId = await crearCasa({ ownerUid: owner.uid, members: [owner.uid, miembro.uid] });
  await fijarCasaIds(owner.uid, [casaId]);
  await fijarCasaIds(miembro.uid, [casaId]);
  await db.collection('users').doc(miembro.uid).set({ activeCasaId: casaId }, { merge: true });
  return { owner, miembro, casaId };
}

test('salirDeCasa: un miembro sale; deja de ser miembro, de tenerla en casaIds/activa y en sus claims', async () => {
  const { owner, miembro, casaId } = await casaConMiembro();
  await ok('sincronizarClaims', miembro, {});
  assert.ok((await claimsDe(miembro.uid)).casaIds.includes(casaId));

  await ok('salirDeCasa', miembro, { casaId });

  const casa = (await db.collection('casas').doc(casaId).get()).data();
  assert.deepEqual(casa.members, [owner.uid]);
  const user = (await db.collection('users').doc(miembro.uid).get()).data();
  assert.deepEqual(user.casaIds, []);
  assert.equal(user.activeCasaId, undefined);
  assert.equal((await claimsDe(miembro.uid)).casaIds.includes(casaId), false);
});

test('salirDeCasa: el propietario no puede salir; un extraño no es miembro', async () => {
  const { owner, casaId } = await casaConMiembro();
  const extrano = await crearUsuario();
  const r = await llamar('salirDeCasa', owner.idToken, { casaId });
  assert.equal(r.error?.status, 'FAILED_PRECONDITION');
  assert.equal((await llamar('salirDeCasa', extrano.idToken, { casaId })).error?.status, 'PERMISSION_DENIED');
  assert.equal((await llamar('salirDeCasa', extrano.idToken, {})).error?.status, 'INVALID_ARGUMENT');
});

test('quitarMiembroCasa: solo el propietario, nunca a sí mismo, y avisa al miembro', async () => {
  const { owner, miembro, casaId } = await casaConMiembro();
  const otro = await crearUsuario();
  assert.equal((await llamar('quitarMiembroCasa', miembro.idToken, { casaId, uid: owner.uid })).error?.status, 'PERMISSION_DENIED');
  assert.equal((await llamar('quitarMiembroCasa', owner.idToken, { casaId, uid: owner.uid })).error?.status, 'INVALID_ARGUMENT');
  assert.equal((await llamar('quitarMiembroCasa', owner.idToken, { casaId, uid: otro.uid })).error?.status, 'NOT_FOUND');

  await ok('quitarMiembroCasa', owner, { casaId, uid: miembro.uid });

  assert.deepEqual((await db.collection('casas').doc(casaId).get()).data().members, [owner.uid]);
  assert.deepEqual((await db.collection('users').doc(miembro.uid).get()).data().casaIds, []);
  assert.ok((await leerNotificaciones(miembro.uid)).some((n) => n.tipo === 'miembro_quitado_casa'));
});

test('eliminarCuenta con miembros dice qué hacer y, tras quitarlos, funciona', async () => {
  const { owner, miembro, casaId } = await casaConMiembro();
  const r = await llamar('eliminarCuenta', owner.idToken, {});
  assert.equal(r.error?.status, 'FAILED_PRECONDITION');
  assert.match(r.error.message, /Quita antes a los demás miembros/);

  await ok('quitarMiembroCasa', owner, { casaId, uid: miembro.uid });
  await ok('eliminarCuenta', owner, {});
  assert.equal((await db.collection('casas').doc(casaId).get()).exists, false);
});

// ---------------------------------------------------------------------------
// B-02 / M1: la regla de cierre
// ---------------------------------------------------------------------------

test('B-02: cerrar anula presupuestos enviados y en borrador y cambios pendientes, con historial y aviso', async () => {
  const { owner, pro, ids } = await escenario({ estado: 'enCurso' });
  const enviado = await presupuesto(ids, pro, 100);
  const borrador = await presupuesto(ids, pro, 90, { enviar: false });
  const cambioId = await cambio(ids, pro, 10);

  await ok('finalizarTrabajoPropietario', owner, ids);

  assert.equal((await leerDoc(ids, 'presupuestos', enviado)).estado, 'cancelado');
  assert.equal((await leerDoc(ids, 'presupuestos', borrador)).estado, 'cancelado');
  const c = await leerDoc(ids, 'cambiosAlcance', cambioId);
  assert.equal(c.estado, 'cancelado');
  assert.equal(c.motivoCancelacion, 'trabajo_cerrado');
  const h = await leerHistorial(ids.casaId, ids.elementoId, ids.registroId);
  const anulados = h.filter((e) => e.accion === 'cancelado');
  assert.equal(anulados.length, 3);
  assert.ok(anulados.every((e) => e.motivo === 'Anulado al cerrar el trabajo'));
  const aviso = (await leerNotificaciones(pro.uid)).find((n) => n.tipo === 'trabajo_finalizado_profesional');
  assert.match(aviso.cuerpo, /anulado/);
});

test('M1: con el trabajo pendiente de confirmar, aceptar el presupuesto fija el importe y confirmar deja pendiente de pago', async () => {
  const { owner, pro, ids } = await escenario({ estado: 'enCurso' });
  const id = await presupuesto(ids, pro, 100);
  await ok('finalizarTrabajoPro', pro, ids);
  await ok('responderPresupuesto', owner, { ...ids, presupuestoId: id, aceptar: true });
  let r = await leer(ids);
  assert.equal(r.estado, 'pendienteConfirmacion');
  assert.equal(r.presupuesto, 100);
  await ok('finalizarTrabajoPropietario', owner, ids);
  r = await leer(ids);
  assert.equal(r.estado, 'pendientePago');
  assert.equal((await leerDoc(ids, 'presupuestos', id)).estado, 'aceptado', 'lo aceptado no se anula al cerrar');
});

// ---------------------------------------------------------------------------
// Claims (M2 / MB-16) y D-02
// ---------------------------------------------------------------------------

test('claims: solo trabajos activos, con la casa del trabajo en casasPro', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const activo = await sembrarRegistro({ ownerUid: owner.uid, profesionalUid: pro.uid, estado: 'enCurso' });
  const terminado = await sembrarRegistro({ ownerUid: owner.uid, profesionalUid: pro.uid, estado: 'terminado' });
  await ok('sincronizarClaims', pro, {});
  const claims = await claimsDe(pro.uid);
  assert.deepEqual(claims.registrosProId, [activo.registroId]);
  assert.deepEqual(claims.casasPro, [activo.casaId]);
  assert.equal(claims.registrosProId.includes(terminado.registroId), false);
});

test('D-02: el segundo envío dice por qué no se puede', async () => {
  const { pro, ids } = await escenario();
  await presupuesto(ids, pro, 100);
  const otro = await presupuesto(ids, pro, 150, { enviar: false });
  const r = await llamar('enviarPresupuesto', pro.idToken, { ...ids, presupuestoId: otro });
  assert.equal(r.error?.status, 'FAILED_PRECONDITION');
  assert.match(r.error.message, /responder al presupuesto anterior/);
  assert.equal((await leerDoc(ids, 'presupuestos', otro)).estado, 'borrador');
});

test('D-01: corregir el coste de una compra terminada sin pagos no la reabre', async () => {
  const { ids } = await escenario({ conProfesional: false, estado: 'terminado', extra: { coste: 100 } });
  await regRef(ids).update({ coste: 150 });
  await new Promise((r) => setTimeout(r, 4000));
  assert.equal((await leer(ids)).estado, 'terminado');
});

test('D-01: subir el coste de un terminado con pagos lo deja pendiente de pago', async () => {
  const { owner, ids } = await escenario({ conProfesional: false, estado: 'pendientePago', extra: { coste: 100 } });
  assert.equal((await llamar('registrarPago', owner.idToken, { ...ids, importe: 100, fecha: Date.now() })).error, undefined);
  assert.equal((await leer(ids)).estado, 'terminado');
  await regRef(ids).update({ coste: 150 });
  await esperarA(async () => (await leer(ids)).estado === 'pendientePago', { timeoutMs: 8000 });
});
