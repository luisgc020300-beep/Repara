// test/screens/pro/control_economico_pro_tab_test.dart
//
// Control económico (ampliación REPARA Pro, Fase 2, noviembre 2026): el
// desglose NO debe mezclar conceptos -- presupuestado, cambios aprobados,
// importe acordado, cobrado y pendiente son cinco números distintos, cada
// uno calculado con la fórmula verificada contra functions/index.js (ver
// el plan de esta fase).
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_pro/screens/control_economico_pro_tab.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/profesional_service.dart';

const _uid = 'pro-1';

void _limpiarOverrides() {
  ProfesionalService.debugFirestoreOverride = null;
  ProfesionalService.debugUidOverride = null;
  RegistroService.debugFirestoreOverride = null;
  PagoService.debugFirestoreOverride = null;
  PresupuestoService.debugFirestoreOverride = null;
  CambioAlcanceService.debugFirestoreOverride = null;
}

void _aplicarOverrides(FakeFirebaseFirestore db) {
  ProfesionalService.debugFirestoreOverride = db;
  ProfesionalService.debugUidOverride = _uid;
  RegistroService.debugFirestoreOverride = db;
  PagoService.debugFirestoreOverride = db;
  PresupuestoService.debugFirestoreOverride = db;
  CambioAlcanceService.debugFirestoreOverride = db;
}

void main() {
  tearDown(_limpiarOverrides);

  testWidgets(
    'presupuesto aceptado (200€) + cambio de alcance aprobado (50€) + pago de 100€ -> desglose correcto, nunca mezclado',
    (tester) async {
      final db = FakeFirebaseFirestore();
      await db.collection('users').doc(_uid).set({
        'registrosProRefs': [
          {
            'casaId': 'c1',
            'elementoId': 'e1',
            'elementoNombre': 'Caldera',
            'registroId': 'r1',
            'registroTitulo': 'Revisión caldera',
            'casaNombre': 'Casa Norte',
          },
        ],
      });

      final r1 = db
          .collection('casas')
          .doc('c1')
          .collection('elementos')
          .doc('e1')
          .collection('registros')
          .doc('r1');
      await r1.set({
        'elementoNombre': 'Caldera',
        'tipo': 'reparacion',
        'esConProfesional': true,
        'titulo': 'Revisión caldera',
        'estado': 'presupuestado',
        'fecha': Timestamp.now(),
        // El servidor ya suma aceptado + cambios aprobados en este campo
        // (responderPresupuesto + responderCambioAlcance) -- se seedea tal
        // cual lo dejaría la Cloud Function real: 200 + 50 = 250.
        'presupuesto': 250,
      });
      await r1.collection('presupuestos').doc('p1').set({
        'numero': 1,
        'version': 1,
        'estado': 'aceptado',
        'lineas': [],
        'subtotal': 200,
        'iva': 0,
        'total': 200,
        'fechaCreacion': Timestamp.now(),
      });
      await r1.collection('cambiosAlcance').doc('ca1').set({
        'titulo': 'Pieza adicional',
        'estado': 'aprobado',
        'importeAdicional': 50,
        'createdAt': Timestamp.now(),
      });
      await r1.collection('pagos').doc('pg1').set({
        'fecha': Timestamp.now(),
        'importe': 100,
      });

      _aplicarOverrides(db);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const ControlEconomicoProTab(),
        ),
      );
      await tester.pumpAndSettle();

      // Formato español (prueba del padre del CEO, diciembre 2026). Varias
      // cifras salen en más de un sitio legítimo (KPI, desglose, sección
      // Presupuestos con presupuesto + cambios, saldo pendiente) --
      // findsWidgets en esas, no findsOneWidget.
      expect(
        find.text('200,00 €'),
        findsWidgets,
        reason:
            'Presupuestado = total del presupuesto aceptado, no el acordado',
      );
      expect(
        find.text('50,00 €'),
        findsOneWidget,
        reason: 'Cambios de alcance aprobados, por separado',
      );
      expect(
        find.text('250,00 €'),
        findsWidgets,
        reason: 'Importe acordado = registro.presupuesto (200 + 50)',
      );
      expect(
        find.text('100,00 €'),
        findsWidgets,
        reason: 'Total cobrado = solo los pagos reales',
      );
      expect(
        find.text('150,00 €'),
        findsWidgets,
        reason: 'Pendiente de cobro = 250 - 100',
      );
      expect(find.textContaining('.00 €'), findsNothing);
    },
  );

  testWidgets(
    'sin ningún trabajo, los indicadores salen en 0 y no se muestran listas fantasma',
    (tester) async {
      // La pantalla es larga (KPIs + gráficos + varias secciones) -- un
      // surface de test más alto evita que las últimas secciones queden
      // fuera del viewport "visible" para los finders (mismo fix que en
      // trabajos_pro_tab_test.dart, pero en vertical).
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = FakeFirebaseFirestore();
      await db.collection('users').doc(_uid).set({'registrosProRefs': []});
      _aplicarOverrides(db);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const ControlEconomicoProTab(),
        ),
      );
      await tester.pumpAndSettle();

      // Recortada a totales y gráficas (diseño 2026-12-22): las listas de
      // saldo pendiente y de presupuestos viven en Pagos y Presupuestos.
      expect(find.text('0,00 €'), findsWidgets);
      expect(find.text('Sin cobros registrados todavía.'), findsOneWidget);
      expect(find.text('Trabajos con saldo pendiente'), findsNothing);
      expect(find.text('Presupuestos'), findsNothing);
    },
  );

  testWidgets('el periodo se elige con el botón de filtro, sin pastillas', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    await db.collection('users').doc(_uid).set({'registrosProRefs': []});
    _aplicarOverrides(db);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: const ControlEconomicoProTab(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('Este mes'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('economico-filtro-periodo')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Este año').last);
    await tester.pumpAndSettle();
    expect(find.text('Este año'), findsOneWidget);
    expect(find.textContaining('cobrado (este año)'), findsOneWidget);
  });
}
