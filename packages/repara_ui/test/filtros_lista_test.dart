import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/barra_filtros.dart';
import 'package:repara_ui/filtros_lista.dart';

void main() {
  final ahora = DateTime(2026, 12, 22);

  test('trimestre: desde el día 1 de su primer mes hasta antes del siguiente', () {
    const t4 = PeriodoFiltro.trimestre(2026, 4);
    expect(t4.contiene(DateTime(2026, 10, 1), ahora: ahora), isTrue);
    expect(t4.contiene(DateTime(2026, 12, 31, 23, 59), ahora: ahora), isTrue);
    expect(t4.contiene(DateTime(2026, 9, 30, 23, 59), ahora: ahora), isFalse);
    expect(t4.contiene(DateTime(2027, 1, 1), ahora: ahora), isFalse);
    expect(t4.etiqueta, '4.º trimestre 2026');
  });

  test('mes, este mes y todo', () {
    const marzo = PeriodoFiltro.mes(2026, 3);
    expect(marzo.contiene(DateTime(2026, 3, 15), ahora: ahora), isTrue);
    expect(marzo.contiene(DateTime(2026, 4, 1), ahora: ahora), isFalse);
    expect(marzo.etiqueta, 'Marzo 2026');
    expect(
      PeriodoFiltro.esteMes.contiene(DateTime(2026, 12, 1), ahora: ahora),
      isTrue,
    );
    expect(
      PeriodoFiltro.esteMes.contiene(DateTime(2026, 11, 30), ahora: ahora),
      isFalse,
    );
    expect(PeriodoFiltro.todo.contiene(DateTime(1990), ahora: ahora), isTrue);
    expect(const PeriodoFiltro.mes(2026, 3), marzo);
  });

  test('opciones: todo, este mes, trimestres de este año y el anterior, 12 meses', () {
    final opciones = opcionesPeriodo(ahora: ahora);
    expect(opciones.first, PeriodoFiltro.todo);
    expect(opciones[1], PeriodoFiltro.esteMes);
    expect(opciones, contains(const PeriodoFiltro.trimestre(2026, 4)));
    expect(opciones, contains(const PeriodoFiltro.trimestre(2025, 1)));
    expect(opciones, contains(const PeriodoFiltro.mes(2025, 12)));
    expect(opciones.length, 2 + 4 + 4 + 12);
  });

  testWidgets('la hoja de periodo devuelve el elegido', (tester) async {
    PeriodoFiltro? elegido;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: BotonFiltro(
              icono: Icons.calendar_month_outlined,
              etiqueta: 'Periodo',
              onTap: () async {
                elegido = await elegirPeriodo(
                  context,
                  actual: PeriodoFiltro.todo,
                  ahora: ahora,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Periodo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4.º trimestre 2026'));
    await tester.pumpAndSettle();
    expect(elegido, const PeriodoFiltro.trimestre(2026, 4));
  });
}
