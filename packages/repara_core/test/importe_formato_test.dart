// packages/repara_core/test/importe_formato_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/importe_formato.dart';

void main() {
  group('formatoEuros', () {
    test('coma decimal, punto de miles y espacio antes del símbolo', () {
      expect(formatoEuros(0), '0,00 €');
      expect(formatoEuros(0.5), '0,50 €');
      expect(formatoEuros(12), '12,00 €');
      expect(formatoEuros(12.3), '12,30 €');
      expect(formatoEuros(1250.5), '1.250,50 €');
      expect(formatoEuros(1000000), '1.000.000,00 €');
      expect(formatoEuros(1234567.891), '1.234.567,89 €');
    });

    test('negativos con «-» delante', () {
      expect(formatoEuros(-45.2), '-45,20 €');
      expect(formatoEuros(-1250.5), '-1.250,50 €');
    });

    test('redondeo a céntimos mitad hacia arriba, sin error binario', () {
      expect(formatoEuros(0.005), '0,01 €');
      expect(formatoEuros(1.005), '1,01 €');
      expect(formatoEuros(1999.999), '2.000,00 €');
      expect(formatoEuros(999.995), '1.000,00 €');
    });

    test('un negativo que redondea a cero no sale como «-0,00»', () {
      expect(formatoEuros(-0.001), '0,00 €');
    });

    test('acepta int y double', () {
      expect(formatoEuros(320), '320,00 €');
      expect(formatoEuros(320.5), '320,50 €');
    });
  });

  group('cifraEuros', () {
    test('la misma cifra sin el símbolo', () {
      expect(cifraEuros(1250.5), '1.250,50');
      expect(cifraEuros(-45.2), '-45,20');
    });

    test('`.euros` de design_tokens delega en el mismo formato', () {
      expect(1250.5.euros, cifraEuros(1250.5));
      expect(1.005.euros, '1,01');
    });
  });
}
