// Acciones al pie de la ficha del trabajo, comunes a Hogar y Pro (CEO,
// 2026-12-26): Finalizar (si se puede), Compartir y Descargar PDF.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/ficha_trabajo/acciones_ficha_trabajo.dart';

Future<void> _montar(
  WidgetTester tester,
  Widget hijo, {
  ThemeData? tema,
  double escala = 1,
  double ancho = 800,
}) async {
  tester.view.physicalSize = Size(ancho * 3, 812 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: tema ?? buildReparaLightTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(escala)),
        child: child!,
      ),
      home: Scaffold(
        body: Padding(padding: const EdgeInsets.all(16), child: hijo),
      ),
    ),
  );
}

void main() {
  testWidgets('las tres acciones con su icono y su texto, y cada una llama a lo suyo', (
    tester,
  ) async {
    final llamadas = <String>[];
    await _montar(
      tester,
      AccionesFichaTrabajo(
        onFinalizar: () => llamadas.add('finalizar'),
        onCompartir: () => llamadas.add('compartir'),
        onDescargarPdf: () => llamadas.add('pdf'),
      ),
    );
    expect(find.text('Finalizar'), findsOneWidget);
    expect(find.text('Compartir'), findsOneWidget);
    expect(find.text('Descargar PDF'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.share_outlined), findsOneWidget);
    expect(find.byIcon(Icons.download_outlined), findsOneWidget);

    await tester.tap(find.text('Finalizar'));
    await tester.tap(find.text('Compartir'));
    await tester.tap(find.text('Descargar PDF'));
    expect(llamadas, ['finalizar', 'compartir', 'pdf']);

    // Las tres tarjetas miden lo mismo.
    final anchos = [
      'ficha-accion-finalizar',
      'ficha-accion-compartir',
      'ficha-accion-descargar-pdf',
    ].map((k) => tester.getSize(find.byKey(ValueKey(k))).width).toSet();
    expect(anchos, hasLength(1));
  });

  testWidgets('sin onFinalizar no sale Finalizar', (tester) async {
    await _montar(
      tester,
      AccionesFichaTrabajo(onCompartir: () {}, onDescargarPdf: () {}),
    );
    expect(find.text('Finalizar'), findsNothing);
    expect(find.text('Compartir'), findsOneWidget);
  });

  testWidgets('generando el PDF: indicador y no se puede pulsar otra vez', (
    tester,
  ) async {
    var pdf = 0;
    await _montar(
      tester,
      AccionesFichaTrabajo(
        onCompartir: () {},
        onDescargarPdf: () => pdf++,
        generandoPdf: true,
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Descargar PDF'));
    expect(pdf, 0);
  });

  for (final oscuro in [false, true]) {
    testWidgets(
      'a 375 pt y texto ×1,3 (${oscuro ? 'oscuro' : 'claro'}): una línea, sin desbordes',
      (tester) async {
        await _montar(
          tester,
          AccionesFichaTrabajo(
            onFinalizar: () {},
            onCompartir: () {},
            onDescargarPdf: () {},
          ),
          tema: oscuro ? buildReparaDarkTheme() : buildReparaLightTheme(),
          escala: 1.3,
          ancho: 375,
        );
        expect(tester.takeException(), isNull);
        for (final t in ['Finalizar', 'Compartir', 'Descargar PDF']) {
          final p = tester.renderObject<RenderParagraph>(find.text(t));
          final unaLinea = TextPainter(
            text: p.text,
            textDirection: TextDirection.ltr,
            textScaler: p.textScaler,
            maxLines: 1,
          )..layout();
          expect(p.size.height, closeTo(unaLinea.height, 0.5), reason: t);
          unaLinea.dispose();
        }
      },
    );
  }
}
