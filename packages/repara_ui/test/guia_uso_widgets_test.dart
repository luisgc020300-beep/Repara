// Guías de uso con apartados plegables (CEO, 2026-12-23).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/guia_uso_widgets.dart';

void main() {
  testWidgets('los apartados se abren al tocarlos; el primero viene abierto', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: const GuiaUsoVista(
          titulo: 'Guía',
          intro: 'Intro',
          secciones: [
            GuiaSeccion(
              icono: Icons.info_outline,
              titulo: 'Primero',
              abierta: true,
              bloques: [GuiaParrafo('Texto abierto')],
            ),
            GuiaSeccion(
              icono: Icons.info_outline,
              titulo: 'Segundo',
              bloques: [GuiaParrafo('Texto cerrado')],
            ),
          ],
          preguntas: [GuiaPregunta(pregunta: '¿Algo?', respuesta: 'Sí.')],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Texto abierto'), findsOneWidget);
    expect(find.text('Texto cerrado'), findsNothing);
    await tester.tap(find.text('Segundo'));
    await tester.pumpAndSettle();
    expect(find.text('Texto cerrado'), findsOneWidget);
    expect(find.text('Preguntas frecuentes'), findsOneWidget);
  });
}
