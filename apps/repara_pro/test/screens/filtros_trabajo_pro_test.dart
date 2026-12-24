// Filtros Cliente (por personas, con sus viviendas) y Trabajo encadenados
// de Pagos, Presupuestos y Documentos de Pro (CEO, 2026-12-24).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/profesional.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_pro/models/trabajo_profesional.dart';
import 'package:repara_pro/screens/filtros_trabajo_pro.dart';
import 'package:repara_pro/screens/trabajo_pro_agregado.dart';

RegistroProRef _ref(String id, String casaId, String casa) => RegistroProRef(
  casaId: casaId,
  elementoId: 'e-$id',
  elementoNombre: 'Elemento',
  registroId: id,
  registroTitulo: 'Trabajo $id',
  casaNombre: casa,
);

TrabajoProAgregado _t(String id, String casaId, String casa) =>
    TrabajoProAgregado(ref: _ref(id, casaId, casa));

TrabajoProfesional _privado(String id, String cliente, RegistroProRef v) =>
    TrabajoProfesional(
      id: id,
      clienteId: 'cli-$cliente',
      clienteNombre: cliente,
      titulo: 'Privado $id',
      tipo: TipoRegistro.reparacion,
      estado: EstadoTrabajoProfesional.enCurso,
      vinculo: v,
    );

void main() {
  // Ana: piso (2 trabajos, solo uno con cliente conocido) y chalet. Luis:
  // Casa Granada (uno de sus dos trabajos con cliente). Casa Sola: ningún
  // trabajo con cliente.
  final piso = _t('r1', 'c1', 'Piso Centro');
  final piso2 = _t('r3', 'c1', 'Piso Centro');
  final chalet = _t('r2', 'c2', 'Chalet');
  final granada = _t('r4', 'c3', 'Casa Granada');
  final granada2 = _t('r5', 'c3', 'Casa Granada');
  final sola = _t('r6', 'c9', 'Casa Sola');
  final trabajos = [piso, piso2, chalet, granada, granada2, sola];
  final nombres = nombresClientePorRegistro([
    _privado('p1', 'Ana López', piso.ref),
    _privado('p2', 'Ana López', chalet.ref),
    _privado('p4', 'Luis', granada.ref),
  ]);
  final indice = IndiceClientesPro(trabajos, nombres);

  test('el nombre del cliente sale del trabajo privado que lo vinculó', () {
    expect(nombres, {'r1': 'Ana López', 'r2': 'Ana López', 'r4': 'Luis'});
  });

  test('cada vivienda aparece una sola vez: con su persona si la tiene', () {
    expect(indice.personas.map((p) => p.nombre), ['Ana López', 'Luis']);
    expect(
      indice.personas.first.viviendas.map((v) => v.nombre),
      ['Chalet', 'Piso Centro'],
    );
    // Casa Granada solo con Luis, aunque uno de sus trabajos no tenga
    // cliente; en «sin cliente» solo la casa sin ninguno.
    expect(indice.personas.last.viviendas.map((v) => v.nombre), ['Casa Granada']);
    expect(indice.personas.last.viviendas.single.trabajos, 2);
    expect(indice.sinCliente.map((v) => v.nombre), ['Casa Sola']);
    final todas = [
      for (final p in indice.personas) ...p.viviendas.map((v) => v.casaId),
      ...indice.sinCliente.map((v) => v.casaId),
    ];
    expect(todas.toSet().length, todas.length);
  });

  test('persona = todas sus viviendas; vivienda = solo esa', () {
    final ana = indice.personas.first;
    expect(trabajos.where((t) => indice.acepta(ana.clave, t)), [
      piso,
      piso2,
      chalet,
    ]);
    final pisoClave = ana.viviendas.last.clave;
    expect(trabajos.where((t) => indice.acepta(pisoClave, t)), [piso, piso2]);
    expect(indice.etiqueta(ana.clave), 'Ana López');
    expect(indice.etiqueta(pisoClave), 'Piso Centro · Ana López');
    expect(indice.etiqueta(indice.sinCliente.single.clave), 'Casa Sola');
    expect(ana.detalle, '2 viviendas · 3 trabajos');
    expect(indice.personas.last.detalle, 'Casa Granada · 2 trabajos');
    expect(ana.iniciales, 'AL');
  });

  test('con un cliente elegido, Trabajo solo ofrece sus trabajos', () {
    final o = opcionesTrabajoPro(
      trabajos,
      cliente: indice.personas.last.clave,
      indice: indice,
    );
    expect(o.map((x) => x.valor), [null, 'r4', 'r5']);
  });

  test('cambiar de cliente limpia un trabajo ajeno; elegir trabajo rellena '
      'el cliente', () {
    expect(
      trabajoTrasElegirClientePro(
        cliente: indice.personas.last.clave,
        trabajoId: 'r1',
        trabajos: trabajos,
        indice: indice,
      ),
      isNull,
    );
    expect(
      clienteTrasElegirTrabajoPro(
        cliente: null,
        trabajoId: 'r5',
        trabajos: trabajos,
        indice: indice,
      ),
      indice.personas.last.clave,
    );
    expect(
      clienteTrasElegirTrabajoPro(
        cliente: null,
        trabajoId: 'r6',
        trabajos: trabajos,
        indice: indice,
      ),
      indice.sinCliente.single.clave,
    );
  });

  Future<String?> elegir(
    WidgetTester tester,
    Finder fila, {
    double escala = 1,
  }) async {
    String? elegido = 'sin elegir';
    tester.view.physicalSize = const Size(375 * 3, 812 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(escala)),
          child: child!,
        ),
        home: Scaffold(
          body: SelectorClientePro(
            indice: indice,
            actual: null,
            onElegir: (v) => elegido = v,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(fila);
    await tester.tap(fila);
    return elegido;
  }

  testWidgets('persona con una vivienda: una sola fila; con varias, '
      'persona y viviendas debajo', (tester) async {
    final luis = indice.personas.last;
    expect(await elegir(tester, find.byKey(ValueKey('cliente-${luis.clave}'))),
        luis.clave);
    // Luis tiene una sola vivienda: no hay fila aparte para Casa Granada.
    expect(
      find.byKey(ValueKey('cliente-${luis.viviendas.single.clave}')),
      findsNothing,
    );
    expect(find.text('Casa Granada · 2 trabajos'), findsOneWidget);
    // Ana: su fila y la de cada vivienda.
    final ana = indice.personas.first;
    for (final v in ana.viviendas) {
      expect(find.byKey(ValueKey('cliente-${v.clave}')), findsOneWidget);
    }
    expect(find.text('Viviendas sin cliente asignado'), findsOneWidget);
    expect(find.text('Casa Granada'), findsNothing);
  });

  testWidgets('elegir una vivienda devuelve la vivienda, no la persona', (
    tester,
  ) async {
    final piso = indice.personas.first.viviendas.last;
    expect(
      await elegir(tester, find.byKey(ValueKey('cliente-${piso.clave}'))),
      piso.clave,
    );
  });

  testWidgets('a 375 pt y texto ×1,3 el selector no se desborda', (
    tester,
  ) async {
    expect(
      await elegir(
        tester,
        find.byKey(const ValueKey('cliente-todos')),
        escala: 1.3,
      ),
      isNull,
    );
  });
}
