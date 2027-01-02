// Auditoría QA 2027-01-01, B-04: una factura escaneada que crea un evento
// pregunta «¿Ya está pagada?» (sí por defecto) para no nacer como deuda.
// El pago en sí va por Cloud Function (registrarPago) y no se puede
// ejecutar sin emulador: aquí se prueba cuándo aparece la pregunta.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';

Future<void> _abrir(
  WidgetTester tester, {
  required SugerenciaIA sugerencia,
  String? elementoIdInicial = 'e1',
  String? registroIdInicial,
}) async {
  tester.view.physicalSize = const Size(800 * 3, 3000 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: RevisionDocumentoScreen(
        casaId: 'c1',
        paginas: const [],
        sugerencia: sugerencia,
        elementos: const [(id: 'e1', nombre: 'Caldera')],
        elementoIdInicial: elementoIdInicial,
        registroIdInicial: registroIdInicial,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final _pregunta = find.byKey(const ValueKey('documento-ya-pagada'));

void main() {
  testWidgets('factura con importe que crea evento: pregunta, y sí por defecto', (
    tester,
  ) async {
    await _abrir(
      tester,
      sugerencia: const SugerenciaIA(tipo: TipoDocumento.factura, importe: 120),
    );
    expect(_pregunta, findsOneWidget);
    expect(tester.widget<SwitchListTile>(_pregunta).value, isTrue);
    expect(find.text('¿Ya está pagada?'), findsOneWidget);
  });

  testWidgets('sin importe no pregunta', (tester) async {
    await _abrir(
      tester,
      sugerencia: const SugerenciaIA(tipo: TipoDocumento.factura),
    );
    expect(_pregunta, findsNothing);
  });

  testWidgets('un manual o una garantía no preguntan', (tester) async {
    await _abrir(
      tester,
      sugerencia: const SugerenciaIA(tipo: TipoDocumento.garantia, importe: 50),
    );
    expect(_pregunta, findsNothing);
  });

  testWidgets('documento de un evento que ya existe: no pregunta', (
    tester,
  ) async {
    await _abrir(
      tester,
      sugerencia: const SugerenciaIA(tipo: TipoDocumento.factura, importe: 120),
      registroIdInicial: 'r1',
    );
    expect(_pregunta, findsNothing);
  });

  testWidgets('se puede decir que no: quedará pendiente de pago', (
    tester,
  ) async {
    await _abrir(
      tester,
      sugerencia: const SugerenciaIA(tipo: TipoDocumento.factura, importe: 120),
    );
    await tester.tap(_pregunta);
    await tester.pumpAndSettle();
    expect(find.text('Quedará pendiente de pago.'), findsOneWidget);
  });
}
