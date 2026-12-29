// Inicio de Hogar con el estilo de la referencia del CEO (2026-12-29):
// tarjeta «Garantías activas» y el enlace «Ver todos ›» de los accesos.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_hogar/screens/home_tab.dart';

Future<void> _montar(
  WidgetTester tester,
  Widget hijo, {
  ThemeData? tema,
  double escala = 1,
}) async {
  tester.view.physicalSize = const Size(375 * 3, 812 * 3);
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
  await tester.pump();
}

void main() {
  test('el enlace de los accesos rápidos dice «Ver todos ›»', () {
    expect(textoVerTodosAccesos, 'Ver todos ›');
  });

  testWidgets('Garantías activas: número en vigor y toque', (tester) async {
    var toques = 0;
    await _montar(
      tester,
      TarjetaGarantiasActivas(enVigor: 2, onTap: () => toques++),
    );
    expect(find.text('Garantías activas'), findsOneWidget);
    expect(find.text('2 en vigor'), findsOneWidget);
    expect(find.text('Ver detalles'), findsOneWidget);
    await tester.tap(find.byType(TarjetaGarantiasActivas));
    expect(toques, 1);
  });

  for (final oscuro in [false, true]) {
    testWidgets(
      'Garantías activas a 375 pt y texto ×1,3 (${oscuro ? 'oscuro' : 'claro'}) sin desbordes',
      (tester) async {
        await _montar(
          tester,
          TarjetaGarantiasActivas(enVigor: 12, onTap: () {}),
          tema: oscuro ? buildReparaDarkTheme() : buildReparaLightTheme(),
          escala: 1.3,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
