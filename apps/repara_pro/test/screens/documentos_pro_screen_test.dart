// Documentos de Pro (diseño 2026-12-22, sección 2.5).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_pro/screens/documentos_pro_screen.dart';

import '../helpers/trabajos_pro_fake.dart';

Documento _d({
  TipoDocumento tipo = TipoDocumento.otro,
  OrigenDocumento origen = OrigenDocumento.manual,
}) => Documento(
  id: 'd',
  url: '',
  nombreArchivo: 'x.pdf',
  tipo: tipo,
  origen: origen,
);

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  tearDown(limpiarOverridesPro);

  test('el tipo del filtro sale del origen y, si es manual, del tipo', () {
    expect(
      tipoDocumentoPro(_d(origen: OrigenDocumento.cambio)),
      TipoDocumentoPro.cambio,
    );
    expect(
      tipoDocumentoPro(_d(origen: OrigenDocumento.pago)),
      TipoDocumentoPro.justificante,
    );
    expect(
      tipoDocumentoPro(_d(origen: OrigenDocumento.finTrabajo)),
      TipoDocumentoPro.finTrabajo,
    );
    expect(
      tipoDocumentoPro(_d(tipo: TipoDocumento.factura)),
      TipoDocumentoPro.factura,
    );
    expect(
      tipoDocumentoPro(_d(tipo: TipoDocumento.garantia)),
      TipoDocumentoPro.garantia,
    );
    expect(
      tipoDocumentoPro(_d(tipo: TipoDocumento.contrato)),
      TipoDocumentoPro.otro,
    );
    // Cada tipo tiene su etiqueta fija.
    expect(
      TipoDocumentoPro.values.map(etiquetaTipoDocumentoPro).toList(),
      [
        'FACTURA',
        'JUSTIFICANTE',
        'PRESUPUESTO',
        'CAMBIO',
        'GARANTÍA',
        'FIN DE TRABAJO',
        'OTRO',
      ],
    );
  });

  Future<void> montar(WidgetTester tester, String sufijo) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    aplicarOverridesPro(await crearTrabajosPro(sufijo: sufijo));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: const DocumentosProScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  String cuenta(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey('documentos-cuenta')))
      .data!;

  testWidgets('junta los documentos de todos los trabajos, con referencia', (
    tester,
  ) async {
    await montar(tester, 'a');
    expect(cuenta(tester), '2 documentos');
    expect(find.textContaining('T-7K3F · Casa Pérez'), findsOneWidget);
    // Etiqueta de tipo + proveedor debajo, sin repetir el tipo.
    expect(find.text('FACTURA'), findsOneWidget);
    expect(find.text('Ferretería Sol'), findsOneWidget);
    expect(find.text('PRESUPUESTO'), findsOneWidget);
    expect(find.textContaining('Subido por el cliente'), findsOneWidget);
    // Sin filtros, «Ver todos» está deshabilitado.
    final verTodos = tester.widget<TextButton>(
      find.byKey(const ValueKey('documentos-ver-todos')),
    );
    expect(verTodos.onPressed, isNull);
  });

  testWidgets('buscador y Ver todos', (tester) async {
    await montar(tester, 'b');
    await tester.enterText(
      find.byKey(const ValueKey('documentos-buscar')),
      'ferre',
    );
    await tester.pumpAndSettle();
    expect(cuenta(tester), '1 documento');

    await tester.tap(find.byKey(const ValueKey('documentos-ver-todos')));
    await tester.pumpAndSettle();
    expect(cuenta(tester), '2 documentos');
  });

  testWidgets('filtro por tipo', (tester) async {
    await montar(tester, 'c');
    await tester.tap(find.byKey(const ValueKey('documentos-filtro-tipo')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Factura'));
    await tester.pumpAndSettle();
    expect(cuenta(tester), '1 documento');
    expect(find.textContaining('T-9QD2'), findsNothing);
  });

  testWidgets('a 375 pt y texto ×1,3 las filas no se desbordan', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375 * 3, 812 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    aplicarOverridesPro(await crearTrabajosPro(sufijo: 'ancho'));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: const DocumentosProScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('FACTURA'), findsOneWidget);
  });
}
