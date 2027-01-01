// packages/repara_ui/test/pago_detail_screen_test.dart
//
// crear()/actualizar() de PagoService pasan por una Cloud Function real
// (FirebaseFunctions.instanceFor(...)), que no se puede invocar sin el
// emulador de Firebase -- mismo criterio de honestidad que el resto de la
// suite (ver registro_simple_pagos_test.dart en la app). Aquí se comprueba
// lo que sí se puede probar sin red: validación, el tope de presupuesto
// (que lee Firestore directamente vía PagoService.totalPagado, antes de
// llegar a la Cloud Function), la UI editable/solo lectura, y la capacidad
// inyectada para el comprobante.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/importe_entrada.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_ui/miniatura_documento.dart';
import 'package:repara_ui/pago_detail_screen.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _FakeUrlLauncherPlatform extends UrlLauncherPlatform {
  String? ultimaUrlLanzada;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    ultimaUrlLanzada = url;
    return true;
  }
}

const _casaId = 'c1';
const _elementoId = 'e1';
const _registroId = 'r1';

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  tearDown(() => PagoService.debugFirestoreOverride = null);

  Widget envolver(Widget child) => MaterialApp(
    theme: buildReparaLightTheme(),
    home: child,
  );

  testWidgets('importe vacío o inválido muestra un error y no intenta guardar', (
    tester,
  ) async {
    await tester.pumpWidget(
      envolver(
        const PagoDetailScreen(
          casaId: _casaId,
          elementoId: _elementoId,
          registroId: _registroId,
          registroTitulo: 'Caldera',
          presupuesto: null,
          editable: true,
        ),
      ),
    );
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(find.text('Introduce un importe válido.'), findsOneWidget);
  });

  testWidgets('B-03: «1.200» son 1.200 € y se enseña antes de guardar', (
    tester,
  ) async {
    PagoService.debugFirestoreOverride = FakeFirebaseFirestore();
    await tester.pumpWidget(
      envolver(
        const PagoDetailScreen(
          casaId: _casaId,
          elementoId: _elementoId,
          registroId: _registroId,
          registroTitulo: 'Caldera',
          presupuesto: 1000,
          editable: true,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, '1.200');
    await tester.pump();
    expect(find.text('Se guardará: 1.200,00 €'), findsOneWidget);

    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    // Antes se leía 1,20 € y pasaba el tope sin avisar.
    expect(
      find.textContaining('Como mucho puedes registrar 1.000,00 €'),
      findsOneWidget,
    );
  });

  testWidgets('B-03: un importe que no se entiende da error, no otro valor', (
    tester,
  ) async {
    await tester.pumpWidget(
      envolver(
        const PagoDetailScreen(
          casaId: _casaId,
          elementoId: _elementoId,
          registroId: _registroId,
          registroTitulo: 'Caldera',
          presupuesto: null,
          editable: true,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, '1.20.0');
    await tester.pump();
    expect(find.textContaining('Se guardará'), findsNothing);
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text(kErrorImporteNoSeEntiende), findsOneWidget);
  });

  testWidgets(
    'un importe que supera el presupuesto restante muestra el tope disponible',
    (tester) async {
      final db = FakeFirebaseFirestore();
      await db
          .collection('casas')
          .doc(_casaId)
          .collection('elementos')
          .doc(_elementoId)
          .collection('registros')
          .doc(_registroId)
          .collection('pagos')
          .add({
            'fecha': Timestamp.fromDate(DateTime(2026, 10, 1)),
            'importe': 700,
          });
      PagoService.debugFirestoreOverride = db;

      await tester.pumpWidget(
        envolver(
          const PagoDetailScreen(
            casaId: _casaId,
            elementoId: _elementoId,
            registroId: _registroId,
            registroTitulo: 'Caldera',
            presupuesto: 1000,
            editable: true,
          ),
        ),
      );
      await tester.enterText(find.byType(TextField).first, '500');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Como mucho puedes registrar 300,00 €'),
        findsOneWidget,
      );
    },
  );

  testWidgets('no editable: sin campos de texto ni botón de guardar/eliminar', (
    tester,
  ) async {
    await tester.pumpWidget(
      envolver(
        PagoDetailScreen(
          casaId: _casaId,
          elementoId: _elementoId,
          registroId: _registroId,
          registroTitulo: 'Caldera',
          presupuesto: null,
          editable: false,
          pago: Pago(id: 'pago000001', fecha: DateTime(2026, 10, 1), importe: 120),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    expect(find.text('Guardar'), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(find.text('120,00 €'), findsOneWidget);
  });

  testWidgets(
    'editable con un pago existente muestra el botón de eliminar',
    (tester) async {
      await tester.pumpWidget(
        envolver(
          PagoDetailScreen(
            casaId: _casaId,
            elementoId: _elementoId,
            registroId: _registroId,
            registroTitulo: 'Caldera',
            presupuesto: null,
            editable: true,
            pago: Pago(id: 'pago000001', fecha: DateTime(2026, 10, 1), importe: 120),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    },
  );

  testWidgets(
    'con un comprobante y sin verificarAcceso, abre el documento directamente',
    (tester) async {
      final fake = _FakeUrlLauncherPlatform();
      UrlLauncherPlatform.instance = fake;
      await tester.pumpWidget(
        envolver(
          PagoDetailScreen(
            casaId: _casaId,
            elementoId: _elementoId,
            registroId: _registroId,
            registroTitulo: 'Caldera',
            presupuesto: null,
            editable: false,
            pago: Pago(
              id: 'pago000001',
              fecha: DateTime(2026, 10, 1),
              importe: 120,
              comprobante: 'https://example.com/recibo.pdf',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MiniaturaDocumento), findsOneWidget);
      // scrollUntilVisible para en cuanto el widget EXISTE en el árbol, no
      // necesariamente dentro del viewport visible todavía -- un segundo
      // arrastre de sobra lo deja ya tocable de verdad (mismo patrón que
      // registro_simple_pagos_test.dart en la app).
      await tester.scrollUntilVisible(
        find.byType(MiniaturaDocumento),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MiniaturaDocumento));
      await tester.pumpAndSettle();

      expect(fake.ultimaUrlLanzada, 'https://example.com/recibo.pdf');
    },
  );

  testWidgets(
    'con un comprobante y verificarAcceso que deniega, no llega a abrir nada',
    (tester) async {
      final fake = _FakeUrlLauncherPlatform();
      UrlLauncherPlatform.instance = fake;
      var verificado = false;
      await tester.pumpWidget(
        envolver(
          PagoDetailScreen(
            casaId: _casaId,
            elementoId: _elementoId,
            registroId: _registroId,
            registroTitulo: 'Caldera',
            presupuesto: null,
            editable: false,
            pago: Pago(
              id: 'pago000001',
              fecha: DateTime(2026, 10, 1),
              importe: 120,
              comprobante: 'https://example.com/recibo.pdf',
            ),
            verificarAcceso: (_) async {
              verificado = true;
              return false;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byType(MiniaturaDocumento),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MiniaturaDocumento));
      await tester.pumpAndSettle();

      expect(verificado, isTrue);
      expect(fake.ultimaUrlLanzada, isNull);
    },
  );

  // Revisión de usabilidad (2026-12-30): el recibo se lee desde quien
  // mira -- el propietario paga, el profesional recibe.
  group('etiqueta del importe', () {
    Future<void> montar(
      WidgetTester tester, {
      required bool editable,
      bool? vistaPagador,
    }) => tester.pumpWidget(
      envolver(
        PagoDetailScreen(
          casaId: _casaId,
          elementoId: _elementoId,
          registroId: _registroId,
          registroTitulo: 'Caldera',
          presupuesto: null,
          editable: editable,
          vistaPagador: vistaPagador,
          pago: Pago(id: 'pago000001', fecha: DateTime(2026, 10, 1), importe: 120),
        ),
      ),
    );

    testWidgets('quien paga (Hogar, editable) lee «CANTIDAD PAGADA»', (
      tester,
    ) async {
      await montar(tester, editable: true);
      await tester.pumpAndSettle();
      expect(find.text(textoCantidadPagada), findsOneWidget);
      expect(find.text(textoCantidadRecibida), findsNothing);
    });

    testWidgets('Hogar en solo lectura también: «CANTIDAD PAGADA»', (
      tester,
    ) async {
      await montar(tester, editable: false, vistaPagador: true);
      await tester.pumpAndSettle();
      expect(find.text(textoCantidadPagada), findsOneWidget);
    });

    testWidgets('quien cobra (Pro, solo lectura) lee «CANTIDAD RECIBIDA»', (
      tester,
    ) async {
      await montar(tester, editable: false);
      await tester.pumpAndSettle();
      expect(find.text(textoCantidadRecibida), findsOneWidget);
      expect(find.text(textoCantidadPagada), findsNothing);
    });
  });
}
