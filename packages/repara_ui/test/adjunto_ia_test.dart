// packages/repara_ui/test/adjunto_ia_test.dart
//
// «Añadir foto o documento» (CEO, diciembre 2026): lo que se rellena a
// partir de la respuesta de la IA. Lo que de verdad cuenta (totales) lo
// recalcula crearPresupuesto en Functions; aquí se comprueba que la línea
// propuesta da ese mismo total al céntimo.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_ui/adjunto_ia.dart';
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
}
