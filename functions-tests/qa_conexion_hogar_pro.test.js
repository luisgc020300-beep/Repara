// functions-tests/qa_conexion_hogar_pro.test.js
//
// QA 2026-12-05: flujo completo Pro -> Hogar (invitar -> aceptar ->
// presupuesto -> aprobar -> cambio de alcance -> finalizar -> pago) y los
// fallos encontrados en esa QA (ver
// ideas/repara/2026-12-05-qa-conexion-hogar-pro.md en el estudio). Cada
// test BUG-xx comprueba el comportamiento YA ARREGLADO (rama
// fix/conexion-hogar-pro): si vuelve a fallar, es una regresión real.
// GAP documenta el comportamiento actual de joinCasa con un código de
// profesional (BUG-05, se arregla en otra rama): al fusionarla, ajustar
// su aserción.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { admin, db, crearUsuario, llamar, idUnico, leerRegistro, leerNotificaciones, esperarA } = require('./helpers');

async function escenario({ presupuestoEstimado } = {}) {
  const pro = await crearUsuario();
  const propietario = await crearUsuario();
  const casaId = idUnico('casa');
  await db.collection('casas').doc(casaId).set({ nombre: 'Piso de Luis', ownerUid: propietario.uid, members: [propietario.uid] });
  const trabajoId = idUnico('trabajo-privado');
  await db.collection('profesionales').doc(pro.uid).collection('trabajosPro').doc(trabajoId).set({
    clienteId: 'cliente-1', clienteNombre: 'Luis', titulo: 'Reparación pérgola', tipo: 'reparacion', estado: 'abierto',
    ...(presupuestoEstimado != null ? { presupuestoEstimado } : {}),
  });
  const { result: inv } = await llamar('invitarClienteAHogar', pro.idToken, {
    trabajoProfesionalId: trabajoId, emailCliente: propietario.email,
  });
  const { error, result } = await llamar('responderInvitacionHogar', propietario.idToken, {
    invitacionId: inv.invitacionId, aceptar: true, casaId,
  });
  assert.equal(error, undefined);
  const v = result.vinculo;
  return { pro, propietario, casaId, trabajoId, elementoId: v.elementoId, registroId: v.registroId, invitacionId: inv.invitacionId };
}

const LINEAS = [{ descripcion: 'Mano de obra', cantidad: 1, precioUnitario: 100, ivaPorcentaje: 21 }]; // total 121

test('FLUJO: sin importe estimado, presupuesto -> aprobar -> cambio -> finalizar -> pago funciona de punta a punta', async () => {
  const e = await escenario();
  const ids = { casaId: e.casaId, elementoId: e.elementoId, registroId: e.registroId };

  const c = await llamar('crearPresupuesto', e.pro.idToken, { ...ids, lineas: LINEAS });
  assert.equal(c.error, undefined);
  assert.equal((await llamar('enviarPresupuesto', e.pro.idToken, { ...ids, presupuestoId: c.result.presupuestoId })).error, undefined);
  // el profesional no puede autoaprobarse
  const auto = await llamar('responderPresupuesto', e.pro.idToken, { ...ids, presupuestoId: c.result.presupuestoId, aceptar: true });
  assert.equal(auto.error.status, 'PERMISSION_DENIED');
  const ok = await llamar('responderPresupuesto', e.propietario.idToken, { ...ids, presupuestoId: c.result.presupuestoId, aceptar: true });
  assert.equal(ok.error, undefined);
  assert.equal((await leerRegistro(e.casaId, e.elementoId, e.registroId)).presupuesto, 121);

  const ca = await llamar('crearCambioAlcance', e.pro.idToken, { ...ids, titulo: 'Más madera', importeAdicional: 50 });
  assert.equal(ca.error, undefined);
  assert.equal((await llamar('responderCambioAlcance', e.pro.idToken, { ...ids, cambioAlcanceId: ca.result.cambioAlcanceId, aprobar: true })).error.status, 'PERMISSION_DENIED');
  assert.equal((await llamar('responderCambioAlcance', e.propietario.idToken, { ...ids, cambioAlcanceId: ca.result.cambioAlcanceId, aprobar: true })).error, undefined);
  assert.equal((await leerRegistro(e.casaId, e.elementoId, e.registroId)).presupuesto, 171);

  assert.equal((await llamar('marcarTrabajoFinalizadoProfesional', e.pro.idToken, ids)).error, undefined);
  assert.equal((await llamar('finalizarTrabajoPropietario', e.propietario.idToken, ids)).error, undefined);
  assert.equal((await leerRegistro(e.casaId, e.elementoId, e.registroId)).estado, 'pendientePago');

  assert.equal((await llamar('registrarPago', e.pro.idToken, { ...ids, importe: 171, fecha: Date.now() })).error.status, 'PERMISSION_DENIED');
  assert.equal((await llamar('registrarPago', e.propietario.idToken, { ...ids, importe: 171, fecha: Date.now() })).error, undefined);
  assert.equal((await leerRegistro(e.casaId, e.elementoId, e.registroId)).estado, 'terminado');
});

