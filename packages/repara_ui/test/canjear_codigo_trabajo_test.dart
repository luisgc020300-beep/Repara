// packages/repara_ui/test/canjear_codigo_trabajo_test.dart
//
// Traducción de los errores de canjearCodigoInvitacion (functions/index.js)
// a mensajes comprensibles -- el flujo completo (diálogo + Cloud Function)
// necesita Firebase y no se prueba aquí.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_ui/canjear_codigo_trabajo.dart';

void main() {
  test('código inexistente: pide revisar cómo está escrito', () {
    expect(
      mensajeErrorCanjeCodigo('not-found', 'No existe ninguna invitación.'),
      'Ese código no existe. Revisa que esté bien escrito.',
    );
  });

  test('ya usado o caducado: muestra el mensaje exacto del servidor', () {
    expect(
      mensajeErrorCanjeCodigo(
        'failed-precondition',
        'Este código ya se ha usado.',
      ),
      'Este código ya se ha usado.',
    );
    expect(
      mensajeErrorCanjeCodigo(
        'failed-precondition',
        'Este código ha caducado. Pide uno nuevo.',
      ),
      'Este código ha caducado. Pide uno nuevo.',
    );
  });

  test('failed-precondition sin mensaje del servidor: texto genérico', () {
    expect(
      mensajeErrorCanjeCodigo('failed-precondition', null),
      'Ese código ya no es válido. Pide uno nuevo a tu cliente.',
    );
    expect(
      mensajeErrorCanjeCodigo('failed-precondition', '   '),
      'Ese código ya no es válido. Pide uno nuevo a tu cliente.',
    );
  });

  test('canjear tu propia invitación: mensaje del servidor', () {
    expect(
      mensajeErrorCanjeCodigo(
        'invalid-argument',
        'No puedes canjear tu propia invitación.',
      ),
      'No puedes canjear tu propia invitación.',
    );
  });

  test('sin conexión', () {
    const esperado = 'Sin conexión. Revisa tu internet e inténtalo de nuevo.';
    expect(mensajeErrorCanjeCodigo('unavailable', null), esperado);
    expect(mensajeErrorCanjeCodigo('deadline-exceeded', null), esperado);
  });

  test('demasiados intentos', () {
    expect(
      mensajeErrorCanjeCodigo('resource-exhausted', 'x'),
      'Demasiados intentos. Inténtalo de nuevo mañana.',
    );
  });

  test('error desconocido: mensaje genérico', () {
    expect(
      mensajeErrorCanjeCodigo('internal', 'stack interno'),
      'No se pudo canjear el código. Inténtalo de nuevo.',
    );
    expect(
      mensajeErrorCanjeCodigo(null, null),
      'No se pudo canjear el código. Inténtalo de nuevo.',
    );
  });
}
