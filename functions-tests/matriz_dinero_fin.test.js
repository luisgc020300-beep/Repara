// functions-tests/matriz_dinero_fin.test.js
//
// Matriz QA «dinero» (2027-01-01): finalizar con cosas de dinero pendientes.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { llamar, leerRegistro } = require('./helpers');
const { escenario, presupuesto, pagar, leerDoc } = require('./matriz_dinero_comun');

const leer = (ids) => leerRegistro(ids.casaId, ids.elementoId, ids.registroId);

test('F: quién puede finalizar, confirmar y deshacer', async () => {
  const { owner, pro, otroPro, extrano, miembro, ids } = await escenario({ estado: 'enCurso' });
  for (const u of [pro, otroPro, extrano]) {
    assert.equal((await llamar('finalizarTrabajoPropietario', u.idToken, ids)).error?.status, 'PERMISSION_DENIED');
  }
  for (const u of [owner, otroPro, extrano]) {
    assert.equal((await llamar('finalizarTrabajoPro', u.idToken, ids)).error?.status, 'PERMISSION_DENIED');
  }
  assert.equal((await llamar('finalizarTrabajoPro', pro.idToken, ids)).error, undefined);
  for (const u of [pro, extrano]) {
    assert.equal((await llamar('rechazarFinalizacionProfesional', u.idToken, ids)).error?.status, 'PERMISSION_DENIED');
  }
  assert.equal((await llamar('rechazarFinalizacionProfesional', miembro.idToken, ids)).error, undefined);
  assert.equal((await leer(ids)).estado, 'enCurso');
});

test('F: dos miembros confirman a la vez: solo una confirmación', async () => {
  const { owner, miembro, ids } = await escenario({ estado: 'pendienteConfirmacion', presupuesto: 100 });
  const rs = await Promise.all([owner, miembro].map((u) => llamar('finalizarTrabajoPropietario', u.idToken, ids)));
  assert.equal(rs.filter((r) => !r.error).length, 1, JSON.stringify(rs));
  assert.equal((await leer(ids)).estado, 'pendientePago');
});

test('F: pagar mientras está pendiente de confirmar no cambia el estado; confirmar cierra', async () => {
  const { owner, ids } = await escenario({ estado: 'pendienteConfirmacion', presupuesto: 100 });
  await pagar(ids, owner, 100);
  assert.equal((await leer(ids)).estado, 'pendienteConfirmacion');
  await llamar('finalizarTrabajoPropietario', owner.idToken, ids);
  assert.equal((await leer(ids)).estado, 'terminado');
});

// FALLO conocido: B-02 (auditoría 2027-01-01), comprobado aquí en servidor.
test('B-02: finalizar con un presupuesto sin responder no lo deja «por revisar» para siempre', async () => {
  const { owner, pro, ids } = await escenario({ estado: 'enCurso' });
  const presupuestoId = await presupuesto(ids, pro, 100);
  await llamar('finalizarTrabajoPropietario', owner.idToken, ids);
  await llamar('responderPresupuesto', owner.idToken, { ...ids, presupuestoId, aceptar: false });
  assert.notEqual((await leerDoc(ids, 'presupuestos', presupuestoId)).estado, 'enviado');
});

// FALLO conocido: M1 (auditoría Firebase 2027-01-01)
test('M1: aceptar un presupuesto no borra la finalización declarada por el profesional', async () => {
  const { owner, pro, ids } = await escenario({ estado: 'enCurso' });
  const presupuestoId = await presupuesto(ids, pro, 100);
  await llamar('finalizarTrabajoPro', pro.idToken, ids);
  await llamar('responderPresupuesto', owner.idToken, { ...ids, presupuestoId, aceptar: true });
  assert.equal((await leer(ids)).estado, 'pendienteConfirmacion');
});