test('BUG-01 (alta): con importe estimado en el trabajo privado, el propietario puede aceptar el presupuesto formal del profesional', async () => {
  const e = await escenario({ presupuestoEstimado: 220 });
  const ids = { casaId: e.casaId, elementoId: e.elementoId, registroId: e.registroId };
  const inicial = await leerRegistro(e.casaId, e.elementoId, e.registroId);
  // El estimado es solo informativo: no es un presupuesto aceptado ni deuda.
  assert.equal(inicial.estado, 'nuevo');
  assert.equal(inicial.presupuesto, null);
  assert.equal(inicial.presupuestoEstimado, 220);

  const c = await llamar('crearPresupuesto', e.pro.idToken, { ...ids, lineas: LINEAS });
  assert.equal(c.error, undefined);
  assert.equal((await llamar('enviarPresupuesto', e.pro.idToken, { ...ids, presupuestoId: c.result.presupuestoId })).error, undefined);
  const r = await llamar('responderPresupuesto', e.propietario.idToken, { ...ids, presupuestoId: c.result.presupuestoId, aceptar: true });
  assert.equal(r.error, undefined, `aceptar falló: ${r.error && r.error.message}`);
  const final = await leerRegistro(e.casaId, e.elementoId, e.registroId);
  assert.equal(final.presupuesto, 121);
  assert.equal(final.presupuestoEstimado, 220);
});

test('BUG-02 (media): el profesional recibe aviso cuando el propietario confirma/finaliza el trabajo', async () => {
  const e = await escenario();
  const ids = { casaId: e.casaId, elementoId: e.elementoId, registroId: e.registroId };
  assert.equal((await llamar('marcarTrabajoFinalizadoProfesional', e.pro.idToken, ids)).error, undefined);
  assert.equal((await llamar('finalizarTrabajoPropietario', e.propietario.idToken, ids)).error, undefined);
  let notis = [];
  try {
    notis = await esperarA(async () => {
      const l = await leerNotificaciones(e.pro.uid);
      return l.some((n) => n.tipo === 'trabajo_finalizado_profesional') ? l : null;
    }, { timeoutMs: 4000 });
  } catch (_) {
    notis = await leerNotificaciones(e.pro.uid);
  }
  assert.ok(notis.some((n) => n.tipo === 'trabajo_finalizado_profesional'), 'el profesional no recibió ningún aviso de finalización');
});

test('BUG-06 (media-baja): la invitación directa desde Hogar avisa al profesional', async () => {
  const pro = await crearUsuario();
  const propietario = await crearUsuario();
  await db.collection('users').doc(pro.uid).set({ esProfesional: true }, { merge: true });
  const casaId = idUnico('casa');
  await db.collection('casas').doc(casaId).set({ nombre: 'Piso de Luis', ownerUid: propietario.uid, members: [propietario.uid] });
  const elementoId = idUnico('elemento');
  const registroId = idUnico('registro');
  const elementoRef = db.collection('casas').doc(casaId).collection('elementos').doc(elementoId);
  await elementoRef.set({ nombre: 'Caldera' });
  await elementoRef.collection('registros').doc(registroId).set({ titulo: 'Revisión caldera', estado: 'nuevo', esConProfesional: true });

  const r = await llamar('invitarProfesional', propietario.idToken, { casaId, elementoId, registroId, emailProfesional: pro.email });
  assert.equal(r.error, undefined, JSON.stringify(r.error));
  assert.equal(r.result.tipo, 'directa');
  const notis = await leerNotificaciones(pro.uid);
  const n = notis.find((x) => x.tipo === 'invitacion_recibida');
  assert.ok(n, 'el profesional no recibió aviso de la invitación directa');
  assert.equal(n.invitacionId, r.result.invitacionId);
  // Sin ids del registro: el profesional aún no tiene acceso a él.
  assert.equal(n.registroId, undefined);
});

