// packages/repara_core/test/cita_service_test.dart
//
// QA 2027-01-01, X8: al editar una cita, lo que se deja vacío se borra.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/stream_sharing.dart';

void main() {
  // El Firestore falso tiene que existir ANTES de crear cualquier
  // FieldValue (los primeros tests crean FieldValue.delete()): si no, la
  // fábrica de FieldValue queda en la de method channel y luego
  // fake_cloud_firestore no acepta el serverTimestamp de crearPropia.
  setUpAll(FakeFirebaseFirestore.new);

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

  group('citas propias del propietario (CEO, 2027-01-02)', () {
    tearDown(() {
      CitaService.debugFirestoreOverride = null;
      CitaService.debugUidOverride = null;
      debugLimpiarCacheDeStreamsCompartidos();
    });

    test('los datos nuevos solo llevan lo que admiten las reglas', () {
      final datos = CitaService.datosCitaPropia(
        casaId: 'c1',
        elementoId: 'e1',
        registroId: 'r1',
        registroTitulo: 'Fuga en el baño',
        fecha: DateTime(2027, 1, 8, 10),
        todoElDia: false,
        creadaPor: 'u1',
        nota: '  El fontanero viene a revisar ',
      );
      expect(datos['propia'], isTrue);
      expect(datos['creadaPor'], 'u1');
      expect(datos['titulo'], 'El fontanero viene a revisar');
      expect(datos['casaId'], 'c1');
      expect(datos['registroId'], 'r1');
      expect(datos.containsKey('compartida'), isFalse);
      expect(datos.containsKey('estado'), isFalse);
    });

    test('crear, leer del trabajo, editar y borrar', () async {
      final db = FakeFirebaseFirestore();
      CitaService.debugFirestoreOverride = db;
      CitaService.debugUidOverride = 'u1';
      await CitaService.crearPropia(
        casaId: 'c1',
        elementoId: 'e1',
        registroId: 'r1',
        registroTitulo: 'Fuga',
        fecha: DateTime(2027, 1, 8, 10),
        nota: 'Viene el fontanero',
      );
      // Una de otro trabajo no sale en este.
      await CitaService.crearPropia(
        casaId: 'c1',
        elementoId: 'e1',
        registroId: 'r2',
        registroTitulo: 'Otro',
        fecha: DateTime(2027, 1, 9, 10),
      );
      final citas = await CitaService.streamCitasPropias(
        casaId: 'c1',
        registroId: 'r1',
      ).first;
      expect(citas, hasLength(1));
      final cita = citas.single;
      expect(cita.propia, isTrue);
      expect(cita.creadaPor, 'u1');
      expect(cita.titulo, 'Viene el fontanero');

      await CitaService.actualizarPropia(
        casaId: 'c1',
        citaId: cita.id,
        fecha: DateTime(2027, 1, 10, 17, 30),
        nota: '',
      );
      final editada = Cita.fromDoc(
        await db.collection('casas').doc('c1').collection('citas').doc(cita.id).get(),
      );
      expect(editada.fecha, DateTime(2027, 1, 10, 17, 30));
      expect(editada.titulo, '');
      expect(editada.creadaPor, 'u1');

      expect(await CitaService.citasPropiasDeCasa('c1'), hasLength(2));
      await CitaService.eliminarPropia(casaId: 'c1', citaId: cita.id);
      expect(await CitaService.citasPropiasDeCasa('c1'), hasLength(1));
    });
  });
}
