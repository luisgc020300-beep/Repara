// test/screens/pro/trabajos_pro_tab_test.dart
//
// Vista de trabajos (ampliación REPARA Pro, Fase 1, noviembre 2026;
// rediseño del 2026-12-04): un único control segmentado (Activos por
// defecto, Cobro pendiente, Finalizados) filtra la Lista -- compartidos y
// privados juntos --, la vista Tablero se abre con un icono de la cabecera
// y agrupa cada trabajo en la columna que le corresponde según su estado
// real, y "Por cliente" ya no se ofrece en esta pantalla.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_pro/models/trabajo_profesional.dart';
import 'package:repara_pro/screens/trabajo_pro_agregado.dart';
import 'package:repara_pro/screens/trabajos_pro_tab.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_pro/services/trabajo_profesional_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/profesional_service.dart';
import 'package:repara_core/registro.dart';

const _uid = 'pro-1';

Future<FakeFirebaseFirestore> _seed() async {
  final db = FakeFirebaseFirestore();
  await db.collection('users').doc(_uid).set({
    'registrosProRefs': [
      {
        'casaId': 'c1',
        'elementoId': 'e1',
        'elementoNombre': 'Caldera',
        'registroId': 'r1',
        'registroTitulo': 'Sin presupuestar aún',
        'casaNombre': 'Casa Norte',
      },
      {
        'casaId': 'c1',
        'elementoId': 'e1',
        'elementoNombre': 'Caldera',
        'registroId': 'r2',
        'registroTitulo': 'Obra en marcha',
        'casaNombre': 'Casa Norte',
      },
      {
        'casaId': 'c2',
        'elementoId': 'e2',
        'elementoNombre': 'Tejado',
        'registroId': 'r3',
        'registroTitulo': 'Reparación de tejas',
        'casaNombre': 'Casa Sur',
      },
    ],
  });

  Future<void> crear(
    String casaId,
    String elementoId,
    String registroId,
    Map<String, dynamic> datos,
  ) => db
      .collection('casas')
      .doc(casaId)
      .collection('elementos')
      .doc(elementoId)
      .collection('registros')
      .doc(registroId)
      .set(datos);

  await crear('c1', 'e1', 'r1', {
    'elementoNombre': 'Caldera',
    'tipo': 'reparacion',
    'esConProfesional': true,
    'titulo': 'Sin presupuestar aún',
    'estado': 'nuevo',
    'fecha': Timestamp.now(),
  });
  await crear('c1', 'e1', 'r2', {
    'elementoNombre': 'Caldera',
    'tipo': 'reparacion',
    'esConProfesional': true,
    'titulo': 'Obra en marcha',
    'estado': 'enCurso',
    'fecha': Timestamp.now(),
  });
  await crear('c2', 'e2', 'r3', {
    'elementoNombre': 'Tejado',
    'tipo': 'reparacion',
    'esConProfesional': true,
    'titulo': 'Reparación de tejas',
    'estado': 'terminado',
    'fecha': Timestamp.now(),
  });

  return db;
}

/// SegmentedButton<_FiltroEstadoPro> (tipo privado de la pantalla).
final _segmentado = find.byWidgetPredicate((w) => w is SegmentedButton);

void _usar(FakeFirebaseFirestore db) {
  ProfesionalService.debugFirestoreOverride = db;
  ProfesionalService.debugUidOverride = _uid;
  RegistroService.debugFirestoreOverride = db;
  PagoService.debugFirestoreOverride = db;
  PresupuestoService.debugFirestoreOverride = db;
  CambioAlcanceService.debugFirestoreOverride = db;
  TrabajoProfesionalService.debugFirestoreOverride = db;
  TrabajoProfesionalService.debugUidOverride = _uid;
}

