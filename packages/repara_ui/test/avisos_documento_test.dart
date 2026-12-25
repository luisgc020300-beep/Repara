// Avisos suaves al guardar un documento (diseño 2026-12-22, sección 2.8).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));

  test('solo avisa si es una factura que supera el presupuesto', () {
    expect(
      facturaSuperaPresupuesto(
        tipo: TipoDocumento.factura,
        importe: 2400,
        referencia: 242,
      ),
      isTrue,
    );
    // Una factura menor (anticipo, material) no avisa.
    expect(
      facturaSuperaPresupuesto(
        tipo: TipoDocumento.factura,
        importe: 100,
        referencia: 242,
      ),
      isFalse,
    );
    // Otro tipo o sin presupuesto, tampoco.
    expect(
      facturaSuperaPresupuesto(
        tipo: TipoDocumento.garantia,
        importe: 2400,
        referencia: 242,
      ),
      isFalse,
    );
    expect(
      facturaSuperaPresupuesto(
        tipo: TipoDocumento.factura,
        importe: 2400,
        referencia: null,
      ),
      isFalse,
    );
  });

  test('fecha futura: posterior a hoy, no hoy mismo', () {
    final ahora = DateTime(2026, 12, 22, 10);
    expect(fechaDocumentoFutura(DateTime(2026, 12, 22, 23), ahora: ahora), isFalse);
    expect(fechaDocumentoFutura(DateTime(2026, 12, 23), ahora: ahora), isTrue);
    expect(fechaDocumentoFutura(null, ahora: ahora), isFalse);
  });

  testWidgets('el aviso de factura deja corregir o guardar así', (tester) async {
    bool? resultado;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                resultado = await avisoFacturaSuperaPresupuesto(
                  context,
                  importe: 2400,
                  referencia: 242,
                );
              },
              child: const Text('guardar'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('guardar'));
    await tester.pumpAndSettle();
    expect(find.text('¿Es de otro gasto?'), findsOneWidget);
    expect(find.textContaining('No coincide con el presupuesto (242,00 €)'), findsOneWidget);
    expect(find.textContaining('2.400,00 €'), findsOneWidget);
    await tester.tap(find.text('Corregir importe'));
    await tester.pumpAndSettle();
    expect(resultado, isFalse);
  });
}
