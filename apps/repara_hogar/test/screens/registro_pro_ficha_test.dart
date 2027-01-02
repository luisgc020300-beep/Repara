// apps/repara_hogar/test/screens/registro_pro_ficha_test.dart
//
// Ficha visual del trabajo con profesional (rediseño del CEO, 2026-12-21):
// la actividad reciente sale de los mismos eventos del historial (con el
// cierre sintetizado solo para registros antiguos), el resumen económico
// hace las mismas cuentas que la antigua _TarjetaEconomica (ahora las
// cifras de la pantalla principal, 2026-12-30), cada fila de actividad
// lleva a su caja y la hoja «Añadir actualización» solo lanza las acciones
// que se le pasan. Piezas sin Firebase: se montan sueltas.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/historial_evento.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_hogar/models/contacto.dart';
import 'package:repara_hogar/screens/registro_detail_screen.dart'
    show destinosHojaAnadirHogar, telefonoProfesionalHogar;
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

    test('el propietario lee «Queda por pagar», el profesional el cobro', () {
      final hogar = construirActividad(
        _registro(EstadoRegistro.pendientePago),
        const [],
        rol: RolEnTrabajo.propietario,
      );
      expect(hogar.single.subtitulo, 'Queda por pagar');
      final pro = construirActividad(
        _registro(EstadoRegistro.pendientePago),
        const [],
      );
      expect(pro.single.subtitulo, 'Pendiente de cobrar del todo');
    });

    test('presupuesto, cambio, cita, pago y documento llevan a su caja', () {
      expect(
        seccionDeActividad(CategoriaActividad.presupuesto),
        SeccionFichaTrabajo.presupuestos,
      );
      expect(
        seccionDeActividad(CategoriaActividad.cambio),
        SeccionFichaTrabajo.presupuestos,
      );
      expect(
        seccionDeActividad(CategoriaActividad.cita),
        SeccionFichaTrabajo.citas,
      );
      expect(
        seccionDeActividad(CategoriaActividad.pago),
        SeccionFichaTrabajo.pagos,
      );
      expect(
        seccionDeActividad(CategoriaActividad.documento),
        SeccionFichaTrabajo.documentos,
      );
      expect(seccionDeActividad(CategoriaActividad.registro), isNull);
      expect(actividadNavegable(CategoriaActividad.cambio), isTrue);
      expect(actividadNavegable(CategoriaActividad.registro), isFalse);
    });
  });

  // Las cifras de la pantalla principal «como antes» (CEO, 2026-12-31):
  // la tarjeta de tres columnas, y solo con presupuesto aceptado.
  group('CifrasFichaTrabajo', () {
    testWidgets('Presupuesto / Pagado / Pendiente con las cuentas de siempre', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const CifrasFichaTrabajo(
            rol: RolEnTrabajo.propietario,
            presupuesto: 7861.67,
            pagado: 3661.67,
          ),
        ),
      );
      expect(find.text('Presupuesto'), findsOneWidget);
      expect(find.text('Pagado'), findsOneWidget);
      expect(find.text('Pendiente'), findsOneWidget);
      expect(find.text('7.861,67 €'), findsOneWidget);
      expect(find.text('3.661,67 €'), findsOneWidget);
      expect(find.text('4.200,00 €'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('sin presupuesto aceptado: una sola línea', (tester) async {
      await tester.pumpWidget(
        _app(
          const CifrasFichaTrabajo(
            rol: RolEnTrabajo.propietario,
            presupuesto: null,
            pagado: 0,
          ),
        ),
      );
      expect(find.text('Sin presupuesto todavía'), findsOneWidget);
      expect(find.text('Pagado'), findsNothing);
    });

    testWidgets('se pinta en modo oscuro', (tester) async {
      await tester.pumpWidget(
        _app(
          const CifrasFichaTrabajo(
            rol: RolEnTrabajo.propietario,
            presupuesto: 100,
            pagado: 20,
          ),
          tema: buildReparaDarkTheme(),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('80,00 €'), findsOneWidget);
    });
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

  // Información general (parte B, CEO 2026-12-30): Llamar / WhatsApp con el
  // teléfono que el propietario ya tiene, nunca el de la ficha privada.
  group('teléfono del profesional', () {
    Registro conectado({List<ProfesionalRegistro> profesionales = const []}) =>
        Registro(
          id: 'r1',
          elementoNombre: 'Grifo',
          tipo: TipoRegistro.reparacion,
          esConProfesional: true,
          titulo: 'Grifo',
          estado: EstadoRegistro.enCurso,
          fecha: DateTime(2026, 12, 1),
          profesionalUid: 'pro-1',
          profesionales: profesionales,
        );

    test('el del contacto vinculado a su cuenta', () {
      final telefono = telefonoProfesionalHogar(conectado(), const [
        Contacto(
          id: 'c0',
          nombre: 'Otro',
          telefono: '600000000',
          tipo: TipoContacto.particular,
        ),
        Contacto(
          id: 'c1',
          nombre: 'Fontanería López',
          telefono: '612 345 678',
          tipo: TipoContacto.empresa,
          profesionalUidVinculado: 'pro-1',
        ),
      ]);
      expect(telefono, '612 345 678');
    });

    test('si no, el apuntado en el trabajo; si no, ninguno', () {
      expect(
        telefonoProfesionalHogar(
          conectado(
            profesionales: const [
              ProfesionalRegistro(nombre: 'López', telefono: '699111222'),
            ],
          ),
          const [],
        ),
        '699111222',
      );
      expect(telefonoProfesionalHogar(conectado(), const []), isNull);
    });
  });

  // Una sola manera de añadir (CEO, 2026-12-31): el botón fijo y el botón
  // de cada caja lanzan el mismo destino, que abre la misma función
  // (_anadir en registro_detail_screen.dart).
  group('botón fijo y botones de las cajas', () {
    for (final conectado in [true, false]) {
      test('lo que añade cada caja está en la hoja (conectado: $conectado)', () {
        final hoja = destinosHojaAnadirHogar(conectado: conectado);
        expect(hoja.toSet(), {
          DestinoAnadir.pago,
          DestinoAnadir.documento,
          DestinoAnadir.foto,
        });
        for (final s in SeccionFichaTrabajo.values) {
          final destino = destinoAnadirSeccion(
            s,
            RolEnTrabajo.propietario,
            sinProfesional: !conectado,
          );
          if (destino == null) continue;
          // La factura, la cita y el presupuesto se añaden desde su caja
          // (el botón fijo es «pago, documento o foto»; la factura y el
          // presupuesto son documentos con el tipo ya puesto).
          if (destino == DestinoAnadir.factura ||
              destino == DestinoAnadir.cita ||
              destino == DestinoAnadir.presupuesto) {
            continue;
          }
          expect(hoja, contains(destino), reason: s.name);
        }
        // El botón fijo nunca lleva presupuestos ni citas.
        expect(hoja, isNot(contains(DestinoAnadir.presupuesto)));
        expect(hoja, isNot(contains(DestinoAnadir.cita)));
      });
    }
  });
}
