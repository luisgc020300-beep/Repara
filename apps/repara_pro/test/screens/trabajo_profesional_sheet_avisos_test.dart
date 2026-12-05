// test/screens/trabajo_profesional_sheet_avisos_test.dart
//
// Prueba del CEO (2026-12-05): los avisos de validación salían como SnackBar
// detrás de la hoja inferior y parecía que «Crear trabajo» no hacía nada.
// Ahora se ven dentro de la propia hoja.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_pro/screens/trabajo_profesional_sheet.dart';

void main() {
  testWidgets('crear un trabajo sin título ni cliente avisa dentro de la hoja', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => mostrarEditorTrabajoProfesional(context),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Crear trabajo'));
    await tester.tap(find.text('Crear trabajo'));
    await tester.pumpAndSettle();

    expect(find.text('Ponle un título al trabajo.'), findsOneWidget);
    expect(find.text('Elige un cliente para este trabajo.'), findsOneWidget);
    // Nada de SnackBar escondido detrás de la hoja.
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Nuevo trabajo'), findsOneWidget);
  });
}
