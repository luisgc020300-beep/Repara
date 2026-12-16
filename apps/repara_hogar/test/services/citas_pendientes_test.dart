// apps/repara_hogar/test/services/citas_pendientes_test.dart
//
// Apartado «Citas» de Inicio (prueba del padre del CEO, diciembre 2026):
// todas las citas pendientes de la casa, de la más próxima a la más lejana.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_hogar/services/elemento_service.dart';

void main() {
  tearDown(() {
    ElementoService.debugFirestoreOverride = null;
    RegistroService.debugFirestoreOverride = null;
    CitaService.debugFirestoreOverride = null;
  });

  test('solo las compartidas, no completadas ni rechazadas y de hoy en adelante', () async {
    final db = FakeFirebaseFirestore();
    final ahora = DateTime(2026, 12, 16, 9);
    final elemento = db.collection('casas').doc('c1').collection('elementos').doc('e1');
    await elemento.set({
      'nombre': 'Caldera',
      'createdAt': Timestamp.fromDate(ahora),
    });
    await elemento.collection('registros').doc('r1').set({
      'elementoNombre': 'Caldera',
      'tipo': 'reparacion',
      'esConProfesional': true,
      'titulo': 'Cambio de válvula',
      'estado': 'enCurso',
      'fecha': Timestamp.fromDate(ahora),
      'profesionalUid': 'pro-1',
    });
    final citas = db.collection('profesionales').doc('pro-1').collection('citas');
    Map<String, dynamic> cita(String titulo, DateTime fecha, {bool completada = false, String? estado}) => {
      'titulo': titulo,
      'fecha': Timestamp.fromDate(fecha),
      'casaId': 'c1',
      'elementoId': 'e1',
      'registroId': 'r1',
      'compartida': true,
      'completada': completada,
      'estado': ?estado,
    };
    await citas.doc('lejana').set(cita('Segunda visita', DateTime(2026, 12, 30, 10)));
    await citas.doc('proxima').set(cita('Visita', DateTime(2026, 12, 18, 10)));
    await citas.doc('hoy-temprano').set(cita('Hoy', DateTime(2026, 12, 16, 8)));
    await citas.doc('pasada').set(cita('Pasada', DateTime(2026, 12, 1, 10)));
    await citas.doc('hecha').set(cita('Hecha', DateTime(2026, 12, 20), completada: true));
    await citas.doc('rechazada').set(cita('No', DateTime(2026, 12, 21), estado: 'rechazada'));

    ElementoService.debugFirestoreOverride = db;
    RegistroService.debugFirestoreOverride = db;
    CitaService.debugFirestoreOverride = db;

    final r = await ElementoService.citasPendientes('c1', ahora: ahora);
    expect(r.map((x) => x.cita.id), ['hoy-temprano', 'proxima', 'lejana']);
    expect(r.first.registroTitulo, 'Cambio de válvula');
    expect(r.first.elemento.nombre, 'Caldera');
  });
}
