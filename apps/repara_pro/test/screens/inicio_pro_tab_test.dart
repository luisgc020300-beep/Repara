// test/screens/pro/inicio_pro_tab_test.dart
//
// Dashboard profesional (ampliación REPARA Pro, Fase 1, noviembre 2026):
// el estado vacío no debe mostrar listas fantasma, y con datos reales los
// KPIs/"Necesita tu atención" deben reflejar lo que hay de verdad.
import 'package:cloud_firestore/cloud_firestore.dart' hide Type;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_pro/screens/citas_pro_screen.dart';
import 'package:repara_pro/screens/inicio_pro_tab.dart';
import 'package:repara_pro/screens/documentos_pro_screen.dart';
import 'package:repara_pro/screens/pagos_pro_screen.dart';
import 'package:repara_pro/screens/presupuestos_pro_screen.dart';
import 'package:repara_pro/screens/repara_pro_shell_screen.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/historial_service.dart';
import 'package:repara_core/invitacion_service.dart';
import 'package:repara_core/notificacion_service.dart';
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
  InvitacionService.debugFirestoreOverride = null;
  InvitacionService.debugUidOverride = null;
  HistorialService.debugFirestoreOverride = null;
  NotificacionService.debugFirestoreOverride = null;
  NotificacionService.debugUidOverride = null;
  CitaService.debugFirestoreOverride = null;
  CitaService.debugUidOverride = null;
  ReparaProShellScreen.pestanaSolicitada.value = null;
}

void _aplicarOverrides(FakeFirebaseFirestore db) {
  ProfesionalService.debugFirestoreOverride = db;
  ProfesionalService.debugUidOverride = _uid;
  RegistroService.debugFirestoreOverride = db;
  PagoService.debugFirestoreOverride = db;
  PresupuestoService.debugFirestoreOverride = db;
  CambioAlcanceService.debugFirestoreOverride = db;
  InvitacionService.debugFirestoreOverride = db;
  InvitacionService.debugUidOverride = _uid;
  HistorialService.debugFirestoreOverride = db;
  NotificacionService.debugFirestoreOverride = db;
  NotificacionService.debugUidOverride = _uid;
  CitaService.debugFirestoreOverride = db;
  CitaService.debugUidOverride = _uid;
}

