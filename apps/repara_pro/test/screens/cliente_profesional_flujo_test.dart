// test/screens/pro/cliente_profesional_flujo_test.dart
//
// Clientes/trabajos privados (Fase 1, noviembre 2026): crear un cliente
// privado lo hace aparecer en la lista combinada de ClientesProTab con la
// insignia "Privado" (distinta de un cliente derivado de un trabajo
// compartido), y desde su ficha se puede crear un trabajo privado sin
// depender de ninguna invitación de REPARA Hogar.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_pro/screens/clientes_pro_tab.dart';
import 'package:repara_pro/services/cliente_profesional_service.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_pro/services/trabajo_profesional_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/primer_uso_service.dart';
import 'package:repara_core/profesional_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _uid = 'pro-1';

void _limpiarOverrides() {
  ProfesionalService.debugFirestoreOverride = null;
  ProfesionalService.debugUidOverride = null;
  RegistroService.debugFirestoreOverride = null;
  PagoService.debugFirestoreOverride = null;
  PresupuestoService.debugFirestoreOverride = null;
  CambioAlcanceService.debugFirestoreOverride = null;
  ClienteProfesionalService.debugFirestoreOverride = null;
  ClienteProfesionalService.debugUidOverride = null;
  TrabajoProfesionalService.debugFirestoreOverride = null;
  TrabajoProfesionalService.debugUidOverride = null;
}

Future<FakeFirebaseFirestore> _crearDbVacia() async {
  final db = FakeFirebaseFirestore();
  await db.collection('users').doc(_uid).set({'registrosProRefs': []});
  ProfesionalService.debugFirestoreOverride = db;
  ProfesionalService.debugUidOverride = _uid;
  RegistroService.debugFirestoreOverride = db;
  PagoService.debugFirestoreOverride = db;
  PresupuestoService.debugFirestoreOverride = db;
  CambioAlcanceService.debugFirestoreOverride = db;
  ClienteProfesionalService.debugFirestoreOverride = db;
  ClienteProfesionalService.debugUidOverride = _uid;
  TrabajoProfesionalService.debugFirestoreOverride = db;
  TrabajoProfesionalService.debugUidOverride = _uid;
  return db;
}

void main() {
  tearDown(_limpiarOverrides);
  // Sin esto, el primer toque en "+" de cada test mostraría el diálogo de
  // ayuda "¿Qué es un cliente privado?" (ver trabajos_pro_tab.dart y
  // clientes_pro_tab.dart, auditoría de calidad noviembre 2026) en vez de
  // abrir la hoja directamente -- este archivo no es el que prueba ese
  // diálogo (ver ayuda_primer_uso_pro_test.dart).
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await PrimerUsoService.marcarVisto('nuevo_cliente_privado');
  });

  testWidgets(
    'crear un cliente lo muestra en la pestaña Clientes, sin insignia PRIVADO',
    (tester) async {
      await _crearDbVacia();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const ClientesProTab(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Nombre'),
        'María López',
      );
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      expect(find.text('María López'), findsOneWidget);
      expect(find.text('Clientes (1)'), findsOneWidget);
      expect(find.text('PRIVADO'), findsNothing);
    },
  );

  testWidgets(
    'crear un trabajo privado desde la ficha del cliente lo hace aparecer en su historial',
    (tester) async {
      await _crearDbVacia();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const ClientesProTab(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Nombre'),
        'María López',
      );
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('María López'));
      await tester.pumpAndSettle();

      expect(
        find.text('Sin trabajos todavía con este cliente.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Nuevo trabajo'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Título'),
        'Cambiar grifo',
      );
      await tester.tap(find.text('Crear trabajo'));
      await tester.pumpAndSettle();

      expect(find.text('Cambiar grifo'), findsOneWidget);
      expect(find.text('Abierto'), findsOneWidget);
    },
  );
}
