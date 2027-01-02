// test/storage_upload_test.dart
//
// conReintentoDePermisos() -- reintento único tras resincronizar claims
// cuando Storage deniega por "unauthorized" (diciembre 2026).
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/mensajes_error.dart';
import 'package:repara_core/storage_upload.dart';

FirebaseException _storage(String code) =>
    FirebaseException(plugin: 'firebase_storage', code: code);

void main() {
  group('conReintentoDePermisos', () {
    test('si la primera subida va bien, no resincroniza', () async {
      var resyncs = 0;
      final r = await conReintentoDePermisos(() async => 'ok', resincronizar: () async => resyncs++);
      expect(r, 'ok');
      expect(resyncs, 0);
    });

    test('ante unauthorized resincroniza y reintenta una vez', () async {
      var intentos = 0;
      var resyncs = 0;
      final r = await conReintentoDePermisos(() async {
        intentos++;
        if (intentos == 1) throw _storage('unauthorized');
        return 'ok';
      }, resincronizar: () async => resyncs++);
      expect(r, 'ok');
      expect(intentos, 2);
      expect(resyncs, 1);
    });

    test('si sigue denegado tras reintentar, propaga el error', () async {
      var intentos = 0;
      await expectLater(
        conReintentoDePermisos(() async {
          intentos++;
          throw _storage('unauthorized');
        }, resincronizar: () async {}),
        throwsA(isA<FirebaseException>()),
      );
      expect(intentos, 2);
    });

    test('otros errores no se reintentan', () async {
      var intentos = 0;
      var resyncs = 0;
      await expectLater(
        conReintentoDePermisos(() async {
          intentos++;
          throw _storage('canceled');
        }, resincronizar: () async => resyncs++),
        throwsA(isA<FirebaseException>()),
      );
      expect(intentos, 1);
      expect(resyncs, 0);
    });
  });

  group('mensajes de error en español', () {
    test('invalid-credential da un mensaje claro, nunca el texto en inglés', () {
      final m = mensajeErrorAuth(FirebaseAuthException(
        code: 'invalid-credential',
        message: 'The supplied auth credential is malformed or has expired.',
      ));
      expect(m, contains('Correo o contraseña incorrectos'));
      expect(m, isNot(contains('supplied')));
    });

    test('código desconocido usa el mensaje por defecto', () {
      expect(
        mensajeErrorAuth(FirebaseAuthException(code: 'algo-raro'), porDefecto: 'X'),
        'X',
      );
    });

    test('unauthorized de Storage explica el problema de permisos', () {
      expect(mensajeErrorStorage(_storage('unauthorized')), contains('permiso'));
    });
  });

  group('metadatosDeSubida', () {
    test('marca quién sube el archivo', () {
      expect(metadatosDeSubida('u1')?.customMetadata, {'subidoPor': 'u1'});
    });

    test('sin sesión, sin metadatos', () {
      expect(metadatosDeSubida(null), isNull);
      expect(metadatosDeSubida(''), isNull);
    });
  });
}
