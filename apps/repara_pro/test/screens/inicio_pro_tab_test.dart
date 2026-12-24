// test/screens/pro/inicio_pro_tab_test.dart
//
// Dashboard profesional (ampliación REPARA Pro, Fase 1, noviembre 2026):
// el estado vacío no debe mostrar listas fantasma, y con datos reales los
// KPIs/"Necesita tu atención" deben reflejar lo que hay de verdad.
import 'package:cloud_firestore/cloud_firestore.dart' hide Type;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'package:repara_core/documento_service.dart';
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
  DocumentoService.debugFirestoreOverride = null;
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
  DocumentoService.debugFirestoreOverride = db;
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
      // Cabecera y resumen de actividad (diseño 2026-12-23).
      expect(find.text('MODO PROFESIONAL'), findsOneWidget);
      expect(find.text('Repara Pro'), findsOneWidget);
      expect(find.text('Resumen de actividad'), findsOneWidget);
      expect(find.text('Este mes'), findsOneWidget);
      expect(find.text('Trabajos de este mes'), findsOneWidget);
      // Rejilla de accesos con sus datos vivos, en vacío.
      expect(find.text('Ninguno esperando'), findsOneWidget);
      expect(find.text('Sin citas hoy'), findsOneWidget);
      expect(find.text('Todo cobrado'), findsOneWidget);
      expect(find.text('0 documentos'), findsOneWidget);
      // Sin avisos: ni contador ni «Ver todo».
      await tester.scrollUntilVisible(
        find.text('Nada pendiente de tu atención ahora mismo.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.byKey(const ValueKey('inicio-pro-atencion-contador')),
        findsNothing,
      );
      expect(find.text('Ver todo'), findsNothing);
      // «Actividad reciente» va debajo de «Necesita tu atención».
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

      await db.collection('casas').doc('c2').collection('documentos').add({
        'nombreArchivo': 'factura.pdf',
        'tipo': 'factura',
        'elementoId': 'e2',
        'registroId': 'r2',
      });
      _aplicarOverrides(db);

      await tester.pumpWidget(
        MaterialApp(theme: buildReparaLightTheme(), home: const InicioProTab()),
      );
      await tester.pumpAndSettle();

      // Datos vivos de los botones.
      expect(find.text('1 esperando respuesta'), findsOneWidget);
      expect(find.text('120,00 € pendiente'), findsOneWidget);
      expect(find.text('1 documento'), findsOneWidget);

      // Resumen de este mes, sobre los trabajos del mes: lo acordado (200),
      // lo cobrado (80) y la diferencia (120).
      Finder cifra(String clave, String texto) => find.descendant(
        of: find.byKey(ValueKey(clave)),
        matching: find.text(texto),
      );
      expect(cifra('inicio-pro-presupuestado', '200,00 €'), findsOneWidget);
      expect(cifra('inicio-pro-cobrado', '80,00 €'), findsOneWidget);
      expect(cifra('inicio-pro-falta', '120,00 €'), findsOneWidget);

      final scroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Revisión caldera'), 200,
          scrollable: scroll);
      expect(find.text('Revisión caldera'), findsOneWidget);
      // Dos trabajos + la tarjeta «Pago pendiente».
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('inicio-pro-atencion-contador')),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('inicio-pro-aviso-pago')),
        200,
        scrollable: scroll,
      );
      expect(find.text('Gotera'), findsOneWidget);
      expect(
        find.textContaining('Pendiente de cobro: 120,00 €'),
        findsOneWidget,
      );
      expect(find.text('Pago pendiente'), findsOneWidget);
      expect(find.textContaining('120,00 € · Desde el'), findsOneWidget);

      // La tarjeta abre Pagos en la vista Pendiente. scrollUntilVisible
      // para en cuanto la tarjeta se construye (puede estar aún bajo el
      // borde de la pantalla, en la zona de caché): hay que traerla a la
      // vista antes de tocarla.
      final avisoPago = find.byKey(const ValueKey('inicio-pro-aviso-pago'));
      await tester.ensureVisible(avisoPago);
      await tester.pumpAndSettle();
      await tester.tap(avisoPago);
      await tester.pumpAndSettle();
      expect(find.byType(PagosProScreen), findsOneWidget);
      expect(
        tester.widget<PagosProScreen>(find.byType(PagosProScreen)).pendiente,
        isTrue,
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
    // «Hoy: 1», y «· próxima 09:00» si aún no son las 9.
    expect(find.textContaining('Hoy: 1'), findsOneWidget);

    // Cada acceso abre su pantalla.
    Future<void> abreYVuelve(String clave, Type pantalla) async {
      await tester.ensureVisible(find.byKey(ValueKey(clave)));
      await tester.pumpAndSettle();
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

    // «pendiente» abre Pagos en la vista Pendiente.
    await tester.ensureVisible(find.byKey(const ValueKey('inicio-pro-falta')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inicio-pro-falta')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PagosProScreen>(find.byType(PagosProScreen)).pendiente,
      isTrue,
    );
  });

  testWidgets('el selector de periodo cambia el resumen de actividad', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    await db.collection('users').doc(_uid).set({'registrosProRefs': []});
    _aplicarOverrides(db);

    await tester.pumpWidget(
      MaterialApp(theme: buildReparaLightTheme(), home: const InicioProTab()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('inicio-pro-periodo')));
    await tester.pumpAndSettle();
    for (final o in ['Mes anterior', 'Últimos 3 meses', 'Todo']) {
      expect(find.text(o), findsOneWidget, reason: o);
    }
    await tester.tap(find.text('Mes anterior'));
    await tester.pumpAndSettle();
    expect(find.text('Mes anterior'), findsOneWidget);
    expect(find.text('Este mes'), findsNothing);
    expect(find.text('Trabajos del mes anterior'), findsOneWidget);
  });

  testWidgets('en modo oscuro Inicio se pinta sin errores', (tester) async {
    final db = FakeFirebaseFirestore();
    await db.collection('users').doc(_uid).set({'registrosProRefs': []});
    _aplicarOverrides(db);

    await tester.pumpWidget(
      MaterialApp(theme: buildReparaDarkTheme(), home: const InicioProTab()),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Repara Pro'), findsOneWidget);
    expect(find.text('¿Un cliente te ha dado un código?'), findsOneWidget);
  });

  // iPhone de 375 × 812 pt (CEO, 2026-12-24: «Presupuest os» partido): los
  // títulos de los botones, de la sección y del resumen caben en una línea,
  // con el texto normal y con el texto grande del sistema, y no hay
  // desbordes. En los tests la fuente Ahem es más ancha que la real, así que
  // si cabe aquí, cabe en el móvil.
  for (final escala in [1.0, 1.3]) {
    testWidgets('a 375 pt y texto ×$escala nada se parte ni se desborda', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375 * 3, 812 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final db = FakeFirebaseFirestore();
      final sufijo = 'ancho-${(escala * 10).round()}';
      await db.collection('users').doc(_uid).set({
        'registrosProRefs': [
          {
            'casaId': 'c-$sufijo',
            'elementoId': 'e-$sufijo',
            'elementoNombre': 'Tejado',
            'registroId': 'r-$sufijo',
            'registroTitulo': 'Gotera del tejado',
            'casaNombre': 'Casa Granada',
          },
        ],
      });
      final r = db
          .collection('casas')
          .doc('c-$sufijo')
          .collection('elementos')
          .doc('e-$sufijo')
          .collection('registros')
          .doc('r-$sufijo');
      await r.set({
        'elementoNombre': 'Tejado',
        'tipo': 'reparacion',
        'esConProfesional': true,
        'titulo': 'Gotera del tejado',
        'estado': 'pendientePago',
        'fecha': Timestamp.now(),
        'presupuesto': 10145.67,
      });
      await r.collection('pagos').doc('pg').set({
        'fecha': Timestamp.now(),
        'importe': 3340,
      });
      _aplicarOverrides(db);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(escala)),
            child: child!,
          ),
          home: const InicioProTab(),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      void expectUnaLinea(String texto) {
        final p = tester.renderObject<RenderParagraph>(find.text(texto));
        final unaLinea = TextPainter(
          text: p.text,
          textDirection: TextDirection.ltr,
          textScaler: p.textScaler,
          maxLines: 1,
        )..layout();
        expect(p.size.height, closeTo(unaLinea.height, 0.5), reason: texto);
        unaLinea.dispose();
      }

      for (final t in [
        // Cabecera azul marino compacta.
        'MODO PROFESIONAL',
        'Repara Pro',
        'Presupuestos',
        'Citas',
        'Pagos',
        'Documentos',
        'Resumen de actividad',
        'presupuestado',
        'cobrado',
        'pendiente',
        'Necesita tu atención',
        'Ver todo',
      ]) {
        expectUnaLinea(t);
      }
      // La cabecera es la franja baja de las demás pestañas (68 pt).
      expect(tester.getSize(find.byType(AppBar)).height, lessThanOrEqualTo(68));
      // Con avisos: el contador sigue junto al título.
      expect(
        find.byKey(const ValueKey('inicio-pro-atencion-contador')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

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
