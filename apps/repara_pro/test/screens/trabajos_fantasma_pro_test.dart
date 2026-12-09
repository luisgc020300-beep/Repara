// apps/repara_pro/test/screens/trabajos_fantasma_pro_test.dart
//
// Trabajos fantasma (prueba del CEO en iPhone, 2026-12-09): Pro listaba un
// trabajo («Reparación piscina · Casa prueba · Sin presupuestar») cuyo
// registro ya no existía, porque users/{uid}.registrosProRefs nunca se
// limpiaba. El agregador (Inicio, Trabajos, Clientes, Control económico)
// oculta ahora las refs cuyo Registro no se puede leer -- snapshot vacío o
// permission-denied, que es lo que de verdad devuelve Firestore al
// profesional --, pero nunca mientras ese Registro todavía está cargando ni
// por un error de red.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/profesional_service.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_core/stream_sharing.dart';
import 'package:repara_pro/screens/trabajo_pro_agregado.dart';
import 'package:repara_pro/screens/trabajos_pro_tab.dart';
import 'package:repara_pro/services/trabajo_profesional_service.dart';

const _uid = 'pro-1';

Map<String, dynamic> _ref(String registroId, String titulo) => {
  'casaId': 'c1',
  'elementoId': 'e1',
  'elementoNombre': 'Piscina',
  'registroId': registroId,
  'registroTitulo': titulo,
  'casaNombre': 'Casa prueba',
};

/// r-vivo existe; r-borrado y r-denegado están en las refs pero no en
/// Firestore (r-denegado además se simula como permission-denied).
Future<FakeFirebaseFirestore> _seed() async {
  final db = FakeFirebaseFirestore();
  await db.collection('users').doc(_uid).set({
    'registrosProRefs': [
      _ref('r-vivo', 'Cambio de bomba'),
      _ref('r-borrado', 'Reparación piscina'),
      _ref('r-denegado', 'Limpieza filtro'),
    ],
  });
  await db
      .collection('casas')
      .doc('c1')
      .collection('elementos')
      .doc('e1')
      .collection('registros')
      .doc('r-vivo')
      .set({
        'elementoNombre': 'Piscina',
        'tipo': 'reparacion',
        'esConProfesional': true,
        'titulo': 'Cambio de bomba',
        'estado': 'nuevo',
        'fecha': Timestamp.now(),
      });
  return db;
}

Stream<Registro?> _registroReal(
  FakeFirebaseFirestore db,
  String casaId,
  String elementoId,
  String registroId,
) => db
    .collection('casas')
    .doc(casaId)
    .collection('elementos')
    .doc(elementoId)
    .collection('registros')
    .doc(registroId)
    .snapshots()
    .map((d) => d.exists ? Registro.fromDoc(d) : null);

void _usar(
  FakeFirebaseFirestore db, {
  Map<String, Stream<Registro?>> especiales = const {},
}) {
  ProfesionalService.debugFirestoreOverride = db;
  ProfesionalService.debugUidOverride = _uid;
  RegistroService.debugFirestoreOverride = db;
  RegistroService.debugStreamRegistroOverride = (c, e, r) =>
      especiales[r] ?? _registroReal(db, c, e, r);
  PagoService.debugFirestoreOverride = db;
  PresupuestoService.debugFirestoreOverride = db;
  CambioAlcanceService.debugFirestoreOverride = db;
  TrabajoProfesionalService.debugFirestoreOverride = db;
  TrabajoProfesionalService.debugUidOverride = _uid;
}

Stream<Registro?> _error(String code) => Stream<Registro?>.error(
  FirebaseException(plugin: 'cloud_firestore', code: code),
);

Future<List<TrabajoProAgregado>> _agregados(WidgetTester tester) async {
  late List<TrabajoProAgregado> recibidos;
  await tester.pumpWidget(
    MaterialApp(
      home: TrabajosProAgregadosBuilder(
        builder: (context, trabajos, cargando) {
          recibidos = trabajos;
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return recibidos;
}

void main() {
  setUp(debugLimpiarCacheDeStreamsCompartidos);
  tearDown(() {
    ProfesionalService.debugFirestoreOverride = null;
    ProfesionalService.debugUidOverride = null;
    RegistroService.debugFirestoreOverride = null;
    RegistroService.debugStreamRegistroOverride = null;
    PagoService.debugFirestoreOverride = null;
    PresupuestoService.debugFirestoreOverride = null;
    CambioAlcanceService.debugFirestoreOverride = null;
    TrabajoProfesionalService.debugFirestoreOverride = null;
    TrabajoProfesionalService.debugUidOverride = null;
  });

  testWidgets(
    'oculta las refs cuyo registro no existe o da permission-denied',
    (tester) async {
      _usar(
        await _seed(),
        especiales: {'r-denegado': _error('permission-denied')},
      );
      final trabajos = await _agregados(tester);
      expect(trabajos.map((t) => t.ref.registroId), ['r-vivo']);
    },
  );

  testWidgets('un error de red no oculta el trabajo', (tester) async {
    _usar(
      await _seed(),
      especiales: {
        'r-borrado': _error('unavailable'),
        'r-denegado': _error('unavailable'),
      },
    );
    final trabajos = await _agregados(tester);
    expect(
      trabajos.map((t) => t.ref.registroId).toSet(),
      {'r-vivo', 'r-borrado', 'r-denegado'},
    );
  });

  testWidgets('mientras el registro todavía carga, el trabajo no se oculta', (
    tester,
  ) async {
    final pendiente1 = StreamController<Registro?>();
    final pendiente2 = StreamController<Registro?>();
    addTearDown(pendiente1.close);
    addTearDown(pendiente2.close);
    _usar(
      await _seed(),
      especiales: {
        'r-borrado': pendiente1.stream,
        'r-denegado': pendiente2.stream,
      },
    );
    final trabajos = await _agregados(tester);
    final ids = trabajos.map((t) => t.ref.registroId).toSet();
    expect(ids, containsAll(['r-vivo', 'r-borrado']));
    expect(
      trabajos.firstWhere((t) => t.ref.registroId == 'r-borrado').registro,
      isNull,
    );
  });

  testWidgets('la lista «Trabajos» no muestra el trabajo fantasma', (
    tester,
  ) async {
    _usar(
      await _seed(),
      especiales: {'r-denegado': _error('permission-denied')},
    );
    await tester.pumpWidget(
      MaterialApp(theme: buildReparaLightTheme(), home: const TrabajosProTab()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cambio de bomba'), findsOneWidget);
    expect(find.text('Reparación piscina'), findsNothing);
    expect(find.text('Limpieza filtro'), findsNothing);
  });
}
