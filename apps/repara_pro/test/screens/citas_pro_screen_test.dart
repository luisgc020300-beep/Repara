// apps/repara_pro/test/screens/citas_pro_screen_test.dart
//
// Citas de REPARA Pro (diseño Pro/Hogar homogéneo, CEO 2026-12-22): solo
// vista de mes, los días con citas se ven rellenos y con el número de
// citas, crear una cita la hace aparecer, tocar la cita de un trabajo abre
// la ficha del trabajo y una cita suelta abre el editor.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/primer_uso_service.dart';
import 'package:repara_core/profesional_service.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_pro/screens/citas_pro_screen.dart';
import 'package:repara_pro/screens/registro_pro_detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _uid = 'pro-1';

String _claveDia(DateTime d) => '${d.year}-${d.month}-${d.day}';

Future<FakeFirebaseFirestore> _db() async {
  final db = FakeFirebaseFirestore();
  await db.collection('users').doc(_uid).set({'registrosProRefs': []});
  CitaService.debugFirestoreOverride = db;
  CitaService.debugUidOverride = _uid;
  ProfesionalService.debugFirestoreOverride = db;
  ProfesionalService.debugUidOverride = _uid;
  return db;
}

Future<void> _citaEn(
  FakeFirebaseFirestore db,
  String titulo,
  DateTime fecha, {
  bool conTrabajo = false,
}) => db.collection('profesionales').doc(_uid).collection('citas').add({
  'titulo': titulo,
  'fecha': Timestamp.fromDate(fecha),
  'todoElDia': false,
  'completada': false,
  if (conTrabajo) ...{
    'casaId': 'c1',
    'elementoId': 'e1',
    'registroId': 'r1',
    'registroTitulo': 'Caldera',
    'casaNombre': 'Casa Pérez',
  },
});

