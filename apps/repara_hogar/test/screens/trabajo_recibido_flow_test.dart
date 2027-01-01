// Trabajo recibido de un profesional (CEO, 2026-12-30): primero el trabajo,
// después «¿Dónde lo guardo?» con la respuesta ya propuesta, sin IA.
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_hogar/models/elemento.dart';
import 'package:repara_hogar/models/habitacion.dart';
import 'package:repara_hogar/models/invitacion_hogar.dart';
import 'package:repara_hogar/screens/trabajo_recibido_flow.dart';

const _cocina = Habitacion(id: 'h-cocina', nombre: 'Cocina', orden: 0);
const _bano = Habitacion(id: 'h-bano', nombre: 'Baño', orden: 1);
const _fregadero = Elemento(
  id: 'e-freg',
  nombre: 'Fregadero',
  habitacionId: 'h-cocina',
);

/// Abre [pantalla] desde un botón y guarda lo que devuelve al cerrarse.
Future<List<Object?>> _abrir(WidgetTester tester, Widget pantalla) async {
  final resultados = <Object?>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => resultados.add(
              await Navigator.push<Object?>(
                context,
                MaterialPageRoute(builder: (_) => pantalla),
              ),
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return resultados;
}

void main() {
  test('textos de quién lo manda y de la cita', () {
    expect(quienMandaTrabajo('  Fontanería López '), 'Fontanería López');
    expect(quienMandaTrabajo(null), 'Tu profesional');
    expect(textoCitaTrabajo(DateTime(2027, 1, 8, 10, 5)), '8 ene 2027 · 10:05');
    expect(textoCitaTrabajo(DateTime(2027, 1, 8)), '8 ene 2027');
  });

  testWidgets('pantalla 1: el trabajo con «Guardar en mi casa» y «Ahora no»', (
    tester,
  ) async {
    final resultados = await _abrir(
      tester,
      TrabajoRecibidoScreen(
        invitacion: InvitacionHogar(
          id: 'i1',
          titulo: 'Reparación fuga del fregadero',
          propietarioUid: 'yo',
          profesionalUid: 'pro-1',
          profesionalNombre: 'Fontanería López',
          estado: EstadoInvitacionHogar.pendiente,
          presupuestoEstimado: 120,
        ),
      ),
    );
    expect(find.text('Fontanería López te ha mandado:'), findsOneWidget);
    expect(find.text('Reparación fuga del fregadero'), findsOneWidget);
    expect(find.text('${120.0.euros} €'), findsOneWidget);
    expect(find.text('Cita'), findsNothing);
    await tester.tap(find.text(textoGuardarEnMiCasa));
    await tester.pumpAndSettle();
    expect(resultados, [true]);
  });

  testWidgets('M5: la fecha del profesional es «Fecha prevista», no «Cita»', (
    tester,
  ) async {
    await _abrir(
      tester,
      TrabajoRecibidoScreen(
        invitacion: InvitacionHogar(
          id: 'i1',
          titulo: 'Arreglar toldo',
          propietarioUid: 'yo',
          profesionalUid: 'pro-1',
          profesionalNombre: 'Fontanería López',
          estado: EstadoInvitacionHogar.pendiente,
          fechaProgramada: DateTime(2027, 1, 8, 10),
        ),
      ),
    );
    expect(find.text(textoFechaPrevista), findsOneWidget);
    expect(find.text('Cita'), findsNothing);
  });

  test('M-03: al fallar se enseña el motivo del servidor si lo hay', () {
    expect(
      mensajeErrorGuardarTrabajo(
        FirebaseFunctionsException(
          code: 'failed-precondition',
          message: 'Esta invitación ya no está disponible.',
        ),
      ),
      'Esta invitación ya no está disponible.',
    );
    expect(
      mensajeErrorGuardarTrabajo(StateError('red')),
      'No se pudo guardar el trabajo. $textoQuedaEnInicio',
    );
  });

  testWidgets('pantalla 2: propone el elemento que ya existe', (tester) async {
    final resultados = await _abrir(
      tester,
      const DondeGuardarScreen(
        titulo: 'Reparación fuga del FREGADERO',
        elementos: [_fregadero],
        habitaciones: [_cocina, _bano],
      ),
    );
    expect(find.text('Fregadero · Cocina'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('donde-guardar-confirmar')));
    await tester.pumpAndSettle();
    final r = resultados.single as RespuestaDondeGuardar;
    expect(r.destino?.elementoId, 'e-freg');
    expect(r.luego, isFalse);
  });

  testWidgets(
    'pantalla 2 sin coincidencia: «Crear» con el nombre editable y la habitación adivinada',
    (tester) async {
      final resultados = await _abrir(
        tester,
        const DondeGuardarScreen(
          titulo: 'Cambio de la cisterna',
          elementos: [_fregadero],
          habitaciones: [_cocina, _bano],
        ),
      );
      expect(find.text('Crear «Cisterna»'), findsOneWidget);
      // La habitación del diccionario (cisterna → Baño) ya elegida.
      expect(find.text('Baño'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('donde-guardar-nombre')),
        'Cisterna del aseo',
      );
      await tester.pump();
      expect(find.text('Crear «Cisterna del aseo»'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('donde-guardar-confirmar')));
      await tester.pumpAndSettle();
      final nuevo = (resultados.single as RespuestaDondeGuardar).destino?.nuevo;
      expect(nuevo?.nombre, 'Cisterna del aseo');
      expect(nuevo?.habitacionId, 'h-bano');
    },
  );

  testWidgets('sin habitación adivinada, pide elegir una antes de confirmar', (
    tester,
  ) async {
    final resultados = await _abrir(
      tester,
      const DondeGuardarScreen(
        titulo: 'Arreglar persiana',
        elementos: [],
        habitaciones: [_cocina],
      ),
    );
    await tester.tap(find.byKey(const ValueKey('donde-guardar-confirmar')));
    await tester.pumpAndSettle();
    expect(resultados, isEmpty);
    expect(
      find.text('Elige una habitación (o «Sin habitación»).'),
      findsOneWidget,
    );
  });

  testWidgets('«Lo decido luego» no guarda en ningún elemento', (tester) async {
    final resultados = await _abrir(
      tester,
      const DondeGuardarScreen(
        titulo: 'Reparación fuga del fregadero',
        elementos: [_fregadero],
        habitaciones: [_cocina],
      ),
    );
    await tester.tap(find.byKey(const ValueKey('donde-guardar-luego')));
    await tester.pumpAndSettle();
    final r = resultados.single as RespuestaDondeGuardar;
    expect(r.luego, isTrue);
    expect(r.destino, isNull);
  });

  testWidgets('«Elegir otro» abre el selector con los elementos y su habitación', (
    tester,
  ) async {
    await _abrir(
      tester,
      const DondeGuardarScreen(
        titulo: 'Reparación fuga del fregadero',
        elementos: [_fregadero],
        habitaciones: [_cocina],
      ),
    );
    await tester.tap(find.byKey(const ValueKey('donde-guardar-elegir-otro')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('elegir-elemento-crear')), findsOneWidget);
    expect(find.text('Fregadero'), findsOneWidget);
    expect(find.text('Cocina'), findsOneWidget);
  });

  for (final oscuro in [false, true]) {
    testWidgets(
      'a 375 pt y texto ×1,3 (${oscuro ? 'oscuro' : 'claro'}) no se desborda',
      (tester) async {
        tester.view.physicalSize = const Size(375 * 3, 812 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: oscuro ? buildReparaDarkTheme() : buildReparaLightTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const DondeGuardarScreen(
              titulo: 'Cambio de la cisterna del baño de arriba',
              elementos: [_fregadero],
              habitaciones: [_cocina, _bano],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
