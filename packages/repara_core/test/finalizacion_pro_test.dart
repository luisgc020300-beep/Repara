// packages/repara_core/test/finalizacion_pro_test.dart
//
// «Terminar trabajo» de Pro (CEO, 2026-12-10): de dónde sale la sugerencia
// de la IA y textos/fechas auxiliares.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/finalizacion_pro.dart';
import 'package:repara_core/presupuesto.dart';

Presupuesto _p(String id, EstadoPresupuesto estado, DateTime fecha, {int? g, int? r}) => Presupuesto(
  id: id,
  numero: 1,
  version: 1,
  estado: estado,
  lineas: const [],
  subtotal: 0,
  iva: 0,
  total: 0,
  fechaRespuesta: fecha,
  garantiaMesesSugerida: g,
  revisionMesesSugerida: r,
);

CambioAlcance _c(String id, EstadoCambioAlcance estado, DateTime fecha, {int? g, int? r}) => CambioAlcance(
  id: id,
  titulo: 'Cambio',
  estado: estado,
  createdAt: fecha,
  garantiaMesesSugerida: g,
  revisionMesesSugerida: r,
);

void main() {
  group('sugerenciaFinalizacion', () {
    test('sin nada aceptado o sin sugerencias: null', () {
      expect(sugerenciaFinalizacion(presupuestos: const [], cambios: const []), isNull);
      expect(
        sugerenciaFinalizacion(
          presupuestos: [_p('a', EstadoPresupuesto.enviado, DateTime(2026, 12, 1), g: 12)],
          cambios: [_c('c', EstadoCambioAlcance.pendiente, DateTime(2026, 12, 2), g: 24)],
        ),
        isNull,
      );
      expect(
        sugerenciaFinalizacion(
          presupuestos: [_p('a', EstadoPresupuesto.aceptado, DateTime(2026, 12, 1))],
          cambios: const [],
        ),
        isNull,
      );
    });

    test('el aceptado más reciente manda; un cambio sin dato no borra el del presupuesto', () {
      final s = sugerenciaFinalizacion(
        presupuestos: [_p('a', EstadoPresupuesto.aceptado, DateTime(2026, 11, 1), g: 12, r: 12)],
        cambios: [
          _c('c1', EstadoCambioAlcance.aprobado, DateTime(2026, 12, 1), r: 6),
          _c('c2', EstadoCambioAlcance.rechazado, DateTime(2026, 12, 5), g: 36),
        ],
      )!;
      expect(s.garantiaMeses, 12);
      expect(s.revisionMeses, 6);
    });

    test('ignora valores fuera de 1-120', () {
      final s = sugerenciaFinalizacion(
        presupuestos: [_p('a', EstadoPresupuesto.aceptado, DateTime(2026, 11, 1), g: 500, r: 12)],
        cambios: const [],
      )!;
      expect(s.garantiaMeses, isNull);
      expect(s.revisionMeses, 12);
    });
  });

  test('textoMeses', () {
    expect(textoMeses(6), '6 meses');
    expect(textoMeses(12), '1 año');
    expect(textoMeses(24), '2 años');
    expect(textoMeses(18), '18 meses');
    expect(textoMeses(1), '1 mes');
  });

  test('fechaDiaIso', () {
    expect(fechaDiaIso(DateTime(2027, 3, 5, 23, 59)), '2027-03-05');
  });
}
