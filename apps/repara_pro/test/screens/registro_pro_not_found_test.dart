// test/screens/pro/registro_pro_not_found_test.dart
//
// Mismo fix que elemento_not_found_test.dart/registro_not_found_test.dart
// (auditoría R4, octubre 2026), aplicado al lado profesional de la ficha de
// un registro -- ver el comentario completo en registro_detail_screen.dart.
// Usa FakeFirebaseFirestore, nada de Firebase real.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_pro/screens/registro_pro_detail_screen.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_core/design_tokens.dart';

void main() {
  tearDown(() {
    RegistroService.debugFirestoreOverride = null;
    RegistroService.debugStreamRegistroOverride = null;
  });

  Future<void> abrirConError(WidgetTester tester, String code) async {
    // Lo que devuelve Firestore de verdad al profesional cuando el registro
    // se ha borrado: la regla evalúa resource.data sobre un doc inexistente
    // y responde permission-denied (trabajos fantasma, CEO 2026-12-09).
    RegistroService.debugStreamRegistroOverride = (_, _, _) =>
        Stream<Registro?>.error(
          FirebaseException(plugin: 'cloud_firestore', code: code),
        );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: const RegistroProDetailScreen(
          casaId: 'c1',
          elementoId: 'e-fantasma',
          registroId: 'r-fantasma',
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'un trabajo borrado (permission-denied) muestra "Este trabajo ya no existe."',
    (tester) async {
      await abrirConError(tester, 'permission-denied');
      expect(find.text('Este trabajo ya no existe.'), findsOneWidget);
      expect(find.text('No se pudo cargar este trabajo.'), findsNothing);
      expect(find.byType(AppBar), findsOneWidget);
    },
  );

  testWidgets('not-found también muestra "Este trabajo ya no existe."', (
    tester,
  ) async {
    await abrirConError(tester, 'not-found');
    expect(find.text('Este trabajo ya no existe.'), findsOneWidget);
  });

  testWidgets('un error de red mantiene el aviso genérico', (tester) async {
    await abrirConError(tester, 'unavailable');
    expect(find.text('No se pudo cargar este trabajo.'), findsOneWidget);
    expect(find.text('Este trabajo ya no existe.'), findsNothing);
  });

  testWidgets(
    'abrir, del lado del profesional, la ficha de un evento que no existe muestra un aviso claro, '
    'nunca un spinner infinito',
    (tester) async {
      RegistroService.debugFirestoreOverride = FakeFirebaseFirestore();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const RegistroProDetailScreen(
            casaId: 'c1',
            elementoId: 'e-fantasma',
            registroId: 'r-fantasma',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Este trabajo ya no existe.'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(AppBar), findsOneWidget);
    },
  );
}
