// functions-tests/finalizar_trabajo.test.js
//
// Lógica pura de «Terminar trabajo» de Pro (CEO, 2026-12-10): saneado de
// meses, fechas, URLs de fotos y qué se escribe en el elemento. No necesita
// emulador (ver finalizar_trabajo_pro.test.js para la Cloud Function real).
const { test } = require('node:test');
const assert = require('node:assert/strict');
const f = require('../functions/finalizar_trabajo');

test('sanearMeses: enteros 0-120; vacío = 0; el resto es inválido (null)', () => {
  assert.equal(f.sanearMeses(undefined), 0);
  assert.equal(f.sanearMeses(null), 0);
  assert.equal(f.sanearMeses(''), 0);
  assert.equal(f.sanearMeses(0), 0);
  assert.equal(f.sanearMeses(12), 12);
  assert.equal(f.sanearMeses('24'), 24);
  assert.equal(f.sanearMeses(120), 120);
  for (const malo of [121, -1, 1.5, 'doce', NaN, Infinity, {}, [], true]) {
    assert.equal(f.sanearMeses(malo), null, String(malo));
  }
});

test('sanearMesesSugeridos: 1-120 redondeado o null (la IA solo sugiere)', () => {
  assert.equal(f.sanearMesesSugeridos(12), 12);
  assert.equal(f.sanearMesesSugeridos('6'), 6);
  assert.equal(f.sanearMesesSugeridos(23.6), 24);
  for (const malo of [null, undefined, '', 0, -3, 500, 'dos años', NaN, {}]) {
    assert.equal(f.sanearMesesSugeridos(malo), null, String(malo));
  }
});

test('sumarMeses recorta al último día del mes', () => {
  assert.deepEqual(f.sumarMeses({ y: 2027, m: 1, d: 31 }, 1), { y: 2027, m: 2, d: 28 });
  assert.deepEqual(f.sumarMeses({ y: 2028, m: 1, d: 31 }, 1), { y: 2028, m: 2, d: 29 });
  assert.deepEqual(f.sumarMeses({ y: 2026, m: 12, d: 10 }, 12), { y: 2027, m: 12, d: 10 });
  assert.deepEqual(f.sumarMeses({ y: 2026, m: 12, d: 10 }, 6), { y: 2027, m: 6, d: 10 });
  assert.deepEqual(f.sumarMeses({ y: 2026, m: 11, d: 15 }, 2), { y: 2027, m: 1, d: 15 });
});

test('resolverFechaFin: por defecto hoy en Madrid; rechaza fechas raras o fuera de rango', () => {
  // 2026-12-10 23:30 UTC ya es 2026-12-11 en Madrid.
  const ahora = Date.UTC(2026, 11, 10, 23, 30);
  assert.deepEqual(f.resolverFechaFin(undefined, ahora), { y: 2026, m: 12, d: 11 });
  assert.deepEqual(f.resolverFechaFin('2026-12-01', ahora), { y: 2026, m: 12, d: 1 });
  assert.equal(f.resolverFechaFin('2026-02-30', ahora), null);
  assert.equal(f.resolverFechaFin('10/12/2026', ahora), null);
  assert.equal(f.resolverFechaFin('2020-01-01', ahora), null);
  assert.equal(f.resolverFechaFin('2027-06-01', ahora), null);
});

test('las fechas de día se guardan a las 12:00 UTC (mismo día en toda España)', () => {
  assert.equal(new Date(f.msDia({ y: 2027, m: 3, d: 1 })).toISOString(), '2027-03-01T12:00:00.000Z');
});

test('urlFotoFinalizacionValida: solo la carpeta del propio registro en el bucket del proyecto', () => {
  const ctx = { bucket: 'repara-test.appspot.com', casaId: 'c1', elementoId: 'e1', registroId: 'r1' };
  const buena = 'https://firebasestorage.googleapis.com/v0/b/repara-test.appspot.com/o/casas%2Fc1%2Fdocumentos%2FporRegistro%2Fe1%2Fr1%2F123_fin.jpg?alt=media&token=abc';
  assert.equal(f.urlFotoFinalizacionValida(buena, ctx), true);
  assert.equal(f.urlFotoFinalizacionValida(buena.replace('r1', 'r2'), ctx), false);
  assert.equal(f.urlFotoFinalizacionValida(buena.replace('porRegistro', 'generales'), ctx), false);
  assert.equal(f.urlFotoFinalizacionValida(buena.replace('repara-test', 'otro'), ctx), false);
  assert.equal(f.urlFotoFinalizacionValida('https://evil.example/x.jpg?alt=media', ctx), false);
  assert.equal(f.urlFotoFinalizacionValida(buena.replace('alt=media', 'alt=json'), ctx), false);
  assert.equal(f.urlFotoFinalizacionValida(42, ctx), false);
});