test('BUG-03 (media): aceptar dos invitaciones del mismo trabajo privado no debe crear dos registros ni pisar el vínculo', async () => {
  const pro = await crearUsuario();
  const propietario = await crearUsuario();
  const casaId = idUnico('casa');
  await db.collection('casas').doc(casaId).set({ nombre: 'Casa', ownerUid: propietario.uid, members: [propietario.uid] });
  const trabajoId = idUnico('trabajo-privado');
  await db.collection('profesionales').doc(pro.uid).collection('trabajosPro').doc(trabajoId).set({
    clienteId: 'c', clienteNombre: 'Luis', titulo: 'Piscina', tipo: 'reparacion', estado: 'abierto',
  });
  // dos códigos/invitaciones sobre el mismo trabajo (el código se pierde al cerrar la hoja y se vuelve a generar)
  const a = await llamar('invitarClienteAHogar', pro.idToken, { trabajoProfesionalId: trabajoId, emailCliente: propietario.email });
  const b = await llamar('invitarClienteAHogar', pro.idToken, { trabajoProfesionalId: trabajoId, emailCliente: propietario.email });
  assert.equal(a.error, undefined);
  assert.equal(b.error, undefined);
  // Arreglo: la segunda reutiliza la pendiente en vez de crear otra.
  assert.equal(b.result.invitacionId, a.result.invitacionId);
  assert.equal(b.result.reutilizada, true);
  const r1 = await llamar('responderInvitacionHogar', propietario.idToken, { invitacionId: a.result.invitacionId, aceptar: true, casaId });
  assert.equal(r1.error, undefined);
  const r2 = await llamar('responderInvitacionHogar', propietario.idToken, { invitacionId: b.result.invitacionId, aceptar: true, casaId });
  assert.notEqual(r2.error, undefined, 'la segunda aceptación debería fallar: el trabajo ya está vinculado');
});

test('BUG-03b: con dos invitaciones vivas sobre el mismo trabajo (datos antiguos), la segunda aceptación falla y no pisa el vínculo', async () => {
  const pro = await crearUsuario();
  const propietario = await crearUsuario();
  const casaId = idUnico('casa');
  await db.collection('casas').doc(casaId).set({ nombre: 'Casa', ownerUid: propietario.uid, members: [propietario.uid] });
  const trabajoId = idUnico('trabajo-privado');
  await db.collection('profesionales').doc(pro.uid).collection('trabajosPro').doc(trabajoId).set({
    clienteId: 'c', clienteNombre: 'Luis', titulo: 'Piscina', tipo: 'reparacion', estado: 'abierto',
  });
  const a = await llamar('invitarClienteAHogar', pro.idToken, { trabajoProfesionalId: trabajoId, emailCliente: propietario.email });
  // Duplicado sembrado a mano, como los que pudo dejar la versión anterior.
  const dup = await db.collection('invitacionesHogar').add({
    ...(await db.collection('invitacionesHogar').doc(a.result.invitacionId).get()).data(),
  });
  const r1 = await llamar('responderInvitacionHogar', propietario.idToken, { invitacionId: a.result.invitacionId, aceptar: true, casaId });
  assert.equal(r1.error, undefined);
  const r2 = await llamar('responderInvitacionHogar', propietario.idToken, { invitacionId: dup.id, aceptar: true, casaId });
  assert.equal(r2.error?.status, 'FAILED_PRECONDITION');
  const trabajo = (await db.collection('profesionales').doc(pro.uid).collection('trabajosPro').doc(trabajoId).get()).data();
  assert.equal(trabajo.vinculo.registroId, r1.result.vinculo.registroId, 'el vínculo original no debe pisarse');
  assert.equal((await db.collection('invitacionesHogar').doc(dup.id).get()).data().estado, 'pendiente');
});

