// Barra de filtros común de Pro (rediseño del CEO, 2026-12-22).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/barra_filtros.dart';
import 'package:repara_ui/filtros_lista.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));

  test('importe: coma decimal y punto de miles, o punto decimal', () {
    expect(leerImporteFiltro('1.234,50'), 1234.5);
    expect(leerImporteFiltro('12.5'), 12.5);
    expect(leerImporteFiltro('80 €'), 80);
    expect(leerImporteFiltro(''), isNull);
  });

  test('avanzados: importe y fechas (hasta incluido)', () {
    final f = FiltrosAvanzados(
      importeMin: 50,
      importeMax: 200,
      desde: DateTime(2026, 10, 1),
      hasta: DateTime(2026, 10, 31),
    );
    expect(f.aceptaImporte(50), isTrue);
    expect(f.aceptaImporte(201), isFalse);
    expect(f.aceptaImporte(null), isFalse);
    expect(f.aceptaFecha(DateTime(2026, 10, 31, 23, 59)), isTrue);
    expect(f.aceptaFecha(DateTime(2026, 11, 1)), isFalse);
    expect(f.aceptaFecha(DateTime(2026, 9, 30, 23)), isFalse);
    expect(FiltrosAvanzados.vacio.aceptaFecha(null), isTrue);
    expect(f.cuantos, 2);
  });

  for (final (nombre, tema, paleta) in [
    ('claro', buildReparaLightTheme(), ReparaColors.light),
    ('oscuro', buildReparaDarkTheme(), ReparaColors.dark),
  ]) {
    testWidgets('filtro activo: valor debajo, texto ink legible ($nombre)', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: tema,
          home: Scaffold(
            body: BotonFiltro(
              icono: Icons.person_outline,
              etiqueta: 'Cliente',
              valor: 'Casa Pérez',
              onTap: () {},
            ),
          ),
        ),
      );
      final valor = tester.widget<Text>(find.text('Casa Pérez'));
      final etiqueta = tester.widget<Text>(find.text('Cliente'));
      expect(valor.style?.color, paleta.ink);
      expect(etiqueta.style?.color, paleta.ink);
    });
  }

  testWidgets('el panel avanzado solo aplica al pulsar «Aplicar filtros»', (
    tester,
  ) async {
    FiltrosAvanzados? aplicado;
    var limpiado = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: BarraFiltros(
              filtros: [
                BotonFiltro(
                  icono: Icons.person_outline,
                  etiqueta: 'Cliente',
                  onTap: () {},
                ),
              ],
              hayFiltros: true,
              onLimpiar: () => limpiado = true,
              avanzados: const ConfigFiltrosAvanzados(
                estados: [OpcionFiltro('cobrado', 'Cobrado')],
                conImporte: true,
                conFechas: true,
              ),
              onAvanzados: (f) => aplicado = f,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('filtros-avanzados')));
    await tester.pumpAndSettle();
    expect(find.text('Filtros avanzados'), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey('filtro-importe-min')),
      '100',
    );
    await tester.tap(find.text('Cobrado'));
    await tester.pumpAndSettle();
    expect(aplicado, isNull);
    await tester.tap(find.byKey(const ValueKey('filtros-aplicar')));
    await tester.pumpAndSettle();
    expect(aplicado?.importeMin, 100);
    expect(aplicado?.estado, 'cobrado');
    expect(find.byKey(const ValueKey('panel-filtros-avanzados')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('filtros-limpiar')));
    expect(limpiado, isTrue);
  });
}
