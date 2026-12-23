// Importes que nunca se parten (CEO, 2026-12-23).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/ios_list.dart';

void main() {
  testWidgets('en pantalla estrecha el importe sigue en una línea', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: const Scaffold(
          body: IosValueRow(
            label: 'Cambios de presupuesto aprobados',
            value: '4.950,23 €',
          ),
        ),
      ),
    );
    final valor = tester.widget<Text>(find.text('4.950,23 €'));
    expect(valor.maxLines, 1);
    expect(valor.softWrap, isFalse);
    expect(tester.takeException(), isNull);
    // Una sola línea de alto.
    final alto = tester.getSize(find.text('4.950,23 €')).height;
    expect(alto, lessThan(30));
  });
}