void main() {
  // Citas (abierta desde el menú) formatea fechas en es_ES; en la app lo
  // inicializa main.dart, en los tests hay que hacerlo aquí.
  setUpAll(() => initializeDateFormatting('es_ES'));
  tearDown(_limpiarOverrides);

  testWidgets(
    'sin trabajos ni invitaciones, el Dashboard muestra los estados vacíos reales',
    (tester) async {
      final db = FakeFirebaseFirestore();
      await db.collection('users').doc(_uid).set({'registrosProRefs': []});
      _aplicarOverrides(db);

      await tester.pumpWidget(
        MaterialApp(theme: buildReparaLightTheme(), home: const InicioProTab()),
      );
      await tester.pumpAndSettle();

      // Sin invitaciones, la sección se oculta; el acceso al código sigue.
      expect(find.text('Invitaciones pendientes'), findsNothing);
      expect(find.text('No tienes invitaciones nuevas.'), findsNothing);
      expect(find.text('¿Un cliente te ha dado un código?'), findsOneWidget);
      expect(
        find.text('Nada pendiente de tu atención ahora mismo.'),
        findsOneWidget,
      );
      // Menú de accesos con sus estados vacíos.
      expect(find.text('Nada para hoy'), findsOneWidget);
      expect(find.text('Nada pendiente'), findsOneWidget);
      expect(find.text('Ninguno esperando'), findsOneWidget);
      expect(find.text('De tus trabajos'), findsOneWidget);
      // «Actividad reciente» sigue en Inicio (diseño 2.1), pero con el menú
      // queda por debajo de la pantalla de 600 px del test y el ListView no
      // la construye hasta acercarse: se baja hasta ella.
      await tester.scrollUntilVisible(
        find.text('Todavía no hay actividad registrada.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Todavía no hay actividad registrada.'), findsOneWidget);
    },
  );

  testWidgets(
    'un presupuesto enviado y un trabajo con saldo pendiente aparecen en los KPIs y en "Necesita tu atención"',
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
          {
            'casaId': 'c2',
            'elementoId': 'e2',
            'elementoNombre': 'Tejado',
            'registroId': 'r2',
            'registroTitulo': 'Gotera',
            'casaNombre': 'Casa Sur',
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
        'estado': 'nuevo',
        'fecha': Timestamp.now(),
      });
      await r1.collection('presupuestos').doc('p1').set({
        'numero': 1,
        'version': 1,
        'estado': 'enviado',
        'lineas': [],
        'subtotal': 0,
        'iva': 0,
        'total': 150,
        'fechaCreacion': Timestamp.now(),
      });

      final r2 = db
          .collection('casas')
          .doc('c2')
          .collection('elementos')
          .doc('e2')
          .collection('registros')
          .doc('r2');
      await r2.set({
        'elementoNombre': 'Tejado',
        'tipo': 'reparacion',
        'esConProfesional': true,
        'titulo': 'Gotera',
        'estado': 'pendientePago',
        'fecha': Timestamp.now(),
        'presupuesto': 200,
      });
      await r2.collection('pagos').doc('pg1').set({
        'fecha': Timestamp.now(),
        'importe': 80,
      });

      _aplicarOverrides(db);

      await tester.pumpWidget(
        MaterialApp(theme: buildReparaLightTheme(), home: const InicioProTab()),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 esperando respuesta'), findsOneWidget);
      expect(find.text('120,00 € pendiente'), findsOneWidget);
      expect(find.text('Revisión caldera'), findsOneWidget);
      expect(find.text('Gotera'), findsOneWidget);
      expect(
        find.textContaining('Pendiente de cobro: 120,00 €'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    '"¿Un cliente te ha dado un código?" abre el diálogo de canje y '
    'cancelar no hace nada',
    (tester) async {
      final db = FakeFirebaseFirestore();
      await db.collection('users').doc(_uid).set({'registrosProRefs': []});
      _aplicarOverrides(db);

      await tester.pumpWidget(
        MaterialApp(theme: buildReparaLightTheme(), home: const InicioProTab()),
      );
      await tester.pumpAndSettle();

      final boton = find.text('¿Un cliente te ha dado un código?');
      await tester.ensureVisible(boton);
      await tester.pumpAndSettle();
      await tester.tap(boton);
      await tester.pumpAndSettle();
      expect(find.text('Código de invitación'), findsOneWidget);
      expect(find.text('Canjear'), findsOneWidget);

      // Sin pump tras cerrar: AppDialog.promptText dispone su controller
      // mientras el diálogo aún anima el cierre (ver app_dialog_test.dart,
      // vaciarMicrotasks) -- basta con resolver el Future del diálogo.
      await tester.tap(find.text('Cancelar'));
      for (var i = 0; i < 10; i++) {
        await Future<void>.value();
      }
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  testWidgets('el menú de Inicio tiene Citas, Pagos, Presupuestos y Documentos', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    await db.collection('users').doc(_uid).set({'registrosProRefs': []});
    final hoy = DateTime.now();
    await db.collection('profesionales').doc(_uid).collection('citas').add({
      'titulo': 'Visita',
      'fecha': Timestamp.fromDate(DateTime(hoy.year, hoy.month, hoy.day, 9)),
      'todoElDia': false,
      'completada': false,
    });
    _aplicarOverrides(db);

    await tester.pumpWidget(
      MaterialApp(theme: buildReparaLightTheme(), home: const InicioProTab()),
    );
    await tester.pumpAndSettle();

    for (final titulo in ['Citas', 'Pagos', 'Presupuestos', 'Documentos']) {
      expect(find.text(titulo), findsOneWidget, reason: titulo);
    }
    expect(find.text('Hoy: 1'), findsOneWidget);

    // Cada acceso abre su pantalla.
    Future<void> abreYVuelve(String clave, Type pantalla) async {
      await tester.tap(find.byKey(ValueKey(clave)));
      await tester.pumpAndSettle();
      expect(find.byType(pantalla), findsOneWidget, reason: clave);
      Navigator.of(tester.element(find.byType(pantalla))).pop();
      await tester.pumpAndSettle();
    }

    await abreYVuelve('inicio-pro-menu-citas', CitasProScreen);
    await abreYVuelve('inicio-pro-menu-pagos', PagosProScreen);
    await abreYVuelve('inicio-pro-menu-presupuestos', PresupuestosProScreen);
    await abreYVuelve('inicio-pro-menu-documentos', DocumentosProScreen);

    // «falta por cobrar» abre Pagos en la vista Pendiente.
    await tester.tap(find.byKey(const ValueKey('inicio-pro-falta')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PagosProScreen>(find.byType(PagosProScreen)).pendiente,
      isTrue,
    );
  });

  test('mensajeExitoCanjePro indica el trabajo y dónde aceptarlo', () {
    expect(
      mensajeExitoCanjePro((
        casaNombre: 'Casa Norte',
        registroTitulo: 'Gotera',
      )),
      'Código canjeado: "Gotera" en Casa Norte. '
      'Acéptalo en "Invitaciones pendientes", en Inicio.',
    );
    expect(
      mensajeExitoCanjePro((casaNombre: '', registroTitulo: '')),
      'Código canjeado: el trabajo. '
      'Acéptalo en "Invitaciones pendientes", en Inicio.',
    );
  });
}
