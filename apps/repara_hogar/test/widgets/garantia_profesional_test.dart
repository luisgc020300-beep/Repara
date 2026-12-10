// apps/repara_hogar/test/widgets/garantia_profesional_test.dart
//
// Hogar ve lo que el profesional declaró al terminar en Pro (CEO,
// 2026-12-10): garantía con fecha de fin y «Declarada por …», próxima
// revisión, y el botón de contacto solo con el teléfono que el propietario
// ya tiene guardado de él en los contactos de la casa (decisión 4). En el
// elemento, la atribución desaparece si el propietario cambia la fecha.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_hogar/models/contacto.dart';
import 'package:repara_hogar/models/elemento.dart';
import 'package:repara_hogar/services/contacto_service.dart';
import 'package:repara_hogar/widgets/garantia_profesional.dart';

Registro _registro({
  int? garantiaMeses,
  DateTime? garantiaHasta,
  int? revisionMeses,
  DateTime? proximaRevision,
  DeclaracionProfesional? declaracion,
}) => Registro(
  id: 'r1',
  elementoNombre: 'Grifo cocina',
  tipo: TipoRegistro.reparacion,
  esConProfesional: true,
  titulo: 'Cambio de grifo',
  estado: EstadoRegistro.pendienteConfirmacion,
  fecha: DateTime(2026, 12, 1),
  garantiaMeses: garantiaMeses,
  garantiaAlcance: garantiaMeses != null && garantiaMeses > 0 ? 'Cambio de grifo' : null,
  garantiaHasta: garantiaHasta,
  revisionMeses: revisionMeses,
  proximaRevision: proximaRevision,
  garantiaDeclaradaPor: declaracion,
);

Future<void> _pintar(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pump();
}

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));

  testWidgets('muestra la garantía, quién la declaró y la próxima revisión', (tester) async {
    await _pintar(
      tester,
      SeccionFinTrabajo(
        registro: _registro(
          garantiaMeses: 24,
          garantiaHasta: DateTime(2028, 12, 10, 12),
          revisionMeses: 12,
          proximaRevision: DateTime(2027, 12, 10, 12),
          declaracion: const DeclaracionProfesional(nombre: 'Fontanería Pérez', uid: 'p1'),
        ),
      ),
    );
    expect(find.text('Al terminar'), findsOneWidget);
    expect(find.text('10 diciembre 2028'), findsOneWidget);
    expect(find.text('2 años · Cambio de grifo'), findsOneWidget);
    expect(find.text('10 diciembre 2027'), findsOneWidget);
    expect(find.text('Declarada por Fontanería Pérez'), findsOneWidget);
  });

  testWidgets('sin garantía pero con revisión: «Recomendada por …»', (tester) async {
    await _pintar(
      tester,
      SeccionFinTrabajo(
        registro: _registro(
          garantiaMeses: 0,
          revisionMeses: 6,
          proximaRevision: DateTime(2027, 6, 10, 12),
          declaracion: const DeclaracionProfesional(nombre: 'Clima Sur'),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('fin-garantia')), findsNothing);
    expect(find.text('Recomendada por Clima Sur'), findsOneWidget);
  });

  testWidgets('un trabajo sin nada declarado no pinta la sección', (tester) async {
    final r = _registro(garantiaMeses: 0, revisionMeses: 0);
    expect(SeccionFinTrabajo.tieneContenido(r), isFalse);
    await _pintar(tester, SeccionFinTrabajo(registro: r));
    expect(find.text('Al terminar'), findsNothing);
  });

  Contacto contacto({String id = 'c1', String telefono = '600999888', String? vinculado}) => Contacto(
    id: id,
    nombre: 'Juan fontanero',
    telefono: telefono,
    tipo: TipoContacto.particular,
    profesionalUidVinculado: vinculado,
  );

  test('contactoDelProfesional: solo el contacto vinculado a su cuenta y con teléfono', () {
    const d = DeclaracionProfesional(nombre: 'Fontanería Pérez', uid: 'p1');
    expect(contactoDelProfesional([contacto(vinculado: 'otro'), contacto(id: 'c2', vinculado: 'p1')], d)?.id, 'c2');
    expect(contactoDelProfesional([contacto(vinculado: 'p1', telefono: '  ')], d), isNull);
    // Mismo nombre pero sin vincular: nunca se adivina.
    expect(contactoDelProfesional([contacto()], d), isNull);
    expect(contactoDelProfesional([contacto(vinculado: 'p1')], const DeclaracionProfesional(nombre: 'Sin uid')), isNull);
  });

  testWidgets('botón de contacto con el teléfono guardado en los contactos de la casa', (tester) async {
    final db = FakeFirebaseFirestore();
    ContactoService.debugFirestoreOverride = db;
    addTearDown(() => ContactoService.debugFirestoreOverride = null);
    await db.collection('casas').doc('casa1').collection('contactos').doc('c1').set({
      'nombre': 'Juan fontanero',
      'telefono': '600999888',
      'tipo': 'particular',
      'profesionalUidVinculado': 'p1',
    });

    await _pintar(
      tester,
      const BotonContactarProfesional(
        casaId: 'casa1',
        declaracion: DeclaracionProfesional(nombre: 'Fontanería Pérez', uid: 'p1'),
      ),
    );
    await tester.pump();
    expect(find.text('Contactar con Fontanería Pérez'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('contactar-profesional')));
    await tester.pumpAndSettle();
    expect(find.text('600999888'), findsOneWidget);
    expect(find.text('Llamar'), findsOneWidget);
    expect(find.text('Abrir chat de WhatsApp'), findsOneWidget);
  });

  testWidgets('sin el profesional en los contactos de la casa no hay botón', (tester) async {
    final db = FakeFirebaseFirestore();
    ContactoService.debugFirestoreOverride = db;
    addTearDown(() => ContactoService.debugFirestoreOverride = null);
    await db.collection('casas').doc('casa1').collection('contactos').doc('c1').set({
      'nombre': 'Fontanería Pérez',
      'telefono': '600999888',
      'tipo': 'particular',
    });

    await _pintar(
      tester,
      const BotonContactarProfesional(
        casaId: 'casa1',
        declaracion: DeclaracionProfesional(nombre: 'Fontanería Pérez', uid: 'p1'),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('contactar-profesional')), findsNothing);
  });

  test('Elemento: la atribución solo vale mientras la fecha sea la declarada', () async {
    final db = FakeFirebaseFirestore();
    final hasta = Timestamp.fromDate(DateTime.utc(2028, 12, 10, 12));
    final revision = Timestamp.fromDate(DateTime.utc(2027, 12, 10, 12));
    final ref = db.collection('elementos').doc('e1');
    await ref.set({
      'nombre': 'Grifo',
      'garantiaHasta': hasta,
      'garantiaDeclaradaPor': {'uid': 'p1', 'nombre': 'Fontanería Pérez', 'hasta': hasta},
      'proximoMantenimiento': revision,
      'revisionRecomendadaPor': {'uid': 'p1', 'nombre': 'Fontanería Pérez', 'fecha': revision},
    });
    var el = Elemento.fromDoc(await ref.get());
    expect(el.garantiaDeclaradaVigente?.nombre, 'Fontanería Pérez');
    expect(el.revisionRecomendadaVigente?.uid, 'p1');

    // El propietario edita la próxima revisión en Hogar.
    await ref.update({'proximoMantenimiento': Timestamp.fromDate(DateTime(2027, 3, 1))});
    el = Elemento.fromDoc(await ref.get());
    expect(el.revisionRecomendadaVigente, isNull);
    expect(el.garantiaDeclaradaVigente, isNotNull);
  });
}
