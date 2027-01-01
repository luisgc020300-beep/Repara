// functions-tests/matriz_dinero_cambios.test.js
//
// Matriz QA «dinero» (2027-01-01): cambios de presupuesto.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { llamar, leerRegistro } = require('./helpers');
const { escenario, cambio, pagar, leerDoc } = require('./matriz_dinero_comun');

const presupuestoDe = async (ids) => (await leerRegistro(ids.casaId, ids.elementoId, ids.registroId)).presupuesto;
const responder = (ids, u, cambioAlcanceId, aprobar) =>
  llamar('responderCambioAlcance', u.idToken, { ...ids, cambioAlcanceId, aprobar });

test('C: solo el profesional asignado crea cambios (ni propietario, miembro, extraño u otro profesional)', async () => {
  const { owner, miembro, extrano, otroPro, ids } = await escenario({ presupuesto: 100 });
  for (const u of [owner, miembro, extrano, otroPro]) {
    const { error } = await llamar('crearCambioAlcance', u.idToken, { ...ids, titulo: 'x', importeAdicional: 10 });
    assert.equal(error?.status, 'PERMISSION_DENIED');
  }
});

test('C: trabajo sin profesional en la app: nadie puede crear cambios', async () => {
  const { owner, pro, ids } = await escenario({ conProfesional: false, presupuesto: 100 });
  for (const u of [owner, pro]) {
    const { error } = await llamar('crearCambioAlcance', u.idToken, { ...ids, titulo: 'x', importeAdicional: 10 });
    assert.equal(error?.status, 'PERMISSION_DENIED');
  }
});

test('C: importes no válidos se rechazan (texto con formato español, enorme)', async () => {
  const { pro, ids } = await escenario({ presupuesto: 100 });
  for (const importeAdicional of ['1.200,50', 'abc', 1000001, -1000001]) {
    const { error } = await llamar('crearCambioAlcance', pro.idToken, { ...ids, titulo: 'x', importeAdicional });
    assert.equal(error?.status, 'INVALID_ARGUMENT', String(importeAdicional));
  }
});

test('C: positivo y negativo con decimales mueven el presupuesto; rechazado no lo mueve', async () => {
  const { owner, pro, ids } = await escenario({ presupuesto: 100 });
  const mas = await cambio(ids, pro, 20.55);
  const menos = await cambio(ids, pro, -10.05);
  const no = await cambio(ids, pro, 500);
  assert.equal((await responder(ids, owner, mas, true)).error, undefined);
  assert.equal((await responder(ids, owner, menos, true)).error, undefined);
  assert.equal((await responder(ids, owner, no, false)).error, undefined);
  assert.ok(Math.abs((await presupuestoDe(ids)) - 110.5) < 0.001);
});

test('C: el profesional, el extraño y otro profesional no pueden aprobar', async () => {
  const { pro, extrano, otroPro, ids } = await escenario({ presupuesto: 100 });
  const id = await cambio(ids, pro, 10);
  for (const u of [pro, extrano, otroPro]) {
    assert.equal((await responder(ids, u, id, true)).error?.status, 'PERMISSION_DENIED');
  }
  assert.equal(await presupuestoDe(ids), 100);
});

test('C: dos rebajas pendientes que juntas dejan el presupuesto por debajo de lo pagado: solo entra una', async () => {
  const { owner, miembro, pro, ids } = await escenario({ presupuesto: 100 });
  const a = await cambio(ids, pro, -40, 'A');
  const b = await cambio(ids, pro, -40, 'B');
  await pagar(ids, owner, 50);
  const rs = await Promise.all([responder(ids, owner, a, true), responder(ids, miembro, b, true)]);
  assert.equal(rs.filter((r) => !r.error).length, 1, JSON.stringify(rs));
  assert.equal(await presupuestoDe(ids), 60);
});

test('C: sin presupuesto aceptado no se admite una rebaja', async () => {
  const { pro, ids } = await escenario();
  const { error } = await llamar('crearCambioAlcance', pro.idToken, { ...ids, titulo: 'x', importeAdicional: -5 });
  assert.equal(error?.status, 'FAILED_PRECONDITION');
});

test('C: después de terminado no se puede crear, aprobar ni rechazar', async () => {
  const { owner, pro, ids } = await escenario({ presupuesto: 100, estado: 'enCurso' });
  const id = await cambio(ids, pro, 10);
  await pagar(ids, owner, 100);
  await llamar('finalizarTrabajoPropietario', owner.idToken, ids);
  const nuevo = await llamar('crearCambioAlcance', pro.idToken, { ...ids, titulo: 'y', importeAdicional: 1 });
  assert.equal(nuevo.error?.status, 'FAILED_PRECONDITION');
  assert.equal((await responder(ids, owner, id, true)).error?.status, 'FAILED_PRECONDITION');
  assert.equal(await presupuestoDe(ids), 100);
});

// FALLO conocido: B-02 (auditoría 2027-01-01), comprobado aquí en servidor.
for (const quien of ['propietario', 'profesional']) {
  test(`B-02: finaliza el ${quien} con un cambio sin responder: no queda pendiente para siempre`, async () => {
    const { owner, pro, ids } = await escenario({ presupuesto: 100, estado: 'enCurso' });
    const id = await cambio(ids, pro, 10);
    if (quien === 'profesional') await llamar('finalizarTrabajoPro', pro.idToken, ids);
    await llamar('finalizarTrabajoPropietario', owner.idToken, ids);
    // Vale cualquiera de los arreglos: se anula al cerrar, se puede
    // rechazar después, o no se deja finalizar.
    await responder(ids, owner, id, false);
    assert.notEqual((await leerDoc(ids, 'cambiosAlcance', id)).estado, 'pendiente');
  });
}
