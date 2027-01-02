// Pantalla principal de un trabajo con profesional (diseño aprobado por el
// CEO, 2026-12-30): «Qué toca ahora» según estado y papel, cifras solo con
// presupuesto aceptado, cajas con su resumen e insignia, y cada caja abre
// su pantalla con el AppBar de su nombre. Piezas sin Firebase.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_ui/ficha_trabajo/ficha_trabajo_widgets.dart';

// Miércoles 30 de diciembre de 2026, 9:00.
final _ahora = DateTime(2026, 12, 30, 9);

Registro _registro({
  EstadoRegistro estado = EstadoRegistro.enCurso,
  double? presupuesto,
  String? profesionalNombre = 'Fontanería López',
  DateTime? garantiaHasta,
  int? garantiaMeses,
  DeclaracionProfesional? garantiaDeclaradaPor,
}) => Registro(
  id: 'reg-1',
  elementoNombre: 'Grifo',
  tipo: TipoRegistro.reparacion,
  esConProfesional: true,
  titulo: 'Cambio de llave de paso y grifo de cocina',
  estado: estado,
  fecha: DateTime(2026, 12, 1),
  profesionalUid: 'pro-1',
  profesionalNombre: profesionalNombre,
  presupuesto: presupuesto,
  garantiaHasta: garantiaHasta,
  garantiaMeses: garantiaMeses,
  garantiaDeclaradaPor: garantiaDeclaradaPor,
);

Presupuesto _presupuesto(EstadoPresupuesto estado, double total) => Presupuesto(
  id: 'p-${estado.name}',
  numero: 1,
  version: 1,
  estado: estado,
  lineas: const [],
  subtotal: total,
  iva: 0,
  total: total,
);

CambioAlcance _cambio(EstadoCambioAlcance estado, double? importe) =>
    CambioAlcance(
      id: 'c-${estado.name}',
      titulo: 'Válvula',
      estado: estado,
      importeAdicional: importe,
    );

Cita _cita(
  DateTime fecha, {
  EstadoCita estado = EstadoCita.confirmada,
  bool completada = false,
}) => Cita(
  id: 'cita-${fecha.toIso8601String()}',
  titulo: 'Visita',
  fecha: fecha,
  estado: estado,
  completada: completada,
);

QueTocaAhora _queToca({
  required RolEnTrabajo rol,
  Registro? registro,
  List<Presupuesto> presupuestos = const [],
  List<CambioAlcance> cambios = const [],
  List<Cita> citas = const [],
  double pagado = 0,
}) => calcularQueTocaAhora(
  rol: rol,
  registro: registro ?? _registro(),
  presupuestos: presupuestos,
  cambios: cambios,
  citas: citas,
  pagado: pagado,
  ahora: _ahora,
);

Future<void> _montar(
  WidgetTester tester,
  Widget hijo, {
  ThemeData? tema,
  double escala = 1,
  double ancho = 390,
}) async {
  tester.view.physicalSize = Size(ancho * 3, 2400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: tema ?? buildReparaLightTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(escala)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: hijo,
        ),
      ),
    ),
  );
}

