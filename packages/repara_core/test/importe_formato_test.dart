// packages/repara_core/test/importe_formato_test.dart
//
// Formato español único para Hogar y Pro (prueba del padre del CEO,
// diciembre 2026): «1.234,56 €».
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/importe_formato.dart';

void main() {
  test('importes: punto de miles, coma decimal y siempre dos decimales', () {
    expect(formatoEuros(1234.56), '1.234,56 €');
    expect(formatoEuros(1250), '1.250,00 €');
    expect(formatoEuros(0.5), '0,50 €');
    expect(formatoEuros(1234567.8), '1.234.567,80 €');
    expect(formatoEuros(-45.2), '-45,20 €');
    expect(formatoEuros(0), '0,00 €');
    expect(cifraEuros(999.999), '1.000,00');
    expect(cifraEuros(1.005), '1,01');
  });

  test('la extensión .euros da lo mismo que cifraEuros', () {
    for (final v in [0, 0.1, 20, 859.1, 1038, 1234.56, 98765.43]) {
      expect(v.euros, cifraEuros(v));
    }
  });

  test('números que no son importes', () {
    expect(numeroEs(2.5, decimales: 1), '2,5');
    expect(numeroEs(3, decimales: 1), '3');
    expect(numeroEs(1500), '1.500');
    expect(numeroEs(4.75, decimales: 1), '4,8');
    expect(numeroEs(1.25), '1,25');
  });
}
