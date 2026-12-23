// Guía de uso de Hogar, al día (CEO, 2026-12-23).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_hogar/screens/guia_uso_screen.dart';

void main() {
  testWidgets('cubre las partes nuevas de la app', (tester) async {
    await tester.pumpWidget(
      MaterialApp(theme: buildReparaLightTheme(), home: const GuiaUsoScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Todo lo que hace REPARA Hogar'), findsOneWidget);
    final lista = find.byType(Scrollable).first;
    for (final titulo in [
      'Eventos y trabajos',
      'Un trabajo con profesional',
      'Fotos y portada del trabajo',
      'Garantías',
      'Vincular un trabajo con tu profesional',
      'Expediente de la vivienda',
    ]) {
      await tester.scrollUntilVisible(find.text(titulo), 200, scrollable: lista);
      expect(find.text(titulo), findsOneWidget, reason: titulo);
    }
    // Nunca habla de emitir facturas ni de Verifactu.
    expect(find.textContaining('Verifactu'), findsNothing);
  });
}
