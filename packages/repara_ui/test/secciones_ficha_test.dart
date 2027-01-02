// Parte B de la ficha (CEO, 2026-12-30): botones de añadir según el papel,
// valorar solo con el trabajo terminado, garantía del profesional, enlaces
// de Llamar/WhatsApp, presupuestos y cambios con lo pendiente primero, y
// la hoja «Revisar» que pide confirmación antes de aceptar o rechazar.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_ui/cita_section.dart' show EtiquetaEstadoCita;
import 'package:repara_ui/ficha_trabajo/ficha_trabajo_widgets.dart';

Registro _registro({
  EstadoRegistro estado = EstadoRegistro.enCurso,
  String? profesionalUid = 'pro-1',
  DateTime? garantiaHasta,
  int? garantiaMeses,
  bool declarada = false,
  String? descripcion,
}) => Registro(
  id: 'reg-7k3f',
  elementoNombre: 'Grifo',
  tipo: TipoRegistro.reparacion,
  esConProfesional: true,
  titulo: 'Cambio de grifo',
  estado: estado,
  fecha: DateTime(2026, 12, 1),
  descripcion: descripcion,
  profesionalUid: profesionalUid,
  profesionalNombre: 'Fontanería López',
  garantiaHasta: garantiaHasta,
  garantiaMeses: garantiaMeses,
  garantiaDeclaradaPor: declarada
      ? const DeclaracionProfesional(nombre: 'Fontanería López')
      : null,
);

Presupuesto _presupuesto(String id, EstadoPresupuesto estado) => Presupuesto(
  id: id,
  numero: 1,
  version: 1,
  estado: estado,
  lineas: const [
    LineaPresupuesto(
      descripcion: 'Sustitución de grifo',
      cantidad: 1,
      precioUnitario: 150,
      ivaPorcentaje: 21,
    ),
    LineaPresupuesto(
      descripcion: 'Juntas',
      cantidad: 2,
      precioUnitario: 25,
      ivaPorcentaje: 21,
    ),
  ],
  subtotal: 200,
  iva: 42,
  total: 242,
);

/// Como tester.takeException(), pero si hay un error lo imprime entero
/// (widget, línea de creación, restricciones) para que el log del CI diga
/// qué ha desbordado. La comprobación sigue igual de estricta.
Object? _excepcionConDiagnostico(WidgetTester tester) {
  final e = tester.takeException();
  if (e is FlutterError) {
    debugPrint(e.toStringDeep());
    for (final d in e.diagnostics) {
      debugPrint(d.toStringDeep());
    }
  } else if (e != null) {
    debugPrint('$e');
  }
  return e;
}

