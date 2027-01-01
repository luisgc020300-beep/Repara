// functions-tests/matriz_dinero_pagos.test.js
//
// Matriz QA «dinero» (2027-01-01): pagos.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { db, llamar, leerRegistro, leerPagos, esperarA } = require('./helpers');
const { escenario, regRef, pagar } = require('./matriz_dinero_comun');

const leer = (ids) => leerRegistro(ids.casaId, ids.elementoId, ids.registroId);
const pagos = (ids) => leerPagos(ids.casaId, ids.elementoId, ids.registroId);
const datos = (ids, pagoId, importe, extra = {}) => ({ ...ids, pagoId, importe, fecha: Date.now(), ...extra });

test('G: importes no válidos se rechazan (0, negativo, menos de un céntimo, enorme, texto, vacío)', async () => {
  const { owner, ids } = await escenario({ presupuesto: 100 });
  for (const importe of [0, -5, 0.001, 1000001, 'abc', '1.200,50', '', null]) {
    const { error } = await pagar(ids, owner, importe);
    assert.equal(error?.status, 'INVALID_ARGUMENT', JSON.stringify(importe));
  }
  assert.equal((await pagos(ids)).length, 0);
});

test('G: plazos con céntimos hasta el total exacto; un céntimo y medio de más se rechaza', async () => {
  const { owner, miembro, ids } = await escenario({ presupuesto: 100, estado: 'pendientePago' });
  for (const [u, importe] of [[owner, 33.33], [miembro, 33.33], [owner, 33.34]]) {
    assert.equal((await pagar(ids, u, importe)).error, undefined);
  }
  assert.equal((await leer(ids)).estado, 'terminado');
  assert.equal((await pagar(ids, owner, 0.02)).error?.status, 'FAILED_PRECONDITION');
});

test('G: con y sin justificante se guarda (o no) el comprobante', async () => {
  const { owner, ids } = await escenario({ presupuesto: 100 });
  await pagar(ids, owner, 10, { comprobante: 'https://example.test/recibo.pdf' });
  await pagar(ids, owner, 10);
  const lista = await pagos(ids);
  assert.equal(lista.filter((p) => p.comprobante).length, 1);
  assert.equal(lista.length, 2);
});

test('G: el profesional asignado, otro profesional y un extraño no pueden crear, editar ni borrar pagos', async () => {
  const { owner, pro, otroPro, extrano, ids } = await escenario({ presupuesto: 100 });
  const { result } = await pagar(ids, owner, 10);
  for (const u of [pro, otroPro, extrano]) {
    for (const r of [
      await pagar(ids, u, 10),
      await llamar('actualizarPago', u.idToken, datos(ids, result.pagoId, 20)),
      await llamar('eliminarPago', u.idToken, { ...ids, pagoId: result.pagoId }),
    ]) assert.equal(r.error?.status, 'PERMISSION_DENIED');
  }
  assert.equal((await pagos(ids))[0].importe, 10);
});

test('G: sin presupuesto (con profesional) se puede adelantar dinero y finalizar queda terminado', async () => {
  const { owner, ids } = await escenario({ estado: 'enCurso' });
  assert.equal((await pagar(ids, owner, 250)).error, undefined);
  await llamar('finalizarTrabajoPropietario', owner.idToken, ids);
  assert.equal((await leer(ids)).estado, 'terminado');
});

// FALLO conocido: D-05
test('D-05: borrar el concepto, la descripción y el método de un pago los borra de verdad', async () => {
  const { owner, ids } = await escenario({ presupuesto: 100 });
  const extra = { concepto: 'Señal', descripcion: 'Primera parte', metodo: 'bizum' };
  const { result } = await pagar(ids, owner, 10, extra);
  // Igual que PagoService.actualizar: manda null en los campos vaciados.
  const r = await llamar('actualizarPago', owner.idToken,
    datos(ids, result.pagoId, 10, { concepto: null, descripcion: null, metodo: null }));
  assert.equal(r.error, undefined);
  const [p] = await pagos(ids);
  assert.equal(p.concepto ?? null, null);
  assert.equal(p.descripcion ?? null, null);
  assert.equal(p.metodo ?? null, null);
});

// FALLO conocido: D-06
test('D-06: en un trabajo sin profesional con coste no se puede pagar más que el coste', async () => {
  const { owner, ids } = await escenario({ conProfesional: false, estado: 'pendientePago', extra: { coste: 100 } });
  const { error } = await pagar(ids, owner, 1000);
  assert.equal(error?.status, 'FAILED_PRECONDITION');
});

// FALLO conocido: D-01
for (const [caso, coste] of [['se quita el coste', null], ['se corrige el coste a lo ya pagado', 40]]) {
  test(`D-01: ${caso} y el trabajo no se queda «pendiente de pago» para siempre`, async () => {
    const { owner, ids } = await escenario({ conProfesional: false, estado: 'pendientePago', extra: { coste: 100 } });
    await pagar(ids, owner, 40);
    // Escritura directa permitida por firestore.rules (editar_registro_sheet).
    await regRef(ids).update({ coste });
    await esperarA(async () => (await leer(ids)).estado === 'terminado', { timeoutMs: 8000 });
  });
}

test('G: pagar un trabajo que no existe no crea nada', async () => {
  const { owner, ids } = await escenario();
  const { error } = await pagar({ ...ids, registroId: 'no-existe' }, owner, 10);
  assert.equal(error?.status, 'NOT_FOUND');
  assert.equal((await db.collection('casas').doc(ids.casaId).collection('elementos').doc(ids.elementoId)
    .collection('registros').doc('no-existe').collection('pagos').get()).size, 0);
});
