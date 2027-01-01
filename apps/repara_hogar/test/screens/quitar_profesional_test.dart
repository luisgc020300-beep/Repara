// CEO 2027-01-01: «Quitar profesional» solo si aún no ha enviado ningún
// presupuesto y el trabajo sigue abierto.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_hogar/screens/registro_detail_screen.dart';

Registro _registro({
  EstadoRegistro estado = EstadoRegistro.nuevo,
  String? profesionalUid = 'pro-1',
  double? presupuesto,
}) => Registro(
  id: 'r1',
  elementoNombre: 'Caldera',
  tipo: TipoRegistro.reparacion,
  esConProfesional: true,
  titulo: 'Revisión',
  estado: estado,
  fecha: DateTime(2027, 1, 1),
  profesionalUid: profesionalUid,
  presupuesto: presupuesto,
);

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

void main() {
  test('sin presupuestos (o solo un borrador): se puede quitar', () {
    expect(puedeQuitarProfesional(_registro(), const []), isTrue);
    expect(
      puedeQuitarProfesional(_registro(), [_p(EstadoPresupuesto.borrador)]),
      isTrue,
    );
  });

  test('con un presupuesto enviado, aceptado o rechazado: no se ofrece', () {
    for (final e in [
      EstadoPresupuesto.enviado,
      EstadoPresupuesto.aceptado,
      EstadoPresupuesto.rechazado,
    ]) {
      expect(puedeQuitarProfesional(_registro(), [_p(e)]), isFalse, reason: e.name);
    }
    expect(puedeQuitarProfesional(_registro(presupuesto: 100), const []), isFalse);
  });

  test('trabajo cerrado o sin profesional: no se ofrece', () {
    expect(
      puedeQuitarProfesional(
        _registro(estado: EstadoRegistro.pendienteConfirmacion),
        const [],
      ),
      isFalse,
    );
    expect(
      puedeQuitarProfesional(_registro(estado: EstadoRegistro.terminado), const []),
      isFalse,
    );
    expect(puedeQuitarProfesional(_registro(profesionalUid: null), const []), isFalse);
  });

  test('la pregunta nombra al profesional', () {
    expect(
      preguntaQuitarProfesional('Fontanería López'),
      '¿Quitar a Fontanería López de este trabajo? Dejará de verlo.',
    );
  });

  test('MB-08: sin correo no queda «Invitación enviada a » en blanco', () {
    expect(textoInvitacionEnviada('pro@x.es'), 'Invitación enviada a pro@x.es');
    expect(textoInvitacionEnviada(''), 'Invitación enviada');
    expect(textoInvitacionEnviada(null), 'Invitación enviada');
  });
}
