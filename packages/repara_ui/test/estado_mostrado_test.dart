// Estado mostrado según los hechos (CEO, 2026-12-22).
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_ui/estado_registro_chip.dart';

Registro _r(EstadoRegistro e, {String? pro, double? presupuesto}) => Registro(
  id: 'r',
  elementoNombre: 'Caldera',
  tipo: TipoRegistro.reparacion,
  esConProfesional: true,
  titulo: 'T',
  estado: e,
  fecha: DateTime(2026, 12, 1),
  profesionalUid: pro,
  presupuesto: presupuesto,
);

void main() {
  test('con profesional y presupuesto aceptado, «Presupuestado» se ve En curso', () {
    expect(
      estadoRegistroMostrado(
        _r(EstadoRegistro.presupuestado, pro: 'p', presupuesto: 3000),
      ),
      EstadoRegistro.enCurso,
    );
    expect(
      estadoRegistroMostrado(_r(EstadoRegistro.nuevo, pro: 'p', presupuesto: 10)),
      EstadoRegistro.enCurso,
    );
  });

  test('sin presupuesto aceptado o sin profesional conectado, el guardado', () {
    expect(
      estadoRegistroMostrado(_r(EstadoRegistro.presupuestado, pro: 'p')),
      EstadoRegistro.presupuestado,
    );
    expect(
      estadoRegistroMostrado(
        _r(EstadoRegistro.presupuestado, presupuesto: 3000),
      ),
      EstadoRegistro.presupuestado,
    );
  });

  test('pendiente de pago, terminado y archivado se respetan', () {
    for (final e in [
      EstadoRegistro.pendienteConfirmacion,
      EstadoRegistro.pendientePago,
      EstadoRegistro.terminado,
      EstadoRegistro.archivado,
    ]) {
      expect(
        estadoRegistroMostrado(_r(e, pro: 'p', presupuesto: 100)),
        e,
      );
    }
  });
}
