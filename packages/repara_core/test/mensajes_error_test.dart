// packages/repara_core/test/mensajes_error_test.dart
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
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

  group('mensajeErrorAuth -- cuenta creada con Google', () {
    test('credenciales incorrectas orienta a Google o a crear contraseña', () {
      for (final code in ['invalid-credential', 'wrong-password', 'user-not-found']) {
        final m = mensajeErrorAuth(FirebaseAuthException(code: code));
        expect(m, contains('Continuar con Google'), reason: code);
        expect(m, contains('¿Olvidaste tu contraseña?'), reason: code);
      }
    });

    test('correo ya en uso al registrarse también lo explica', () {
      final m = mensajeErrorAuth(FirebaseAuthException(code: 'email-already-in-use'));
      expect(m, contains('Google'));
      expect(m, contains('¿Olvidaste tu contraseña?'));
    });
  });
}
