#!/usr/bin/env node
// scripts/generar_textos_legales.js
//
// Copia docs/legal/terminos.md y docs/legal/privacidad.md (los textos que
// redacta legal) como constantes Dart en
// packages/repara_ui/lib/legal/textos_legales.dart, para que las apps los
// muestren como texto nativo sin red ni assets (feat/legal-nativo,
// diciembre 2026).
//
// Uso (desde la raíz del repo): node scripts/generar_textos_legales.js
//
// Al cambiar un texto legal: edita el .md, ejecuta este script, sube
// kVersionLegalVigente (packages/repara_core/lib/aceptacion_legal.dart) a la
// fecha de la línea «Versión: …» y pasa los tests (textos_legales_test.dart
// comprueba que todo cuadra).
const fs = require('node:fs');
const path = require('node:path');

const raiz = path.resolve(__dirname, '..');
const destino = path.join(raiz, 'packages/repara_ui/lib/legal/textos_legales.dart');

function leer(nombre) {
  const texto = fs.readFileSync(path.join(raiz, 'docs/legal', nombre), 'utf8').replace(/\r\n/g, '\n');
  // Se embebe como r'''…''': no puede contener la secuencia de cierre.
  if (texto.includes("'''")) throw new Error(`${nombre} contiene ''' y no se puede embeber.`);
  return texto.endsWith('\n') ? texto : `${texto}\n`;
}

const salida = `// GENERADO por scripts/generar_textos_legales.js a partir de
// docs/legal/*.md -- no editar a mano: edita el .md y vuelve a generar.

/// Términos de uso (docs/legal/terminos.md).
const String textoTerminosMd = r'''
${leer('terminos.md')}''';

/// Política de privacidad (docs/legal/privacidad.md).
const String textoPrivacidadMd = r'''
${leer('privacidad.md')}''';
`;

fs.mkdirSync(path.dirname(destino), { recursive: true });
fs.writeFileSync(destino, salida);
console.log(`Generado ${path.relative(raiz, destino)}`);
