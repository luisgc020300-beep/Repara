// apps/repara_hogar/test/screens/registro_no_disponible_test.dart
//
// Trabajos fantasma (prueba del CEO, 2026-12-09), por coherencia con Pro: si
// el registro ya no existe -- o se ha perdido el acceso, que Firestore
// devuelve como permission-denied y no como snapshot vacío -- la ficha dice
// "Este evento ya no existe." en vez de "No se pudo cargar este evento.".
// Un error de otro tipo (red) mantiene el aviso genérico. No cambia ninguna
// regla de permisos: solo el texto que ve el usuario.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_hogar/models/casa.dart';
import 'package:repara_hogar/screens/registro_detail_screen.dart';

const _casa = Casa(
  id: 'c1',
  nombre: 'Mi casa',
  ownerUid: 'u1',
  members: ['u1'],
  memberProfiles: {},
);

Future<void> _abrir(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: const RegistroDetailScreen(
        casa: _casa,
        elementoId: 'e-fantasma',
        registroId: 'r-fantasma',
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _conError(String code) {
  RegistroService.debugStreamRegistroOverride = (_, _, _) =>
      Stream<Registro?>.error(
        FirebaseException(plugin: 'cloud_firestore', code: code),
      );
}

void main() {
  tearDown(() {
    RegistroService.debugFirestoreOverride = null;
    RegistroService.debugStreamRegistroOverride = null;
  });

  testWidgets('un evento que no existe muestra "Este evento ya no existe."', (
    tester,
  ) async {
    RegistroService.debugFirestoreOverride = FakeFirebaseFirestore();
    await _abrir(tester);
    expect(find.text('Este trabajo ya no existe.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('permission-denied se trata como "ya no existe"', (
    tester,
  ) async {
    _conError('permission-denied');
    await _abrir(tester);
    expect(find.text('Este trabajo ya no existe.'), findsOneWidget);
    expect(find.text('No se pudo cargar este trabajo.'), findsNothing);
    expect(find.byType(AppBar), findsOneWidget);
  });

  testWidgets('un error de red mantiene "No se pudo cargar este evento."', (
    tester,
  ) async {
    _conError('unavailable');
    await _abrir(tester);
    expect(find.text('No se pudo cargar este trabajo.'), findsOneWidget);
  });
}
