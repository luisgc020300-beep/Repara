// Ficha común de Pro (CEO, 2026-12-23): presupuestos y cambios se crean
// desde el botón fijo; en la cabecera de la sección ya no hay botón y, si
// está vacía, queda un enlace dentro del estado vacío.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/registro.dart' show RolEnTrabajo;
import 'package:repara_ui/cambio_alcance_section.dart';
import 'package:repara_ui/presupuestos_section.dart';

Widget _app(Widget hijo) => MaterialApp(
  theme: buildReparaLightTheme(),
  home: Scaffold(body: SingleChildScrollView(child: hijo)),
);

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  setUp(() {
    final db = FakeFirebaseFirestore();
    PresupuestoService.debugFirestoreOverride = db;
    CambioAlcanceService.debugFirestoreOverride = db;
  });
  tearDown(() {
    PresupuestoService.debugFirestoreOverride = null;
    CambioAlcanceService.debugFirestoreOverride = null;
  });

  testWidgets('presupuestos vacíos: sin botón en cabecera, enlace en el vacío', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const PresupuestosSection(
          casaId: 'c',
          elementoId: 'e',
          registroId: 'r',
          rol: RolEnTrabajo.profesional,
          accionEnCabecera: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Crear presupuesto'), findsNothing);
    expect(find.text('Crear el primer presupuesto'), findsOneWidget);
  });

  testWidgets('cambios: el enlace solo sale con presupuesto aceptado', (
    tester,
  ) async {
    Widget seccion(bool aceptado) => _app(
      CambiosAlcanceSection(
        casaId: 'c',
        elementoId: 'e',
        registroId: 'r',
        rol: RolEnTrabajo.profesional,
        accionEnCabecera: false,
        hayPresupuestoAceptado: aceptado,
      ),
    );
    await tester.pumpWidget(seccion(false));
    await tester.pumpAndSettle();
    expect(find.text('Cambiar / ampliar'), findsNothing);
    expect(find.text('Pedir un cambio de presupuesto'), findsNothing);

    await tester.pumpWidget(seccion(true));
    await tester.pumpAndSettle();
    expect(find.text('Pedir un cambio de presupuesto'), findsOneWidget);
  });
}