Future<void> _montar(
  WidgetTester tester,
  Widget hijo, {
  ThemeData? tema,
  double escala = 1,
  double ancho = 390,
}) async {
  tester.view.physicalSize = Size(ancho * 3, 2000 * 3);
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
  group('añadir según el papel', () {
    test('Hogar: pagos y documentos; presupuestos y citas solo se revisan', () {
      const hogar = RolEnTrabajo.propietario;
      expect(textoAnadirSeccion(SeccionFichaTrabajo.pagos, hogar), 'Añadir pago');
      expect(
        textoAnadirSeccion(SeccionFichaTrabajo.documentos, hogar),
        'Añadir documento',
      );
      expect(textoAnadirSeccion(SeccionFichaTrabajo.presupuestos, hogar), isNull);
      expect(textoAnadirSeccion(SeccionFichaTrabajo.citas, hogar), isNull);
      expect(textoAnadirSeccion(SeccionFichaTrabajo.informacion, hogar), isNull);
    });

    test('Pro: presupuestos, citas y documentos; los pagos solo los ve', () {
      const pro = RolEnTrabajo.profesional;
      expect(
        textoAnadirSeccion(SeccionFichaTrabajo.presupuestos, pro),
        'Nuevo presupuesto',
      );
      expect(textoAnadirSeccion(SeccionFichaTrabajo.citas, pro), 'Nueva cita');
      expect(
        textoAnadirSeccion(SeccionFichaTrabajo.documentos, pro),
        'Añadir documento',
      );
      expect(textoAnadirSeccion(SeccionFichaTrabajo.pagos, pro), isNull);
    });
  });

  group('valorar', () {
    test('solo el propietario, con el trabajo terminado', () {
      const hogar = RolEnTrabajo.propietario;
      expect(
        puedeValorarTrabajo(_registro(estado: EstadoRegistro.terminado), hogar),
        isTrue,
      );
      for (final estado in [
        EstadoRegistro.nuevo,
        EstadoRegistro.presupuestado,
        EstadoRegistro.enCurso,
        EstadoRegistro.pendienteConfirmacion,
        EstadoRegistro.pendientePago,
      ]) {
        expect(
          puedeValorarTrabajo(_registro(estado: estado), hogar),
          isFalse,
          reason: estado.name,
        );
      }
      expect(
        puedeValorarTrabajo(
          _registro(estado: EstadoRegistro.terminado),
          RolEnTrabajo.profesional,
        ),
        isFalse,
      );
      // Sin profesional conectado no hay a quién valorar.
      expect(
        puedeValorarTrabajo(
          _registro(estado: EstadoRegistro.terminado, profesionalUid: null),
          hogar,
        ),
        isFalse,
      );
    });

    test('estrellas', () {
      expect(estrellasValoracion(4), '★★★★☆');
      expect(estrellasValoracion(0), '☆☆☆☆☆');
      expect(estrellasValoracion(9), '★★★★★');
    });
  });

  group('garantía del profesional', () {
    final ahora = DateTime(2026, 12, 30);

    test('texto con duración y fecha', () {
      final r = _registro(
        estado: EstadoRegistro.terminado,
        garantiaHasta: DateTime(2028, 12, 15),
        garantiaMeses: 24,
        declarada: true,
      );
      expect(
        textoGarantiaProfesional(r),
        'Garantía del profesional: 2 años · hasta 15/12/2028',
      );
      expect(avisoGarantiaProfesional(r, ahora), isNull);
    });

    test('aviso con menos de 3 meses, y al terminar', () {
      final pronto = _registro(
        garantiaHasta: DateTime(2027, 2, 10),
        garantiaMeses: 6,
        declarada: true,
      );
      expect(
        avisoGarantiaProfesional(pronto, ahora),
        'Quedan menos de 3 meses de garantía.',
      );
      final pasada = _registro(
        garantiaHasta: DateTime(2026, 11, 1),
        garantiaMeses: 6,
        declarada: true,
      );
      expect(avisoGarantiaProfesional(pasada, ahora), 'La garantía ya ha terminado.');
    });

    test('sin garantía declarada: nada', () {
      expect(textoGarantiaProfesional(_registro()), isNull);
      expect(avisoGarantiaProfesional(_registro(), ahora), isNull);
    });

    test('duración', () {
      expect(duracionGarantia(12), '1 año');
      expect(duracionGarantia(36), '3 años');
      expect(duracionGarantia(18), '18 meses');
      expect(duracionGarantia(1), '1 mes');
    });

    testWidgets('bloque «El trabajo»: con garantía y su aviso', (tester) async {
      await _montar(
        tester,
        BloqueElTrabajo(
          registro: _registro(
            estado: EstadoRegistro.terminado,
            garantiaHasta: DateTime(2027, 2, 10),
            garantiaMeses: 12,
            declarada: true,
            descripcion: 'Gotea por la base',
          ),
          habitacion: 'Cocina',
          ahora: ahora,
        ),
      );
      expect(find.text('Gotea por la base'), findsOneWidget);
      expect(find.text('Grifo · Cocina'), findsOneWidget);
      expect(find.text('T-7K3F'), findsOneWidget);
      expect(find.text('01/12/2026'), findsOneWidget);
      expect(find.text('Terminado'), findsOneWidget);
      expect(
        find.text('Garantía del profesional: 1 año · hasta 10/02/2027'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('ficha-garantia-aviso')), findsOneWidget);
    });

    testWidgets('bloque «El trabajo»: sin garantía no hay bloque', (
      tester,
    ) async {
      var tocado = false;
      await _montar(
        tester,
        BloqueElTrabajo(registro: _registro(), onTapElemento: () => tocado = true),
      );
      expect(
        find.byKey(const ValueKey('ficha-garantia-profesional')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('ficha-ir-elemento')));
      expect(tocado, isTrue);
    });
  });

  group('Llamar y WhatsApp', () {
    test('enlaces de siempre', () {
      expect(
        uriWhatsApp('+34 612 345 678').toString(),
        'https://wa.me/34612345678',
      );
      expect(uriLlamar('612 345 678').toString(), 'tel:612345678');
    });

    testWidgets('dos botones', (tester) async {
      await _montar(tester, const BotonesLlamarWhatsApp(telefono: '612345678'));
      expect(find.text('Llamar'), findsOneWidget);
      expect(find.text('WhatsApp'), findsOneWidget);
    });
  });

  group('presupuestos y cambios juntos', () {
    test('lo pendiente primero; el propietario no ve borradores', () {
      final lista = ordenarPresupuestosYCambios(
        [
          _presupuesto('p-acept', EstadoPresupuesto.aceptado),
          _presupuesto('p-borr', EstadoPresupuesto.borrador),
        ],
        const [
          CambioAlcance(
            id: 'c-ok',
            titulo: 'Llave',
            estado: EstadoCambioAlcance.aprobado,
          ),
          CambioAlcance(
            id: 'c-pend',
            titulo: 'Válvula',
            estado: EstadoCambioAlcance.pendiente,
            importeAdicional: 85,
          ),
        ],
      );
      expect(lista.first.cambio?.id, 'c-pend');
      expect(lista.first.pendiente, isTrue);
      expect(lista.map((e) => e.presupuesto?.id ?? e.cambio!.id), [
        'c-pend',
        'p-acept',
        'c-ok',
      ]);
      final pro = ordenarPresupuestosYCambios(
        [_presupuesto('p-borr', EstadoPresupuesto.borrador)],
        const [],
        rol: RolEnTrabajo.profesional,
      );
      expect(pro.single.presupuesto?.id, 'p-borr');
    });

    testWidgets('la fila pendiente dice «Por revisar» y se puede tocar', (
      tester,
    ) async {
      ElementoPresupuestos? tocado;
      await _montar(
        tester,
        ListaPresupuestosFicha(
          elementos: ordenarPresupuestosYCambios(
            [
              _presupuesto('p-acept', EstadoPresupuesto.aceptado),
              _presupuesto('p-env', EstadoPresupuesto.enviado),
            ],
            const [],
          ),
          rol: RolEnTrabajo.propietario,
          onTap: (e) => tocado = e,
        ),
      );
      expect(find.text('Por revisar'), findsOneWidget);
      expect(find.text('Aceptado'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('fila-presupuesto-p-env')));
      expect(tocado?.presupuesto?.id, 'p-env');
    });
  });

  group('hoja «Revisar»', () {
    Future<List<bool>> abrir(
      WidgetTester tester,
      RevisionPendiente revision, {
      ThemeData? tema,
      double escala = 1,
      double ancho = 390,
    }) async {
      final respuestas = <bool>[];
      tester.view.physicalSize = Size(ancho * 3, 900 * 3);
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
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => mostrarHojaRevisar(
                    context,
                    revision: revision,
                    responder: (aceptar) async => respuestas.add(aceptar),
                  ),
                  child: const Text('abrir'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      return respuestas;
    }

    final presupuesto = RevisionPendiente.presupuesto(
      _presupuesto('p1', EstadoPresupuesto.enviado),
      casaId: 'c',
      elementoId: 'e',
      registroId: 'r',
      profesional: 'Fontanería López',
    );

    testWidgets('presupuesto: importe, quién lo manda y sus líneas', (
      tester,
    ) async {
      await abrir(tester, presupuesto);
      expect(find.text('Presupuesto de 242,00 €'), findsOneWidget);
      expect(find.text('Te lo ha mandado Fontanería López'), findsOneWidget);
      expect(find.text('Sustitución de grifo'), findsOneWidget);
      expect(find.text('150,00 €'), findsOneWidget);
      expect(find.text('2 × 25,00 €'), findsOneWidget);
      expect(find.text('IVA'), findsOneWidget);
      expect(find.text('242,00 €'), findsOneWidget);
    });

    testWidgets('aceptar pide confirmación; «Volver» no responde', (
      tester,
    ) async {
      final respuestas = await abrir(tester, presupuesto);
      await tester.tap(find.byKey(const ValueKey('hoja-revisar-aceptar')));
      await tester.pumpAndSettle();
      expect(find.text('¿Aceptar el presupuesto de 242,00 €?'), findsOneWidget);
      expect(find.text(textoNoSePuedeDeshacer), findsOneWidget);
      await tester.tap(find.text('Volver'));
      await tester.pumpAndSettle();
      expect(respuestas, isEmpty);
      expect(find.byKey(const ValueKey('hoja-revisar')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('hoja-revisar-aceptar')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sí, aceptar'));
      await tester.pumpAndSettle();
      expect(respuestas, [true]);
      // Respondido: la hoja se cierra.
      expect(find.byKey(const ValueKey('hoja-revisar')), findsNothing);
    });

    testWidgets('rechazar también pide confirmación', (tester) async {
      final respuestas = await abrir(tester, presupuesto);
      await tester.tap(find.byKey(const ValueKey('hoja-revisar-rechazar')));
      await tester.pumpAndSettle();
      expect(find.text('¿Rechazar el presupuesto de 242,00 €?'), findsOneWidget);
      await tester.tap(find.text('Sí, rechazar'));
      await tester.pumpAndSettle();
      expect(respuestas, [false]);
    });

    testWidgets('cambio de presupuesto: con su importe y signo', (
      tester,
    ) async {
      final respuestas = await abrir(
        tester,
        RevisionPendiente.cambio(
          const CambioAlcance(
            id: 'c1',
            titulo: 'Válvula de seguridad',
            estado: EstadoCambioAlcance.pendiente,
            importeAdicional: 85,
            motivo: 'Estaba rota',
          ),
          casaId: 'c',
          elementoId: 'e',
          registroId: 'r',
          profesional: 'Fontanería López',
        ),
      );
      expect(find.text('Cambio de presupuesto de +85,00 €'), findsOneWidget);
      expect(find.text('Válvula de seguridad'), findsOneWidget);
      expect(find.text('Estaba rota'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hoja-revisar-aceptar')));
      await tester.pumpAndSettle();
      expect(
        find.text('¿Aceptar el cambio de presupuesto de +85,00 €?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Sí, aceptar'));
      await tester.pumpAndSettle();
      expect(respuestas, [true]);
    });

    testWidgets('cita: día y hora en la pregunta', (tester) async {
      await abrir(
        tester,
        RevisionPendiente.cita(
          Cita(
            id: 'cita-1',
            titulo: 'Revisión',
            fecha: DateTime(2027, 1, 7, 10),
            estado: EstadoCita.pendienteConfirmacion,
          ),
          profesionalUid: 'pro-1',
          profesional: 'Fontanería López',
        ),
      );
      expect(find.text('Cita del jueves 7 de enero a las 10:00'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hoja-revisar-aceptar')));
      await tester.pumpAndSettle();
      expect(
        find.text('¿Aceptar la cita del jueves 7 de enero a las 10:00?'),
        findsOneWidget,
      );
    });

    for (final ancho in [320.0, 375.0]) {
      testWidgets('sin desbordes a ${ancho.toInt()} pt, ×1,3 y modo oscuro', (
        tester,
      ) async {
        await abrir(
          tester,
          presupuesto,
          tema: buildReparaDarkTheme(),
          escala: 1.3,
          ancho: ancho,
        );
        expect(_excepcionConDiagnostico(tester), isNull);
      });
    }
  });

  group('sin desbordes en Información general y listas', () {
    for (final ancho in [320.0, 375.0]) {
      testWidgets('${ancho.toInt()} pt, ×1,3, modo oscuro', (tester) async {
        BloqueFotosFicha.debugImagen = (url) => ColoredBox(
          key: ValueKey(url),
          color: Colors.grey,
        );
        addTearDown(() => BloqueFotosFicha.debugImagen = null);
        await _montar(
          tester,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TituloBloqueFicha('Profesional'),
              const BotonesLlamarWhatsApp(telefono: '612345678'),
              const TituloBloqueFicha('El trabajo'),
              BloqueElTrabajo(
                registro: _registro(
                  estado: EstadoRegistro.terminado,
                  garantiaHasta: DateTime(2027, 2, 10),
                  garantiaMeses: 12,
                  declarada: true,
                  descripcion: 'Gotea por la base del grifo de la cocina',
                ),
                habitacion: 'Cocina de la planta baja',
                onTapElemento: () {},
                ahora: DateTime(2026, 12, 30),
              ),
              const TituloBloqueFicha('Fotos'),
              BloqueFotosFicha(
                fotos: const ['a', 'b', 'c', 'd'],
                antes: 'a',
                despues: 'd',
                onAbrir: (_) {},
                onAnadir: () {},
                onElegirPortada: () {},
              ),
              const SizedBox(height: 16),
              CabeceraSeccionFicha(
                titulo: 'Presupuestos',
                resumen: '12.480,50 €',
                acciones: [
                  BotonAnadirSeccion(
                    texto: 'Nuevo presupuesto',
                    onPressed: () {},
                  ),
                ],
              ),
              ListaPresupuestosFicha(
                elementos: ordenarPresupuestosYCambios(
                  [_presupuesto('p1', EstadoPresupuesto.enviado)],
                  const [
                    CambioAlcance(
                      id: 'c1',
                      titulo: 'Sustituir la válvula de seguridad del termo',
                      estado: EstadoCambioAlcance.pendiente,
                      importeAdicional: 1085,
                    ),
                  ],
                ),
                rol: RolEnTrabajo.propietario,
                onTap: (_) {},
              ),
              ListaCitasFicha(
                esTocable: (_) => true,
                citas: ordenarCitasFicha([
                  Cita(
                    id: 'x',
                    titulo: 'Revisión de la instalación completa',
                    fecha: DateTime(2027, 1, 7, 10),
                    estado: EstadoCita.pendienteConfirmacion,
                  ),
                ]),
                onTap: (_) {},
              ),
            ],
          ),
          tema: buildReparaDarkTheme(),
          escala: 1.3,
          ancho: ancho,
        );
        expect(_excepcionConDiagnostico(tester), isNull);
        expect(find.text('Antes'), findsOneWidget);
        expect(find.text('Después'), findsOneWidget);
        expect(find.text('Añadir foto'), findsOneWidget);
      });
    }
  });

  // Ajustes del CEO (2026-12-31).
  group('una sola manera de añadir', () {
    test('cada caja lanza su destino según el papel', () {
      const hogar = RolEnTrabajo.propietario;
      const pro = RolEnTrabajo.profesional;
      expect(destinoAnadirSeccion(SeccionFichaTrabajo.pagos, hogar), DestinoAnadir.pago);
      expect(
        destinoAnadirSeccion(SeccionFichaTrabajo.documentos, hogar),
        DestinoAnadir.documento,
      );
      expect(
        destinoAnadirSeccion(SeccionFichaTrabajo.informacion, hogar),
        DestinoAnadir.foto,
      );
      expect(destinoAnadirSeccion(SeccionFichaTrabajo.presupuestos, hogar), isNull);
      expect(destinoAnadirSeccion(SeccionFichaTrabajo.citas, hogar), isNull);
      expect(destinoAnadirSeccion(SeccionFichaTrabajo.pagos, pro), isNull);
      expect(
        destinoAnadirSeccion(SeccionFichaTrabajo.presupuestos, pro),
        DestinoAnadir.presupuesto,
      );
      expect(destinoAnadirSeccion(SeccionFichaTrabajo.citas, pro), DestinoAnadir.cita);
      // Hay botón exactamente donde hay destino (fotos van aparte).
      for (final rol in RolEnTrabajo.values) {
        for (final s in SeccionFichaTrabajo.values) {
          if (s == SeccionFichaTrabajo.informacion) continue;
          expect(
            textoAnadirSeccion(s, rol) == null,
            destinoAnadirSeccion(s, rol) == null,
            reason: '${s.name} ${rol.name}',
          );
        }
      }
    });

    testWidgets('el botón de añadir es el mismo en todas las cajas', (
      tester,
    ) async {
      final pulsados = <String>[];
      await _montar(
        tester,
        Column(
          children: [
            for (final t in ['Añadir pago', 'Añadir documento', 'Nueva cita'])
              CabeceraSeccionFicha(
                titulo: 'Caja',
                acciones: [
                  BotonAnadirSeccion(texto: t, onPressed: () => pulsados.add(t)),
                ],
              ),
          ],
        ),
        tema: buildReparaDarkTheme(),
      );
      expect(find.byType(OutlinedButton), findsNWidgets(3));
      expect(find.byIcon(Icons.add), findsNWidgets(3));
      final anchos = [
        for (final t in ['Añadir pago', 'Añadir documento', 'Nueva cita'])
          tester.getSize(find.byKey(ValueKey('anadir-$t'))).width,
      ];
      expect(anchos.toSet(), hasLength(1));
      await tester.tap(find.text('Añadir documento'));
      expect(pulsados, ['Añadir documento']);
    });
  });

  group('nombres de los documentos', () {
    Documento doc({
      TipoDocumento tipo = TipoDocumento.otro,
      OrigenDocumento origen = OrigenDocumento.manual,
      String nombreArchivo = 'IMG_1234.jpg',
      String? proveedor,
      double? importe,
      String? descripcion,
    }) => Documento(
      id: 'd',
      url: '',
      nombreArchivo: nombreArchivo,
      tipo: tipo,
      fecha: DateTime(2026, 12, 23),
      proveedor: proveedor,
      importe: importe,
      descripcionTrabajo: descripcion,
      origen: origen,
    );

    test('siempre dice qué es: «<Tipo> · <fecha>»', () {
      expect(
        tituloDocumentoFicha(
          doc(tipo: TipoDocumento.factura, proveedor: 'ELECTRONIC SOLUTION TECHNOLOGY'),
        ),
        'Factura · 23 dic',
      );
      expect(tituloDocumentoFicha(doc(tipo: TipoDocumento.garantia)), 'Garantía · 23 dic');
      expect(tituloDocumentoFicha(doc()), 'Otro documento · 23 dic');
    });

    test('o la etiqueta de su origen', () {
      expect(
        tituloDocumentoFicha(
          doc(origen: OrigenDocumento.pago, importe: 3000, descripcion: 'Pago: Señal'),
        ),
        'Justificante de pago · 3.000,00 €',
      );
      expect(
        tituloDocumentoFicha(
          doc(origen: OrigenDocumento.cambio, descripcion: 'Cambio: Válvula'),
        ),
        'Cambio · Válvula',
      );
      expect(
        tituloDocumentoFicha(doc(origen: OrigenDocumento.presupuesto)),
        'Presupuesto',
      );
    });

    test('debajo: proveedor si aporta y quién lo subió; nunca IMG_…', () {
      expect(
        subtituloDocumentoFicha(
          doc(tipo: TipoDocumento.factura, proveedor: 'Espacio Multimedia SL'),
          autor: 'Subido por ti',
        ),
        'Espacio Multimedia SL · Subido por ti',
      );
      expect(subtituloDocumentoFicha(doc(), autor: 'Del profesional'), 'Del profesional');
      expect(subtituloDocumentoFicha(doc()), isNull);
      expect(
        subtituloDocumentoFicha(doc(nombreArchivo: 'garantia lavadora.pdf')),
        'garantia lavadora.pdf',
      );
    });
  });

  group('citas: solo se toca lo que tiene algo que hacer', () {
    final ahora = DateTime(2026, 12, 30);
    Cita cita(EstadoCita estado, DateTime fecha, {bool completada = false}) => Cita(
      id: '${estado.name}-${fecha.day}',
      titulo: 'Visita',
      fecha: fecha,
      estado: estado,
      completada: completada,
    );
    final futura = DateTime(2027, 1, 7, 10);
    final pasada = DateTime(2026, 12, 1, 10);

    test('Hogar: solo la que espera respuesta', () {
      final s = SeccionCitasFicha(
        rol: RolEnTrabajo.propietario,
        casaId: 'c',
        registro: _registro(),
        ahora: ahora,
      );
      expect(s.esTocable(cita(EstadoCita.pendienteConfirmacion, futura)), isTrue);
      expect(s.esTocable(cita(EstadoCita.confirmada, futura)), isFalse);
      expect(s.esTocable(cita(EstadoCita.confirmada, pasada)), isFalse);
      expect(
        s.esTocable(
          cita(EstadoCita.pendienteConfirmacion, futura, completada: true),
        ),
        isFalse,
      );
      // Trabajo cerrado: nada que responder.
      final cerrado = SeccionCitasFicha(
        rol: RolEnTrabajo.propietario,
        casaId: 'c',
        registro: _registro(estado: EstadoRegistro.terminado),
        ahora: ahora,
      );
      expect(
        cerrado.esTocable(cita(EstadoCita.pendienteConfirmacion, futura)),
        isFalse,
      );
    });

    test('Pro: responder a otra fecha o editar una futura; nunca una pasada', () {
      final s = SeccionCitasFicha(
        rol: RolEnTrabajo.profesional,
        casaId: 'c',
        registro: _registro(),
        onEditarCita: (_) {},
        ahora: ahora,
      );
      expect(s.esTocable(cita(EstadoCita.contrapropuestaPropietario, futura)), isTrue);
      expect(s.esTocable(cita(EstadoCita.confirmada, futura)), isTrue);
      expect(s.esTocable(cita(EstadoCita.confirmada, pasada)), isFalse);
      expect(s.esTocable(cita(EstadoCita.rechazada, futura)), isFalse);
    });

    testWidgets('una cita que no se toca no lleva chevron', (tester) async {
      await _montar(
        tester,
        ListaCitasFicha(
          citas: [
            cita(EstadoCita.pendienteConfirmacion, futura),
            cita(EstadoCita.confirmada, DateTime(2027, 1, 8, 9)),
          ],
          esTocable: (c) => c.estado == EstadoCita.pendienteConfirmacion,
          onTap: (_) {},
        ),
      );
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });
  });

  // Sin profesional de Repara (CEO, 2027-01-02): el propietario añade en
  // todas las cajas; con profesional, Facturas también para los dos.
  group('añadir sin profesional', () {
    test('el propietario lo apunta todo', () {
      const hogar = RolEnTrabajo.propietario;
      String? texto(SeccionFichaTrabajo s) =>
          textoAnadirSeccion(s, hogar, sinProfesional: true);
      DestinoAnadir? destino(SeccionFichaTrabajo s) =>
          destinoAnadirSeccion(s, hogar, sinProfesional: true);
      expect(texto(SeccionFichaTrabajo.presupuestos), 'Añadir presupuesto');
      expect(texto(SeccionFichaTrabajo.pagos), 'Añadir pago');
      expect(texto(SeccionFichaTrabajo.citas), 'Añadir cita');
      expect(texto(SeccionFichaTrabajo.facturas), 'Añadir factura');
      expect(texto(SeccionFichaTrabajo.documentos), 'Añadir documento');
      expect(destino(SeccionFichaTrabajo.presupuestos), DestinoAnadir.presupuesto);
      expect(destino(SeccionFichaTrabajo.citas), DestinoAnadir.cita);
      expect(destino(SeccionFichaTrabajo.facturas), DestinoAnadir.factura);
      for (final s in SeccionFichaTrabajo.values) {
        if (s == SeccionFichaTrabajo.informacion) continue;
        expect(texto(s), isNotNull, reason: s.name);
        expect(destino(s), isNotNull, reason: s.name);
      }
    });

    test('con profesional de Repara el propietario no añade citas ni presupuestos', () {
      const hogar = RolEnTrabajo.propietario;
      expect(textoAnadirSeccion(SeccionFichaTrabajo.citas, hogar), isNull);
      expect(textoAnadirSeccion(SeccionFichaTrabajo.presupuestos, hogar), isNull);
      expect(textoAnadirSeccion(SeccionFichaTrabajo.facturas, hogar), 'Añadir factura');
      expect(
        textoAnadirSeccion(SeccionFichaTrabajo.facturas, RolEnTrabajo.profesional),
        'Añadir factura',
      );
      // Pro nunca entra en el modo sin profesional.
      expect(
        textoAnadirSeccion(
          SeccionFichaTrabajo.pagos,
          RolEnTrabajo.profesional,
          sinProfesional: true,
        ),
        isNull,
      );
    });

    testWidgets('una cita propia va sin etiqueta de estado ni resaltado', (
      tester,
    ) async {
      await _montar(
        tester,
        ListaCitasFicha(
          esTocable: (_) => true,
          citas: [
            Cita(
              id: 'propia',
              titulo: 'El fontanero viene a revisar',
              fecha: DateTime(2027, 1, 7, 10),
              propia: true,
            ),
            Cita(id: 'sin-nota', titulo: '', fecha: DateTime(2027, 1, 8, 9), propia: true),
          ],
          onTap: (_) {},
        ),
      );
      expect(find.text('El fontanero viene a revisar'), findsOneWidget);
      expect(find.text('CONFIRMADA'), findsNothing);
      expect(find.byType(EtiquetaEstadoCita), findsNothing);
      expect(find.text('Jue 7 ene · 10:00'), findsOneWidget);
      expect(find.text('Vie 8 ene · 09:00'), findsOneWidget);
    });
  });
}
