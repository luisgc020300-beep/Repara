// packages/repara_ui/test/aceptacion_legal_gate_test.dart
//
// Aceptación de Términos/Privacidad (feat/legal-nativo, diciembre 2026):
// casilla sin marcar por defecto, enlaces al texto nativo y pantalla
// bloqueante para cuentas sin la versión vigente.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/aceptacion_legal.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/legal/aceptacion_legal_gate.dart';
import 'package:repara_ui/legal/casilla_aceptacion_legal.dart';
import 'package:repara_ui/legal/documento_legal_screen.dart';

Widget _app(Widget home) => MaterialApp(theme: buildReparaLightTheme(), home: home);

void main() {
  tearDown(() {
    AceptacionLegalService.aceptadaAlRegistrarse = null;
    AceptacionLegalService.nombrePendienteDeGoogle = null;
  });

  group('CasillaAceptacionLegal', () {
    testWidgets('muestra el texto exacto y abre cada documento', (tester) async {
      await tester.pumpWidget(
        _app(Scaffold(body: CasillaAceptacionLegal(valor: false, onChanged: (_) {}))),
      );
      expect(
        find.text(
          'He leído y acepto los Términos de uso y he leído la Política de privacidad.',
        ),
        findsOneWidget,
      );

      await tester.tapOnText(find.textRange.ofSubstring('Términos de uso'));
      await tester.pumpAndSettle();
      expect(find.byType(DocumentoLegalScreen), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Términos de uso'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tapOnText(find.textRange.ofSubstring('Política de privacidad'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Política de privacidad'), findsOneWidget);
    });

    testWidgets('tocar la casilla la marca', (tester) async {
      bool? recibido;
      await tester.pumpWidget(
        _app(Scaffold(body: CasillaAceptacionLegal(valor: false, onChanged: (v) => recibido = v))),
      );
      await tester.tap(find.byKey(const Key('casillaAceptacionLegal')));
      expect(recibido, isTrue);
    });
  });

  group('AceptacionLegalGate', () {
    testWidgets('aceptada: muestra la app directamente', (tester) async {
      await tester.pumpWidget(
        _app(
          AceptacionLegalGate(
            app: AppRepara.hogar,
            estado: Stream.value(EstadoAceptacionLegal.aceptada),
            child: const Text('APP'),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('APP'), findsOneWidget);
      expect(find.byType(AceptarTextosLegalesScreen), findsNothing);
    });

    testWidgets('cargando: ni la app ni la pantalla de aceptación', (tester) async {
      await tester.pumpWidget(
        _app(
          AceptacionLegalGate(
            app: AppRepara.hogar,
            estado: Stream.value(EstadoAceptacionLegal.cargando),
            child: const Text('APP'),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('APP'), findsNothing);
      expect(find.byType(AceptarTextosLegalesScreen), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('pendiente: bloquea; sin marcar no deja continuar; al aceptar entra', (
      tester,
    ) async {
      final estado = StreamController<EstadoAceptacionLegal>();
      addTearDown(estado.close);
      final aceptadas = <AppRepara>[];
      await tester.pumpWidget(
        _app(
          AceptacionLegalGate(
            app: AppRepara.pro,
            estado: estado.stream,
            aceptar: (app) async {
              aceptadas.add(app);
              estado.add(EstadoAceptacionLegal.aceptada);
            },
            child: const Text('APP'),
          ),
        ),
      );
      estado.add(EstadoAceptacionLegal.pendiente);
      await tester.pump();

      expect(find.byType(AceptarTextosLegalesScreen), findsOneWidget);
      expect(find.text('APP'), findsNothing);
      final casilla = tester.widget<Checkbox>(find.byKey(const Key('casillaAceptacionLegal')));
      expect(casilla.value, isFalse);

      await tester.tap(find.text('Continuar'));
      await tester.pump();
      expect(find.text(kErrorAceptacionLegal), findsOneWidget);
      expect(aceptadas, isEmpty);
      expect(find.text('APP'), findsNothing);

      await tester.tap(find.byKey(const Key('casillaAceptacionLegal')));
      await tester.pump();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();

      expect(aceptadas, [AppRepara.pro]);
      expect(find.text('APP'), findsOneWidget);
      expect(find.byType(AceptarTextosLegalesScreen), findsNothing);
    });

    testWidgets('pendiente: «Cerrar sesión» es la otra única salida', (tester) async {
      var cerradas = 0;
      await tester.pumpWidget(
        _app(
          AceptacionLegalGate(
            app: AppRepara.hogar,
            estado: Stream.value(EstadoAceptacionLegal.pendiente),
            aceptar: (_) async => fail('no debe aceptar'),
            cerrarSesion: () async => cerradas++,
            child: const Text('APP'),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Cerrar sesión'));
      await tester.pump();
      expect(cerradas, 1);
    });

    testWidgets('casilla marcada al registrarse: guarda la aceptación sin preguntar', (
      tester,
    ) async {
      AceptacionLegalService.aceptadaAlRegistrarse = AppRepara.hogar;
      final aceptadas = <AppRepara>[];
      await tester.pumpWidget(
        _app(
          AceptacionLegalGate(
            app: AppRepara.hogar,
            estado: const Stream.empty(),
            aceptar: (app) async => aceptadas.add(app),
            child: const Text('APP'),
          ),
        ),
      );
      await tester.pump();
      expect(aceptadas, [AppRepara.hogar]);
      expect(AceptacionLegalService.aceptadaAlRegistrarse, isNull);
      expect(find.byType(AceptarTextosLegalesScreen), findsNothing);
    });

    testWidgets('error al guardar: se queda bloqueada y lo dice', (tester) async {
      await tester.pumpWidget(
        _app(
          AceptacionLegalGate(
            app: AppRepara.hogar,
            estado: Stream.value(EstadoAceptacionLegal.pendiente),
            aceptar: (_) async => throw Exception('sin red'),
            child: const Text('APP'),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('casillaAceptacionLegal')));
      await tester.pump();
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      expect(
        find.text('No se pudo guardar. Revisa tu conexión e inténtalo de nuevo.'),
        findsOneWidget,
      );
      expect(find.text('APP'), findsNothing);
    });
  });
}
