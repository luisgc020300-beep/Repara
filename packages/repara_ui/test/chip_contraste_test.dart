// Prueba del CEO en iPhone (2026-12-22): el chip seleccionado salía con el
// texto oscuro sobre el relleno oscuro. El texto debe ir en brandOn.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';

Color? _colorTexto(WidgetTester tester, String texto) {
  final rich = tester.widget<RichText>(
    find.descendant(of: find.text(texto), matching: find.byType(RichText)),
  );
  return rich.text.style?.color;
}

void main() {
  for (final (nombre, tema, paleta) in [
    ('claro', buildReparaLightTheme(), ReparaColors.light),
    ('oscuro', buildReparaDarkTheme(), ReparaColors.dark),
  ]) {
    testWidgets('chip seleccionado legible en $nombre', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: tema,
          home: Scaffold(
            body: Row(
              children: [
                ChoiceChip(
                  label: const Text('Elegido'),
                  selected: true,
                  onSelected: (_) {},
                ),
                ChoiceChip(
                  label: const Text('Otro'),
                  selected: false,
                  onSelected: (_) {},
                ),
              ],
            ),
          ),
        ),
      );
      expect(_colorTexto(tester, 'Elegido'), paleta.brandOn);
      expect(_colorTexto(tester, 'Otro'), paleta.ink);
    });
  }
}
