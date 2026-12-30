// functions-tests/sugerencia_documento.test.js
//
// Saneado de las partidas que la IA lee de un presupuesto (classifyDocument,
// diciembre 2026). Test puro: no necesita emulador ni clave de Anthropic --
// prueba solo la función que limpia la respuesta del modelo antes de
// devolverla al cliente.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { sanearSugerenciaDocumento, sanearLineas } = require('../functions/sugerencia_documento');

test('retrocompatible: los campos de siempre no cambian y los nuevos quedan en null', () => {
  const original = {
    tipo: 'factura',
    fecha: '2026-11-03',
    proveedor: 'Fontanería Pérez',
    importe: 121,
    baseImponible: 100,
    impuestos: 21,
    descripcionTrabajo: 'Cambio de grifo',
    confianza: 'alta',
  };
  const s = sanearSugerenciaDocumento(original);
  for (const [k, v] of Object.entries(original)) assert.deepEqual(s[k], v, k);
  assert.equal(s.lineas, null);
  assert.equal(s.titulo, null);
  assert.equal(s.descripcion, null);
  assert.equal(s.notas, null);
  // Regresión (2026-12-10): una respuesta sin los campos de garantía y
  // revisión los deja en null; Hogar no usa ninguno de los dos.
  assert.equal(s.garantiaMeses, null);
  assert.equal(s.revisionMeses, null);
});

test('garantiaMeses y revisionMeses: enteros 1-120 o null', () => {
  const s = sanearSugerenciaDocumento({ tipo: 'presupuesto', garantiaMeses: 24, revisionMeses: '12' });
  assert.equal(s.garantiaMeses, 24);
  assert.equal(s.revisionMeses, 12);
  const malo = sanearSugerenciaDocumento({ garantiaMeses: 0, revisionMeses: 999 });
  assert.equal(malo.garantiaMeses, null);
  assert.equal(malo.revisionMeses, null);
  const texto = sanearSugerenciaDocumento({ garantiaMeses: 'dos años', revisionMeses: -6 });
  assert.equal(texto.garantiaMeses, null);
  assert.equal(texto.revisionMeses, null);
});

test('null o un valor que no es objeto se devuelve tal cual', () => {
  assert.equal(sanearSugerenciaDocumento(null), null);
  assert.equal(sanearSugerenciaDocumento('hola'), 'hola');
});

test('líneas válidas pasan, con cantidad 1 por defecto e IVA admitido', () => {
  const lineas = sanearLineas([
    { descripcion: '  Mano de obra ', cantidad: 3, precioUnitario: 35, ivaPorcentaje: 21 },
    { descripcion: 'Grifo monomando', precioUnitario: '89,90', ivaPorcentaje: '10' },
  ]);
  assert.deepEqual(lineas, [
    { descripcion: 'Mano de obra', cantidad: 3, precioUnitario: 35, ivaPorcentaje: 21 },
    { descripcion: 'Grifo monomando', cantidad: 1, precioUnitario: 89.9, ivaPorcentaje: 10 },
  ]);
});

test('IVA fuera de {0,4,10,21} queda en null, nunca se inventa', () => {
  const [l] = sanearLineas([{ descripcion: 'X', cantidad: 1, precioUnitario: 10, ivaPorcentaje: 16 }]);
  assert.equal(l.ivaPorcentaje, null);
  const [l2] = sanearLineas([{ descripcion: 'X', cantidad: 1, precioUnitario: 10, ivaPorcentaje: 0 }]);
  assert.equal(l2.ivaPorcentaje, 0);
});

