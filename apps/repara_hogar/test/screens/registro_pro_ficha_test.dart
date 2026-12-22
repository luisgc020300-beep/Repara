// apps/repara_hogar/test/screens/registro_pro_ficha_test.dart
//
// Ficha visual del trabajo con profesional (rediseño del CEO, 2026-12-21):
// la actividad reciente sale de los mismos eventos del historial (con el
// cierre sintetizado solo para registros antiguos), el resumen económico
// hace las mismas cuentas que la antigua _TarjetaEconomica, el control
// segmentado cambia de pestaña y la hoja «Añadir actualización» solo lanza
// las acciones que se le pasan. Piezas sin Firebase: se montan sueltas.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/historial_evento.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_hogar/screens/registro_pro/actividad_item.dart';
import 'package:repara_hogar/screens/registro_pro/ficha_pro_widgets.dart';

Registro _registro(EstadoRegistro estado) => Registro(
  id: 'r1',
  elementoNombre: 'Baño',
  tipo: TipoRegistro.reforma,
  esConProfesional: true,
  titulo: 'Reforma baño',
  estado: estado,
  fecha: DateTime(2026, 12, 1),
);

HistorialEvento _evento(
  EntidadHistorial entidad,
  String accion, {
  double? importe,
  String? motivo,
}) => HistorialEvento(
  id: '$entidad-$accion',
  entidad: entidad,
  accion: accion,
  importe: importe,
  motivo: motivo,
  timestamp: DateTime(2026, 12, 20, 10, 30),
);

