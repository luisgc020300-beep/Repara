// packages/repara_ui/test/matriz_importes_test.dart
//
// Matriz QA «dinero» (2027-01-01): cómo leen los importes las tres funciones
// de parseo que se pueden probar. Los campos de pago, cambio, coste y trabajo
// de Pro parsean en línea con double.tryParse (ver el informe, B-03): cuando
// haya una función única de dinero, esta tabla debe apuntar a ella.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_ui/barra_filtros.dart';
import 'package:repara_ui/presupuestos_section.dart';

void main() {
  final lectores = <String, double? Function(String)>{
    'precio de línea': parsearPrecioLinea,
    'filtro de importe': leerImporteFiltro,
    'lectura de la IA': SugerenciaIA.numeroTolerante,
  };

  lectores.forEach((nombre, leer) {
    group(nombre, () {
      test('formatos que ya se entienden', () {
        expect(leer('1.200,50'), 1200.5);
        expect(leer('1200,5'), 1200.5);
        expect(leer('1200.5'), 1200.5);
        expect(leer('1 200'), 1200);
        expect(leer('1.200,50 €'), 1200.5);
        expect(leer('12.50'), 12.5);
        expect(leer('0'), 0);
      });

      test('vacío, solo «€» o texto: null', () {
        for (final t in ['', '   ', '€', 'abc']) {
          expect(leer(t), isNull, reason: '«$t»');
        }
      });

      // FALLO conocido: B-03
      test('el punto seguido de tres cifras es de miles', () {
        expect(leer('1.200'), 1200);
        expect(leer('1.200 €'), 1200);
        expect(leer('1.200.000'), 1200000);
      });
    });
  });
}
