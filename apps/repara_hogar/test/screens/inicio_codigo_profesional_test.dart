// Inicio de Hogar (CEO, 2026-12-29): tarjeta azul marino «Código de un
// profesional» al final de «Tus accesos rápidos» y el enlace «Ver todos ›».
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_hogar/screens/home_tab.dart';

Future<void> _montar(
  WidgetTester tester,
  Widget hijo, {
  ThemeData? tema,
  double escala = 1,
}) async {
  tester.view.physicalSize = const Size(375 * 3, 812 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: tema ?? buildReparaLightTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(escala)),
        child: child!,
      ),
      home: Scaffold(
        body: Padding(padding: const EdgeInsets.all(16), child: hijo),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  test('el enlace de los accesos rápidos dice «Ver todos ›»', () {
    expect(textoVerTodosAccesos, 'Ver todos ›');
  });

  testWidgets('código de un profesional: título, ayuda, «Introducir» y toque', (
    tester,
  ) async {
    var toques = 0;
    await _montar(tester, TarjetaCodigoProfesional(onTap: () => toques++));
    expect(find.text('Código de un profesional'), findsOneWidget);
    expect(
      find.text('¿Te ha mandado uno por WhatsApp? Escríbelo aquí'),
      findsOneWidget,
    );
    expect(find.text('Introducir'), findsOneWidget);
    expect(find.byIcon(Icons.vpn_key_outlined), findsOneWidget);
    await tester.tap(find.byType(TarjetaCodigoProfesional));
    expect(toques, 1);
  });

  for (final oscuro in [false, true]) {
    testWidgets(
      'código de un profesional a 375 pt y texto ×1,3 '
      '(${oscuro ? 'oscuro' : 'claro'}): sin desbordes y la pastilla entera',
      (tester) async {
        await _montar(
          tester,
          TarjetaCodigoProfesional(onTap: () {}),
          tema: oscuro ? buildReparaDarkTheme() : buildReparaLightTheme(),
          escala: 1.3,
        );
        expect(tester.takeException(), isNull);
        // La pastilla no se encoge: mide lo que necesita su texto.
        final pastilla = tester.getSize(
          find.byKey(const ValueKey('inicio-codigo-introducir')),
        );
        final texto = tester.getSize(find.text('Introducir'));
        expect(pastilla.width, greaterThan(texto.width));
      },
    );
  }
}
