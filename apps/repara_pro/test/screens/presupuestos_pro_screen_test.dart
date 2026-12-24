// Presupuestos de Pro (diseño 2026-12-22, sección 2.4).
import 'package:cloud_firestore/cloud_firestore.dart' hide Type;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/profesional.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_pro/models/trabajo_profesional.dart';
import 'package:repara_pro/screens/trabajo_profesional_sheet.dart';
import 'package:repara_pro/screens/presupuesto_pro_detail_screen.dart';
import 'package:repara_pro/screens/presupuestos_pro_screen.dart';
import 'package:repara_pro/screens/registro_pro_detail_screen.dart';
import 'package:repara_ui/presupuestos_section.dart';
import 'package:repara_pro/screens/trabajo_pro_agregado.dart';

import '../helpers/trabajos_pro_fake.dart';

Presupuesto _p(String id, EstadoPresupuesto e) => Presupuesto(
  id: id,
  numero: 1,
  version: 1,
  estado: e,
  lineas: const [],
  subtotal: 0,
  iva: 0,
  total: 100,
);

TrabajoProAgregado _t(List<Presupuesto> ps) => TrabajoProAgregado(
  ref: const RegistroProRef(
    casaId: 'c',
    elementoId: 'e',
    elementoNombre: '',
    registroId: 'r',
    registroTitulo: 'T',
    casaNombre: 'C',
  ),
  presupuestos: ps,
);

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  tearDown(limpiarOverridesPro);

  test('nuevo presupuesto: misma regla que la ficha del trabajo', () {
    expect(accionNuevoPresupuesto(_t([])), AccionNuevoPresupuesto.crear);
    expect(
      accionNuevoPresupuesto(_t([_p('b', EstadoPresupuesto.rechazado)])),
      AccionNuevoPresupuesto.nuevaVersion,
    );
    expect(
      accionNuevoPresupuesto(_t([_p('b', EstadoPresupuesto.enviado)])),
      AccionNuevoPresupuesto.esperando,
    );
    expect(
      accionNuevoPresupuesto(_t([_p('b', EstadoPresupuesto.aceptado)])),
      AccionNuevoPresupuesto.cambiar,
    );
    expect(
      accionNuevoPresupuesto(_t([_p('b', EstadoPresupuesto.borrador)])),
      AccionNuevoPresupuesto.abrirFicha,
    );
  });

  Future<void> montar(WidgetTester tester, String sufijo) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    aplicarOverridesPro(await crearTrabajosPro(sufijo: sufijo));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: const PresupuestosProScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lista con referencia, estado y filtro por estado', (tester) async {
    await montar(tester, 'a');

    expect(find.text('T-7K3F · Caldera'), findsOneWidget);
    expect(find.text('T-9QD2 · Baño'), findsOneWidget);
    expect(find.textContaining('ACEPTADO'), findsOneWidget);
    expect(find.textContaining('ESPERANDO RESPUESTA'), findsOneWidget);
    // «Cambiar / ampliar» solo en el aceptado de un trabajo activo.
    expect(find.text('Cambiar / ampliar'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('presupuestos-filtro-estado')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Esperando'));
    await tester.pumpAndSettle();
    expect(find.text('T-7K3F · Caldera'), findsNothing);
    expect(find.text('T-9QD2 · Baño'), findsOneWidget);
  });

  testWidgets(
    'tocar un presupuesto abre su detalle con «Ver trabajo», y este la ficha',
    (tester) async {
      await montar(tester, 'det');
      await tester.tap(find.text('T-7K3F · Caldera'));
      await tester.pumpAndSettle();
      expect(find.byType(PresupuestoProDetailScreen), findsOneWidget);
      expect(find.text('Ver trabajo T-7K3F · Caldera'), findsOneWidget);
      expect(find.byType(PresupuestoCard), findsOneWidget);
      expect(find.text('ACEPTADO'), findsOneWidget);
      expect(find.byKey(const ValueKey('presupuesto-cambiar')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('enlace-ver-trabajo')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(RegistroProDetailScreen), findsOneWidget);
    },
  );

  testWidgets('«Cambiar / ampliar» abre el formulario de cambio', (tester) async {
    await montar(tester, 'b');
    await tester.tap(find.text('Cambiar / ampliar'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets(
    'Nuevo presupuesto empieza eligiendo trabajo; uno esperando respuesta lo explica',
    (tester) async {
      await montar(tester, 'c');

      await tester.tap(find.byKey(const ValueKey('presupuestos-nuevo')));
      await tester.pumpAndSettle();
      expect(find.text('¿Para qué trabajo?'), findsOneWidget);
      expect(find.text('+ Trabajo nuevo'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('presupuestos-elegir-reg-banoc-9qd2')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Esperando respuesta'), findsOneWidget);
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('presupuestos-nuevo')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('presupuestos-elegir-reg-calderac-7k3f')),
      );
      await tester.pumpAndSettle();
      // Aceptado: abre directamente el formulario de cambio.
      expect(find.text('Ya hay un presupuesto aceptado'), findsNothing);
      expect(find.byType(BottomSheet), findsOneWidget);
    },
  );

  test('la hoja ordena: sin presupuesto, aceptados, esperando', () {
    TrabajoProAgregado t(String id, List<Presupuesto> ps) => TrabajoProAgregado(
      ref: RegistroProRef(
        casaId: 'c',
        elementoId: 'e',
        elementoNombre: '',
        registroId: id,
        registroTitulo: id,
        casaNombre: 'C',
      ),
      presupuestos: ps,
    );
    final orden = ordenarParaNuevoPresupuesto([
      t('esperando', [_p('a', EstadoPresupuesto.enviado)]),
      t('aceptado', [_p('b', EstadoPresupuesto.aceptado)]),
      t('sin', []),
    ]);
    expect(orden.map((x) => x.ref.registroId), ['sin', 'aceptado', 'esperando']);
    expect(
      estadoEnHojaNuevoPresupuesto(AccionNuevoPresupuesto.cambiar),
      'Aceptado · crear cambio',
    );
  });

  test('privados en la hoja: sin vincular y sin terminar', () {
    TrabajoProfesional p(String id, EstadoTrabajoProfesional e, {bool vinculado = false}) =>
        TrabajoProfesional(
          id: id,
          clienteId: 'cli',
          clienteNombre: 'Ana',
          titulo: id,
          tipo: TipoRegistro.reparacion,
          estado: e,
          vinculo: vinculado
              ? const RegistroProRef(
                  casaId: 'c',
                  elementoId: 'e',
                  elementoNombre: '',
                  registroId: 'r',
                  registroTitulo: '',
                  casaNombre: '',
                )
              : null,
        );
    expect(
      privadosParaPresupuesto([
        p('abierto', EstadoTrabajoProfesional.abierto),
        p('terminado', EstadoTrabajoProfesional.terminado),
        p('vinculado', EstadoTrabajoProfesional.enCurso, vinculado: true),
      ]).map((x) => x.id),
      ['abierto'],
    );
  });

  Future<void> montarConPrivado(
    WidgetTester tester,
    String sufijo, {
    double escala = 1,
  }) async {
    tester.view.physicalSize = const Size(375 * 3, 812 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final db = await crearTrabajosPro(sufijo: sufijo);
    await db
        .collection('profesionales')
        .doc(uidPro)
        .collection('trabajosPro')
        .doc('priv-1')
        .set({
          'clienteId': 'cli-1',
          'clienteNombre': 'Antonio',
          'titulo': 'Persiana',
          'tipo': 'reparacion',
          'estado': 'abierto',
          'createdAt': Timestamp.now(),
        });
    aplicarOverridesPro(db);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(escala)),
          child: child!,
        ),
        home: const PresupuestosProScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('presupuestos-nuevo')));
    await tester.pumpAndSettle();
  }

  testWidgets('la hoja muestra el estado de cada trabajo y los privados', (
    tester,
  ) async {
    await montarConPrivado(tester, 'hoja');
    expect(find.text('Aceptado · crear cambio'), findsOneWidget);
    expect(find.text('Esperando respuesta'), findsOneWidget);
    expect(find.text('Clientes sin Repara Hogar'), findsOneWidget);
    expect(find.text('Vincúlalo para enviarle el presupuesto'), findsOneWidget);

    final privado = find.byKey(const ValueKey('presupuestos-privado-priv-1'));
    await tester.ensureVisible(privado);
    await tester.pumpAndSettle();
    await tester.tap(privado);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(VincularHogarSheet), findsOneWidget);
  });

  testWidgets('la hoja a 375 pt y texto ×1,3 no se desborda', (tester) async {
    await montarConPrivado(tester, 'hoja13', escala: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.text('¿Para qué trabajo?'), findsOneWidget);
  });
}
