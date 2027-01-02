// QA 2027-01-01, B-02 y J-04: qué se avisa antes de terminar un trabajo.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_ui/aviso_pendientes_al_terminar.dart';

Presupuesto _p(EstadoPresupuesto e) => Presupuesto(
  id: 'p-${e.name}',
  numero: 1,
  version: 1,
  estado: e,
  lineas: const [],
  subtotal: 100,
  iva: 21,
  total: 121,
);

CambioAlcance _c(EstadoCambioAlcance e) =>
    CambioAlcance(id: 'c-${e.name}', titulo: 'Válvula', estado: e);

void main() {
  test('sin nada enviado ni pendiente: no avisa', () {
    expect(
      pendientesSinResponder(
        [_p(EstadoPresupuesto.aceptado), _p(EstadoPresupuesto.rechazado)],
        [_c(EstadoCambioAlcance.aprobado)],
      ),
      isNull,
    );
  });

  test('presupuesto enviado, cambio pendiente o los dos', () {
    expect(
      pendientesSinResponder([_p(EstadoPresupuesto.enviado)], const []),
      'un presupuesto',
    );
    expect(
      pendientesSinResponder(const [], [_c(EstadoCambioAlcance.pendiente)]),
      'un cambio de presupuesto',
    );
    expect(
      pendientesSinResponder(
        [_p(EstadoPresupuesto.enviado)],
        [_c(EstadoCambioAlcance.pendiente)],
      ),
      'un presupuesto y un cambio de presupuesto',
    );
  });

  test('J-04: céntimos de redondeo cuentan como pagado', () {
    expect(estaPagadoDelTodo(0.08 + 333.33, 333.41), isTrue);
    expect(estaPagadoDelTodo(333.40, 333.41), isFalse);
  });

  test('admiteCambiosDeDinero: solo con el trabajo abierto', () {
    expect(admiteCambiosDeDinero(EstadoRegistro.nuevo), isTrue);
    expect(admiteCambiosDeDinero(EstadoRegistro.presupuestado), isTrue);
    expect(admiteCambiosDeDinero(EstadoRegistro.enCurso), isTrue);
    for (final e in [
      EstadoRegistro.pendienteConfirmacion,
      EstadoRegistro.pendientePago,
      EstadoRegistro.terminado,
      EstadoRegistro.archivado,
    ]) {
      expect(admiteCambiosDeDinero(e), isFalse, reason: e.name);
    }
  });
}
