// functions-tests/claims.test.js
//
// Custom claims para storage.rules (auditoría Firebase 2027-01-01, M2 y
// MB-16). Test puro: no necesita emulador.
//   node --test claims.test.js
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { calcularClaims, tamano, MAX_CLAIMS_BYTES } = require('../functions/claims');

const id = (p, i) => `${p}${String(i).padStart(20 - p.length, '0')}`; // 20 caracteres, como un id de Firestore

test('solo entran los trabajos activos, con su casa en casasPro', () => {
  const { claims, recortados } = calcularClaims(['casaPropia'], [
    { casaId: 'casaA', registroId: 'r1', estado: 'enCurso' },
    { casaId: 'casaA', registroId: 'r2', estado: 'terminado' },
    { casaId: 'casaB', registroId: 'r3', estado: 'archivado' },
    { casaId: 'casaC', registroId: 'r4', estado: 'pendientePago' },
  ]);
  assert.deepEqual(claims.casaIds, ['casaPropia']);
  assert.deepEqual(claims.registrosProId.sort(), ['r1', 'r4']);
  assert.deepEqual(claims.casasPro.sort(), ['casaA', 'casaC']);
  assert.equal(recortados, 0);
});

test('M2: 60 trabajos terminados no superan el límite de 1000 bytes', () => {
  const registros = Array.from({ length: 60 }, (_, i) => ({ casaId: id('c', i), registroId: id('r', i), estado: 'terminado' }));
  const { claims } = calcularClaims([id('casa', 1)], registros);
  assert.ok(tamano(claims) <= MAX_CLAIMS_BYTES);
  assert.deepEqual(claims.registrosProId, []);
});

test('M2: con demasiados trabajos activos se recorta sin pasar del límite y se prioriza lo que está en marcha', () => {
  const registros = [
    ...Array.from({ length: 40 }, (_, i) => ({ casaId: id('c', i), registroId: id('n', i), estado: 'nuevo' })),
    { casaId: id('c', 99), registroId: id('e', 1), estado: 'enCurso' },
  ];
  const { claims, recortados } = calcularClaims([id('casa', 1)], registros);
  assert.ok(tamano(claims) <= MAX_CLAIMS_BYTES, `tamaño ${tamano(claims)}`);
  assert.ok(recortados > 0);
  assert.ok(claims.registrosProId.includes(id('e', 1)), 'el trabajo en curso debe caber antes que los nuevos');
  // Cada registro que entra tiene su casa en casasPro.
  const casasDeIncluidos = new Set(registros.filter((r) => claims.registrosProId.includes(r.registroId)).map((r) => r.casaId));
  assert.deepEqual(new Set(claims.casasPro), casasDeIncluidos);
});

test('sin datos: claims vacías pero bien formadas', () => {
  assert.deepEqual(calcularClaims(undefined, undefined).claims, { casaIds: [], registrosProId: [], casasPro: [] });
});
