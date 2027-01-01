// functions/sugerencia_documento.js
//
// Saneado en servidor de los campos NUEVOS de la sugerencia de
// classifyDocument (CEO, diciembre 2026: "al añadir el PDF del presupuesto,
// que la IA rellene las líneas"): `lineas`, `titulo`, `descripcion` y
// `notas`; y desde 2026-12-10 `garantiaMeses` y `revisionMeses`.
// Retrocompatible a propósito: el resto de campos (tipo, fecha, importe...)
// se devuelven exactamente como hasta ahora, así que Hogar no nota ningún
// cambio. Sin dependencias de Firebase para poder probarlo con
// `node --test` sin emulador (functions-tests/sugerencia_documento.test.js).
//
// Nada de esto mueve dinero: es solo una SUGERENCIA que el profesional
// revisa y edita antes de enviar. Los totales que cuentan los sigue
// calculando y validando crearPresupuesto (validarLineas + calcularTotales).

const { sanearMesesSugeridos } = require('./finalizar_trabajo');

const IVAS_VALIDOS = [0, 4, 10, 21];
const MAX_LINEAS = 50;

// Mismos topes de cordura que validarLineas() en index.js -- una línea que
// el servidor rechazaría al crear el presupuesto no se propone.
const MAX_CANTIDAD = 100000;
const MAX_PRECIO = 1000000;

/** Número finito a partir de lo que devuelva el modelo ("12,50" incluido). */
function aNumero(valor) {
  if (typeof valor === 'number') return Number.isFinite(valor) ? valor : null;
  if (typeof valor !== 'string') return null;
  let limpio = valor.replace(/€/g, '').replace(/\s/g, '');
  // "1.234,50" (formato español) -> "1234.50"
  if (limpio.includes(',') && limpio.includes('.')) limpio = limpio.replace(/\./g, '');
  limpio = limpio.replace(',', '.');
  if (!limpio) return null;
  const n = Number(limpio);
  return Number.isFinite(n) ? n : null;
}

function texto(valor, max) {
  if (typeof valor !== 'string') return null;
  const limpio = valor.trim();
  return limpio ? limpio.slice(0, max) : null;
}

function redondear(n, decimales) {
  const f = 10 ** decimales;
  return Math.round(n * f) / f;
}

/**
 * Líneas de presupuesto saneadas, o null si no hay ninguna válida. Una
 * línea sin descripción, sin precio o con cantidad/precio fuera de rango
 * se descarta (nunca se "arregla" inventando un valor). La cantidad
 * ausente vale 1; el IVA que no sea 0/4/10/21 queda en null (el cliente
 * pone el 21 % por defecto y el profesional lo ve antes de enviar).
 */
function sanearLineas(lineas) {
  if (!Array.isArray(lineas)) return null;
  const resultado = [];
  for (const l of lineas.slice(0, MAX_LINEAS)) {
    if (!l || typeof l !== 'object') continue;
    const descripcion = texto(l.descripcion, 200);
    if (!descripcion) continue;
    const cantidadBruta = l.cantidad == null ? 1 : aNumero(l.cantidad);
    if (cantidadBruta == null || cantidadBruta <= 0 || cantidadBruta > MAX_CANTIDAD) continue;
    const precio = aNumero(l.precioUnitario);
    if (precio == null || precio < 0 || precio > MAX_PRECIO) continue;
    const ivaBruto = l.ivaPorcentaje == null ? null : aNumero(l.ivaPorcentaje);
    const iva = ivaBruto != null && IVAS_VALIDOS.includes(ivaBruto) ? ivaBruto : null;
    resultado.push({
      descripcion,
      cantidad: redondear(cantidadBruta, 3),
      precioUnitario: redondear(precio, 4),
      ivaPorcentaje: iva,
    });
  }
  return resultado.length ? resultado : null;
}

/**
 * Aparato o producto que describe el documento y que NO está en la lista
 * de elementos de la casa (CEO, 2026-12-30: crear un elemento escaneando
 * su factura, ticket o garantía): {nombre, marca, modelo} o null. Sin
 * nombre no hay elemento que proponer.
 */
function sanearElementoNuevo(valor) {
  if (!valor || typeof valor !== 'object' || Array.isArray(valor)) return null;
  const nombre = texto(valor.nombre, 80);
  if (!nombre) return null;
  return { nombre, marca: texto(valor.marca, 60), modelo: texto(valor.modelo, 60) };
}

/**
 * Devuelve la sugerencia con los campos nuevos saneados. Si [sugerencia] no
 * es un objeto, se devuelve tal cual (null sigue significando "no se pudo
 * leer", como antes).
 *
 * [elementos] (opcional): nombres de los elementos de la casa que se le
 * pasaron a la IA. Si llega, "elementoSugerido" solo se acepta si es uno
 * de ellos (sin distinguir mayúsculas, devolviendo el nombre de la lista);
 * si el modelo propone un nombre que no está, no se pierde: pasa a
 * "elementoNuevo" (si no había ya uno).
 */
function sanearSugerenciaDocumento(sugerencia, { elementos } = {}) {
  if (!sugerencia || typeof sugerencia !== 'object' || Array.isArray(sugerencia)) return sugerencia;
  let elementoSugerido = sugerencia.elementoSugerido;
  let elementoNuevo = sanearElementoNuevo(sugerencia.elementoNuevo);
  if (Array.isArray(elementos)) {
    const propuesto = texto(elementoSugerido, 200);
    const enLista = propuesto
      ? elementos.find((e) => typeof e === 'string' && e.trim().toLowerCase() === propuesto.toLowerCase())
      : undefined;
    elementoSugerido = enLista ?? null;
    if (!enLista && propuesto && !elementoNuevo) {
      elementoNuevo = { nombre: propuesto.slice(0, 80), marca: null, modelo: null };
    }
  }
  // Con un elemento existente no se propone además uno nuevo.
  if (elementoSugerido) elementoNuevo = null;
  return {
    ...sugerencia,
    elementoSugerido: elementoSugerido ?? null,
    elementoNuevo,
    titulo: texto(sugerencia.titulo, 120),
    descripcion: texto(sugerencia.descripcion, 1000),
    notas: texto(sugerencia.notas, 1000),
    lineas: sanearLineas(sugerencia.lineas),
    // «Terminar trabajo» de Pro (CEO, 2026-12-10): meses de garantía y de
    // próxima revisión que diga el documento, enteros 1-120 o null. Solo
    // pre-seleccionan un botón que el profesional confirma.
    garantiaMeses: sanearMesesSugeridos(sugerencia.garantiaMeses),
    revisionMeses: sanearMesesSugeridos(sugerencia.revisionMeses),
  };
}

module.exports = { sanearSugerenciaDocumento, sanearLineas, sanearElementoNuevo, IVAS_VALIDOS };
