// apps/repara_hogar/test/screens/cita_propia_sheet_test.dart
//
// Citas propias del propietario (CEO, 2027-01-02): la hoja apunta la cita
// (día, hora y nota) en casas/{casaId}/citas y, abierta sobre una cita ya
// apuntada, la cambia o la borra.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/stream_sharing.dart';
import 'package:repara_hogar/screens/cita_propia_sheet.dart';

Future<void> _montar(WidgetTester tester, {Cita? cita, ThemeData? tema}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: tema ?? buildReparaLightTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => mostrarCitaPropiaSheet(
                context,
                casaId: 'c1',
                elementoId: 'e1',
                registroId: 'r1',
                registroTitulo: 'Fuga en el baño',
                cita: cita,
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

void main() {
  late FakeFirebaseFirestore db;
  setUp(() {
    db = FakeFirebaseFirestore();
    CitaService.debugFirestoreOverride = db;
    CitaService.debugUidOverride = 'u1';
  });
  tearDown(() {
    CitaService.debugFirestoreOverride = null;
    CitaService.debugUidOverride = null;
    debugLimpiarCacheDeStreamsCompartidos();
  });

  testWidgets('apunta una cita nueva con su nota, como propia del propietario', (
    tester,
  ) async {
    await _montar(tester);
    expect(find.text('Nueva cita'), findsOneWidget);
    expect(find.text('Día'), findsOneWidget);
    expect(find.text('Hora'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
    expect(find.text('Eliminar cita'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('cita-propia-nota')),
      'El fontanero viene a revisar',
    );
    await tester.tap(find.byKey(const ValueKey('cita-propia-guardar')));
    await tester.pumpAndSettle();

    expect(find.text('Nueva cita'), findsNothing);
    final docs = (await db.collection('casas').doc('c1').collection('citas').get()).docs;
    expect(docs, hasLength(1));
    final cita = Cita.fromDoc(docs.single);
    expect(cita.propia, isTrue);
    expect(cita.creadaPor, 'u1');
    expect(cita.registroId, 'r1');
    expect(cita.titulo, 'El fontanero viene a revisar');
    expect(cita.fecha.hour, 10);
  });

  testWidgets('sobre una cita ya apuntada: la borra tras confirmar', (tester) async {
    final ref = db.collection('casas').doc('c1').collection('citas').doc('p1');
    await ref.set({
      'titulo': 'Viene el técnico',
      'fecha': Timestamp.fromDate(DateTime(2027, 1, 8, 17, 30)),
      'todoElDia': false,
      'casaId': 'c1',
      'elementoId': 'e1',
      'registroId': 'r1',
      'completada': false,
      'propia': true,
      'creadaPor': 'u1',
    });
    final cita = Cita.fromDoc(await ref.get());
    await _montar(tester, cita: cita, tema: buildReparaDarkTheme());
    expect(find.text('Cambiar cita'), findsOneWidget);
    expect(find.text('17:30'), findsOneWidget);
    expect(find.text('Viene el técnico'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cita-propia-eliminar')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();

    expect((await ref.get()).exists, isFalse);
  });
}
