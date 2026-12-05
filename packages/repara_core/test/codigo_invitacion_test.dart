// packages/repara_core/test/codigo_invitacion_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/codigo_invitacion.dart';

void main() {
  test('pasa a mayúsculas un código pegado en minúsculas', () {
    expect(normalizarCodigo('ab12cd'), 'AB12CD');
  });

  test('quita espacios, guiones, puntos y saltos de línea', () {
    expect(normalizarCodigo('  AB12CD \n'), 'AB12CD');
    expect(normalizarCodigo('AB-12 CD'), 'AB12CD');
    expect(normalizarCodigo('ab.12.cd'), 'AB12CD');
  });

  test('quita comillas de un código copiado entre comillas', () {
    expect(normalizarCodigo('"AB12CD"'), 'AB12CD');
    expect(normalizarCodigo('«ab12cd»'), 'AB12CD');
  });

  test('un código ya limpio no cambia', () {
    expect(normalizarCodigo('XK7P2M'), 'XK7P2M');
  });

  test('solo espacios o símbolos queda vacío', () {
    expect(normalizarCodigo('  - '), '');
    expect(normalizarCodigo(''), '');
  });
}
