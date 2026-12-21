// functions/fechas_cita.js
//
// Fechas de las citas entre servidor (Cloud Functions corre en UTC) y la app
// (hora de España). Auditoría 2026-12-21, B2: "Proponer otra fecha" a las
// 10:00 quedaba guardada a las 11:00 (12:00 en verano) y los avisos de cita
// salían con la hora en UTC.
//
// - El cliente manda ahora un instante absoluto (ISO con `Z`/offset, o
//   milisegundos). Se respeta tal cual.
// - Compatibilidad con apps ya instaladas: un ISO SIN zona (lo que mandaba
//   `DateTime.toIso8601String()` de un DateTime local) se interpreta como
//   hora de pared de Europe/Madrid, que es lo que el usuario eligió.
// - Los textos de los avisos se formatean siempre en Europe/Madrid.
//
// Sin dependencias de Firebase para poder probarlo con `node --test` sin
// emulador (functions-tests/fechas_cita.test.js).

const ZONA_APP = 'Europe/Madrid';

// ISO local sin zona: 2026-12-22, 2026-12-22T10:00, 2026-12-22T10:00:00.000(000)
const ISO_SIN_ZONA = /^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,9}))?)?)?$/;

/** Desfase (ms) de `zona` respecto a UTC en el instante `ms`. */
function desfaseZona(ms, zona) {
  const partes = {};
  for (const p of new Intl.DateTimeFormat('en-US', {
    timeZone: zona, hourCycle: 'h23',
    year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', second: '2-digit',
  }).formatToParts(new Date(ms))) {
    partes[p.type] = p.value;
  }
  const comoUtc = Date.UTC(
    Number(partes.year), Number(partes.month) - 1, Number(partes.day),
    Number(partes.hour), Number(partes.minute), Number(partes.second),
  );
  return comoUtc - (ms - (ms % 1000));
}

/** Hora de pared en `zona` -> instante (Date). */
function horaDePared(componentes, zona) {
  const [anio, mes, dia, hora, minuto, segundo, msec] = componentes;
  const comoUtc = Date.UTC(anio, mes - 1, dia, hora, minuto, segundo, msec);
  // Dos pasadas: la segunda corrige si el desfase cambia (horario de verano).
  let ms = comoUtc - desfaseZona(comoUtc, zona);
  ms = comoUtc - desfaseZona(ms, zona);
  return new Date(ms);
}

/**
 * Convierte lo que manda el cliente en un instante. Devuelve `null` si no es
 * una fecha válida. Acepta milisegundos (número), ISO con zona o ISO sin
 * zona (apps antiguas: hora de España).
 */
function parsearInstanteCita(valor, zona = ZONA_APP) {
  if (typeof valor === 'number') {
    if (!Number.isFinite(valor)) return null;
    const d = new Date(valor);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  if (typeof valor !== 'string') return null;
  const texto = valor.trim();
  const m = ISO_SIN_ZONA.exec(texto);
  if (m) {
    const fraccion = (m[7] || '0').padEnd(3, '0').slice(0, 3);
    const comps = [
      Number(m[1]), Number(m[2]), Number(m[3]),
      Number(m[4] || 0), Number(m[5] || 0), Number(m[6] || 0), Number(fraccion),
    ];
    const [anio, mes, dia, hora, minuto, segundo] = comps;
    if (mes < 1 || mes > 12 || dia < 1 || dia > 31 || hora > 23 || minuto > 59 || segundo > 59) return null;
    const d = horaDePared(comps, zona);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  const d = new Date(texto);
  return Number.isNaN(d.getTime()) ? null : d;
}

/** "22 de diciembre, 10:00" en hora de España, para los avisos. */
function formatearFechaCita(fecha, zona = ZONA_APP) {
  return fecha.toLocaleDateString('es-ES', {
    timeZone: zona, day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit',
  });
}

module.exports = { ZONA_APP, parsearInstanteCita, formatearFechaCita };
