// test/screens/onboarding_casa_screen_test.dart
//
// «Tengo un código» del onboarding (revisión de Pro, 2026-12-04). El canje
// real se sustituye con OnboardingCasaScreen.canjearCodigo; la lógica de
// qué función se llama está en canje_codigo_hogar_test.dart.
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_hogar/screens/onboarding_casa_screen.dart';
import 'package:repara_hogar/services/canje_codigo_hogar.dart';

void main() {
  Widget envolver(Future<ResultadoCanjeHogar> Function(String) canjear) => MaterialApp(
    theme: buildReparaLightTheme(),
    home: OnboardingCasaScreen(canjearCodigo: canjear),
  );

  testWidgets('un solo botón «Tengo un código» abre el campo de código', (tester) async {
    await tester.pumpWidget(envolver((_) async => const ResultadoCanjeHogar.casa('c')));
    expect(find.text('Tengo un código'), findsOneWidget);
    await tester.tap(find.text('Tengo un código'));
    await tester.pumpAndSettle();
    expect(find.text('Escribe tu código'), findsOneWidget);
    expect(find.text('Usar código'), findsOneWidget);
  });

  testWidgets('código de profesional: vuelve a nombrar la casa con el aviso', (tester) async {
    String? recibido;
    await tester.pumpWidget(envolver((c) async {
      recibido = c;
      return const ResultadoCanjeHogar.profesional(titulo: 'Pérgola', profesionalNombre: 'Antonio');
    }));
    await tester.tap(find.text('Tengo un código'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' ab12-cd ');
    await tester.tap(find.text('Usar código'));
    await tester.pumpAndSettle();

    expect(recibido, 'AB12CD');
    expect(find.text('¿Cómo quieres llamar a tu vivienda?'), findsOneWidget);
    expect(find.textContaining('Antonio quiere compartir «Pérgola»'), findsOneWidget);
    expect(find.text('Crear mi casa'), findsOneWidget);
  });

  testWidgets('código que no existe: un único error claro', (tester) async {
    await tester.pumpWidget(envolver(
      (_) async => throw FirebaseException(
        plugin: 'firebase_functions',
        code: 'not-found',
        message: 'No existe ninguna casa con ese código.',
      ),
    ));
    await tester.tap(find.text('Tengo un código'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ZZZZZZ');
    await tester.tap(find.text('Usar código'));
    await tester.pumpAndSettle();

    expect(find.text('Ese código no existe. Revisa que esté bien escrito.'), findsOneWidget);
    expect(find.text('Escribe tu código'), findsOneWidget);
  });
}