test('BUG-03c: invitar a otro email sobre el mismo trabajo cancela la invitación pendiente anterior', async () => {
  const pro = await crearUsuario();
  const propietario1 = await crearUsuario();
  const propietario2 = await crearUsuario();
  const trabajoId = idUnico('trabajo-privado');
  await db.collection('profesionales').doc(pro.uid).collection('trabajosPro').doc(trabajoId).set({
    clienteId: 'c', clienteNombre: 'Luis', titulo: 'Toldo', tipo: 'reparacion', estado: 'abierto',
  });
  const a = await llamar('invitarClienteAHogar', pro.idToken, { trabajoProfesionalId: trabajoId, emailCliente: propietario1.email });
  const b = await llamar('invitarClienteAHogar', pro.idToken, { trabajoProfesionalId: trabajoId, emailCliente: propietario2.email });
  assert.equal(b.error, undefined);
  assert.notEqual(b.result.invitacionId, a.result.invitacionId);
  assert.equal((await db.collection('invitacionesHogar').doc(a.result.invitacionId).get()).data().estado, 'cancelada');
  assert.equal((await db.collection('invitacionesHogar').doc(b.result.invitacionId).get()).data().estado, 'pendiente');
});

test('BUG-03d: volver a generar el código abierto de un trabajo devuelve el mismo código mientras no caduque', async () => {
  const pro = await crearUsuario();
  const trabajoId = idUnico('trabajo-privado');
  await db.collection('profesionales').doc(pro.uid).collection('trabajosPro').doc(trabajoId).set({
    clienteId: 'c', clienteNombre: 'Luis', titulo: 'Vitro', tipo: 'reparacion', estado: 'abierto',
  });
  const a = await llamar('invitarClienteAHogar', pro.idToken, { trabajoProfesionalId: trabajoId, telefonoCliente: '600000000' });
  const b = await llamar('invitarClienteAHogar', pro.idToken, { trabajoProfesionalId: trabajoId, telefonoCliente: '600000000' });
  assert.equal(a.result.tipo, 'abierta');
  assert.equal(b.result.tipo, 'abierta');
  assert.equal(b.result.codigo, a.result.codigo);
});

test('BUG-08: si el profesional borró el trabajo privado, aceptar da un error claro y cancela la invitación', async () => {
  const pro = await crearUsuario();
  const propietario = await crearUsuario();
  const casaId = idUnico('casa');
  await db.collection('casas').doc(casaId).set({ nombre: 'Casa', ownerUid: propietario.uid, members: [propietario.uid] });
  const trabajoId = idUnico('trabajo-privado');
  const trabajoRef = db.collection('profesionales').doc(pro.uid).collection('trabajosPro').doc(trabajoId);
  await trabajoRef.set({ clienteId: 'c', clienteNombre: 'Luis', titulo: 'Pérgola', tipo: 'reparacion', estado: 'abierto' });
  const a = await llamar('invitarClienteAHogar', pro.idToken, { trabajoProfesionalId: trabajoId, emailCliente: propietario.email });
  await trabajoRef.delete();
  const r = await llamar('responderInvitacionHogar', propietario.idToken, { invitacionId: a.result.invitacionId, aceptar: true, casaId });
  assert.equal(r.error?.status, 'FAILED_PRECONDITION');
  assert.match(r.error.message, /eliminado/);
  assert.equal((await db.collection('invitacionesHogar').doc(a.result.invitacionId).get()).data().estado, 'cancelada');
  const elementos = await db.collection('casas').doc(casaId).collection('elementos').get();
  assert.equal(elementos.size, 0, 'no debe crearse ningún elemento ni registro');
});

test('BUG-04 (media): tras aceptar, el custom claim registrosProId del profesional ya incluye el registro (Storage)', async () => {
  const e = await escenario();
  const u = await admin.auth().getUser(e.pro.uid);
  const claims = u.customClaims || {};
  assert.ok((claims.registrosProId || []).includes(e.registroId),
    'responderInvitacionHogar no llama a sincronizarClaimsUid(profesionalUid): el pro no accede a fotos/documentos hasta reiniciar la app');
});

