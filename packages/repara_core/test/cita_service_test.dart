// packages/repara_core/test/cita_service_test.dart
//
// QA 2027-01-01, X8: al editar una cita, lo que se deja vacío se borra.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';

void main() {
  test('editar sin hora de fin, descripción ni trabajo los borra', () {
    final datos = CitaService.datosParaActualizarCita(
      Cita(id: 'c1', titulo: 'Visita', fecha: DateTime(2027, 1, 10, 9)),
    );
    for (final clave in [
      'descripcion',
      'horaFin',
      'casaId',
      'registroId',
      'fechaPropuesta',
    ]) {
      expect(datos[clave], isA<FieldValue>(), reason: clave);
    }
    expect(datos['titulo'], 'Visita');
  });

  test('lo que sí tiene valor se guarda tal cual', () {
    final datos = CitaService.datosParaActualizarCita(
      Cita(
        id: 'c1',
        titulo: 'Visita',
        fecha: DateTime(2027, 1, 10, 9),
        descripcion: 'Traer llave',
        casaId: 'casa1',
      ),
    );
    expect(datos['descripcion'], 'Traer llave');
    expect(datos['casaId'], 'casa1');
  });
}
