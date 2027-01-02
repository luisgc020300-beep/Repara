// packages/repara_core/test/aceptacion_legal_test.dart
//
// Aceptación de Términos/Privacidad en users/{uid} (feat/legal-nativo,
// diciembre 2026).
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/aceptacion_legal.dart';

const _uid = 'usuario-1';

void main() {
  group('necesitaAceptarLegal', () {
    test('sin documento o sin versiones: hay que aceptar', () {
      expect(necesitaAceptarLegal(null), isTrue);
      expect(necesitaAceptarLegal({}), isTrue);
      expect(necesitaAceptarLegal({'terminosVersion': kVersionLegalVigente}), isTrue);
      expect(necesitaAceptarLegal({'privacidadVersion': kVersionLegalVigente}), isTrue);
    });

    test('con la versión vigente en los dos: no hay que aceptar', () {
      expect(
        necesitaAceptarLegal({
          'terminosVersion': kVersionLegalVigente,
          'privacidadVersion': kVersionLegalVigente,
        }),
        isFalse,
      );
    });

    test('versión anterior: hay que aceptar; posterior: no', () {
      expect(
        necesitaAceptarLegal(
          {'terminosVersion': '2026-12-10', 'privacidadVersion': '2026-12-10'},
          vigente: '2027-03-01',
        ),
        isTrue,
      );
      expect(
        necesitaAceptarLegal(
          {'terminosVersion': '2027-03-01', 'privacidadVersion': '2027-03-01'},
          vigente: '2026-12-10',
        ),
        isFalse,
      );
    });

    test('tipo inesperado en el campo: hay que aceptar', () {
      expect(
        necesitaAceptarLegal({'terminosVersion': 20261210, 'privacidadVersion': kVersionLegalVigente}),
        isTrue,
      );
    });
  });

  group('AceptacionLegalService', () {
    late FakeFirebaseFirestore db;

    setUp(() {
      db = FakeFirebaseFirestore();
      AceptacionLegalService.debugFirestoreOverride = db;
      AceptacionLegalService.debugUidOverride = _uid;
    });

    tearDown(() {
      AceptacionLegalService.debugFirestoreOverride = null;
      AceptacionLegalService.debugUidOverride = null;
    });

    test('datosAceptacion: versión vigente, app y marca de tiempo del servidor', () {
      final datos = AceptacionLegalService.datosAceptacion(AppRepara.pro);
      expect(datos['terminosVersion'], kVersionLegalVigente);
      expect(datos['privacidadVersion'], kVersionPrivacidadVigente);
      expect(datos['app'], 'pro');
      expect(datos['terminosAceptadosEn'], isA<FieldValue>());
      expect(datos.keys.toSet(), {
        'terminosVersion',
        'privacidadVersion',
        'terminosAceptadosEn',
        'app',
      });
    });

    test('registrarAceptacion guarda los campos sin borrar el resto del perfil', () async {
      await db.collection('users').doc(_uid).set({'displayName': 'Ana', 'casaIds': <String>[]});

      await AceptacionLegalService.registrarAceptacion(AppRepara.hogar);

      final datos = (await db.collection('users').doc(_uid).get()).data()!;
      expect(datos['displayName'], 'Ana');
      expect(datos['casaIds'], isEmpty);
      expect(datos['terminosVersion'], kVersionLegalVigente);
      expect(datos['privacidadVersion'], kVersionPrivacidadVigente);
      expect(datos['app'], 'hogar');
      expect(datos['terminosAceptadosEn'], isA<Timestamp>());
    });

    test('streamEstado: pendiente sin aceptar y aceptada tras registrarAceptacion', () async {
      await db.collection('users').doc(_uid).set({'displayName': 'Ana'});

      final estados = <EstadoAceptacionLegal>[];
      final sub = AceptacionLegalService.streamEstado().listen(estados.add);
      await pumpEventQueue();
      expect(estados.last, EstadoAceptacionLegal.pendiente);

      await AceptacionLegalService.registrarAceptacion(AppRepara.pro);
      await pumpEventQueue();
      expect(estados.last, EstadoAceptacionLegal.aceptada);
      await sub.cancel();
    });

    test('streamEstado: cuenta nueva sin documento (respuesta del servidor) → pendiente', () async {
      final estado = await AceptacionLegalService.streamEstado().first;
      expect(estado, EstadoAceptacionLegal.pendiente);
    });

    test('sin usuario: no escribe nada', () async {
      AceptacionLegalService.debugUidOverride = null;
      await AceptacionLegalService.registrarAceptacion(AppRepara.hogar);
      expect((await db.collection('users').get()).docs, isEmpty);
    });
  });

  test('los textos de 2027-01-02 (compra Fundador) piden aceptar de nuevo', () {
    expect(
      necesitaAceptarLegal({
        'terminosVersion': '2026-12-10',
        'privacidadVersion': '2026-12-25',
      }),
      isTrue,
    );
    expect(
      necesitaAceptarLegal({
        'terminosVersion': '2027-01-02',
        'privacidadVersion': '2027-01-02',
      }),
      isFalse,
    );
    expect(kVersionPrivacidadVigente.compareTo(kVersionLegalVigente) >= 0, isTrue);
  });
}