Future<void> _montar(WidgetTester tester, {DateTime? dia}) async {
  // Alto de sobra: la barra de filtros empuja la lista del día hacia abajo.
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: CitasProScreen(diaInicial: dia),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));

  // Sin esto, el primer toque en "+" mostraría la ayuda de primer uso en vez
  // de abrir la hoja (eso se prueba en ayuda_primer_uso_pro_test.dart).
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await PrimerUsoService.marcarVisto('nueva_cita_pro');
  });

  tearDown(() {
    CitaService.debugFirestoreOverride = null;
    CitaService.debugUidOverride = null;
    ProfesionalService.debugFirestoreOverride = null;
    ProfesionalService.debugUidOverride = null;
    RegistroService.debugStreamRegistroOverride = null;
  });

  testWidgets('sin citas, el mes muestra el estado vacío del día', (
    tester,
  ) async {
    await _db();
    await _montar(tester);

    // Solo vista de mes: ya no hay Día ni Semana.
    expect(find.text('Calendario'), findsOneWidget);
    expect(find.text('Por trabajos'), findsOneWidget);
    expect(find.text('Día'), findsNothing);
    expect(find.text('Semana'), findsNothing);
    expect(find.text('Nada programado para este día.'), findsOneWidget);
    final mes = DateFormat('MMMM yyyy', 'es_ES').format(DateTime.now());
    final titulo = tester.widget<Text>(find.byKey(const ValueKey('citas-mes')));
    expect(titulo.data!.toLowerCase(), mes);
  });

  testWidgets('crear una cita nueva la hace aparecer y marca el día', (
    tester,
  ) async {
    await _db();
    await _montar(tester);

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Título'),
      'Visita de presupuesto',
    );
    await tester.tap(find.widgetWithText(SwitchListTile, 'Todo el día'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear cita'));
    await tester.pumpAndSettle();

    expect(find.text('Visita de presupuesto'), findsOneWidget);
    final hoy = DateTime.now();
    expect(
      find.byKey(ValueKey('citas-num-${_claveDia(hoy)}')),
      findsOneWidget,
    );
  });

  testWidgets(
    'un día con dos citas muestra el número y al tocar otro día cambia la lista',
    (tester) async {
      final db = await _db();
      final base = DateTime(2027, 3, 10);
      await _citaEn(db, 'Primera', DateTime(2027, 3, 10, 9));
      await _citaEn(db, 'Segunda', DateTime(2027, 3, 10, 12));
      await _citaEn(db, 'Otro día', DateTime(2027, 3, 15, 9));
      await _montar(tester, dia: base);

      final num = tester.widget<Text>(
        find.byKey(ValueKey('citas-num-${_claveDia(base)}')),
      );
      expect(num.data, '2');
      expect(find.text('Miércoles 10 · 2 citas'), findsOneWidget);
      expect(find.text('Primera'), findsOneWidget);
      expect(find.text('Otro día'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('citas-dia-2027-3-15')));
      await tester.pumpAndSettle();
      expect(find.text('Otro día'), findsOneWidget);
      expect(find.text('Primera'), findsNothing);
      // Un día sin citas no lleva número.
      expect(find.byKey(const ValueKey('citas-num-2027-3-11')), findsNothing);
    },
  );

  testWidgets('las flechas cambian de mes', (tester) async {
    await _db();
    await _montar(tester, dia: DateTime(2027, 3, 10));

    await tester.tap(find.byTooltip('Mes siguiente'));
    await tester.pumpAndSettle();
    final titulo = tester.widget<Text>(find.byKey(const ValueKey('citas-mes')));
    expect(titulo.data, 'Abril 2027');
  });

  testWidgets('tocar la cita de un trabajo abre la ficha del trabajo', (
    tester,
  ) async {
    final db = await _db();
    RegistroService.debugStreamRegistroOverride = (_, _, _) =>
        Stream<Registro?>.error(
          FirebaseException(plugin: 'cloud_firestore', code: 'not-found'),
        );
    await _citaEn(db, 'Revisar caldera', DateTime(2027, 3, 10, 10),
        conTrabajo: true);
    await _montar(tester, dia: DateTime(2027, 3, 10));

    // El lápiz abre el editor, sin salir de Citas.
    await tester.tap(find.byTooltip('Editar cita Revisar caldera'));
    await tester.pumpAndSettle();
    expect(find.text('Editar cita'), findsOneWidget);
    expect(find.byType(RegistroProDetailScreen), findsNothing);
    // Con trabajo vinculado la hoja es casi de pantalla completa: tocar
    // arriba no la cierra. Se cierra como el botón atrás.
    Navigator.of(tester.element(find.text('Editar cita'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Editar cita'), findsNothing);

    // Tocar la tarjeta (no el lápiz) abre la ficha del trabajo.
    await tester.tap(
      find.descendant(
        of: find.byWidgetPredicate(
          (w) =>
              w is Card &&
              (w.key is ValueKey<String>) &&
              (w.key! as ValueKey<String>).value.startsWith('citas-cita-'),
        ),
        matching: find.text('Revisar caldera'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(RegistroProDetailScreen), findsOneWidget);
  });

  testWidgets('tocar una cita suelta abre el editor', (tester) async {
    final db = await _db();
    await _citaEn(db, 'Comprar material', DateTime(2027, 3, 10, 10));
    await _montar(tester, dia: DateTime(2027, 3, 10));

    expect(find.byTooltip('Editar cita Comprar material'), findsNothing);
    await tester.tap(find.text('Comprar material'));
    await tester.pumpAndSettle();
    expect(find.text('Editar cita'), findsOneWidget);
    expect(find.byType(RegistroProDetailScreen), findsNothing);
  });

  testWidgets('el filtro Trabajo deja en el calendario solo sus citas', (
    tester,
  ) async {
    final db = await _db();
    await _citaEn(db, 'Revisar caldera', DateTime(2027, 3, 10, 10),
        conTrabajo: true);
    await _citaEn(db, 'Comprar material', DateTime(2027, 3, 10, 12));
    await _montar(tester, dia: DateTime(2027, 3, 10));
    expect(find.text('Comprar material'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('citas-filtro-trabajo')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('T-R1 · Caldera'));
    await tester.pumpAndSettle();

    expect(find.text('Revisar caldera'), findsOneWidget);
    expect(find.text('Comprar material'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('citas-limpiar')));
    await tester.pumpAndSettle();
    expect(find.text('Comprar material'), findsOneWidget);
  });

  testWidgets('modo oscuro: segmento elegido y números de días con citas en blanco', (
    tester,
  ) async {
    final db = await _db();
    await _citaEn(db, 'Visita', DateTime(2027, 3, 10, 9));
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaDarkTheme(),
        home: CitasProScreen(diaInicial: DateTime(2027, 3, 10)),
      ),
    );
    await tester.pumpAndSettle();

    final calendario = tester.widget<Text>(find.text('Calendario'));
    expect(calendario.style?.color, ReparaColors.dark.brandOn);
    final num = tester.widget<Text>(
      find.byKey(const ValueKey('citas-num-2027-3-10')),
    );
    expect(num.style?.color, ReparaColors.dark.brandOn);
  });
}
