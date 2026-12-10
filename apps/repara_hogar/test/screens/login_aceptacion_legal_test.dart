// test/screens/login_aceptacion_legal_test.dart
//
// Registro con aceptación de Términos/Privacidad en Hogar (diseño con foto)
// (feat/legal-nativo, diciembre 2026): la casilla sale solo al registrarse,
// empieza sin marcar y sin ella no se crea la cuenta ni se continúa con
// Google. Las ramas que sí llaman a Firebase no se prueban aquí.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/aceptacion_legal.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/legal/casilla_aceptacion_legal.dart';
import 'package:repara_ui/legal/documento_legal_screen.dart';
import 'package:repara_ui/login_screen.dart';

Future<void> _abrirRegistro(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: const LoginScreen(
        app: AppRepara.hogar,
        backgroundImageAsset: 'assets/images/login_background.jpg',
        backgroundImageAssetDark: 'assets/images/login_background_dark.png',
      ),
    ),
  );
  await tester.pump();
  final registrarse = find.text('¿No tienes cuenta? Regístrate');
  await tester.ensureVisible(registrarse);
  await tester.tap(registrarse);
  await tester.pump();
}

Future<void> _tocar(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

void main() {
  tearDown(() => AceptacionLegalService.aceptadaAlRegistrarse = null);

  testWidgets('al entrar (no registro) no hay casilla', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: const LoginScreen(
          app: AppRepara.hogar,
          backgroundImageAsset: 'assets/images/login_background.jpg',
          backgroundImageAssetDark: 'assets/images/login_background_dark.png',
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CasillaAceptacionLegal), findsNothing);
  });

  testWidgets('registro: casilla sin marcar; sin marcarla no crea la cuenta', (
    tester,
  ) async {
    await _abrirRegistro(tester);

    final casilla = find.byKey(const Key('casillaAceptacionLegal'));
    expect(casilla, findsOneWidget);
    expect(tester.widget<Checkbox>(casilla).value, isFalse);

    await tester.enterText(find.widgetWithText(TextFormField, 'Correo'), 'ana@ejemplo.com');
    await tester.enterText(find.widgetWithText(TextFormField, 'Contraseña'), 'secreta123');
    await _tocar(tester, find.text('Crear cuenta'));

    expect(find.text(kErrorAceptacionLegal), findsOneWidget);
    expect(AceptacionLegalService.aceptadaAlRegistrarse, isNull);
  });

  testWidgets('registro: sin marcarla tampoco continúa con Google', (tester) async {
    await _abrirRegistro(tester);
    await _tocar(tester, find.text('Continuar con Google'));

    expect(find.text(kErrorAceptacionLegal), findsOneWidget);
    expect(find.text('No se pudo iniciar sesión con Google.'), findsNothing);
    expect(AceptacionLegalService.aceptadaAlRegistrarse, isNull);
  });

  testWidgets('registro: al marcarla desaparece el aviso', (tester) async {
    await _abrirRegistro(tester);
    await _tocar(tester, find.text('Continuar con Google'));
    expect(find.text(kErrorAceptacionLegal), findsOneWidget);

    await _tocar(tester, find.byKey(const Key('casillaAceptacionLegal')));
    expect(
      tester.widget<Checkbox>(find.byKey(const Key('casillaAceptacionLegal'))).value,
      isTrue,
    );
    expect(find.text(kErrorAceptacionLegal), findsNothing);
  });

  testWidgets('registro: «Términos de uso» abre el texto dentro de la app', (
    tester,
  ) async {
    await _abrirRegistro(tester);
    await tester.ensureVisible(find.byType(CasillaAceptacionLegal));
    await tester.pump();
    await tester.tapOnText(find.textRange.ofSubstring('Términos de uso'));
    await tester.pumpAndSettle();
    expect(find.byType(DocumentoLegalScreen), findsOneWidget);
  });
}
