// functions-tests/matriz_dinero_presupuestos.test.js
//
// Matriz QA «dinero» (2027-01-01): presupuestos. Ver
// estudio/ideas/repara/2027-01-01-matriz-a-dinero.md (ids D-xx).
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { llamar, leerRegistro, leerPagos } = require('./helpers');
const { escenario, regRef, LINEA, presupuesto, pagar, leerDoc } = require('./matriz_dinero_comun');

test('P: importes inválidos (negativo, cantidad 0, enormes, texto, sin líneas, IVA fuera de rango) se rechazan', async () => {
  const { pro, ids } = await escenario();
  const casos = [
    [LINEA(-1)],
    [LINEA(10, { cantidad: 0 })],
    [LINEA(10, { cantidad: -2 })],
    [LINEA(1000001)],
    [LINEA(10, { cantidad: 100001 })],
    [LINEA('1.200,50')],
    [LINEA(10, { ivaPorcentaje: 101 })],
    [LINEA(10, { ivaPorcentaje: -1 })],
    [],
    Array.from({ length: 51 }, () => LINEA(1)),
  ];
  for (const lineas of casos) {
    const { error } = await llamar('crearPresupuesto', pro.idToken, { ...ids, lineas });
    assert.equal(error?.status, 'INVALID_ARGUMENT', JSON.stringify(lineas.slice(0, 2)));
  }
});

test('P: decimales y con/sin IVA, los totales los calcula el servidor', async () => {
  const { pro, ids } = await escenario();
  const conIva = await llamar('crearPresupuesto', pro.idToken, {
    ...ids, lineas: [LINEA(33.33, { cantidad: 3, ivaPorcentaje: 21 })],
  });
  assert.equal(conIva.result.subtotal, 99.99);
  assert.equal(conIva.result.iva, 21);
  assert.equal(conIva.result.total, 120.99);
  const sinIva = await llamar('crearPresupuesto', pro.idToken, { ...ids, lineas: [LINEA(0.1), LINEA(0.2)] });
  assert.equal(sinIva.result.total, 0.3);
});

test('P: un extraño y un profesional no asignado no pueden crear presupuestos', async () => {
  const { otroPro, extrano, ids } = await escenario();
  for (const u of [otroPro, extrano]) {
    const { error } = await llamar('crearPresupuesto', u.idToken, { ...ids, lineas: [LINEA(10)] });
    assert.equal(error?.status, 'PERMISSION_DENIED');
  }
});

test('P: el profesional, el extraño y otro profesional no pueden aceptar', async () => {
  const { pro, otroPro, extrano, ids } = await escenario();
  const presupuestoId = await presupuesto(ids, pro, 100);
  for (const u of [pro, otroPro, extrano]) {
    const { error } = await llamar('responderPresupuesto', u.idToken, { ...ids, presupuestoId, aceptar: true });
    assert.equal(error?.status, 'PERMISSION_DENIED');
  }
  assert.equal((await leerRegistro(ids.casaId, ids.elementoId, ids.registroId)).presupuesto, undefined);
});

test('P: un borrador no se puede aceptar ni rechazar', async () => {
  const { owner, pro, ids } = await escenario();
  const presupuestoId = await presupuesto(ids, pro, 100, { enviar: false });
  for (const aceptar of [true, false]) {
    const { error } = await llamar('responderPresupuesto', owner.idToken, { ...ids, presupuestoId, aceptar });
    assert.equal(error?.status, 'FAILED_PRECONDITION');
  }
});

test('P: dos miembros aceptan a la vez el mismo presupuesto: un solo efecto', async () => {
  const { owner, miembro, pro, ids } = await escenario();
  const presupuestoId = await presupuesto(ids, pro, 100);
  const rs = await Promise.all([owner, miembro].map((u) =>
    llamar('responderPresupuesto', u.idToken, { ...ids, presupuestoId, aceptar: true })));
  assert.equal(rs.filter((r) => !r.error).length, 1, JSON.stringify(rs));
  assert.equal((await leerRegistro(ids.casaId, ids.elementoId, ids.registroId)).presupuesto, 100);
});