void main() {
  tearDown(() {
    ProfesionalService.debugFirestoreOverride = null;
    ProfesionalService.debugUidOverride = null;
    RegistroService.debugFirestoreOverride = null;
    PagoService.debugFirestoreOverride = null;
    PresupuestoService.debugFirestoreOverride = null;
    CambioAlcanceService.debugFirestoreOverride = null;
    TrabajoProfesionalService.debugFirestoreOverride = null;
    TrabajoProfesionalService.debugUidOverride = null;
  });

  testWidgets(
    'el filtro "Activos" (por defecto) oculta lo terminado en la lista',
    (tester) async {
      final db = await _seed();
      ProfesionalService.debugFirestoreOverride = db;
      ProfesionalService.debugUidOverride = _uid;
      RegistroService.debugFirestoreOverride = db;
      PagoService.debugFirestoreOverride = db;
      PresupuestoService.debugFirestoreOverride = db;
      CambioAlcanceService.debugFirestoreOverride = db;
      TrabajoProfesionalService.debugFirestoreOverride = db;
      TrabajoProfesionalService.debugUidOverride = _uid;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const TrabajosProTab(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sin presupuestar aún'), findsOneWidget);
      expect(find.text('Obra en marcha'), findsOneWidget);
      expect(find.text('Reparación de tejas'), findsNothing);
    },
  );

  testWidgets(
    'el Tablero se abre con el icono de la cabecera y agrupa cada trabajo en su columna real',
    (tester) async {
      // Las 7 columnas en una fila horizontal no caben en el ancho por
      // defecto del test (800px) -- un finder no encuentra lo que está fuera
      // del viewport visible de un ListView. Mismo fix que
      // documento_editar_eliminar_test.dart.
      tester.view.physicalSize = const Size(2400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final db = await _seed();
      _usar(db);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const TrabajosProTab(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Ver como tablero'));
      await tester.pumpAndSettle();

      // En Tablero no hay segmentado: las fases ya son el filtro.
      expect(_segmentado, findsNothing);
      expect(find.text('Cobro pendiente'), findsNothing);

      // Ya no hay pastillas de fase: un botón de filtro «Fase».
      expect(find.byType(ChoiceChip), findsNothing);
      // Columna por defecto ("Sin presupuestar") ya está seleccionada.
      expect(find.text('Sin presupuestar aún'), findsOneWidget);
      expect(find.text('Obra en marcha'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('tablero-filtro-fase')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('En curso (1)').last);
      await tester.pumpAndSettle();
      expect(find.text('Obra en marcha'), findsOneWidget);
      expect(find.text('Sin presupuestar aún'), findsNothing);

      // Lo terminado tiene su propia columna.
      await tester.tap(find.byKey(const ValueKey('tablero-filtro-fase')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Terminado (1)').last);
      await tester.pumpAndSettle();
      expect(find.text('Reparación de tejas'), findsOneWidget);

      // Y el icono vuelve a la lista.
      await tester.tap(find.byTooltip('Ver como lista'));
      await tester.pumpAndSettle();
      expect(find.text('Cobro pendiente'), findsOneWidget);
    },
  );

  testWidgets(
    'un solo control segmentado: Activos por defecto, Cobro pendiente y Finalizados',
    (tester) async {
      final db = await _seed();
      _usar(db);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const TrabajosProTab(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Activos'), findsOneWidget);
      expect(find.text('Cobro pendiente'), findsOneWidget);
      expect(find.text('Finalizados'), findsOneWidget);
      // Ya no hay chips de vista ni "Por cliente".
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Por cliente'), findsNothing);
      expect(find.text('Todos'), findsNothing);

      await tester.tap(find.text('Finalizados'));
      await tester.pumpAndSettle();
      expect(find.text('Reparación de tejas'), findsOneWidget);
      expect(find.text('Obra en marcha'), findsNothing);

      await tester.tap(find.text('Cobro pendiente'));
      await tester.pumpAndSettle();
      expect(find.text('No tienes cobros pendientes.'), findsOneWidget);
    },
  );

  // Prueba del CEO (2026-12-23): el tablero decía «Sin presupuestar (0)»
  // con un privado abierto en la lista. Lista y tablero cuentan lo mismo.
  testWidgets('el Tablero cuenta también los privados en su fase', (
    tester,
  ) async {
    final db = await _seed();
    _usar(db);
    await TrabajoProfesionalService.crear(
      const TrabajoProfesional(
        id: '',
        clienteId: 'cliente-1',
        clienteNombre: 'Cliente privado',
        titulo: 'Fregadero',
        tipo: TipoRegistro.reparacion,
        estado: EstadoTrabajoProfesional.abierto,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(theme: buildReparaLightTheme(), home: const TrabajosProTab()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ver como tablero'));
    await tester.pumpAndSettle();

    // r1 (compartido, sin presupuestar) + el privado abierto.
    expect(find.text('Sin presupuestar (2)'), findsOneWidget);
    expect(find.text('Fregadero'), findsOneWidget);
    expect(find.text('Sin presupuestar aún'), findsOneWidget);
  });

  test('fase de un privado: abierto → sin presupuestar', () {
    const t = TrabajoProfesional(
      id: 'p',
      clienteId: 'c',
      clienteNombre: 'C',
      titulo: 'T',
      tipo: TipoRegistro.reparacion,
      estado: EstadoTrabajoProfesional.abierto,
    );
    expect(columnaTableroPrivado(t), ColumnaTableroPro.sinPresupuestar);
  });

  testWidgets(
    'los privados van en la misma lista y respetan el filtro',
    (tester) async {
      final db = await _seed();
      _usar(db);

      await TrabajoProfesionalService.crear(
        const TrabajoProfesional(
          id: '',
          clienteId: 'cliente-1',
          clienteNombre: 'Cliente privado',
          titulo: 'Privado abierto',
          tipo: TipoRegistro.reparacion,
          estado: EstadoTrabajoProfesional.abierto,
        ),
      );
      await TrabajoProfesionalService.crear(
        const TrabajoProfesional(
          id: '',
          clienteId: 'cliente-1',
          clienteNombre: 'Cliente privado',
          titulo: 'Privado terminado',
          tipo: TipoRegistro.reparacion,
          estado: EstadoTrabajoProfesional.terminado,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const TrabajosProTab(),
        ),
      );
      await tester.pumpAndSettle();

      // Sin sección aparte.
      expect(find.text('Privados'), findsNothing);
      expect(find.text('Privado abierto'), findsOneWidget);
      expect(find.text('Privado terminado'), findsNothing);
      expect(find.text('Obra en marcha'), findsOneWidget);

      await tester.tap(find.text('Finalizados'));
      await tester.pumpAndSettle();
      expect(find.text('Privado terminado'), findsOneWidget);
      expect(find.text('Privado abierto'), findsNothing);

      // Los privados no llevan cobros dentro de Repara.
      await tester.tap(find.text('Cobro pendiente'));
      await tester.pumpAndSettle();
      expect(find.text('Privado abierto'), findsNothing);
      expect(find.text('Privado terminado'), findsNothing);
    },
  );

  testWidgets(
    'Activos vacío con trabajos terminados ofrece "Ver finalizados"',
    (tester) async {
      final db = FakeFirebaseFirestore();
      await db.collection('users').doc(_uid).set({'registrosProRefs': []});
      _usar(db);
      await TrabajoProfesionalService.crear(
        const TrabajoProfesional(
          id: '',
          clienteId: 'cliente-1',
          clienteNombre: 'Cliente privado',
          titulo: 'Privado terminado',
          tipo: TipoRegistro.reparacion,
          estado: EstadoTrabajoProfesional.terminado,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const TrabajosProTab(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No tienes trabajos en marcha.'), findsOneWidget);
      await tester.tap(find.text('Ver finalizados'));
      await tester.pumpAndSettle();
      expect(find.text('Privado terminado'), findsOneWidget);
    },
  );

  testWidgets(
    'sin ningún trabajo: estado vacío con botón para crear uno y el "+" visible',
    (tester) async {
      final db = FakeFirebaseFirestore();
      await db.collection('users').doc(_uid).set({'registrosProRefs': []});
      _usar(db);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const TrabajosProTab(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Aquí verás todos tus trabajos'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Crear un trabajo'), findsOneWidget);
      expect(find.byTooltip('Nuevo trabajo'), findsOneWidget);
      expect(_segmentado, findsNothing);
    },
  );

  testWidgets(
    'el "+" sigue visible en la vista Tablero',
    (tester) async {
      final db = await _seed();
      _usar(db);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const TrabajosProTab(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Ver como tablero'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Nuevo trabajo'), findsOneWidget);
    },
  );

  testWidgets(
    'un privado ya vinculado no se duplica: solo sale su fila compartida, con su estado real',
    (tester) async {
      final db = await _seed();
      _usar(db);
      // Privado vinculado al registro r3 ("Reparación de tejas"), que en
      // Hogar ya está terminado aunque el privado siga "abierto".
      await db
          .collection('profesionales')
          .doc(_uid)
          .collection('trabajosPro')
          .add({
            'clienteId': 'cliente-1',
            'clienteNombre': 'Luis',
            'titulo': 'Tejas (privado)',
            'tipo': 'reparacion',
            'estado': 'abierto',
            'createdAt': Timestamp.now(),
            'vinculo': {
              'casaId': 'c2',
              'elementoId': 'e2',
              'elementoNombre': 'Tejado',
              'registroId': 'r3',
              'registroTitulo': 'Reparación de tejas',
              'casaNombre': 'Casa Sur',
            },
          });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const TrabajosProTab(),
        ),
      );
      await tester.pumpAndSettle();

      // En Activos no reaparece con el estado viejo del privado.
      expect(find.text('Tejas (privado)'), findsNothing);
      expect(find.textContaining('Vinculado a REPARA Hogar'), findsNothing);

      await tester.tap(find.text('Finalizados'));
      await tester.pumpAndSettle();
      expect(find.text('Reparación de tejas'), findsOneWidget);
      expect(find.text('Tejas (privado)'), findsNothing);
    },
  );

  group('importe a la derecha de cada fila (2026-12-10)', () {
    /// Un solo trabajo compartido, con el Registro en [estado] y lo que
    /// [extra] quiera añadir (presupuestos, cambios, pagos).
    Future<FakeFirebaseFirestore> unTrabajo({
      required String estado,
      double? presupuesto,
      Future<void> Function(DocumentReference<Map<String, dynamic>> r)? extra,
    }) async {
      final db = FakeFirebaseFirestore();
      await db.collection('users').doc(_uid).set({
        'registrosProRefs': [
          {
            'casaId': 'c1',
            'elementoId': 'e1',
            'elementoNombre': 'Caldera',
            'registroId': 'r1',
            'registroTitulo': 'Cambio de caldera',
            'casaNombre': 'Casa Norte',
          },
        ],
      });
      final r = db
          .collection('casas')
          .doc('c1')
          .collection('elementos')
          .doc('e1')
          .collection('registros')
          .doc('r1');
      await r.set({
        'elementoNombre': 'Caldera',
        'tipo': 'sustitucion',
        'esConProfesional': true,
        'titulo': 'Cambio de caldera',
        'estado': estado,
        'fecha': Timestamp.now(),
        // Como lo deja el servidor: aceptado + cambios aprobados.
        if (presupuesto != null) 'presupuesto': presupuesto,
      });
      await extra?.call(r);
      return db;
    }

    Future<void> aceptado(
      DocumentReference<Map<String, dynamic>> r,
      double total,
    ) => r.collection('presupuestos').doc('p1').set({
      'numero': 1,
      'version': 1,
      'estado': 'aceptado',
      'lineas': [],
      'subtotal': total,
      'iva': 0,
      'total': total,
      'fechaCreacion': Timestamp.now(),
    });

    Future<void> abrir(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const TrabajosProTab(),
        ),
      );
      await tester.pumpAndSettle();
    }

    // Prueba del CEO (2026-12-22): trabajos en curso con «Pendiente X €» no
    // salían en «Cobro pendiente», que solo miraba la fase.
    testWidgets(
      '«Cobro pendiente» incluye un trabajo en curso con dinero por cobrar',
      (tester) async {
        final db = await unTrabajo(
          estado: 'enCurso',
          presupuesto: 242,
          extra: (r) async {
            await aceptado(r, 242);
            await r.collection('pagos').doc('pg1').set({
              'fecha': Timestamp.now(),
              'importe': 100,
            });
          },
        );
        _usar(db);
        await abrir(tester);

        // Sale en Activos…
        expect(find.text('Cambio de caldera'), findsOneWidget);
        // …y también en Cobro pendiente, con el mismo pendiente.
        await tester.tap(find.text('Cobro pendiente'));
        await tester.pumpAndSettle();
        expect(find.text('Cambio de caldera'), findsOneWidget);
        expect(find.text('Pendiente 142,00 €'), findsOneWidget);
        expect(find.text('No tienes cobros pendientes.'), findsNothing);
      },
    );

    testWidgets('pagado del todo: no sale en «Cobro pendiente»', (tester) async {
      final db = await unTrabajo(
        estado: 'enCurso',
        presupuesto: 242,
        extra: (r) async {
          await aceptado(r, 242);
          await r.collection('pagos').doc('pg1').set({
            'fecha': Timestamp.now(),
            'importe': 242,
          });
        },
      );
      _usar(db);
      await abrir(tester);
      await tester.tap(find.text('Cobro pendiente'));
      await tester.pumpAndSettle();
      expect(find.text('No tienes cobros pendientes.'), findsOneWidget);
    });

    testWidgets(
      'con saldo por cobrar: «Pendiente» con coma decimal, en color de aviso y leído por el lector',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final db = await unTrabajo(
          estado: 'pendientePago',
          presupuesto: 1240,
          extra: (r) async {
            await aceptado(r, 1000);
            await r.collection('cambiosAlcance').doc('ca1').set({
              'titulo': 'Válvula extra',
              'estado': 'aprobado',
              'importeAdicional': 240,
              'createdAt': Timestamp.now(),
            });
            await r.collection('pagos').doc('pg1').set({
              'fecha': Timestamp.now(),
              'importe': 920,
            });
          },
        );
        _usar(db);
        await abrir(tester);

        final importe = find.text('Pendiente 320,00 €');
        expect(importe, findsOneWidget);
        expect(
          tester.widget<Text>(importe).style?.color,
          ReparaColors.light.warningText,
        );
        expect(
          find.bySemanticsLabel(RegExp('Pendiente de cobro: 320,00 €')),
          findsOneWidget,
        );

        // También en el Tablero, en su columna.
        tester.view.physicalSize = const Size(2400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Ver como tablero'));
        await tester.pumpAndSettle();
        // La fase se elige con el botón «Fase» (ya no hay pastillas).
        await tester.tap(find.byKey(const ValueKey('tablero-filtro-fase')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pendiente de cobro (1)').last);
        await tester.pumpAndSettle();
        expect(find.text('Pendiente 320,00 €'), findsOneWidget);
        semantics.dispose();
      },
    );

    testWidgets(
      'sin nada por cobrar todavía: el total acordado (aceptado + cambios aprobados)',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final db = await unTrabajo(
          estado: 'enCurso',
          presupuesto: 1240,
          extra: (r) async {
            await aceptado(r, 1000);
            await r.collection('cambiosAlcance').doc('ca1').set({
              'titulo': 'Válvula extra',
              'estado': 'aprobado',
              'importeAdicional': 240,
              'createdAt': Timestamp.now(),
            });
            // Un cambio rechazado no suma.
            await r.collection('cambiosAlcance').doc('ca2').set({
              'titulo': 'Termostato',
              'estado': 'rechazado',
              'importeAdicional': 90,
              'createdAt': Timestamp.now(),
            });
          },
        );
        _usar(db);
        await abrir(tester);

        expect(find.text('1.240,00 €'), findsOneWidget);
        expect(find.textContaining('Pendiente'), findsNothing);
        expect(find.bySemanticsLabel(RegExp('Total: 1.240,00 €')), findsOneWidget);
        semantics.dispose();
      },
    );

    testWidgets('sin presupuesto aceptado: ningún importe', (tester) async {
      final db = await unTrabajo(
        estado: 'nuevo',
        extra: (r) => r.collection('presupuestos').doc('p1').set({
          'numero': 1,
          'version': 1,
          'estado': 'enviado',
          'lineas': [],
          'subtotal': 500,
          'iva': 0,
          'total': 500,
          'fechaCreacion': Timestamp.now(),
        }),
      );
      _usar(db);
      await abrir(tester);

      expect(find.text('Cambio de caldera'), findsOneWidget);
      expect(find.textContaining('€'), findsNothing);
    });

    testWidgets(
      'privado: su importe estimado; vinculado o sin estimado, nada',
      (tester) async {
        final semantics = tester.ensureSemantics();
        final db = FakeFirebaseFirestore();
        await db.collection('users').doc(_uid).set({'registrosProRefs': []});
        _usar(db);
        await TrabajoProfesionalService.crear(
          const TrabajoProfesional(
            id: '',
            clienteId: 'cliente-1',
            clienteNombre: 'Ana',
            titulo: 'Con estimado',
            tipo: TipoRegistro.reparacion,
            estado: EstadoTrabajoProfesional.abierto,
            presupuestoEstimado: 300,
          ),
        );
        await TrabajoProfesionalService.crear(
          const TrabajoProfesional(
            id: '',
            clienteId: 'cliente-1',
            clienteNombre: 'Ana',
            titulo: 'Sin estimado',
            tipo: TipoRegistro.reparacion,
            estado: EstadoTrabajoProfesional.abierto,
          ),
        );
        await abrir(tester);

        expect(find.text('Con estimado'), findsOneWidget);
        expect(find.text('Sin estimado'), findsOneWidget);
        expect(find.text('≈ 300,00 €'), findsOneWidget);
        expect(find.textContaining('€'), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp('Importe estimado: 300,00 €')),
          findsOneWidget,
        );
        semantics.dispose();
      },
    );

    testWidgets(
      'móvil estrecho con texto del sistema grande: no desborda',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final db = await unTrabajo(
          estado: 'pendientePago',
          presupuesto: 123456.78,
          extra: (r) => aceptado(r, 123456.78),
        );
        _usar(db);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildReparaLightTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const TrabajosProTab(),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Pendiente 123.456,78 €'), findsOneWidget);
      },
    );
  });
}
