import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_ui/presupuesto_desde_documento.dart';

/// Mismo cálculo que calcularTotales() en functions/index.js.
double totalServidor(LineaPresupuesto l) {
  final base = l.cantidad * l.precioUnitario;
  return ((base + base * (l.ivaPorcentaje / 100)) * 100).roundToDouble() / 100;
}

Documento doc({double? importe, double? base, double? impuestos, String? descripcion}) => Documento(
      id: 'd1',
      url: 'https://x/p.pdf',
      nombreArchivo: 'p.pdf',
      tipo: TipoDocumento.presupuesto,
      importe: importe,
      baseImponible: base,
      impuestos: impuestos,
      descripcionTrabajo: descripcion,
    );

void main() {
  test('sin importe (o importe 0) no se propone presupuesto', () {
    expect(lineaDesdeDocumento(doc()), isNull);
    expect(lineaDesdeDocumento(doc(importe: 0)), isNull);
  });

  test('usa base + impuestos del documento cuando cuadran', () {
    final l = lineaDesdeDocumento(doc(importe: 1210, base: 1000, impuestos: 210))!;
    expect(l.precioUnitario, 1000);
    expect(l.ivaPorcentaje, 21);
    expect(totalServidor(l), 1210);
  });

  test('IVA reducido del documento (10 %)', () {
    final l = lineaDesdeDocumento(doc(importe: 550, base: 500, impuestos: 50))!;
    expect(l.ivaPorcentaje, 10);
    expect(totalServidor(l), 550);
  });

  test('sin desglose: 21 % con total exacto al céntimo', () {
    for (final importe in [1038.18, 859.10, 700.0, 99.99, 12345.67, 0.5]) {
      final l = lineaDesdeDocumento(doc(importe: importe))!;
      expect(totalServidor(l), importe, reason: 'importe $importe');
    }
  });

  test('desglose que no cuadra con el total: se ignora y el total se respeta', () {
    final l = lineaDesdeDocumento(doc(importe: 1000, base: 500, impuestos: 21))!;
    expect(totalServidor(l), 1000);
  });

  test('la descripción del trabajo pasa a la línea', () {
    final l = lineaDesdeDocumento(doc(importe: 121, descripcion: 'Barandilla de acero'))!;
    expect(l.descripcion, startsWith('Barandilla de acero'));
  });

  group('D-02: no mandar otro presupuesto si hay uno vivo', () {
    Presupuesto p(EstadoPresupuesto e) => Presupuesto(
      id: 'p1',
      numero: 1,
      version: 1,
      estado: e,
      lineas: const [],
      subtotal: 100,
      iva: 21,
      total: 121,
    );

    test('ninguno, rechazado o cancelado: se puede', () {
      expect(motivoNoEnviarOtroPresupuesto(const []), isNull);
      expect(motivoNoEnviarOtroPresupuesto([p(EstadoPresupuesto.rechazado)]), isNull);
      expect(motivoNoEnviarOtroPresupuesto([p(EstadoPresupuesto.cancelado)]), isNull);
    });

    test('enviado, aceptado o borrador: no, con el motivo', () {
      expect(
        motivoNoEnviarOtroPresupuesto([p(EstadoPresupuesto.enviado)]),
        contains('tiene que responder'),
      );
      expect(
        motivoNoEnviarOtroPresupuesto([p(EstadoPresupuesto.aceptado)]),
        contains('cambio de presupuesto'),
      );
      expect(
        motivoNoEnviarOtroPresupuesto([p(EstadoPresupuesto.borrador)]),
        contains('sin enviar'),
      );
    });
  });
}
