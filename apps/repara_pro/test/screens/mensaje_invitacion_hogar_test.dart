// test/screens/mensaje_invitacion_hogar_test.dart
//
// Texto que comparte el profesional con un cliente sin cuenta (revisión de
// Pro, 2026-12-04): tiene que decir exactamente dónde meter el código.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_pro/screens/trabajo_profesional_sheet.dart';

void main() {
  final mensaje = mensajeInvitacionAHogar(titulo: 'Pérgola', codigo: 'AB12CD');

  test('nombra la app que hay que descargar y el trabajo', () {
    expect(mensaje, contains('Repara Hogar'));
    expect(mensaje, contains('"Pérgola"'));
  });

  test('dice dónde meter el código al entrar por primera vez', () {
    expect(mensaje, contains('pulsa "Tengo un código" y escribe: AB12CD'));
  });

  test('y dónde, si ya usa Repara Hogar: accesos rápidos o +', () {
    expect(mensaje, contains('Tus accesos rápidos > "Código de un profesional"'));
    expect(mensaje, contains('+ > "Trabajo con código"'));
  });

  test('ya no habla de "cuando te pida un código de invitación"', () {
    expect(mensaje, isNot(contains('cuando te pida un código')));
  });
}