Widget _app(Widget hijo, {ThemeData? tema}) => MaterialApp(
  theme: tema ?? buildReparaLightTheme(),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: hijo,
    ),
  ),
);

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));

  group('construirActividad', () {
    test('traduce cada evento con el título de siempre y su chip', () {
      final items = construirActividad(_registro(EstadoRegistro.enCurso), [
        _evento(
          EntidadHistorial.cambioAlcance,
          'aprobado',
          importe: 200,
          motivo: 'Sustituir válvula',
        ),
        _evento(EntidadHistorial.cita, 'confirmada'),
        _evento(EntidadHistorial.pago, 'registrado', importe: 2400),
      ]);
      expect(items.map((i) => i.titulo), [
        'Cambio de presupuesto aprobado',
        'Cita confirmada',
        'Pago registrado',
      ]);
      expect(items[0].chip, 'Aprobado');
      expect(items[0].tono, TonoActividad.exito);
      expect(items[0].subtitulo, 'Sustituir válvula');
      expect(items[0].importe, 200);
      expect(items[1].categoria, CategoriaActividad.cita);
      expect(items[2].chip, 'Registrado');
    });

    test('sintetiza el cierre solo si no hay evento real de registro', () {
      final sinEvento = construirActividad(
        _registro(EstadoRegistro.terminado),
        const [],
      );
      expect(sinEvento.single.titulo, 'Trabajo finalizado');

      final conEvento = construirActividad(
        _registro(EstadoRegistro.terminado),
        [_evento(EntidadHistorial.registro, 'confirmado')],
      );
      expect(conEvento.single.titulo, 'Trabajo confirmado');
      expect(conEvento.single.chip, 'Confirmado');
    });

    test('pendiente de pago sintetiza «Trabajo confirmado» en aviso', () {
      final items = construirActividad(
        _registro(EstadoRegistro.pendientePago),
        const [],
      );
      expect(items.single.chip, 'Pago pendiente');
      expect(items.single.tono, TonoActividad.aviso);
    });

    test('cita, pago y documento llevan a su pestaña; el resto no', () {
      expect(pestanaDeActividad(CategoriaActividad.cita), PestanaFichaPro.citas);
      expect(pestanaDeActividad(CategoriaActividad.pago), PestanaFichaPro.pagos);
      expect(
        pestanaDeActividad(CategoriaActividad.documento),
        PestanaFichaPro.documentos,
      );
      expect(pestanaDeActividad(CategoriaActividad.presupuesto), isNull);
      expect(pestanaDeActividad(CategoriaActividad.cambio), isNull);
      // Presupuesto y cambios se pueden tocar: llevan a su sección.
      expect(actividadNavegable(CategoriaActividad.cambio), isTrue);
      expect(actividadNavegable(CategoriaActividad.registro), isFalse);
    });
  });

  group('ResumenEconomicoPro', () {
    testWidgets('presupuesto, pagado y pendiente con las cuentas de siempre', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const ResumenEconomicoPro(presupuesto: 7861.67, pagado: 3661.67)),
      );
      expect(find.text('Presupuesto'), findsOneWidget);
      expect(find.text('7.861,67 €'), findsOneWidget);
      expect(find.text('3.661,67 €'), findsOneWidget);
      expect(find.text('Pendiente'), findsOneWidget);
      expect(find.text('4.200,00 €'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('pagado del todo: «Completado» y sin barra', (tester) async {
      await tester.pumpWidget(
        _app(const ResumenEconomicoPro(presupuesto: 100, pagado: 120)),
      );
      expect(find.text('Completado'), findsOneWidget);
      expect(find.text('Pendiente'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('se pinta en modo oscuro', (tester) async {
      await tester.pumpWidget(
        _app(
          const ResumenEconomicoPro(presupuesto: 100, pagado: 20),
          tema: buildReparaDarkTheme(),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('80,00 €'), findsOneWidget);
    });
  });

  testWidgets('el control segmentado avisa de la pestaña elegida', (
    tester,
  ) async {
    PestanaFichaPro? elegida;
    await tester.pumpWidget(
      _app(
        SegmentadoFichaPro(
          seleccionada: PestanaFichaPro.actividad,
          onCambiar: (p) => elegida = p,
        ),
      ),
    );
    for (final t in ['Actividad', 'Citas', 'Pagos', 'Documentos']) {
      expect(find.text(t), findsOneWidget);
    }
    await tester.tap(find.text('Pagos'));
    expect(elegida, PestanaFichaPro.pagos);
  });

  group('ActividadRecientePro', () {
    testWidgets('muestra las 3 más recientes y «Ver todo →»', (tester) async {
      var verTodo = false;
      ActividadItem? tocado;
      final items = construirActividad(_registro(EstadoRegistro.enCurso), [
        _evento(EntidadHistorial.cita, 'confirmada'),
        _evento(EntidadHistorial.pago, 'registrado', importe: 50),
        _evento(EntidadHistorial.documento, 'creado'),
        _evento(EntidadHistorial.presupuesto, 'aceptado'),
      ]);
      await tester.pumpWidget(
        _app(
          ActividadRecientePro(
            items: items,
            onVerTodo: () => verTodo = true,
            onTapItem: (i) => tocado = i,
          ),
        ),
      );
      expect(find.text('Actividad reciente'), findsOneWidget);
      expect(find.text('Cita confirmada'), findsOneWidget);
      expect(find.text('Documento añadido'), findsOneWidget);
      expect(find.text('Presupuesto aceptado'), findsNothing);
      expect(find.text('Confirmada'), findsOneWidget);

      await tester.tap(find.text('Ver todo →'));
      expect(verTodo, isTrue);

      await tester.tap(find.text('Pago registrado'));
      expect(tocado?.categoria, CategoriaActividad.pago);
    });

    testWidgets('sin eventos: el aviso vacío de siempre', (tester) async {
      await tester.pumpWidget(
        _app(
          ActividadRecientePro(
            items: const [],
            onVerTodo: () {},
            onTapItem: (_) {},
          ),
        ),
      );
      expect(find.text('Sin actividad registrada todavía.'), findsOneWidget);
    });
  });

  testWidgets('último pago: fecha e importe, y «Ver pagos»', (tester) async {
    var ver = false;
    await tester.pumpWidget(
      _app(
        TarjetaUltimoPagoPro(
          pago: Pago(id: 'p1', fecha: DateTime(2026, 12, 20), importe: 2400),
          onVerPagos: () => ver = true,
        ),
      ),
    );
    expect(find.text('Último pago'), findsOneWidget);
    expect(find.textContaining('2.400,00 €'), findsOneWidget);
    await tester.tap(find.text('Ver pagos'));
    expect(ver, isTrue);
  });

  testWidgets('la hoja «¿Qué quieres añadir?» lanza la acción elegida', (
    tester,
  ) async {
    var lanzada = '';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            bottomNavigationBar: BotonAnadirActualizacion(
              onPressed: () => mostrarHojaAnadirActualizacion(
                context,
                nota: 'Nota de papeles',
                acciones: [
                  AccionAnadir(
                    icono: Icons.payments_outlined,
                    titulo: 'Añadir pago',
                    onTap: () => lanzada = 'pago',
                  ),
                  AccionAnadir(
                    icono: Icons.document_scanner_outlined,
                    titulo: 'Escanear documento',
                    onTap: () => lanzada = 'documento',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Añadir pago, documento o foto'));
    await tester.pumpAndSettle();
    expect(find.text('¿Qué quieres añadir?'), findsOneWidget);
    expect(find.text('Nota de papeles'), findsOneWidget);
    expect(find.text('Escanear documento'), findsOneWidget);
    await tester.tap(find.text('Escanear documento'));
    await tester.pumpAndSettle();
    expect(lanzada, 'documento');
    expect(find.text('Añadir pago'), findsNothing);
  });
}
