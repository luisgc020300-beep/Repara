// functions-tests/fechas_cita.test.js
//
// Zona horaria de las citas (auditoría 2026-12-21, B2). Test puro: no
// necesita emulador. Se ejecuta también con TZ distinta de UTC para
// comprobar que el resultado no depende de la zona del servidor:
//   TZ=America/New_York node --test fechas_cita.test.js
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { parsearInstanteCita, formatearFechaCita } = require('../functions/fechas_cita');

test('ISO con Z se respeta como instante absoluto', () => {
  const d = parsearInstanteCita('2026-12-22T09:00:00.000Z');
  assert.equal(d.toISOString(), '2026-12-22T09:00:00.000Z');
});

test('ISO con offset se respeta', () => {
  const d = parsearInstanteCita('2026-07-10T10:00:00+02:00');
  assert.equal(d.toISOString(), '2026-07-10T08:00:00.000Z');
});

test('milisegundos se aceptan', () => {
  const ms = Date.UTC(2026, 11, 22, 9, 0);
  assert.equal(parsearInstanteCita(ms).getTime(), ms);
});

test('compatibilidad: ISO sin zona (app antigua) = hora de España en invierno', () => {
  const d = parsearInstanteCita('2026-12-22T10:00:00.000');
  assert.equal(d.toISOString(), '2026-12-22T09:00:00.000Z');
});

test('compatibilidad: ISO sin zona en verano (CEST, +02:00)', () => {
  const d = parsearInstanteCita('2027-07-10T10:00:00.000');
  assert.equal(d.toISOString(), '2027-07-10T08:00:00.000Z');
});

test('compatibilidad: microsegundos de Dart sin zona', () => {
  const d = parsearInstanteCita('2026-12-22T10:30:00.000123');
  assert.equal(d.toISOString(), '2026-12-22T09:30:00.000Z');
});

test('valores inválidos devuelven null', () => {
  for (const v of ['', 'mañana', '2026-13-01T10:00:00', null, undefined, {}, NaN, Infinity]) {
    assert.equal(parsearInstanteCita(v), null, `valor: ${String(v)}`);
  }
});

test('el texto del aviso sale en hora de España', () => {
  const invierno = formatearFechaCita(new Date('2026-12-22T09:00:00.000Z'));
  assert.match(invierno, /22 de diciembre/);
  assert.match(invierno, /10:00/);
  const verano = formatearFechaCita(new Date('2027-07-10T08:00:00.000Z'));
  assert.match(verano, /10 de julio/);
  assert.match(verano, /10:00/);
});

test('ida y vuelta: la hora que elige el usuario es la que lee el aviso', () => {
  // App nueva: DateTime local 10:00 en España -> toUtc().toIso8601String().
  const enviado = new Date('2026-12-22T09:00:00.000Z').toISOString();
  assert.match(formatearFechaCita(parsearInstanteCita(enviado)), /10:00/);
});
