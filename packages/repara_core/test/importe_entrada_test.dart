// packages/repara_core/test/importe_entrada_test.dart
//
// Lectura única de importes escritos por el usuario (auditoría QA
// 2027-01-01, B-03): «1.200» son 1200 €, nunca 1,20 €.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/importe_entrada.dart';

void main() {
  group('leerImporte', () {
    test('formato español', () {
      expect(importeDe('1.200'), 1200);
      expect(importeDe('1.200,50'), 1200.5);
      expect(importeDe('1200,5'), 1200.5);
      expect(importeDe('1.200.000'), 1200000);
      expect(importeDe('1.200.000,99'), 1200000.99);
      expect(importeDe(',50'), 0.5);
    });

    test('punto decimal solo si está claro', () {
      expect(importeDe('1200.5'), 1200.5);
      expect(importeDe('12.50'), 12.5);
      expect(importeDe('0.50'), 0.5);
      // Ambiguos: error, nunca un valor cambiado.
      expect(leerImporte('1200.500').error, isNotNull);
      expect(leerImporte('1.2345').error, isNotNull);
      expect(leerImporte('1.20.30').error, isNotNull);
    });

    test('espacios y «€» se ignoran', () {
      expect(importeDe(' 1 200 € '), 1200);
      expect(importeDe('1.200,50 €'), 1200.5);
      expect(importeDe('50€'), 50);
      expect(importeDe('1\u00A0200'), 1200);
    });

    test('vacío: null y sin error', () {
      for (final t in ['', '   ', '€', null]) {
        final l = leerImporte(t);
        expect(l.vacio, isTrue, reason: '«$t»');
        expect(l.error, isNull);
      }
    });

    test('lo que no se entiende da error, no un valor', () {
      for (final t in ['abc', '12a', '1,2,3', '1.200,5.0', '12,345', '--3']) {
        final l = leerImporte(t);
        expect(l.valor, isNull, reason: '«$t»');
        expect(l.error, isNotNull, reason: '«$t»');
      }
      expect(leerImporte('12,345').error, contains('decimales'));
    });

    test('negativos solo si se permiten', () {
      expect(leerImporte('-50').error, kErrorImporteNegativo);
      expect(importeDe('-50', permitirNegativo: true), -50);
      expect(importeDe('-1.200,50', permitirNegativo: true), -1200.5);
      expect(importeDe('+30'), 30);
      expect(importeDe('-0'), 0);
    });
  });

  test('validarImporte', () {
    expect(validarImporte(''), isNull);
    expect(validarImporte('', obligatorio: true), 'Escribe el importe');
    expect(validarImporte('1.200'), isNull);
    expect(validarImporte('abc'), kErrorImporteNoSeEntiende);
  });

  test('cantidad y porcentaje', () {
    expect(leerCantidad('1.000').valor, 1000);
    expect(leerCantidad('1,5').valor, 1.5);
    expect(leerCantidad('dos').error, isNotNull);
    expect(leerPorcentaje('10%').valor, 10);
    expect(leerPorcentaje('10,5 %').valor, 10.5);
    expect(leerPorcentaje('diez').error, isNotNull);
  });

  test('textoSeGuardara', () {
    expect(textoSeGuardara('1.200,50'), 'Se guardará: 1.200,50 €');
    expect(textoSeGuardara('1.200'), 'Se guardará: 1.200,00 €');
    expect(textoSeGuardara(''), isNull);
    expect(textoSeGuardara('abc'), isNull);
    expect(textoSeGuardara('-5', permitirNegativo: true), 'Se guardará: -5,00 €');
  });

  test('importeParaEditar se vuelve a leer igual', () {
    for (final v in [0, 0.5, 12.5, 1200, 1200.5, 1234567.89]) {
      expect(importeDe(importeParaEditar(v)), v);
    }
    expect(importeParaEditar(1200.5), '1200,50');
    expect(importeParaEditar(1200), '1200');
  });
}
