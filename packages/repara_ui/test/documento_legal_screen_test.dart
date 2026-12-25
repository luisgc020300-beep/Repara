// packages/repara_ui/test/documento_legal_screen_test.dart
//
// Textos legales nativos (feat/legal-nativo, diciembre 2026): renderizador
// mínimo de Markdown, pantalla del documento y coherencia entre los textos
// embebidos, docs/legal/*.md y la versión vigente.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/aceptacion_legal.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/legal/documento_legal_screen.dart';
import 'package:repara_ui/legal/markdown_simple.dart';
import 'package:repara_ui/legal/textos_legales.dart';

void main() {
  group('parsearMarkdownSimple', () {
    test('títulos, secciones, párrafos y listas', () {
      final bloques = parsearMarkdownSimple(
        '# Título\n\n**Versión: 1**\n\nLínea uno\nlínea dos.\n\n## 1. Sección\n\n- uno\n- **dos** y tres\n',
      );
      expect(bloques.map((b) => b.tipo).toList(), [
        TipoBloqueMd.titulo,
        TipoBloqueMd.parrafo,
        TipoBloqueMd.parrafo,
        TipoBloqueMd.seccion,
        TipoBloqueMd.elementoLista,
        TipoBloqueMd.elementoLista,
      ]);
      expect(bloques[0].texto, 'Título');
      expect(bloques[1].trozos, [const TrozoMd('Versión: 1', negrita: true)]);
      expect(bloques[2].texto, 'Línea uno línea dos.');
      expect(bloques[3].texto, '1. Sección');
      expect(bloques[5].trozos, [
        const TrozoMd('dos', negrita: true),
        const TrozoMd(' y tres'),
      ]);
    });

    test('negrita en mitad de un párrafo', () {
      expect(parsearNegritas('a **b** c'), [
        const TrozoMd('a '),
        const TrozoMd('b', negrita: true),
        const TrozoMd(' c'),
      ]);
    });

    test('** sin cerrar se deja como texto', () {
      expect(parsearNegritas('a **b'), [const TrozoMd('a **b')]);
    });

    test('elemento de lista partido en dos líneas se une', () {
      final bloques = parsearMarkdownSimple('- uno\n  sigue\n- dos');
      expect(bloques.length, 2);
      expect(bloques[0].texto, 'uno sigue');
    });

    test('los textos reales no dejan marcas sin interpretar', () {
      for (final md in [textoTerminosMd, textoPrivacidadMd]) {
        final bloques = parsearMarkdownSimple(md);
        expect(bloques, isNotEmpty);
        expect(bloques.first.tipo, TipoBloqueMd.titulo);
        for (final b in bloques) {
          expect(b.texto.contains('**'), isFalse, reason: '$b');
          expect(b.texto.startsWith('#'), isFalse, reason: '$b');
        }
      }
    });
  });

  group('textos embebidos', () {
    test('la versión de los textos es la vigente', () {
      expect(textoTerminosMd, contains('**Versión: $kVersionLegalVigente**'));
      expect(
        textoPrivacidadMd,
        contains('**Versión: $kVersionPrivacidadVigente**'),
      );
    });

    test('la privacidad no tiene pendientes y enlaza a las URLs públicas', () {
      expect(textoPrivacidadMd, isNot(contains('PENDIENTE')));
      expect(textoPrivacidadMd, contains('Luis Gómez Cortes'));
      expect(textoPrivacidadMd, contains('ayudaycontactorepara@gmail.com'));
      expect(
        textoPrivacidadMd,
        contains('https://luisgc020300-beep.github.io/Repara/legal/privacidad.html'),
      );
      expect(
        textoPrivacidadMd,
        contains(
          'https://luisgc020300-beep.github.io/Repara/legal/borrado-cuenta.html',
        ),
      );
    });

    // Los .md de docs/legal/ son la fuente; textos_legales.dart se genera con
    // scripts/generar_textos_legales.js. Si existen, deben coincidir.
    for (final (nombre, embebido) in [
      ('terminos.md', textoTerminosMd),
      ('privacidad.md', textoPrivacidadMd),
    ]) {
      final fuente = File('../../docs/legal/$nombre');
      test(
        '$nombre está sincronizado con textos_legales.dart',
        () {
          var texto = fuente.readAsStringSync().replaceAll('\r\n', '\n');
          if (!texto.endsWith('\n')) texto = '$texto\n';
          expect(
            embebido,
            texto,
            reason: 'Ejecuta node scripts/generar_textos_legales.js',
          );
        },
        skip: fuente.existsSync() ? false : 'docs/legal/$nombre no está en este checkout',
      );
    }
  });

  group('DocumentoLegalScreen', () {
    Future<void> abrir(
      WidgetTester tester,
      DocumentoLegal doc, {
      ThemeData? tema,
      double escala = 1,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: tema ?? buildReparaLightTheme(),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(escala)),
            child: DocumentoLegalScreen(documento: doc),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Términos: título en la barra y texto nativo con secciones', (
      tester,
    ) async {
      await abrir(tester, DocumentoLegal.terminos);
      expect(find.widgetWithText(AppBar, 'Términos de uso'), findsOneWidget);
      expect(
        find.textContaining('Términos de uso de Repara'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.textContaining('16. Contacto'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.textContaining('16. Contacto'),
        findsOneWidget,
      );
    });

    testWidgets('Privacidad en modo oscuro y con texto grande, sin desbordes', (
      tester,
    ) async {
      await abrir(
        tester,
        DocumentoLegal.privacidad,
        tema: buildReparaDarkTheme(),
        escala: 2,
      );
      expect(find.widgetWithText(AppBar, 'Política de privacidad'), findsOneWidget);
      expect(
        find.textContaining('Política de privacidad de Repara'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('los títulos de sección se anuncian como encabezados', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await abrir(tester, DocumentoLegal.terminos);
      expect(
        find.bySemanticsLabel(RegExp('Términos de uso de Repara')),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(RegExp('Términos de uso de Repara')),
        ),
        containsSemantics(isHeader: true),
      );
      handle.dispose();
    });
  });
}
