// packages/repara_ui/test/terminar_trabajo_sheet_test.dart
//
// Hoja «Terminar trabajo» de Pro (CEO, 2026-12-10): botones rápidos,
// pre-relleno de la IA con su etiqueta, sin valores inventados por defecto y
// nada se finaliza hasta pulsar «Confirmar y finalizar». El guardado real
// (subida + Cloud Function) se sustituye por un callback que registra lo
// que recibe.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/finalizacion_pro.dart';
import 'package:repara_ui/terminar_trabajo_sheet.dart';

final _hoy = DateTime(2026, 12, 10);

class _Llamadas {
  final List<DatosTerminarTrabajo> datos = [];
  Future<void> onConfirmar(DatosTerminarTrabajo d) async => datos.add(d);
}

Future<void> _abrir(
  WidgetTester tester,
  _Llamadas llamadas, {
  SugerenciaFinalizacion? sugerencia,
}) async {
  await tester.binding.setSurfaceSize(const Size(800, 2000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  // La hoja va en una ruta empujada (como en la app, donde es un modal):
  // así «Confirmar» y «Cancelar» pueden cerrarla con Navigator.pop.
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    body: TerminarTrabajoSheet(
                      tituloTrabajo: 'Cambio de grifo',
                      sugerencia: sugerencia,
                      onConfirmar: llamadas.onConfirmar,
                      hoy: _hoy,
                    ),
                  ),
                ),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

bool _seleccionado(WidgetTester tester, String key) =>
    tester.widget<ChoiceChip>(find.byKey(ValueKey(key))).selected;

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  tearDown(() => TerminarTrabajoSheetDebug.debugElegirFoto = null);

  testWidgets('muestra los botones rápidos y el aviso de que Repara no emite la garantía', (tester) async {
    await _abrir(tester, _Llamadas());
    for (final t in ['Sin garantía', '6 meses', '1 año', '2 años', '3 años', 'Ninguna', '12 meses']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.text('Otra (meses)'), findsNWidgets(2));
    expect(find.text(textoGarantiaDeclarada), findsOneWidget);
    expect(find.text(textoConfirmarFinalizar), findsOneWidget);
  });

  testWidgets('sin tocar nada: sin garantía, sin revisión, y no se finaliza hasta confirmar', (tester) async {
    final llamadas = _Llamadas();
    await _abrir(tester, llamadas);
    expect(_seleccionado(tester, 'garantia-0'), isTrue);
    expect(_seleccionado(tester, 'revision-0'), isTrue);
    expect(find.byKey(const ValueKey('garantia-alcance')), findsNothing);
    expect(find.text(textoLeidoDelPresupuesto), findsNothing);
    expect(llamadas.datos, isEmpty);

    await tester.tap(find.byKey(const ValueKey('terminar-confirmar')));
    await tester.pumpAndSettle();
    expect(llamadas.datos, hasLength(1));
    // Confirmado: la hoja se cierra.
    expect(find.text(textoTituloTerminarTrabajo), findsNothing);
    final d = llamadas.datos.single;
    expect(d.garantiaMeses, 0);
    expect(d.revisionMeses, 0);
    expect(d.garantiaAlcance, isNull);
    expect(d.fotos, isEmpty);
    expect(d.desde, _hoy);
  });

  testWidgets('botón rápido de garantía: muestra «Sobre qué» con el título del trabajo', (tester) async {
    final llamadas = _Llamadas();
    await _abrir(tester, llamadas);
    await tester.tap(find.byKey(const ValueKey('garantia-24')));
    await tester.pumpAndSettle();
    expect(_seleccionado(tester, 'garantia-24'), isTrue);
    expect(_seleccionado(tester, 'garantia-0'), isFalse);
    final alcance = tester.widget<TextField>(find.byKey(const ValueKey('garantia-alcance')));
    expect(alcance.controller!.text, 'Cambio de grifo');
    expect(find.byKey(const ValueKey('garantia-desde')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('revision-12')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('terminar-confirmar')));
    await tester.pumpAndSettle();
    final d = llamadas.datos.single;
    expect(d.garantiaMeses, 24);
    expect(d.garantiaAlcance, 'Cambio de grifo');
    expect(d.revisionMeses, 12);
  });

  testWidgets('«Otra (meses)» valida 1-120 y no finaliza con un valor inválido', (tester) async {
    final llamadas = _Llamadas();
    await _abrir(tester, llamadas);
    await tester.tap(find.byKey(const ValueKey('garantia-otra')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('garantia-otra-campo')), '500');
    await tester.tap(find.byKey(const ValueKey('terminar-confirmar')));
    await tester.pumpAndSettle();
    expect(llamadas.datos, isEmpty);
    expect(find.textContaining('entre 1 y 120'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('garantia-otra-campo')), '18');
    await tester.tap(find.byKey(const ValueKey('terminar-confirmar')));
    await tester.pumpAndSettle();
    expect(llamadas.datos.single.garantiaMeses, 18);
  });

  testWidgets('pre-relleno de la IA: pre-selecciona y lo etiqueta; al tocar, la etiqueta se va', (tester) async {
    final llamadas = _Llamadas();
    await _abrir(
      tester,
      llamadas,
      sugerencia: const SugerenciaFinalizacion(garantiaMeses: 12, revisionMeses: 6),
    );
    expect(_seleccionado(tester, 'garantia-12'), isTrue);
    expect(_seleccionado(tester, 'revision-6'), isTrue);
    expect(find.text(textoLeidoDelPresupuesto), findsNWidgets(2));
    // Pre-seleccionar no es guardar.
    expect(llamadas.datos, isEmpty);

    await tester.tap(find.byKey(const ValueKey('revision-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('revision-ia')), findsNothing);
    expect(find.byKey(const ValueKey('garantia-ia')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('terminar-confirmar')));
    await tester.pumpAndSettle();
    expect(llamadas.datos.single.garantiaMeses, 12);
    expect(llamadas.datos.single.revisionMeses, 0);
  });

  testWidgets('una sugerencia fuera de los botones rápidos va a «Otra (meses)»', (tester) async {
    await _abrir(tester, _Llamadas(), sugerencia: const SugerenciaFinalizacion(garantiaMeses: 18));
    expect(_seleccionado(tester, 'garantia-otra'), isTrue);
    final campo = tester.widget<TextField>(find.byKey(const ValueKey('garantia-otra-campo')));
    expect(campo.controller!.text, '18');
  });

  testWidgets('fotos: como mucho 3 y se mandan al confirmar', (tester) async {
    final llamadas = _Llamadas();
    var n = 0;
    TerminarTrabajoSheetDebug.debugElegirFoto = (_) async => File('/tmp/fin_${n++}.jpg');
    await _abrir(tester, llamadas);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const ValueKey('terminar-anadir-foto')));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const ValueKey('terminar-anadir-foto')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('terminar-confirmar')));
    await tester.pumpAndSettle();
    expect(llamadas.datos.single.fotos, hasLength(3));
  });

  testWidgets('avisa de que las fotos del final también van a Documentos', (tester) async {
    await _abrir(tester, _Llamadas());
    expect(find.textContaining(textoFotosFinEnDocumentos), findsOneWidget);
    expect(find.text('Opcional, hasta 3. $textoFotosFinEnDocumentos'), findsOneWidget);
  });

  testWidgets('Cancelar no finaliza', (tester) async {
    final llamadas = _Llamadas();
    await _abrir(tester, llamadas);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(llamadas.datos, isEmpty);
    expect(find.text(textoTituloTerminarTrabajo), findsNothing);
  });
}