test('cambiosElemento: la garantía solo se alarga, nunca se acorta', () => {
  const base = { proximoActualMs: null, proximoNuevoMs: null, finMs: 0 };
  assert.equal(f.cambiosElemento({ ...base, garantiaActualMs: null, garantiaNuevaMs: 100 }).garantiaHastaMs, 100);
  assert.equal(f.cambiosElemento({ ...base, garantiaActualMs: 50, garantiaNuevaMs: 100 }).garantiaHastaMs, 100);
  assert.equal(f.cambiosElemento({ ...base, garantiaActualMs: 200, garantiaNuevaMs: 100 }).garantiaHastaMs, null);
  assert.equal(f.cambiosElemento({ ...base, garantiaActualMs: 200, garantiaNuevaMs: null }).garantiaHastaMs, null);
});

test('cambiosElemento: la revisión se adelanta, o sustituye a una ya vencida antes del trabajo', () => {
  const base = { garantiaActualMs: null, garantiaNuevaMs: null, finMs: 1000 };
  assert.equal(f.cambiosElemento({ ...base, proximoActualMs: null, proximoNuevoMs: 5000 }).proximoMantenimientoMs, 5000);
  assert.equal(f.cambiosElemento({ ...base, proximoActualMs: 9000, proximoNuevoMs: 5000 }).proximoMantenimientoMs, 5000);
  assert.equal(f.cambiosElemento({ ...base, proximoActualMs: 3000, proximoNuevoMs: 5000 }).proximoMantenimientoMs, null);
  // Vencida (500) antes del fin del trabajo (1000): se sustituye.
  assert.equal(f.cambiosElemento({ ...base, proximoActualMs: 500, proximoNuevoMs: 5000 }).proximoMantenimientoMs, 5000);
  assert.equal(f.cambiosElemento({ ...base, proximoActualMs: 500, proximoNuevoMs: null }).proximoMantenimientoMs, null);
});

test('resumenFinalizacion para el historial', () => {
  assert.equal(f.resumenFinalizacion({ garantiaMeses: 0, revisionMeses: 0 }), null);
  assert.equal(
    f.resumenFinalizacion({ garantiaMeses: 12, garantiaAlcance: 'Cambio de grifo', revisionMeses: 6 }),
    'Garantía de 12 meses sobre Cambio de grifo · Próxima revisión en 6 meses',
  );
  assert.equal(f.resumenFinalizacion({ garantiaMeses: 1, revisionMeses: 0 }), 'Garantía de 1 mes');
});

test('restauracionElemento: al rechazar, deshace solo lo que sigue siendo de esta declaración', () => {
  const previo = { garantia: { puestaMs: 2000 }, revision: { puestaMs: 3000, intervaloPuesto: 6 } };
  const intacto = { garantiaMs: 2000, garantiaRegistroId: 'r1', proximoMs: 3000, revisionRegistroId: 'r1', intervalo: 6 };
  assert.deepEqual(f.restauracionElemento({ previo, actual: intacto, registroId: 'r1' }),
    { garantia: true, revision: true, intervalo: true });

  // El propietario cambió la fecha a mano: no se toca.
  assert.deepEqual(f.restauracionElemento({ previo, actual: { ...intacto, garantiaMs: 9999, proximoMs: 1 }, registroId: 'r1' }),
    { garantia: false, revision: false, intervalo: false });

  // Otro trabajo pisó la atribución después: no se toca.
  assert.deepEqual(f.restauracionElemento({ previo, actual: { ...intacto, garantiaRegistroId: 'r2', revisionRegistroId: 'r2' }, registroId: 'r1' }),
    { garantia: false, revision: false, intervalo: false });

  // El propietario cambió el intervalo: la revisión vuelve, el intervalo se queda.
  assert.deepEqual(f.restauracionElemento({ previo, actual: { ...intacto, intervalo: 24 }, registroId: 'r1' }),
    { garantia: true, revision: true, intervalo: false });

  // La declaración no cambió nada del elemento (o es de una build antigua).
  assert.deepEqual(f.restauracionElemento({ previo: {}, actual: intacto, registroId: 'r1' }),
    { garantia: false, revision: false, intervalo: false });
  assert.deepEqual(f.restauracionElemento({ previo: undefined, actual: intacto, registroId: 'r1' }),
    { garantia: false, revision: false, intervalo: false });
});
