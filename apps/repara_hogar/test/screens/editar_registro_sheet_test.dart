// Editar evento (CEO, 2026-12-30): los mismos campos que al crearlo --
// tipo (solo sin profesional), título, descripción, fecha y, sin
// profesional, la parte económica.
import 'package:cloud_firestore/cloud_firestore.dart' hide Type;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_hogar/screens/editar_registro_sheet.dart';

const _casa = 'casa-1';
const _elemento = 'elem-1';

Registro _registro({String? profesionalUid}) => Registro(
  id: 'reg-1',
  elementoNombre: 'Caldera',
  tipo: TipoRegistro.reparacion,
  esConProfesional: profesionalUid != null,
  titulo: 'Fuga',
  estado: EstadoRegistro.terminado,
  fecha: DateTime(2026, 11, 3),
  profesionalUid: profesionalUid,
);

Future<FakeFirebaseFirestore> _abrir(
  WidgetTester tester,
  Registro registro,
) async {
  final db = FakeFirebaseFirestore();
  await db
      .collection('casas')
      .doc(_casa)
      .collection('elementos')
      .doc(_elemento)
      .collection('registros')
      .doc(registro.id)
      .set(registro.toMap());
  RegistroService.debugFirestoreOverride = db;
  addTearDown(() => RegistroService.debugFirestoreOverride = null);
  tester.view.physicalSize = const Size(800 * 3, 2400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => mostrarEditarRegistroSheet(
              context,
              casaId: _casa,
              elementoId: _elemento,
              registro: registro,
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return db;
}

void main() {
  testWidgets('sin profesional: tipo editable, fecha y guardar escribe tipo y fecha', (
    tester,
  ) async {
    final db = await _abrir(tester, _registro());
    expect(find.byKey(const ValueKey('editar-registro-tipos')), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(TipoRegistro.values.length));
    expect(find.byKey(const ValueKey('editar-registro-fecha')), findsOneWidget);
    expect(find.text('3/11/2026'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, nombreTipoRegistro(TipoRegistro.compra)));
    await tester.pump();
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();

    final doc = await db
        .collection('casas')
        .doc(_casa)
        .collection('elementos')
        .doc(_elemento)
        .collection('registros')
        .doc('reg-1')
        .get();
    expect(doc.data()!['tipo'], 'compra');
    expect(doc.data()!['fecha'], isA<Timestamp>());
    expect((doc.data()!['fecha'] as Timestamp).toDate(), DateTime(2026, 11, 3));
  });

  testWidgets('con profesional: el tipo se ve pero no se cambia', (tester) async {
    final db = await _abrir(tester, _registro(profesionalUid: 'pro-1'));
    expect(find.byKey(const ValueKey('editar-registro-tipos')), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.byKey(const ValueKey('editar-registro-tipo-fijo')), findsOneWidget);
    expect(find.text(nombreTipoRegistro(TipoRegistro.reparacion)), findsOneWidget);
    expect(find.byKey(const ValueKey('editar-registro-fecha')), findsOneWidget);

    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    final doc = await db
        .collection('casas')
        .doc(_casa)
        .collection('elementos')
        .doc(_elemento)
        .collection('registros')
        .doc('reg-1')
        .get();
    expect(doc.data()!['tipo'], 'reparacion');
  });
}
