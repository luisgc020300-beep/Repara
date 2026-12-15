// apps/repara_pro/test/screens/trabajo_pro_presupuesto_con_cambios_test.dart
//
// Económico > Presupuestos (prueba del padre del CEO, diciembre 2026): cada
// evento muestra presupuesto + cambios aprobados, no solo el presupuesto.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/profesional.dart';
import 'package:repara_pro/screens/trabajo_pro_agregado.dart';

const _ref = RegistroProRef(
  casaId: 'c1',
  elementoId: 'e1',
  elementoNombre: 'Caldera',
  registroId: 'r1',
  registroTitulo: 'Revisión caldera',
  casaNombre: 'Casa Norte',
);

Presupuesto _p(String id, EstadoPresupuesto estado, double total) => Presupuesto(
  id: id,
  numero: 1,
  version: 1,
  estado: estado,
  lineas: const [],
  subtotal: total,
  iva: 0,
  total: total,
);

CambioAlcance _c(String id, EstadoCambioAlcance estado, double importe, {String? presupuestoId}) =>
    CambioAlcance(
      id: id,
      titulo: 'Cambio $id',
      estado: estado,
      importeAdicional: importe,
      presupuestoId: presupuestoId,
    );

void main() {
  test('el aceptado suma sus cambios aprobados (también los sin presupuestoId)', () {
    final rechazado = _p('p1', EstadoPresupuesto.rechazado, 300);
    final aceptado = _p('p2', EstadoPresupuesto.aceptado, 200);
    final t = TrabajoProAgregado(
      ref: _ref,
      presupuestos: [aceptado, rechazado],
      cambiosAlcance: [
        _c('a', EstadoCambioAlcance.aprobado, 50, presupuestoId: 'p2'),
        _c('b', EstadoCambioAlcance.aprobado, 25),
        _c('c', EstadoCambioAlcance.pendiente, 999, presupuestoId: 'p2'),
        _c('d', EstadoCambioAlcance.rechazado, 999),
      ],
    );
    expect(t.totalConCambios(aceptado), 275);
    expect(t.cambiosAprobadosDe(rechazado), 0);
    expect(t.totalConCambios(rechazado), 300);
  });
}