test('GAP: un código de profesional (invitacionesHogarAbiertas) pasado a joinCasa da not-found y gasta un intento (onboarding de Hogar)', async () => {
  const pro = await crearUsuario();
  const nuevo = await crearUsuario();
  const trabajoId = idUnico('trabajo-privado');
  await db.collection('profesionales').doc(pro.uid).collection('trabajosPro').doc(trabajoId).set({
    clienteId: 'c', clienteNombre: 'Luis', titulo: 'X', tipo: 'otro', estado: 'abierto',
  });
  const { result } = await llamar('invitarClienteAHogar', pro.idToken, { trabajoProfesionalId: trabajoId, emailCliente: 'sin-cuenta-qa@test.local' });
  const r = await llamar('joinCasa', nuevo.idToken, { joinCode: result.codigo });
  assert.equal(r.error.status, 'NOT_FOUND');
  const hoy = new Date().toISOString().slice(0, 10);
  const intentos = await db.collection('intentosCodigo').doc(`${nuevo.uid}_joinCasa_${hoy}`).get();
  assert.equal(intentos.data().intentos, 1);
});

test('BUG-09 (baja): una rebaja que deja el presupuesto por debajo de lo pagado o en negativo se rechaza; una rebaja válida se aplica', async () => {
  const e = await escenario();
  const ids = { casaId: e.casaId, elementoId: e.elementoId, registroId: e.registroId };
  const c = await llamar('crearPresupuesto', e.pro.idToken, { ...ids, lineas: LINEAS });
  await llamar('enviarPresupuesto', e.pro.idToken, { ...ids, presupuestoId: c.result.presupuestoId });
  assert.equal((await llamar('responderPresupuesto', e.propietario.idToken, { ...ids, presupuestoId: c.result.presupuestoId, aceptar: true })).error, undefined);
  assert.equal((await llamar('registrarPago', e.propietario.idToken, { ...ids, importe: 100, fecha: Date.now() })).error, undefined);

  // Al crear: por debajo de cero, error inmediato.
  const negativo = await llamar('crearCambioAlcance', e.pro.idToken, { ...ids, titulo: 'Rebaja enorme', importeAdicional: -500 });
  assert.equal(negativo.error?.status, 'FAILED_PRECONDITION');
  // Al crear: por debajo de lo pagado (121 - 50 = 71 < 100), error inmediato.
  const bajoPagado = await llamar('crearCambioAlcance', e.pro.idToken, { ...ids, titulo: 'Rebaja', importeAdicional: -50 });
  assert.equal(bajoPagado.error?.status, 'FAILED_PRECONDITION');

  // Válida al crearla, pero un pago posterior la deja por debajo: se rechaza al aprobar.
  const ok = await llamar('crearCambioAlcance', e.pro.idToken, { ...ids, titulo: 'Menos material', importeAdicional: -15 });
  assert.equal(ok.error, undefined);
  assert.equal((await llamar('registrarPago', e.propietario.idToken, { ...ids, importe: 15, fecha: Date.now() })).error, undefined);
  const aprobar = await llamar('responderCambioAlcance', e.propietario.idToken, { ...ids, cambioAlcanceId: ok.result.cambioAlcanceId, aprobar: true });
  assert.equal(aprobar.error?.status, 'FAILED_PRECONDITION');
  assert.equal((await leerRegistro(e.casaId, e.elementoId, e.registroId)).presupuesto, 121);

  // Una rebaja que respeta lo pagado sí se aplica (121 - 6 = 115 >= 115).
  const valida = await llamar('crearCambioAlcance', e.pro.idToken, { ...ids, titulo: 'Ajuste', importeAdicional: -6 });
  assert.equal(valida.error, undefined);
  assert.equal((await llamar('responderCambioAlcance', e.propietario.idToken, { ...ids, cambioAlcanceId: valida.result.cambioAlcanceId, aprobar: true })).error, undefined);
  assert.equal((await leerRegistro(e.casaId, e.elementoId, e.registroId)).presupuesto, 115);
});
