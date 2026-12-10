// packages/repara_ui/test/adjunto_ia_test.dart
//
// «Añadir foto o documento» (CEO, diciembre 2026): lo que se rellena a
// partir de la respuesta de la IA. Lo que de verdad cuenta (totales) lo
// recalcula crearPresupuesto en Functions; aquí se comprueba que la línea
// propuesta da ese mismo total al céntimo.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_ui/adjunto_ia.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/presupuesto_desde_documento.dart';

/// Mismo cálculo que calcularTotales() en functions/index.js.
double totalServidor(List<LineaPresupuesto> lineas) {
  var subtotal = 0.0, iva = 0.0;
  for (final l in lineas) {
    final base = l.cantidad * l.precioUnitario;
    subtotal += base;
    iva += base * (l.ivaPorcentaje / 100);
  }
  return ((subtotal + iva) * 100).roundToDouble() / 100;
}

void main() {
  // OJO, orden de inicialización: cloud_firestore guarda su fábrica de
  // FieldValue en un `static final` la PRIMERA vez que se crea un FieldValue
  // en el isolate. FakeFirebaseFirestore cambia esa fábrica al construirse,
  // pero si antes algún test ya llamó a Documento.toMap() (que usa
  // FieldValue.serverTimestamp()), queda fijada la del canal real y el fake
  // falla al escribir (cast a MockFieldValuePlatform). Crear un fake aquí,
  // antes de cualquier test, fija la fábrica del fake para todo el archivo.
  setUpAll(() => FakeFirebaseFirestore());

  group('lineasDesdeSugerencia', () {
    test('usa las partidas de la IA; IVA 21 % si el documento no lo dice', () {
      final lineas = lineasDesdeSugerencia(
        const SugerenciaIA(
          tipo: TipoDocumento.presupuesto,
          lineas: [
            LineaSugerida(descripcion: 'Grifo', cantidad: 1, precioUnitario: 89.9, ivaPorcentaje: 10),
            LineaSugerida(descripcion: 'Mano de obra', cantidad: 2, precioUnitario: 35),
          ],
        ),
      );
      expect(lineas.map((l) => l.descripcion), ['Grifo', 'Mano de obra']);
      expect(lineas[0].ivaPorcentaje, 10);
      expect(lineas[1].ivaPorcentaje, 21);
      expect(lineas[1].cantidad, 2);
    });

    test('sin partidas: una línea con el título y el total exacto', () {
      for (final importe in [1038.18, 859.10, 99.99, 0.5]) {
        final lineas = lineasDesdeSugerencia(
          SugerenciaIA(tipo: TipoDocumento.presupuesto, titulo: 'Reforma', importe: importe),
        );
        expect(lineas, hasLength(1));
        expect(lineas.single.descripcion, 'Reforma');
        expect(lineas.single.ivaPorcentaje, 21);
        expect(totalServidor(lineas), importe, reason: 'importe $importe');
      }
    });

    test('sin título: la línea lleva el tipo del documento', () {
      final lineas = lineasDesdeSugerencia(
        const SugerenciaIA(tipo: TipoDocumento.presupuesto, importe: 121),
      );
      expect(lineas.single.descripcion, 'Presupuesto');
      expect(totalServidor(lineas), 121);
    });

    test('con impuestos y sin base: IVA deducido del documento', () {
      final lineas = lineasDesdeSugerencia(
        const SugerenciaIA(tipo: TipoDocumento.presupuesto, importe: 550, impuestos: 50),
      );
      expect(lineas.single.ivaPorcentaje, 10);
      expect(totalServidor(lineas), 550);
    });

    test('ni partidas ni total: nada que rellenar', () {
      expect(
        lineasDesdeSugerencia(const SugerenciaIA(tipo: TipoDocumento.otro, titulo: 'Algo')),
        isEmpty,
      );
    });
  });

  group('lineaDesdeImporte', () {
    test('desglose con IVA redondeado (9,98 %) se propone al 10 % legal', () {
      final l = lineaDesdeImporte(
        importe: 110.20,
        baseImponible: 100.20,
        impuestos: 10.00,
        descripcion: 'X',
      )!;
      expect(l.ivaPorcentaje, 10);
      expect(totalServidor([l]), 110.20);
    });

    test('importe nulo, cero o negativo: null', () {
      expect(lineaDesdeImporte(importe: null, descripcion: 'X'), isNull);
      expect(lineaDesdeImporte(importe: 0, descripcion: 'X'), isNull);
      expect(lineaDesdeImporte(importe: -5, descripcion: 'X'), isNull);
    });
  });

  group('mensajeErrorLecturaIA', () {
    test('límite diario: el mensaje del servidor y que se puede seguir a mano', () {
      final m = mensajeErrorLecturaIA(
        'resource-exhausted',
        'Has alcanzado el límite diario de análisis con IA. Inténtalo de nuevo mañana.',
      );
      expect(m, contains('límite diario'));
      expect(m, contains('a mano'));
    });

    test('un mensaje que ya dice «a mano» no se repite', () {
      const servidor = 'El servicio de IA tardó demasiado en responder. Puedes rellenar los datos a mano.';
      expect(mensajeErrorLecturaIA('unavailable', servidor), servidor);
    });

    test('cualquier otro fallo: mensaje genérico', () {
      expect(mensajeErrorLecturaIA('internal', 'Error del servicio de IA: 500'),
          'No se pudo contactar con el servicio de IA. Puedes rellenarlo a mano.');
      expect(mensajeErrorLecturaIA(null, null), contains('a mano'));
    });
  });

  test('numeroParaCampo quita los ceros sobrantes', () {
    expect(numeroParaCampo(21), '21');
    expect(numeroParaCampo(89.9), '89.9');
    expect(numeroParaCampo(85.9504, decimales: 4), '85.9504');
    expect(numeroParaCampo(1.5, decimales: 3), '1.5');
  });

  // «Solicitar cambio del evento»: título, descripción y coste adicional.
  group('datosCambioDesdeSugerencia', () {
    test('título, descripción y el total del documento como coste', () {
      final d = datosCambioDesdeSugerencia(
        const SugerenciaIA(
          tipo: TipoDocumento.presupuesto,
          titulo: '  Válvula adicional ',
          descripcion: 'Sustituir la válvula de corte de la cocina.',
          importe: 145.2,
        ),
      );
      expect(d.titulo, 'Válvula adicional');
      expect(d.descripcion, 'Sustituir la válvula de corte de la cocina.');
      expect(d.coste, 145.2);
    });

    test('sin descripción usa la descripción del trabajo', () {
      final d = datosCambioDesdeSugerencia(
        const SugerenciaIA(
          tipo: TipoDocumento.presupuesto,
          descripcionTrabajo: 'Cambio de bajante',
        ),
      );
      expect(d.descripcion, 'Cambio de bajante');
      expect(d.titulo, isNull);
      expect(d.coste, isNull);
    });

    test('sin total pero con partidas: su suma con IVA (21 % si no lo dice), al céntimo', () {
      final d = datosCambioDesdeSugerencia(
        const SugerenciaIA(
          tipo: TipoDocumento.presupuesto,
          lineas: [
            LineaSugerida(descripcion: 'Válvula', cantidad: 1, precioUnitario: 18.35, ivaPorcentaje: 10),
            LineaSugerida(descripcion: 'Mano de obra', cantidad: 1.5, precioUnitario: 35),
          ],
        ),
      );
      // 18,35 × 1,10 = 20,185 + 52,50 × 1,21 = 63,525 -> 83,71
      expect(d.coste, 83.71);
    });

    test('total cero, negativo o ausente sin partidas: sin coste (nunca se inventa)', () {
      for (final importe in [null, 0.0, -10.0]) {
        final d = datosCambioDesdeSugerencia(
          SugerenciaIA(tipo: TipoDocumento.otro, importe: importe),
        );
        expect(d.coste, isNull, reason: '$importe');
      }
    });

    test('textos vacíos quedan en null y los largos se recortan a los topes del servidor', () {
      final d = datosCambioDesdeSugerencia(
        SugerenciaIA(
          tipo: TipoDocumento.otro,
          titulo: '   ',
          descripcion: 'x' * 1500,
        ),
      );
      expect(d.titulo, isNull);
      expect(d.descripcion!.length, 1000);
    });
  });

  // CEO, 2026-12-10: todo adjunto de un evento acaba también en Documentos.
  group('descripción por origen', () {
    test('cambio, presupuesto y fin de trabajo', () {
      expect(descripcionDocumentoCambio('  Válvula extra '), 'Cambio: Válvula extra');
      expect(descripcionDocumentoPresupuesto(null), 'Presupuesto');
      expect(
        descripcionDocumentoPresupuesto(
          const SugerenciaIA(tipo: TipoDocumento.presupuesto, titulo: 'Reforma baño'),
        ),
        'Presupuesto: Reforma baño',
      );
      expect(
        descripcionDocumentoPresupuesto(
          const SugerenciaIA(
            tipo: TipoDocumento.presupuesto,
            titulo: 'Reforma baño',
            descripcionTrabajo: 'Cambiar plato de ducha',
          ),
        ),
        'Presupuesto: Cambiar plato de ducha',
      );
      expect(descripcionDocumentoFinDeTrabajo, 'Fin de trabajo');
    });
  });

  group('documentoDelEvento', () {
    final sugerencia = SugerenciaIA(
      tipo: TipoDocumento.presupuesto,
      proveedor: 'Fontanería Paco',
      fecha: DateTime(2026, 12, 1),
      importe: 145.2,
      baseImponible: 120,
      impuestos: 25.2,
      moneda: 'EUR',
      garantiaTexto: '2 años',
    );

    test('varias páginas: la primera es la principal y el resto adicionales', () {
      final d = documentoDelEvento(
        elementoId: 'e1',
        registroId: 'r1',
        urls: const ['u1', 'u2', 'u3'],
        nombreArchivo: 'IMG_1.jpg',
        tipo: TipoDocumento.otro,
        origen: OrigenDocumento.cambio,
        origenId: 'c1',
        descripcionTrabajo: 'Cambio: Válvula',
        ahora: DateTime(2026, 12, 10),
      );
      expect(d.url, 'u1');
      expect(d.archivosAdicionales, ['u2', 'u3']);
      expect(d.nombreArchivo, 'IMG_1.jpg');
      expect(d.elementoId, 'e1');
      expect(d.registroId, 'r1');
      expect(d.fecha, DateTime(2026, 12, 10));
      expect(d.creadoPorIA, isFalse);
      expect(d.descripcionTrabajo, 'Cambio: Válvula');
      expect(d.origen, OrigenDocumento.cambio);
      expect(d.origenId, 'c1');
      expect(d.toMap()['origen'], 'cambio');
      expect(d.toMap()['origenId'], 'c1');
    });

    test('un documento manual no escribe origen', () {
      final d = documentoDelEvento(
        elementoId: 'e1',
        registroId: 'r1',
        urls: const ['u1'],
        nombreArchivo: 'a.pdf',
        tipo: TipoDocumento.otro,
        descripcionTrabajo: null,
        origen: OrigenDocumento.manual,
      );
      expect(d.toMap().containsKey('origen'), isFalse);
      expect(d.toMap().containsKey('origenId'), isFalse);
    });

    test('la fecha explícita (p. ej. la del pago) manda sobre la de la IA', () {
      final d = documentoDelEvento(
        elementoId: 'e1',
        registroId: 'r1',
        urls: const ['u1'],
        nombreArchivo: 'recibo.jpg',
        tipo: TipoDocumento.otro,
        descripcionTrabajo: 'Pago',
        origen: OrigenDocumento.pago,
        sugerencia: SugerenciaIA(tipo: TipoDocumento.factura, fecha: DateTime(2026, 1, 1)),
        fecha: DateTime(2026, 12, 9),
      );
      expect(d.fecha, DateTime(2026, 12, 9));
    });

    test('sin importe (cambio, fotos): nunca duplica el dinero, pero guarda proveedor y fecha', () {
      final d = documentoDelEvento(
        elementoId: 'e1',
        registroId: 'r1',
        urls: const ['u1'],
        nombreArchivo: 'a.pdf',
        tipo: TipoDocumento.otro,
        origen: OrigenDocumento.cambio,
        descripcionTrabajo: 'Cambio: x',
        sugerencia: sugerencia,
        conImporte: false,
      );
      expect(d.importe, isNull);
      expect(d.baseImponible, isNull);
      expect(d.impuestos, isNull);
      expect(d.moneda, isNull);
      expect(d.proveedor, 'Fontanería Paco');
      expect(d.fecha, DateTime(2026, 12, 1));
      expect(d.garantiaTexto, '2 años');
      expect(d.creadoPorIA, isTrue);
    });

    test('el presupuesto sí lleva su importe', () {
      final d = documentoDelEvento(
        elementoId: 'e1',
        registroId: 'r1',
        urls: const ['u1'],
        nombreArchivo: 'p.pdf',
        tipo: TipoDocumento.presupuesto,
        origen: OrigenDocumento.presupuesto,
        origenId: 'p1',
        descripcionTrabajo: 'Presupuesto',
        sugerencia: sugerencia,
      );
      expect(d.importe, 145.2);
      expect(d.baseImponible, 120);
    });
  });

  group('guardarDocumentoDelEvento', () {
    late List<Object> registrados;

    setUp(() {
      registrados = [];
      AppError.debugRegistrar = (e, _) => registrados.add(e);
    });

    tearDown(() {
      AppError.debugRegistrar = null;
      DocumentoService.debugFirestoreOverride = null;
      DocumentoService.debugUidOverride = null;
    });

    test('crea el Documento del evento con quién lo subió, sin importe por defecto', () async {
      final db = FakeFirebaseFirestore();
      DocumentoService.debugFirestoreOverride = db;
      DocumentoService.debugUidOverride = 'pro-1';

      final id = await guardarDocumentoDelEvento(
        casaId: 'c1',
        elementoId: 'e1',
        registroId: 'r1',
        urls: const ['https://x/cambiosAlcance/1.jpg', 'https://x/cambiosAlcance/2.jpg'],
        nombreArchivo: '1.jpg',
        tipo: TipoDocumento.otro,
        origen: OrigenDocumento.cambio,
        origenId: 'c1',
        descripcionTrabajo: 'Cambio: Tubería picada',
        sugerencia: const SugerenciaIA(tipo: TipoDocumento.otro, importe: 80),
      );

      expect(id, isNotNull, reason: 'Error al guardar: $registrados');
      final snap = await db.collection('casas').doc('c1').collection('documentos').doc(id).get();
      final data = snap.data()!;
      expect(data['createdBy'], 'pro-1');
      expect(data['url'], 'https://x/cambiosAlcance/1.jpg');
      expect(data['archivosAdicionales'], ['https://x/cambiosAlcance/2.jpg']);
      expect(data['descripcionTrabajo'], 'Cambio: Tubería picada');
      expect(data['origen'], 'cambio');
      expect(data['origenId'], 'c1');
      expect(data['elementoId'], 'e1');
      expect(data['registroId'], 'r1');
      expect(data.containsKey('importe'), isFalse);
      expect(data['fecha'], isA<Timestamp>());
      expect(registrados, isEmpty);
    });

    test('sin archivos no crea nada', () async {
      final db = FakeFirebaseFirestore();
      DocumentoService.debugFirestoreOverride = db;
      final id = await guardarDocumentoDelEvento(
        casaId: 'c1',
        elementoId: 'e1',
        registroId: 'r1',
        urls: const [],
        nombreArchivo: '',
        tipo: TipoDocumento.otro,
        origen: OrigenDocumento.finTrabajo,
        descripcionTrabajo: descripcionDocumentoFinDeTrabajo,
      );
      expect(id, isNull);
      final docs = await db.collection('casas').doc('c1').collection('documentos').get();
      expect(docs.docs, isEmpty);
    });

    test('si falla, no lanza (la acción principal sigue) y el fallo queda registrado', () async {
      // Sin override: en el test no hay Firebase y guardar falla de verdad.
      final id = await guardarDocumentoDelEvento(
        casaId: 'c1',
        elementoId: 'e1',
        registroId: 'r1',
        urls: const ['u1'],
        nombreArchivo: 'fin_1.jpg',
        tipo: TipoDocumento.otro,
        origen: OrigenDocumento.finTrabajo,
        descripcionTrabajo: descripcionDocumentoFinDeTrabajo,
      );
      expect(id, isNull);
      expect(registrados, hasLength(1));
    });
  });

  // CEO, 2026-12-10: el justificante de un pago también va a Documentos.
  group('justificante de pago', () {
    late List<Object> registrados;

    // Un fallo se registra aquí, no en Crashlytics (no hay Firebase en el
    // test): así, si algo falla, el test dice qué.
    setUp(() {
      registrados = [];
      AppError.debugRegistrar = (e, _) => registrados.add(e);
    });

    tearDown(() {
      AppError.debugRegistrar = null;
      DocumentoService.debugFirestoreOverride = null;
      DocumentoService.debugUidOverride = null;
    });

    test('descripción y nombre del archivo a partir de la URL de Storage', () {
      expect(descripcionDocumentoPago('Señal'), 'Pago: Señal');
      expect(descripcionDocumentoPago('  '), 'Pago');
      expect(descripcionDocumentoPago(null), 'Pago');
      expect(
        nombreArchivoDeUrl(
          'https://firebasestorage.googleapis.com/v0/b/x/o/casas%2Fc1%2Fdocumentos%2FporRegistro%2Fe1%2Fr1%2F1733840000000_recibo.jpg?alt=media&token=t',
        ),
        'recibo.jpg',
      );
      expect(nombreArchivoDeUrl('', porDefecto: 'justificante'), 'justificante');
      expect(TipoDocumento.justificante.name, 'justificante');
      expect(nombreTipoDocumento(TipoDocumento.justificante), 'Justificante de pago');
    });

    test('al guardar el pago: Documento justificante, misma URL, sin importe y origen pago', () async {
      final db = FakeFirebaseFirestore();
      DocumentoService.debugFirestoreOverride = db;
      DocumentoService.debugUidOverride = 'owner-1';
      const url = 'https://firebasestorage.googleapis.com/v0/b/x/o/casas%2Fc1%2Fdocumentos%2FporRegistro%2Fe1%2Fr1%2F1_recibo.pdf?alt=media';

      final id = await guardarJustificanteDePago(
        casaId: 'c1',
        elementoId: 'e1',
        registroId: 'r1',
        pagoId: 'pg1',
        comprobanteUrl: url,
        concepto: 'Señal',
        fecha: DateTime(2026, 12, 9),
      );

      expect(id, isNotNull, reason: 'Error al guardar: $registrados');
      final data = (await db.collection('casas').doc('c1').collection('documentos').doc(id).get()).data()!;
      expect(data['tipo'], 'justificante');
      expect(data['url'], url);
      expect(data['nombreArchivo'], 'recibo.pdf');
      expect(data['descripcionTrabajo'], 'Pago: Señal');
      expect(data['origen'], 'pago');
      expect(data['origenId'], 'pg1');
      expect(data['createdBy'], 'owner-1');
      expect(data.containsKey('importe'), isFalse);
      expect((data['fecha'] as Timestamp).toDate(), DateTime(2026, 12, 9));
    });

    test('sin comprobante no crea nada', () async {
      final db = FakeFirebaseFirestore();
      DocumentoService.debugFirestoreOverride = db;
      for (final url in [null, '', '  ']) {
        final id = await guardarJustificanteDePago(
          casaId: 'c1',
          elementoId: 'e1',
          registroId: 'r1',
          pagoId: 'pg1',
          comprobanteUrl: url,
          concepto: null,
          fecha: DateTime(2026, 12, 9),
        );
        expect(id, isNull);
      }
      expect((await db.collection('casas').doc('c1').collection('documentos').get()).docs, isEmpty);
    });

    test('si falla, no tumba el pago y queda registrado', () async {
      final id = await guardarJustificanteDePago(
        casaId: 'c1',
        elementoId: 'e1',
        registroId: 'r1',
        pagoId: 'pg1',
        comprobanteUrl: 'https://x/recibo.jpg',
        concepto: 'Señal',
        fecha: DateTime(2026, 12, 9),
      );
      expect(id, isNull);
      expect(registrados, hasLength(1));
    });
  });
}