test('P: la versión sustituida (rechazada) no se puede aceptar; la nueva sí', async () => {
  const { owner, pro, ids } = await escenario();
  const v1 = await presupuesto(ids, pro, 100);
  await llamar('responderPresupuesto', owner.idToken, { ...ids, presupuestoId: v1, aceptar: false });
  const c = await llamar('crearNuevaVersionPresupuesto', pro.idToken, { ...ids, presupuestoAnteriorId: v1, lineas: [LINEA(90)] });
  const v2 = c.result.presupuestoId;
  await llamar('enviarPresupuesto', pro.idToken, { ...ids, presupuestoId: v2 });

  const viejo = await llamar('responderPresupuesto', owner.idToken, { ...ids, presupuestoId: v1, aceptar: true });
  assert.equal(viejo.error?.status, 'FAILED_PRECONDITION');
  const nuevo = await llamar('responderPresupuesto', owner.idToken, { ...ids, presupuestoId: v2, aceptar: true });
  assert.equal(nuevo.error, undefined);
  assert.equal((await leerRegistro(ids.casaId, ids.elementoId, ids.registroId)).presupuesto, 90);
  assert.equal((await leerDoc(ids, 'presupuestos', v2)).version, 2);
});

test('P: trabajo sin profesional: un miembro crea y no puede autoaprobarse; otro miembro sí', async () => {
  const { owner, miembro, ids } = await escenario({ conProfesional: false });
  const presupuestoId = await presupuesto(ids, owner, 100);
  const propio = await llamar('responderPresupuesto', owner.idToken, { ...ids, presupuestoId, aceptar: true });
  assert.equal(propio.error?.status, 'PERMISSION_DENIED');
  const otro = await llamar('responderPresupuesto', miembro.idToken, { ...ids, presupuestoId, aceptar: true });
  assert.equal(otro.error, undefined);
});

// FALLO conocido: D-02
test('D-02: con un presupuesto pendiente no queda un segundo presupuesto enviado (vía «subir documento»)', async () => {
  const { pro, ids } = await escenario();
  await presupuesto(ids, pro, 100);
  // Mismo camino que ofrecerEnviarComoPresupuesto: crear + enviar sin mirar
  // si ya hay uno esperando.
  const c = await llamar('crearPresupuesto', pro.idToken, { ...ids, lineas: [LINEA(150)] });
  if (!c.error) await llamar('enviarPresupuesto', pro.idToken, { ...ids, presupuestoId: c.result.presupuestoId });
  const snap = await regRef(ids).collection('presupuestos').where('estado', '==', 'enviado').get();
  assert.equal(snap.size, 1, 'el propietario tiene dos presupuestos por responder a la vez');
});

// FALLO conocido: D-03
test('D-03: no se puede dejar el presupuesto aceptado por debajo de lo ya pagado', async () => {
  const { owner, pro, ids } = await escenario();
  assert.equal((await pagar(ids, owner, 500)).error, undefined); // señal antes del presupuesto
  const presupuestoId = await presupuesto(ids, pro, 121);
  await llamar('responderPresupuesto', owner.idToken, { ...ids, presupuestoId, aceptar: true });
  const r = await leerRegistro(ids.casaId, ids.elementoId, ids.registroId);
  const pagado = (await leerPagos(ids.casaId, ids.elementoId, ids.registroId)).reduce((a, p) => a + p.importe, 0);
  assert.ok(r.presupuesto == null || r.presupuesto >= pagado, `presupuesto ${r.presupuesto} < pagado ${pagado}`);
});

// FALLO conocido: D-07
test('D-07: no se crean borradores sobre un trabajo pendiente de pago (luego no se pueden enviar)', async () => {
  const { pro, ids } = await escenario({ estado: 'pendientePago' });
  const { error } = await llamar('crearPresupuesto', pro.idToken, { ...ids, lineas: [LINEA(10)] });
  assert.equal(error?.status, 'FAILED_PRECONDITION');
});
