// Inicio de Hogar (CEO, 2026-12-29): tarjeta azul marino «Código de un
// profesional» al final de «Tus accesos rápidos» y el enlace «Ver todos ›».
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
    expect(find.text('Código de profesional'), findsOneWidget);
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

  void expectUnaLinea(WidgetTester tester, String texto) {
    final p = tester.renderObject<RenderParagraph>(find.text(texto));
    final unaLinea = TextPainter(
      text: p.text,
      textDirection: TextDirection.ltr,
      textScaler: p.textScaler,
      maxLines: 1,
    )..layout();
    expect(p.size.height, closeTo(unaLinea.height, 0.5), reason: texto);
    unaLinea.dispose();
  }

  for (final escala in [1.0, 1.3]) {
    testWidgets(
      'código de profesional a 375 pt y texto ×$escala: título en una línea '
      'sin cortar y ayuda en hasta dos',
      (tester) async {
        await _montar(
          tester,
          TarjetaCodigoProfesional(onTap: () {}),
          escala: escala,
        );
        expect(tester.takeException(), isNull);
        final titulo = tester.renderObject<RenderParagraph>(
          find.byKey(const ValueKey('inicio-codigo-titulo')),
        );
        expect(titulo.didExceedMaxLines, isFalse);
        expectUnaLinea(tester, 'Código de profesional');
        final ayuda = tester.renderObject<RenderParagraph>(
          find.text('¿Te ha mandado uno por WhatsApp? Escríbelo aquí'),
        );
        final unaLinea = TextPainter(
          text: ayuda.text,
          textDirection: TextDirection.ltr,
          textScaler: ayuda.textScaler,
          maxLines: 1,
        )..layout();
        expect(ayuda.size.height, lessThanOrEqualTo(unaLinea.height * 2 + 1));
        unaLinea.dispose();
      },
    );
  }

  for (final (ancho, escala) in [(320.0, 1.0), (320.0, 1.3), (375.0, 1.3)]) {
    testWidgets(
      'las 4 tarjetas caben a $ancho pt con texto ×$escala: sin desbordes, '
      'nombres en una línea y contadores dentro',
      (tester) async {
        tester.view.physicalSize = Size(ancho * 3, 812 * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        TarjetaResumenInicio tarjeta(String etiqueta, int n, int fondo) =>
            TarjetaResumenInicio(
              key: ValueKey('tarjeta-$etiqueta'),
              icon: Icons.build_outlined,
              numero: n,
              etiqueta: etiqueta,
              destacado: n > 0,
              fondo: fondo,
              onTap: () {},
            );
        await tester.pumpWidget(
          MaterialApp(
            theme: buildReparaLightTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(escala)),
              child: child!,
            ),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: FilaTarjetasResumen(
                  tarjetas: [
                    tarjeta('Garantías', 3, 1),
                    tarjeta('Revisiones', 7, 2),
                    tarjeta('En curso', 14, 3),
                    tarjeta('Citas', 0, 4),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        final anchoDisponible = ancho - 32;
        for (final e in ['Garantías', 'Revisiones', 'En curso', 'Citas']) {
          final caja = tester.getRect(find.byKey(ValueKey('tarjeta-$e')));
          // Caben las cuatro, cuadradas, dentro del ancho.
          expect(caja.width, closeTo((anchoDisponible - 30) / 4, 0.5));
          expect(caja.height, closeTo(caja.width, 0.5));
          expect(caja.right, lessThanOrEqualTo(ancho - 16 + 0.5));
          expectUnaLinea(tester, e);
        }
        for (final (e, n) in [('Garantías', '3'), ('Revisiones', '7'), ('En curso', '14')]) {
          final caja = tester.getRect(find.byKey(ValueKey('tarjeta-$e')));
          final contador = tester.getRect(
            find.descendant(
              of: find.byKey(ValueKey('tarjeta-$e')),
              matching: find.text(n),
            ),
          );
          expect(caja.contains(contador.topLeft), isTrue, reason: e);
          expect(caja.contains(contador.bottomRight), isTrue, reason: e);
        }
      },
    );
  }
}