test('se descartan líneas sin descripción, sin precio, con cantidad <= 0 o números no finitos', () => {
  const lineas = sanearLineas([
    { descripcion: '', cantidad: 1, precioUnitario: 10 },
    { descripcion: 'Sin precio', cantidad: 1 },
    { descripcion: 'Cantidad cero', cantidad: 0, precioUnitario: 10 },
    { descripcion: 'Cantidad negativa', cantidad: -2, precioUnitario: 10 },
    { descripcion: 'Precio negativo', cantidad: 1, precioUnitario: -5 },
    { descripcion: 'Infinito', cantidad: 1, precioUnitario: Infinity },
    { descripcion: 'Texto', cantidad: 'muchas', precioUnitario: 10 },
    { descripcion: 'Precio absurdo', cantidad: 1, precioUnitario: 1e12 },
    null,
    'no soy una línea',
    { descripcion: 'Buena', cantidad: 2, precioUnitario: 0 },
  ]);
  assert.deepEqual(lineas, [{ descripcion: 'Buena', cantidad: 2, precioUnitario: 0, ivaPorcentaje: null }]);
});

test('sin ninguna línea válida, o si no es una lista, lineas es null', () => {
  assert.equal(sanearLineas([]), null);
  assert.equal(sanearLineas([{ descripcion: '' }]), null);
  assert.equal(sanearLineas('3 partidas'), null);
  assert.equal(sanearLineas(undefined), null);
});

test('como mucho 50 líneas y textos recortados', () => {
  const muchas = Array.from({ length: 80 }, (_, i) => ({ descripcion: `L${i}`, cantidad: 1, precioUnitario: 1 }));
  assert.equal(sanearLineas(muchas).length, 50);
  const s = sanearSugerenciaDocumento({
    titulo: 'a'.repeat(500),
    descripcion: 'b'.repeat(5000),
    notas: '   ',
    lineas: [{ descripcion: 'c'.repeat(500), cantidad: 1, precioUnitario: 1 }],
  });
  assert.equal(s.titulo.length, 120);
  assert.equal(s.descripcion.length, 1000);
  assert.equal(s.notas, null);
  assert.equal(s.lineas[0].descripcion.length, 200);
});

// Crear un elemento escaneando su factura, ticket o garantía (CEO,
// 2026-12-30): elementoSugerido solo de la lista; un producto que no está
// llega en elementoNuevo.
test('elementoNuevo: nombre, marca y modelo saneados; sin nombre, null', () => {
  const s = sanearSugerenciaDocumento(
    { tipo: 'factura', elementoSugerido: null, elementoNuevo: { nombre: ' Altavoz ', marca: 'Sony', modelo: '' } },
    { elementos: ['Caldera'] },
  );
  assert.deepEqual(s.elementoNuevo, { nombre: 'Altavoz', marca: 'Sony', modelo: null });
  assert.equal(s.elementoSugerido, null);
  assert.equal(sanearSugerenciaDocumento({ elementoNuevo: { marca: 'Sony' } }).elementoNuevo, null);
  assert.equal(sanearSugerenciaDocumento({ elementoNuevo: 'Altavoz' }).elementoNuevo, null);
});

test('elementoSugerido solo si está en la lista; si no, pasa a elementoNuevo', () => {
  const enLista = sanearSugerenciaDocumento(
    { elementoSugerido: 'caldera', elementoNuevo: { nombre: 'Otro' } },
    { elementos: ['Caldera', 'Horno'] },
  );
  assert.equal(enLista.elementoSugerido, 'Caldera');
  assert.equal(enLista.elementoNuevo, null, 'con un elemento existente no se propone otro');

  const inventado = sanearSugerenciaDocumento(
    { elementoSugerido: 'Altavoz' },
    { elementos: ['Caldera'] },
  );
  assert.equal(inventado.elementoSugerido, null);
  assert.deepEqual(inventado.elementoNuevo, { nombre: 'Altavoz', marca: null, modelo: null });
});

test('recibo de la luz: ni elementoSugerido ni elementoNuevo', () => {
  const s = sanearSugerenciaDocumento(
    { tipo: 'factura', proveedor: 'Iberdrola', elementoSugerido: null, elementoNuevo: null },
    { elementos: ['Caldera'] },
  );
  assert.equal(s.elementoSugerido, null);
  assert.equal(s.elementoNuevo, null);
});
