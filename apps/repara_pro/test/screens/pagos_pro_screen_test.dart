// Pagos de Pro (diseño 2026-12-22, sección 2.3): total arriba, filtro de
// periodo, vista Pendiente con «pendiente / total».
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_pro/screens/pagos_pro_screen.dart';

import '../helpers/trabajos_pro_fake.dart';

String _texto(WidgetTester tester, Finder f) {
  final textos = tester
      .widgetList<Text>(find.descendant(of: f, matching: find.byType(Text)))
      .map((t) => t.data ?? '')
      .join(' | ');
  return textos;
}

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  tearDown(limpiarOverridesPro);

  Future<void> montar(WidgetTester tester, {bool pendiente = false}) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: PagosProScreen(pendiente: pendiente),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Cobrado: total de todos los pagos y cada pago con su referencia', (
    tester,
  ) async {
    aplicarOverridesPro(await crearTrabajosPro(sufijo: 'a'));
    await montar(tester);

    final total = find.byKey(const ValueKey('pagos-total'));
    expect(_texto(tester, total), contains('150,00 €'));
    expect(_texto(tester, total), contains('Según lo apuntado por tus clientes'));
    final fila = find.byKey(const ValueKey('pagos-pago-pg-oct'));
    expect(fila, findsOneWidget);
    expect(_texto(tester, fila), contains('Pago 2'));
    expect(_texto(tester, fila), contains('T-7K3F · Caldera'));
    expect(_texto(tester, fila), contains('Apuntado por el cliente · Bizum'));
    expect(find.byKey(const ValueKey('pagos-pago-pg-mar')), findsOneWidget);
  });

  testWidgets('el periodo filtra los pagos y el total; Quitar filtros vuelve', (
    tester,
  ) async {
    aplicarOverridesPro(await crearTrabajosPro(sufijo: 'b'));
    await montar(tester);

    await tester.tap(find.byKey(const ValueKey('pagos-filtro-periodo')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Este mes'));
    await tester.pumpAndSettle();

    // Los pagos de prueba son de marzo y octubre de 2026.
    expect(find.text('Ningún pago con estos filtros.'), findsOneWidget);
    expect(
      _texto(tester, find.byKey(const ValueKey('pagos-total'))),
      contains('0,00 €'),
    );

    await tester.tap(find.byKey(const ValueKey('pagos-limpiar')));
    await tester.pumpAndSettle();
    expect(
      _texto(tester, find.byKey(const ValueKey('pagos-total'))),
      contains('150,00 €'),
    );
  });

  testWidgets('avanzados: el método de pago y el importe filtran los pagos', (
    tester,
  ) async {
    aplicarOverridesPro(await crearTrabajosPro(sufijo: 'e'));
    await montar(tester);

    await tester.tap(find.byKey(const ValueKey('filtros-avanzados')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('filtro-importe-min')),
      '60',
    );
    await tester.tap(find.byKey(const ValueKey('filtros-aplicar')));
    await tester.pumpAndSettle();

    // Solo queda el pago de 100 € (el de 50 € no llega al mínimo).
    expect(find.byKey(const ValueKey('pagos-pago-pg-mar')), findsOneWidget);
    expect(find.byKey(const ValueKey('pagos-pago-pg-oct')), findsNothing);
    expect(
      _texto(tester, find.byKey(const ValueKey('pagos-total'))),
      contains('100,00 €'),
    );
  });

  testWidgets('un filtro elegido se lee: nombre y valor, sin pastilla oscura', (
    tester,
  ) async {
    aplicarOverridesPro(await crearTrabajosPro(sufijo: 'f'));
    await montar(tester);
    await tester.tap(find.byKey(const ValueKey('pagos-filtro-cliente')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Casa Pérez').last);
    await tester.pumpAndSettle();
    final boton = find.byKey(const ValueKey('pagos-filtro-cliente'));
    expect(_texto(tester, boton), contains('Cliente | Casa Pérez'));
  });

  testWidgets('elegir un trabajo rellena el cliente; Trabajo solo ofrece '
      'los del cliente', (tester) async {
    aplicarOverridesPro(await crearTrabajosPro(sufijo: 'enc'));
    await montar(tester);
    // Primero el trabajo: el cliente se rellena (sin nombre de cliente: el
    // trabajo no viene de un cliente privado vinculado).
    await tester.tap(find.byKey(const ValueKey('pagos-filtro-trabajo')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('T-7K3F · Caldera').last);
    await tester.pumpAndSettle();
    expect(
      _texto(tester, find.byKey(const ValueKey('pagos-filtro-cliente'))),
      contains('Sin nombre de cliente'),
    );
    // Con la vivienda Casa Ruiz elegida, Caldera (Casa Pérez) se limpia y
    // Trabajo solo ofrece Baño.
    await tester.tap(find.byKey(const ValueKey('pagos-filtro-cliente')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Casa Ruiz').last);
    await tester.pumpAndSettle();
    final trabajo = find.byKey(const ValueKey('pagos-filtro-trabajo'));
    expect(_texto(tester, trabajo), isNot(contains('Caldera')));
    await tester.tap(trabajo);
    await tester.pumpAndSettle();
    expect(find.text('T-9QD2 · Baño'), findsOneWidget);
    expect(find.text('T-7K3F · Caldera'), findsNothing);
  });

  testWidgets('Pendiente: trabajos con saldo, sin filtro de periodo', (
    tester,
  ) async {
    aplicarOverridesPro(await crearTrabajosPro(sufijo: 'c'));
    await montar(tester, pendiente: true);

    expect(find.byKey(const ValueKey('pagos-filtro-periodo')), findsNothing);
    final fila = find.byKey(const ValueKey('pagos-pendiente-reg-calderac-7k3f'));
    expect(fila, findsOneWidget);
    expect(_texto(tester, fila), contains('92,00 €'));
    expect(_texto(tester, fila), contains('de 242,00 €'));
    // El Baño no tiene presupuesto aceptado: no debe nada todavía.
    expect(
      find.byKey(const ValueKey('pagos-pendiente-reg-banoc-9qd2')),
      findsNothing,
    );
  });

  testWidgets('sin pagos, el vacío explica quién los apunta', (tester) async {
    final db = await crearTrabajosPro(sufijo: 'd');
    await db.collection('users').doc(uidPro).set({'registrosProRefs': []});
    aplicarOverridesPro(db);
    await montar(tester);
    expect(
      find.text(
        'Aún no hay pagos apuntados. Los apunta tu cliente desde Repara Hogar.',
      ),
      findsOneWidget,
    );
  });
}
