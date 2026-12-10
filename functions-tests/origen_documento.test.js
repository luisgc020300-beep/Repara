// functions-tests/origen_documento.test.js
//
// Un solo aviso por acción (CEO, 2026-12-10): lógica pura que decide si el
// Documento adjunto a un cambio, presupuesto, fin de trabajo o pago se queda
// sin aviso propio (porque la acción ya avisó). `origen` lo escribe el
// cliente: solo vale si cuadra con la acción real. No necesita emulador
// (ver documentos_trigger.test.js para el trigger real).
const { test } = require('node:test');
const assert = require('node:assert/strict');
const o = require('../functions/origen_documento');

const AHORA = Date.UTC(2026, 11, 10, 12, 0, 0);
const ts = (ms) => ({ toMillis: () => ms });
const PRO = 'pro-1';
const OWNER = 'owner-1';

test('sanearOrigen: solo los conocidos; el resto es manual', () => {
  for (const ok of ['manual', 'cambio', 'presupuesto', 'finTrabajo', 'pago']) {
    assert.equal(o.sanearOrigen(ok), ok);
  }
  for (const malo of [undefined, null, '', 'CAMBIO', 'otro', 1, {}, []]) {
    assert.equal(o.sanearOrigen(malo), 'manual', String(malo));
  }
});

test('coleccionDeOrigen', () => {
  assert.equal(o.coleccionDeOrigen('cambio'), 'cambiosAlcance');
  assert.equal(o.coleccionDeOrigen('presupuesto'), 'presupuestos');
  assert.equal(o.coleccionDeOrigen('pago'), 'pagos');
  assert.equal(o.coleccionDeOrigen('finTrabajo'), null);
  assert.equal(o.coleccionDeOrigen('manual'), null);
});

test('manual o sin origen: siempre avisa', () => {
  assert.equal(o.accionYaAvisa({ doc: { createdBy: PRO }, registro: {}, entidad: null, ahoraMs: AHORA }), false);
  assert.equal(o.accionYaAvisa({ doc: { createdBy: PRO, origen: 'manual' }, registro: {}, entidad: {}, ahoraMs: AHORA }), false);
});

test('cambio: solo si existe, lo creó quien sube el documento y es reciente', () => {
  const doc = { createdBy: PRO, origen: 'cambio', origenId: 'c1', url: 'u' };
  const cambio = { creadoPorUid: PRO, createdAt: ts(AHORA - 60 * 1000) };
  assert.equal(o.accionYaAvisa({ doc, registro: {}, entidad: cambio, ahoraMs: AHORA }), true);
  // No existe.
  assert.equal(o.accionYaAvisa({ doc, registro: {}, entidad: null, ahoraMs: AHORA }), false);
  // Lo creó otro.
  assert.equal(o.accionYaAvisa({ doc, registro: {}, entidad: { ...cambio, creadoPorUid: OWNER }, ahoraMs: AHORA }), false);
  // Viejo: un cambio de hace días no sirve para silenciar un documento nuevo.
  assert.equal(o.accionYaAvisa({
    doc, registro: {}, entidad: { ...cambio, createdAt: ts(AHORA - o.VENTANA_ORIGEN_MS - 1) }, ahoraMs: AHORA,
  }), false);
  // Sin fecha.
  assert.equal(o.accionYaAvisa({ doc, registro: {}, entidad: { creadoPorUid: PRO }, ahoraMs: AHORA }), false);
});

test('presupuesto: mismo criterio con fechaCreacion', () => {
  const doc = { createdBy: PRO, origen: 'presupuesto', origenId: 'p1', url: 'u' };
  assert.equal(o.accionYaAvisa({
    doc, registro: {}, entidad: { creadoPorUid: PRO, fechaCreacion: ts(AHORA - 5000) }, ahoraMs: AHORA,
  }), true);
  assert.equal(o.accionYaAvisa({
    doc, registro: {}, entidad: { creadoPorUid: OWNER, fechaCreacion: ts(AHORA - 5000) }, ahoraMs: AHORA,
  }), false);
});

test('finTrabajo: el profesional del registro y la URL está entre las fotos del final', () => {
  const doc = { createdBy: PRO, origen: 'finTrabajo', url: 'https://x/fin_1.jpg' };
  const registro = { profesionalUid: PRO, fotosFinalizacion: ['https://x/fin_1.jpg', 'https://x/fin_2.jpg'] };
  assert.equal(o.accionYaAvisa({ doc, registro, entidad: null, ahoraMs: AHORA }), true);
  assert.equal(o.accionYaAvisa({ doc: { ...doc, url: 'https://x/otra.jpg' }, registro, entidad: null, ahoraMs: AHORA }), false);
  assert.equal(o.accionYaAvisa({ doc: { ...doc, createdBy: OWNER }, registro, entidad: null, ahoraMs: AHORA }), false);
  assert.equal(o.accionYaAvisa({ doc, registro: { profesionalUid: PRO }, entidad: null, ahoraMs: AHORA }), false);
});

test('pago: lo registró quien sube el documento y el justificante es el mismo archivo', () => {
  const doc = { createdBy: OWNER, origen: 'pago', origenId: 'pg1', url: 'https://x/recibo.jpg' };
  const pago = { createdBy: OWNER, comprobante: 'https://x/recibo.jpg', createdAt: ts(AHORA - 30 * 1000) };
  assert.equal(o.accionYaAvisa({ doc, registro: {}, entidad: pago, ahoraMs: AHORA }), true);
  assert.equal(o.accionYaAvisa({ doc, registro: {}, entidad: { ...pago, comprobante: 'https://x/otro.jpg' }, ahoraMs: AHORA }), false);
  assert.equal(o.accionYaAvisa({ doc, registro: {}, entidad: { ...pago, createdBy: PRO }, ahoraMs: AHORA }), false);
  assert.equal(o.accionYaAvisa({ doc: { ...doc, url: '' }, registro: {}, entidad: { ...pago, comprobante: '' }, ahoraMs: AHORA }), false);
  // Comprobante añadido mucho después de crear el pago: ese no avisó, este sí.
  assert.equal(o.accionYaAvisa({
    doc, registro: {}, entidad: { ...pago, createdAt: ts(AHORA - o.VENTANA_ORIGEN_MS - 1) }, ahoraMs: AHORA,
  }), false);
});

test('sin createdBy nunca se omite el aviso', () => {
  const doc = { origen: 'cambio', origenId: 'c1' };
  assert.equal(o.accionYaAvisa({
    doc, registro: {}, entidad: { creadoPorUid: undefined, createdAt: ts(AHORA) }, ahoraMs: AHORA,
  }), false);
});
