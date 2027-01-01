// QA 2027-01-01, B1: avisos que van al profesional (y solo a él).
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/notificacion.dart';

void main() {
  test('la respuesta del cliente a una cita es un aviso para Pro', () {
    for (final tipo in [
      'cita_confirmada',
      'cita_rechazada',
      'cita_contrapropuesta',
      'invitacion_hogar_canjeada',
      'valoracion_recibida',
      'trabajo_profesional_quitado',
    ]) {
      expect(tipoEsParaProfesional(tipo), isTrue, reason: tipo);
    }
  });

  test('los avisos a la casa no se cuelan en Pro', () {
    for (final tipo in [
      'cita_creada',
      'cita_contrapropuesta_aceptada',
      'cita_contrapropuesta_rechazada',
      'miembro_quitado_casa',
      'presupuesto_enviado',
    ]) {
      expect(tipoEsParaProfesional(tipo), isFalse, reason: tipo);
    }
  });
}
