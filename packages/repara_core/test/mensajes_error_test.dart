// packages/repara_core/test/mensajes_error_test.dart
import 'package:firebase_storage/firebase_storage.dart' show FirebaseException;
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/mensajes_error.dart';

void main() {
  group('esErrorDeDocumentoNoDisponible', () {
    test('permission-denied y not-found de Firestore cuentan como no disponible', () {
      expect(
        esErrorDeDocumentoNoDisponible(
          FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
        ),
        isTrue,
      );
      expect(
        esErrorDeDocumentoNoDisponible(
          FirebaseException(plugin: 'cloud_firestore', code: 'not-found'),
        ),
        isTrue,
      );
    });

    test('otros errores (red, desconocidos) no', () {
      expect(
        esErrorDeDocumentoNoDisponible(
          FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
        ),
        isFalse,
      );
      expect(esErrorDeDocumentoNoDisponible(StateError('x')), isFalse);
      expect(esErrorDeDocumentoNoDisponible(null), isFalse);
    });
  });
}
