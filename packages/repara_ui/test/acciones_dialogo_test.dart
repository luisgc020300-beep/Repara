// Botones de diálogo con margen y, si no caben, apilados a ancho completo
// (CEO, 2026-12-23: «Vincular con Repara Hogar» iba justo).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_dialog.dart';

// En los tests cada letra mide lo mismo que el tamaño de letra (fuente de
// pruebas Ahem): «Vincular con Repara Hogar» ocupa ~350 px, mucho más que en
// un móvil real. Por eso la prueba «con sitio» usa textos cortos.
Future<void> _abrir(
  WidgetTester tester,
  double ancho, {
  String cancelar = 'Ahora no',
  String confirmar = 'Vincular con Repara Hogar',
}) async {
  tester.view.physicalSize = Size(ancho, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => AppDialog.confirm(
              context,
              title: 'Trabajo creado',
              message: 'Para enviar el presupuesto, tu cliente tiene que verlo.',
              cancelLabel: cancelar,
              confirmLabel: confirmar,
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('en móvil estrecho, la principal a ancho completo encima', (
    tester,
  ) async {
    await _abrir(tester, 320);
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey('dialogo-acciones-apiladas')),
      findsOneWidget,
    );
    final principal = tester.getRect(find.text('Vincular con Repara Hogar'));
    final cancelar = tester.getRect(find.text('Ahora no'));
    expect(principal.top, lessThan(cancelar.top));
  });

  testWidgets('con sitio, en una fila', (tester) async {
    await _abrir(tester, 900, cancelar: 'No', confirmar: 'Vincular');
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('dialogo-acciones-apiladas')), findsNothing);
  });
}