void main() {
  group('Qué toca ahora · Hogar', () {
    test('presupuesto enviado: quién y cuánto, con «Revisar»', () {
      final q = _queToca(
        rol: RolEnTrabajo.propietario,
        presupuestos: [_presupuesto(EstadoPresupuesto.enviado, 240)],
      );
      expect(
        q.texto,
        'Fontanería López te ha mandado un presupuesto de 240,00 €',
      );
      expect(q.accion, AccionQueToca.revisarPresupuesto);
      expect(etiquetaAccionQueToca(q.accion!), 'Revisar');
    });

    test('cambio de presupuesto pendiente: con su signo, «Revisar»', () {
      final q = _queToca(
        rol: RolEnTrabajo.propietario,
        registro: _registro(presupuesto: 320),
        presupuestos: [_presupuesto(EstadoPresupuesto.aceptado, 320)],
        cambios: [_cambio(EstadoCambioAlcance.pendiente, 85)],
      );
      expect(
        q.texto,
        'Fontanería López te ha mandado un cambio de presupuesto de +85,00 €',
      );
      expect(q.accion, AccionQueToca.revisarPresupuesto);
    });

    test('sin nombre de profesional: «Tu profesional»', () {
      final q = _queToca(
        rol: RolEnTrabajo.propietario,
        registro: _registro(profesionalNombre: null),
        presupuestos: [_presupuesto(EstadoPresupuesto.enviado, 50)],
      );
      expect(q.texto, startsWith('Tu profesional te ha mandado'));
    });

    test('cita propuesta y pendiente: día y hora, con «Ver cita»', () {
      final q = _queToca(
        rol: RolEnTrabajo.propietario,
        citas: [
          _cita(
            DateTime(2027, 1, 7, 10),
            estado: EstadoCita.pendienteConfirmacion,
          ),
        ],
      );
      expect(
        q.texto,
        'Tienes una cita propuesta el jueves 7 de enero a las 10:00',
      );
      expect(q.accion, AccionQueToca.verCita);
      expect(etiquetaAccionQueToca(q.accion!), 'Ver cita');
    });

    test('una cita ya confirmada, pasada o completada no pide nada', () {
      final q = _queToca(
        rol: RolEnTrabajo.propietario,
        citas: [
          _cita(DateTime(2027, 1, 7, 10)),
          _cita(
            DateTime(2026, 12, 1, 10),
            estado: EstadoCita.pendienteConfirmacion,
          ),
          _cita(
            DateTime(2027, 1, 8, 10),
            estado: EstadoCita.pendienteConfirmacion,
            completada: true,
          ),
        ],
      );
      expect(q.esAlDia, isTrue);
    });

    test('aceptado con algo por pagar: «Quedan X € por pagar», «Apuntar pago»', () {
      final q = _queToca(
        rol: RolEnTrabajo.propietario,
        registro: _registro(presupuesto: 320),
        presupuestos: [_presupuesto(EstadoPresupuesto.aceptado, 320)],
        pagado: 200,
      );
      expect(q.texto, 'Quedan 120,00 € por pagar');
      expect(q.accion, AccionQueToca.apuntarPago);
      expect(etiquetaAccionQueToca(q.accion!), 'Apuntar pago');
    });

    test('pagado del todo: «Todo al día», sin botón', () {
      final q = _queToca(
        rol: RolEnTrabajo.propietario,
        registro: _registro(estado: EstadoRegistro.terminado, presupuesto: 180),
        pagado: 180,
      );
      expect(q.esAlDia, isTrue);
      expect(q.texto, textoTodoAlDia);
      expect(q.accion, isNull);
    });

    test('prioridad: presupuesto/cambio > cita > pago', () {
      final cita = _cita(
        DateTime(2027, 1, 7, 10),
        estado: EstadoCita.pendienteConfirmacion,
      );
      final conTodo = _queToca(
        rol: RolEnTrabajo.propietario,
        registro: _registro(presupuesto: 320),
        presupuestos: [_presupuesto(EstadoPresupuesto.aceptado, 320)],
        cambios: [_cambio(EstadoCambioAlcance.pendiente, 85)],
        citas: [cita],
        pagado: 100,
      );
      expect(conTodo.accion, AccionQueToca.revisarPresupuesto);

      final citaYPago = _queToca(
        rol: RolEnTrabajo.propietario,
        registro: _registro(presupuesto: 320),
        presupuestos: [_presupuesto(EstadoPresupuesto.aceptado, 320)],
        citas: [cita],
        pagado: 100,
      );
      expect(citaYPago.accion, AccionQueToca.verCita);
    });
  });

  group('Qué toca ahora · Pro', () {
    test('sin presupuesto: «Manda el presupuesto» con «Crear presupuesto»', () {
      final q = _queToca(rol: RolEnTrabajo.profesional);
      expect(q.texto, 'Manda el presupuesto');
      expect(q.accion, AccionQueToca.crearPresupuesto);
      expect(etiquetaAccionQueToca(q.accion!), 'Crear presupuesto');
    });

    test('un presupuesto rechazado cuenta como «sin presupuesto»', () {
      final q = _queToca(
        rol: RolEnTrabajo.profesional,
        presupuestos: [_presupuesto(EstadoPresupuesto.rechazado, 240)],
      );
      expect(q.accion, AccionQueToca.crearPresupuesto);
    });

    test('presupuesto enviado: esperando al cliente, sin botón', () {
      final q = _queToca(
        rol: RolEnTrabajo.profesional,
        presupuestos: [_presupuesto(EstadoPresupuesto.enviado, 240)],
      );
      expect(q.texto, 'Esperando que el cliente acepte el presupuesto');
      expect(q.accion, isNull);
      expect(q.esAlDia, isFalse);
    });

    test('cambio pendiente: esperando al cliente, sin botón', () {
      final q = _queToca(
        rol: RolEnTrabajo.profesional,
        registro: _registro(presupuesto: 320),
        cambios: [_cambio(EstadoCambioAlcance.pendiente, 85)],
      );
      expect(
        q.texto,
        'Esperando que el cliente acepte el cambio de presupuesto',
      );
      expect(q.accion, isNull);
    });

    test('aceptado con cobro pendiente: sin botón (Pro no apunta pagos)', () {
      final q = _queToca(
        rol: RolEnTrabajo.profesional,
        registro: _registro(presupuesto: 500),
        pagado: 100,
      );
      expect(q.texto, 'Cobro pendiente de 400,00 €');
      expect(q.accion, isNull);
    });

    test('Pro nunca pide responder citas', () {
      final q = _queToca(
        rol: RolEnTrabajo.profesional,
        registro: _registro(presupuesto: 500),
        pagado: 500,
        citas: [
          _cita(
            DateTime(2027, 1, 7, 10),
            estado: EstadoCita.pendienteConfirmacion,
          ),
        ],
      );
      expect(q.esAlDia, isTrue);
    });

    test('terminado sin presupuesto: no pide mandarlo', () {
      final q = _queToca(
        rol: RolEnTrabajo.profesional,
        registro: _registro(estado: EstadoRegistro.terminado),
      );
      expect(q.esAlDia, isTrue);
    });
  });

  test('nunca se sugiere valorar, en ningún estado ni papel', () {
    expect(
      AccionQueToca.values.map(etiquetaAccionQueToca).join(' ').toLowerCase(),
      isNot(contains('valor')),
    );
    for (final rol in RolEnTrabajo.values) {
      for (final estado in EstadoRegistro.values) {
        for (final pagado in [0.0, 500.0]) {
          final q = _queToca(
            rol: rol,
            registro: _registro(estado: estado, presupuesto: 500),
            pagado: pagado,
          );
          expect(q.texto.toLowerCase(), isNot(contains('valor')));
          expect(q.texto.toLowerCase(), isNot(contains('reseña')));
        }
      }
    }
  });

  group('textos de las cifras', () {
    test('sin presupuesto aceptado: una sola línea', () {
      expect(
        lineaSinPresupuestoAceptado(240),
        'Presupuesto 240,00 € · pendiente de aceptar',
      );
      expect(lineaSinPresupuestoAceptado(null), 'Sin presupuesto todavía');
    });
  });

  group('resúmenes de las cajas', () {
    test('Información general: profesional · elemento · habitación', () {
      final r = resumenInformacionGeneral(
        registro: _registro(),
        profesional: 'Fontanería López',
        habitacion: 'Cocina',
      );
      expect(r.texto, 'Fontanería López · Grifo · Cocina');
      expect(r.insignia, isNull);
      // Pro: sin el profesional (es quien mira) ni la habitación.
      expect(
        resumenInformacionGeneral(registro: _registro()).texto,
        'Grifo',
      );
    });

    test('Información general: terminado con garantía del profesional', () {
      final r = resumenInformacionGeneral(
        registro: _registro(
          estado: EstadoRegistro.terminado,
          garantiaHasta: DateTime(2028, 3, 15),
          garantiaMeses: 12,
          garantiaDeclaradaPor: const DeclaracionProfesional(
            nombre: 'Fontanería López',
          ),
        ),
        profesional: 'Fontanería López',
        habitacion: 'Cocina',
      );
      expect(r.texto, 'Fontanería López · Garantía hasta 03/2028');
    });

    test('Presupuestos: aceptado con un cambio pendiente e insignia', () {
      final r = resumenPresupuestos(
        rol: RolEnTrabajo.propietario,
        registro: _registro(presupuesto: 320),
        presupuestos: [_presupuesto(EstadoPresupuesto.aceptado, 320)],
        cambios: [
          _cambio(EstadoCambioAlcance.pendiente, 85),
          _cambio(EstadoCambioAlcance.aprobado, 20),
        ],
      );
      expect(r.texto, 'Aceptado: 320,00 € · 1 cambio pendiente');
      expect(r.insignia, '1 pendiente');
      expect(r.aviso, isTrue);
    });

    test('Presupuestos: por revisar (Hogar), enviado (Pro) o ninguno', () {
      final enviado = [_presupuesto(EstadoPresupuesto.enviado, 240)];
      expect(
        resumenPresupuestos(
          rol: RolEnTrabajo.propietario,
          registro: _registro(),
          presupuestos: enviado,
          cambios: const [],
        ).texto,
        'Presupuesto de 240,00 € por revisar',
      );
      expect(
        resumenPresupuestos(
          rol: RolEnTrabajo.profesional,
          registro: _registro(),
          presupuestos: enviado,
          cambios: const [],
        ).texto,
        'Enviado: 240,00 € · esperando respuesta',
      );
      final ninguno = resumenPresupuestos(
        rol: RolEnTrabajo.propietario,
        registro: _registro(),
        presupuestos: const [],
        cambios: const [],
      );
      expect(ninguno.texto, 'Sin presupuesto todavía');
      expect(ninguno.insignia, isNull);
    });

    test('Pagos: Hogar «Has pagado / Te quedan», Pro «Cobrado / Pendiente»', () {
      final hogar = resumenPagos(
        rol: RolEnTrabajo.propietario,
        presupuesto: 405,
        pagado: 150,
      );
      expect(hogar.texto, 'Has pagado 150,00 € · Te quedan 255,00 €');
      expect(hogar.insignia, isNull);
      expect(
        resumenPagos(
          rol: RolEnTrabajo.profesional,
          presupuesto: 405,
          pagado: 150,
        ).texto,
        'Cobrado 150,00 € · Pendiente 255,00 €',
      );
    });

    test('Pagos: insignia «Pagado» al cubrirlo («Cobrado» en Pro)', () {
      expect(
        resumenPagos(
          rol: RolEnTrabajo.propietario,
          presupuesto: 180,
          pagado: 180,
        ).insignia,
        'Pagado',
      );
      expect(
        resumenPagos(
          rol: RolEnTrabajo.profesional,
          presupuesto: 180,
          pagado: 180,
        ).insignia,
        'Cobrado',
      );
      expect(
        resumenPagos(
          rol: RolEnTrabajo.propietario,
          presupuesto: null,
          pagado: 0,
        ).texto,
        'Sin pagos todavía',
      );
    });

    test('Citas: la próxima «Jue 7 ene · 10:00» o «Sin citas pendientes»', () {
      final r = resumenCitas([
        _cita(DateTime(2027, 1, 8, 9)),
        _cita(
          DateTime(2027, 1, 7, 10),
          estado: EstadoCita.pendienteConfirmacion,
        ),
        _cita(DateTime(2026, 12, 1, 10)),
      ], ahora: _ahora);
      expect(r.texto, 'Jue 7 ene · 10:00');
      expect(r.insignia, 'Por confirmar');
      expect(
        resumenCitas(const [], ahora: _ahora).texto,
        'Sin citas pendientes',
      );
    });

    test('Documentos: «N documentos»', () {
      expect(resumenDocumentos(0).texto, 'Sin documentos todavía');
      expect(resumenDocumentos(1).texto, '1 documento');
      expect(resumenDocumentos(3).texto, '3 documentos');
    });
  });

  // Cifras «como antes» (CEO, 2026-12-31): una tarjeta de tres columnas
  // con icono, etiqueta e importe y la barra de lo pagado; las mismas
  // etiquetas en Hogar y Pro.
  group('cifras', () {
    for (final rol in RolEnTrabajo.values) {
      testWidgets('con presupuesto aceptado: la tarjeta de siempre (${rol.name})', (
        tester,
      ) async {
        await _montar(
          tester,
          CifrasFichaTrabajo(rol: rol, presupuesto: 405, pagado: 150),
        );
        expect(
          find.byKey(const ValueKey('ficha-pro-resumen-economico')),
          findsOneWidget,
        );
        for (final t in [
          'Presupuesto',
          'Pagado',
          'Pendiente',
          '405,00 €',
          '150,00 €',
          '255,00 €',
        ]) {
          expect(find.text(t), findsOneWidget, reason: t);
        }
        expect(find.byIcon(Icons.receipt_long_outlined), findsOneWidget);
        expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
        expect(find.byIcon(Icons.hourglass_empty_outlined), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expect(find.byKey(const ValueKey('ficha-cifras-linea')), findsNothing);
      });
    }

    testWidgets('pagado del todo: «Completado» y sin barra', (tester) async {
      await _montar(
        tester,
        const CifrasFichaTrabajo(
          rol: RolEnTrabajo.propietario,
          presupuesto: 100,
          pagado: 120,
        ),
      );
      expect(find.text('Completado'), findsOneWidget);
      expect(find.text('Pendiente'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('sin presupuesto aceptado: una línea y ninguna cifra', (
      tester,
    ) async {
      await _montar(
        tester,
        const CifrasFichaTrabajo(
          rol: RolEnTrabajo.propietario,
          presupuesto: null,
          pagado: 0,
          presupuestoPorAceptar: 240,
        ),
      );
      expect(
        find.text('Presupuesto 240,00 € · pendiente de aceptar'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ficha-pro-resumen-economico')),
        findsNothing,
      );
      expect(find.text('Pagado'), findsNothing);
    });
  });

  group('tarjeta «Qué toca ahora»', () {
    testWidgets('un solo botón, que lanza su acción', (tester) async {
      AccionQueToca? lanzada;
      await _montar(
        tester,
        TarjetaQueTocaAhora(
          queToca: const QueTocaAhora(
            'Quedan 120,00 € por pagar',
            accion: AccionQueToca.apuntarPago,
          ),
          onAccion: (a) => lanzada = a,
        ),
      );
      expect(find.text('QUÉ TOCA AHORA'), findsOneWidget);
      expect(find.text('Quedan 120,00 € por pagar'), findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      await tester.tap(find.text('Apuntar pago'));
      expect(lanzada, AccionQueToca.apuntarPago);
    });

    testWidgets('«Todo al día»: pequeño y sin botón', (tester) async {
      await _montar(
        tester,
        TarjetaQueTocaAhora(queToca: QueTocaAhora.alDia, onAccion: (_) {}),
      );
      expect(find.text('Qué toca ahora'), findsOneWidget);
      expect(find.text('Todo al día'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });

    testWidgets('Pro esperando al cliente: texto sin botón', (tester) async {
      await _montar(
        tester,
        TarjetaQueTocaAhora(
          queToca: const QueTocaAhora(
            'Esperando que el cliente acepte el presupuesto',
          ),
          onAccion: (_) {},
        ),
      );
      expect(
        find.text('Esperando que el cliente acepte el presupuesto'),
        findsOneWidget,
      );
      expect(find.byType(FilledButton), findsNothing);
    });
  });

  group('cajas', () {
    final resumenes = {
      SeccionFichaTrabajo.informacion: const ResumenCaja(
        'Fontanería López · Grifo · Cocina',
      ),
      SeccionFichaTrabajo.presupuestos: const ResumenCaja(
        'Aceptado: 320,00 € · 1 cambio pendiente',
        insignia: '1 pendiente',
        aviso: true,
      ),
      SeccionFichaTrabajo.pagos: const ResumenCaja(
        'Has pagado 180,00 € · Te quedan 0,00 €',
        insignia: 'Pagado',
      ),
      SeccionFichaTrabajo.citas: const ResumenCaja('Sin citas pendientes'),
      SeccionFichaTrabajo.facturas: const ResumenCaja('1 factura · 242,00 €'),
      SeccionFichaTrabajo.documentos: const ResumenCaja('2 documentos'),
    };

    testWidgets('las seis, en orden, con resumen e insignia', (tester) async {
      SeccionFichaTrabajo? abierta;
      await _montar(
        tester,
        CajasFichaTrabajo(resumenes: resumenes, onAbrir: (s) => abierta = s),
      );
      final titulos = [
        'Información general',
        'Presupuestos',
        'Pagos',
        'Citas',
        'Facturas',
        'Documentos',
      ];
      double? yAnterior;
      for (final t in titulos) {
        expect(find.text(t), findsOneWidget, reason: t);
        final y = tester.getTopLeft(find.text(t)).dy;
        if (yAnterior != null) expect(y, greaterThan(yAnterior));
        yAnterior = y;
      }
      expect(find.text('1 pendiente'), findsOneWidget);
      expect(find.text('Pagado'), findsOneWidget);
      expect(find.text('Aceptado: 320,00 € · 1 cambio pendiente'), findsOneWidget);
      expect(find.text('1 factura · 242,00 €'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsNWidgets(6));

      await tester.tap(find.text('Pagos'));
      expect(abierta, SeccionFichaTrabajo.pagos);
    });

    testWidgets('tocar una caja abre su pantalla, con su AppBar y sin la foto', (
      tester,
    ) async {
      final registro = _registro();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: SingleChildScrollView(
                child: CajasFichaTrabajo(
                  resumenes: resumenes,
                  onAbrir: (s) => abrirSeccionFicha(
                    context,
                    seccion: s,
                    registro: registro,
                    registroStream: Stream<Registro?>.value(registro),
                    builder: (context, r) => Text('contenido de ${s.name}'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      for (final s in SeccionFichaTrabajo.values) {
        await tester.tap(find.byKey(ValueKey('ficha-caja-${s.name}')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text(tituloSeccionFicha(s)),
          ),
          findsOneWidget,
          reason: s.name,
        );
        expect(find.text('contenido de ${s.name}'), findsOneWidget);
        expect(find.byType(SliverAppBar), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    });
  });

  group('sin desbordes', () {
    Widget pantalla(RolEnTrabajo rol) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BloqueTituloFicha(
          registro: _registro(
            estado: EstadoRegistro.pendienteConfirmacion,
            presupuesto: 12480.5,
          ),
          profesional: rol == RolEnTrabajo.propietario
              ? 'Fontanería y Calefacción López Hermanos'
              : null,
          habitacion: 'Baño principal de la planta de arriba',
        ),
        const SizedBox(height: 16),
        CifrasFichaTrabajo(rol: rol, presupuesto: 12480.5, pagado: 3150.25),
        const SizedBox(height: 16),
        TarjetaQueTocaAhora(
          queToca: const QueTocaAhora(
            'Fontanería y Calefacción López Hermanos te ha mandado un cambio de presupuesto de +1.085,00 €',
            accion: AccionQueToca.revisarPresupuesto,
          ),
          onAccion: (_) {},
        ),
        const SizedBox(height: 16),
        TarjetaQueTocaAhora(queToca: QueTocaAhora.alDia, onAccion: (_) {}),
        const SizedBox(height: 16),
        CajasFichaTrabajo(
          resumenes: {
            SeccionFichaTrabajo.informacion: const ResumenCaja(
              'Fontanería y Calefacción López Hermanos · Garantía hasta 03/2028',
            ),
            SeccionFichaTrabajo.presupuestos: const ResumenCaja(
              'Aceptado: 12.480,50 € · 2 cambios pendientes',
              insignia: '2 pendientes',
              aviso: true,
            ),
            SeccionFichaTrabajo.pagos: const ResumenCaja(
              'Has pagado 3.150,25 € · Te quedan 9.330,25 €',
              insignia: 'Pagado',
            ),
            SeccionFichaTrabajo.citas: const ResumenCaja(
              'Mié 30 dic · 10:00',
              insignia: 'Por confirmar',
              aviso: true,
            ),
            SeccionFichaTrabajo.facturas: const ResumenCaja(
              '12 facturas · 12.480,50 €',
            ),
            SeccionFichaTrabajo.documentos: const ResumenCaja('12 documentos'),
          },
          onAbrir: (_) {},
        ),
      ],
    );

    for (final ancho in [375.0, 320.0]) {
      for (final rol in RolEnTrabajo.values) {
        testWidgets('${ancho.toInt()} pt, texto ×1,3, ${rol.name}', (
          tester,
        ) async {
          await _montar(tester, pantalla(rol), escala: 1.3, ancho: ancho);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('modo oscuro a 320 pt y ×1,3', (tester) async {
      await _montar(
        tester,
        pantalla(RolEnTrabajo.propietario),
        tema: buildReparaDarkTheme(),
        escala: 1.3,
        ancho: 320,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Todo al día'), findsOneWidget);
    });
  });

  // BUG CONOCIDO (informe QA 2027-01-01, B-02): con el trabajo cerrado el
  // servidor rechaza cualquier respuesta, así que no debe pedirse.
  test('trabajo cerrado: no pide revisar un presupuesto ni un cambio', () {
    for (final estado in [EstadoRegistro.pendientePago, EstadoRegistro.terminado]) {
      final conPresupuesto = _queToca(
        rol: RolEnTrabajo.propietario,
        registro: _registro(estado: estado),
        presupuestos: [_presupuesto(EstadoPresupuesto.enviado, 100)],
      );
      expect(conPresupuesto.accion, isNot(AccionQueToca.revisarPresupuesto));

      final conCambio = _queToca(
        rol: RolEnTrabajo.propietario,
        registro: _registro(estado: estado, presupuesto: 100),
        cambios: [_cambio(EstadoCambioAlcance.pendiente, 50)],
      );
      expect(conCambio.accion, isNot(AccionQueToca.revisarPresupuesto));
    }
  });

  // Facturas y documentos (CEO, 2027-01-02): cada documento en una sola
  // caja; los justificantes de pago siguen en Pagos.
  group('facturas, presupuestos en documento y el resto', () {
    Documento doc(
      String id,
      TipoDocumento tipo, {
      double? importe,
      OrigenDocumento origen = OrigenDocumento.manual,
    }) => Documento(
      id: id,
      url: 'https://x/$id',
      nombreArchivo: '$id.pdf',
      tipo: tipo,
      importe: importe,
      origen: origen,
    );

    final docs = [
      doc('factura', TipoDocumento.factura, importe: 200),
      doc('factura2', TipoDocumento.factura, importe: 42),
      doc('recibo', TipoDocumento.factura, origen: OrigenDocumento.pago),
      doc('justificante', TipoDocumento.justificante, origen: OrigenDocumento.pago),
      doc('presupuesto', TipoDocumento.presupuesto, importe: 300),
      doc('adjunto', TipoDocumento.presupuesto, origen: OrigenDocumento.presupuesto),
      doc('garantia', TipoDocumento.garantia),
      doc('otro', TipoDocumento.otro),
    ];

    test('ningún documento en dos cajas', () {
      final facturas = facturasFicha(docs).map((d) => d.id).toList();
      final presupuestos = presupuestosDocumentoFicha(
        docs,
      ).map((d) => d.id).toList();
      final resto = documentosRestoFicha(docs).map((d) => d.id).toList();
      expect(facturas, ['factura', 'factura2']);
      // El adjunto de un presupuesto formal ya sale en su tarjeta.
      expect(presupuestos, ['presupuesto']);
      expect(resto, ['recibo', 'justificante', 'garantia', 'otro']);
      expect(facturas.toSet().intersection(resto.toSet()), isEmpty);
      expect(presupuestos.toSet().intersection(resto.toSet()), isEmpty);
    });

    test('resumen de Facturas: cuántas y cuánto', () {
      expect(resumenFacturas(const []).texto, 'Sin facturas todavía');
      expect(resumenFacturas(facturasFicha(docs)).texto, '2 facturas · 242,00 €');
      expect(
        resumenFacturas([doc('f', TipoDocumento.factura)]).texto,
        '1 factura',
      );
    });

    test('resumen de Presupuestos en documento', () {
      expect(
        resumenPresupuestosDocumento(const []).texto,
        'Sin presupuestos todavía',
      );
      expect(
        resumenPresupuestosDocumento(presupuestosDocumentoFicha(docs)).texto,
        '1 presupuesto · 300,00 €',
      );
    });

    test('ningún texto dice que Repara emite facturas ni habla de Verifactu', () {
      final textos = [
        tituloSeccionFicha(SeccionFichaTrabajo.facturas),
        resumenFacturas(facturasFicha(docs)).texto,
        textoAnadirFacturaQueToca,
        etiquetaAccionQueToca(AccionQueToca.anadirFactura),
      ].join(' ').toLowerCase();
      expect(textos, isNot(contains('verifactu')));
      expect(textos, isNot(contains('emit')));
      expect(textos, isNot(contains('factura electrónica')));
    });
  });

  // Evento sin profesional de Repara (CEO, 2027-01-02): el propietario lo
  // apunta todo él.
  group('Qué toca ahora · sin profesional', () {
    Registro simple({
      EstadoRegistro estado = EstadoRegistro.enCurso,
      double? coste,
    }) => Registro(
      id: 'reg-s',
      elementoNombre: 'Caldera',
      tipo: TipoRegistro.reparacion,
      esConProfesional: false,
      titulo: 'Fuga en la caldera',
      estado: estado,
      fecha: DateTime(2026, 12, 20),
      coste: coste,
    );

    Cita propia(DateTime fecha) => Cita(
      id: 'p-${fecha.toIso8601String()}',
      titulo: 'El fontanero viene a revisar',
      fecha: fecha,
      propia: true,
    );

    QueTocaAhora calcular(
      Registro r, {
      List<Cita> citas = const [],
      double pagado = 0,
      List<Documento> facturas = const [],
    }) => calcularQueTocaAhoraSinProfesional(
      registro: r,
      citas: citas,
      pagado: pagado,
      facturas: facturas,
      ahora: _ahora,
    );

    test('pago pendiente: «Quedan X € por pagar» con «Apuntar pago»', () {
      final q = calcular(
        simple(estado: EstadoRegistro.pendientePago, coste: 180),
        pagado: 60,
        citas: [propia(DateTime(2026, 12, 31, 10))],
      );
      expect(q.texto, 'Quedan 120,00 € por pagar');
      expect(q.accion, AccionQueToca.apuntarPago);
    });

    test('su cita de los próximos días: «Tienes una cita el …» con «Ver cita»', () {
      final q = calcular(
        simple(),
        citas: [propia(DateTime(2027, 1, 5, 10))],
      );
      expect(q.texto, 'Tienes una cita el martes 5 de enero a las 10:00');
      expect(q.accion, AccionQueToca.verCita);
    });

    test('una cita lejana o pasada no sale', () {
      expect(
        calcular(simple(), citas: [propia(DateTime(2027, 2, 20, 10))]).esAlDia,
        isTrue,
      );
      expect(
        calcular(simple(), citas: [propia(DateTime(2026, 12, 1, 10))]).esAlDia,
        isTrue,
      );
    });

    test('terminado con coste y sin factura: «Añadir factura»', () {
      final q = calcular(
        simple(estado: EstadoRegistro.terminado, coste: 90),
        pagado: 90,
      );
      expect(q.texto, textoAnadirFacturaQueToca);
      expect(q.accion, AccionQueToca.anadirFactura);
      expect(etiquetaAccionQueToca(q.accion!), 'Añadir factura');
    });

    test('terminado con factura, o sin coste: «Todo al día»', () {
      final factura = Documento(
        id: 'f',
        url: 'https://x/f',
        nombreArchivo: 'f.pdf',
        tipo: TipoDocumento.factura,
      );
      expect(
        calcular(
          simple(estado: EstadoRegistro.terminado, coste: 90),
          pagado: 90,
          facturas: [factura],
        ).esAlDia,
        isTrue,
      );
      expect(
        calcular(simple(estado: EstadoRegistro.terminado)).esAlDia,
        isTrue,
      );
    });

    test('nunca sugiere valorar', () {
      for (final estado in EstadoRegistro.values) {
        final q = calcular(simple(estado: estado, coste: 50), pagado: 50);
        expect(q.texto.toLowerCase(), isNot(contains('valor')));
      }
    });
  });

  testWidgets('cifras de un evento sin profesional: «Coste / Pagado / Pendiente»', (
    tester,
  ) async {
    await _montar(
      tester,
      const CifrasFichaTrabajo(
        rol: RolEnTrabajo.propietario,
        presupuesto: 180,
        pagado: 60,
        etiquetaTotal: 'Coste',
      ),
      escala: 1.3,
      ancho: 320,
    );
    expect(find.text('Coste'), findsOneWidget);
    expect(find.text('Presupuesto'), findsNothing);
    expect(find.text('Pagado'), findsOneWidget);
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.text('120,00 €'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
