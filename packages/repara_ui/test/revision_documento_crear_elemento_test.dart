// Crear un elemento escaneando su factura, ticket o garantía (CEO,
// 2026-12-30): en la revisión del documento, «+ Crear elemento nuevo»
// siempre disponible, el nombre que propone la IA (elementoNuevo) y un
// selector de habitación con la lista en vivo y «Sin habitación».
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_ui/nueva_habitacion_dialog.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';

Future<String> _crearNoUsado(String casaId, ElementoNuevoBorrador b) async =>
    'nuevo';

Future<void> _abrir(
  WidgetTester tester, {
  SugerenciaIA? sugerencia,
  bool paraCrearElemento = false,
  StreamHabitacionesDisponibles? habitaciones,
  String? habitacionIdInicial,
  CrearHabitacion? crearHabitacion,
}) async {
  tester.view.physicalSize = const Size(800 * 3, 3000 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: RevisionDocumentoScreen(
        casaId: 'c1',
        paginas: const [],
        sugerencia: sugerencia,
        elementos: const [(id: 'e1', nombre: 'Caldera')],
        crearElementoNuevo: _crearNoUsado,
        habitacionesDisponibles: habitaciones,
        habitacionIdInicial: habitacionIdInicial,
        crearHabitacion: crearHabitacion,
        paraCrearElemento: paraCrearElemento,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('la IA propone un aparato que no está: bloque con su nombre', (
    tester,
  ) async {
    await _abrir(
      tester,
      sugerencia: const SugerenciaIA(
        tipo: TipoDocumento.factura,
        elementoNuevo: ElementoNuevoSugerido(nombre: 'Altavoz', marca: 'Sony'),
      ),
    );
    expect(find.byKey(const ValueKey('revision-crear-elemento')), findsOneWidget);
    final campo = tester.widget<TextField>(
      find.byKey(const ValueKey('revision-nombre-elemento')),
    );
    expect(campo.controller!.text, 'Altavoz Sony');
    expect(find.textContaining('«Altavoz Sony»'), findsOneWidget);
  });

  testWidgets('para crear elemento sin aparato en el documento: aviso y nombre vacío', (
    tester,
  ) async {
    await _abrir(
      tester,
      paraCrearElemento: true,
      sugerencia: const SugerenciaIA(tipo: TipoDocumento.factura),
    );
    expect(find.text(textoSinAparatoEnDocumento), findsOneWidget);
    final campo = tester.widget<TextField>(
      find.byKey(const ValueKey('revision-nombre-elemento')),
    );
    expect(campo.controller!.text, isEmpty);
  });

  testWidgets('«+ Crear elemento nuevo» siempre está en el desplegable', (
    tester,
  ) async {
    await _abrir(tester);
    expect(find.byKey(const ValueKey('revision-crear-elemento')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('revision-elemento')));
    await tester.pumpAndSettle();
    expect(find.text('+ Crear elemento nuevo').last, findsOneWidget);
    await tester.tap(find.text('+ Crear elemento nuevo').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('revision-crear-elemento')), findsOneWidget);
    // «No crear» vuelve al desplegable.
    await tester.tap(find.text('No crear, elegir uno que ya existe'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('revision-elemento')), findsOneWidget);
  });

  testWidgets('selector de habitación en vivo, con «Sin habitación» y la preseleccionada', (
    tester,
  ) async {
    final habitaciones = StreamController<List<HabitacionResumen>>.broadcast();
    addTearDown(habitaciones.close);
    await _abrir(
      tester,
      paraCrearElemento: true,
      habitaciones: (_) => habitaciones.stream,
      habitacionIdInicial: 'h2',
    );
    // Antes de que lleguen las habitaciones: «Sin habitación».
    expect(find.text('Sin habitación'), findsOneWidget);

    habitaciones.add(const [(id: 'h1', nombre: 'Salón'), (id: 'h2', nombre: 'Baño')]);
    await tester.pumpAndSettle();
    // La preseleccionada, en cuanto llega.
    expect(find.text('Baño'), findsOneWidget);

    // Una habitación creada hace un momento aparece sin volver a abrir.
    habitaciones.add(const [
      (id: 'h1', nombre: 'Salón'),
      (id: 'h2', nombre: 'Baño'),
      (id: 'h3', nombre: 'Gimnasio'),
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Baño'));
    await tester.pumpAndSettle();
    expect(find.text('Gimnasio').last, findsOneWidget);
    expect(find.text('Sin habitación').last, findsOneWidget);
    await tester.tap(find.text('Gimnasio').last);
    await tester.pumpAndSettle();
    expect(find.text('Gimnasio'), findsOneWidget);
  });

  testWidgets('crear elemento sin nombre no guarda y pide el nombre', (
    tester,
  ) async {
    await _abrir(tester, paraCrearElemento: true);
    await tester.tap(find.text('Guardar en el historial'));
    await tester.pumpAndSettle();
    expect(find.text('Escribe el nombre del elemento.'), findsOneWidget);
  });

  testWidgets('«+ Nueva habitación»: pide el nombre, la crea y queda elegida', (
    tester,
  ) async {
    final habitaciones = StreamController<List<HabitacionResumen>>.broadcast();
    addTearDown(habitaciones.close);
    final creadas = <String>[];
    await _abrir(
      tester,
      paraCrearElemento: true,
      habitaciones: (_) => habitaciones.stream,
      crearHabitacion: (casaId, nombre) async {
        creadas.add('$casaId/$nombre');
        return 'h-nueva';
      },
    );
    habitaciones.add(const [(id: 'h1', nombre: 'Salón')]);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sin habitación'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(textoNuevaHabitacion).last);
    await tester.pumpAndSettle();
    expect(find.text('Nueva habitación'), findsOneWidget);

    // Vacío y repetido no valen.
    await tester.tap(find.byKey(const ValueKey('nueva-habitacion-crear')));
    await tester.pumpAndSettle();
    expect(find.text('Escribe un nombre para la habitación.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('nueva-habitacion-nombre')),
      ' salón ',
    );
    await tester.tap(find.byKey(const ValueKey('nueva-habitacion-crear')));
    await tester.pumpAndSettle();
    expect(find.text('Ya tienes una habitación con ese nombre.'), findsOneWidget);
    expect(creadas, isEmpty);

    await tester.enterText(
      find.byKey(const ValueKey('nueva-habitacion-nombre')),
      '  Gimnasio ',
    );
    await tester.tap(find.byKey(const ValueKey('nueva-habitacion-crear')));
    await tester.pumpAndSettle();
    expect(creadas, ['c1/Gimnasio']);
    // Elegida aunque el stream aún no la haya traído.
    expect(find.text('Gimnasio'), findsOneWidget);
  });

  testWidgets('«+ Nueva habitación» cancelada vuelve a la elección anterior', (
    tester,
  ) async {
    final habitaciones = StreamController<List<HabitacionResumen>>.broadcast();
    addTearDown(habitaciones.close);
    await _abrir(
      tester,
      paraCrearElemento: true,
      habitaciones: (_) => habitaciones.stream,
      habitacionIdInicial: 'h1',
      crearHabitacion: (casaId, nombre) async => 'nunca',
    );
    habitaciones.add(const [(id: 'h1', nombre: 'Salón')]);
    await tester.pumpAndSettle();
    expect(find.text('Salón'), findsOneWidget);
    await tester.tap(find.text('Salón'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(textoNuevaHabitacion).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar').last);
    await tester.pumpAndSettle();
    expect(find.text('Salón'), findsOneWidget);
    expect(find.text(textoNuevaHabitacion), findsNothing);
  });

  test('validarNombreHabitacion', () {
    expect(validarNombreHabitacion('  ', const []), isNotNull);
    expect(validarNombreHabitacion('a' * 41, const []), isNotNull);
    expect(validarNombreHabitacion('COCINA', const ['Cocina']), isNotNull);
    expect(validarNombreHabitacion(' Gimnasio ', const ['Cocina']), isNull);
  });

  test('mensajes de error de la IA', () {
    expect(mensajeErrorIA(StateError('x')), textoIASinConexion);
  });
}
