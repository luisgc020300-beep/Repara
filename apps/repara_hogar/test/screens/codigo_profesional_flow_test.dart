// «Código de un profesional» desde Hogar (CEO, 2026-12-23). Desde
// 2026-12-30 primero se enseña el trabajo y después «¿Dónde lo guardo?».
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_hogar/models/casa.dart';
import 'package:repara_hogar/models/invitacion_hogar.dart';
import 'package:repara_hogar/screens/codigo_profesional_flow.dart';
import 'package:repara_hogar/screens/trabajo_recibido_flow.dart';
import 'package:repara_hogar/services/elemento_service.dart';
import 'package:repara_hogar/services/habitacion_service.dart';

InvitacionHogar _inv(
  String id,
  String titulo,
  DateTime creada, {
  String? descripcion,
  double? importe,
  DateTime? cita,
}) => InvitacionHogar(
  id: id,
  titulo: titulo,
  descripcion: descripcion,
  presupuestoEstimado: importe,
  fechaProgramada: cita,
  propietarioUid: 'yo',
  profesionalUid: 'pro-1',
  profesionalNombre: 'Paco',
  estado: EstadoInvitacionHogar.pendiente,
  createdAt: creada,
);

const _casa = Casa(
  id: 'c1',
  nombre: 'Mi casa',
  ownerUid: 'yo',
  members: ['yo'],
  memberProfiles: {},
);

Future<void> _sembrarCasa() async {
  final db = FakeFirebaseFirestore();
  final casa = db.collection('casas').doc('c1');
  await casa.collection('habitaciones').doc('h1').set({
    'nombre': 'Jardín',
    'orden': 0,
  });
  await casa.collection('elementos').doc('e1').set({
    'nombre': 'Pérgola',
    'habitacionId': 'h1',
    'createdAt': Timestamp.fromDate(DateTime(2026, 11, 1)),
  });
  ElementoService.debugFirestoreOverride = db;
  HabitacionService.debugFirestoreOverride = db;
}

Future<void> _abrirYCanjear(WidgetTester tester, {String? elementoId}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => anadirTrabajoConCodigo(
              context,
              casa: _casa,
              elementoId: elementoId,
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField), 'ab12cd');
  await tester.tap(find.text('Continuar'));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    debugCanjearCodigoProfesional = null;
    debugPendientesHogar = null;
    debugResponderInvitacionHogar = null;
    ElementoService.debugFirestoreOverride = null;
    HabitacionService.debugFirestoreOverride = null;
  });

  test('la invitación del canje es la más reciente con ese título', () {
    final inv = invitacionDelCanje(
      [
        _inv('vieja', 'Pérgola', DateTime(2026, 12, 1)),
        _inv('nueva', 'Pérgola', DateTime(2026, 12, 20)),
        _inv('otra', 'Baño', DateTime(2026, 12, 22)),
      ],
      titulo: 'Pérgola',
      profesionalNombre: 'Paco',
    );
    expect(inv?.id, 'nueva');
  });

  testWidgets(
    'desde un elemento: enseña el trabajo, propone ese elemento y lo guarda ahí',
    (tester) async {
      await _sembrarCasa();
      String? aceptadaEn;
      debugCanjearCodigoProfesional = (codigo) async {
        expect(codigo, 'AB12CD');
        return (titulo: 'Arreglar toldo', profesionalNombre: 'Paco');
      };
      debugPendientesHogar = () async => [
        _inv(
          'i1',
          'Arreglar toldo',
          DateTime(2026, 12, 20),
          descripcion: 'Cambiar la lona rota',
          importe: 240,
          cita: DateTime(2027, 1, 8, 10),
        ),
      ];
      debugResponderInvitacionHogar =
          (invitacionId, {elementoId, elementoNombre, habitacionId}) async {
            aceptadaEn = '$invitacionId@$elementoId';
            return null; // sin navegar a la ficha en el test
          };

      await _abrirYCanjear(tester, elementoId: 'e1');

      // Pantalla 1: el trabajo antes que nada.
      expect(find.text('Paco te ha mandado:'), findsOneWidget);
      expect(find.text('Arreglar toldo'), findsOneWidget);
      expect(find.text('Cambiar la lona rota'), findsOneWidget);
      expect(find.text('${240.0.euros} €'), findsOneWidget);
      expect(find.text('8 ene 2027 · 10:00'), findsOneWidget);
      await tester.tap(find.text(textoGuardarEnMiCasa));
      await tester.pumpAndSettle();

      // Pantalla 2: la respuesta ya propuesta, el elemento desde el que se
      // metió el código.
      expect(find.text(textoDondeLoGuardo), findsOneWidget);
      expect(find.text('Pérgola · Jardín'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('donde-guardar-confirmar')));
      await tester.pumpAndSettle();
      expect(aceptadaEn, 'i1@e1');
    },
  );

  testWidgets('«Ahora no» no guarda nada: la invitación queda en Inicio', (
    tester,
  ) async {
    await _sembrarCasa();
    var respuestas = 0;
    debugCanjearCodigoProfesional = (codigo) async =>
        (titulo: 'Arreglar toldo', profesionalNombre: 'Paco');
    debugPendientesHogar = () async => [
      _inv('i1', 'Arreglar toldo', DateTime(2026, 12, 20)),
    ];
    debugResponderInvitacionHogar =
        (invitacionId, {elementoId, elementoNombre, habitacionId}) async {
          respuestas++;
          return null;
        };

    await _abrirYCanjear(tester);
    await tester.tap(find.text('Ahora no'));
    await tester.pumpAndSettle();

    expect(respuestas, 0);
    expect(find.text(textoQuedaEnInicio), findsOneWidget);
  });

  testWidgets('un código no válido enseña el error de siempre', (tester) async {
    debugCanjearCodigoProfesional = (codigo) async =>
        throw FirebaseFunctionsException(
          code: 'not-found',
          message: 'Código no válido',
        );

    await _abrirYCanjear(tester);

    expect(find.text(textoGuardarEnMiCasa), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
