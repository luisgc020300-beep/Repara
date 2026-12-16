// apps/repara_pro/test/widgets/garantia_trabajo_pro_test.dart
//
// La garantía del trabajo en Pro sale SIEMPRE del propio evento (prueba
// del padre del CEO, diciembre 2026), nunca del elemento.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_pro/widgets/garantia_trabajo_pro.dart';

Registro _registro({int? garantiaMeses, DateTime? garantiaHasta, String? alcance}) => Registro(
  id: 'reg-1',
  elementoNombre: 'Caldera',
  tipo: TipoRegistro.reparacion,
  esConProfesional: true,
  titulo: 'Cambio de válvula',
  estado: EstadoRegistro.pendienteConfirmacion,
  fecha: DateTime(2026, 12, 1),
  garantiaMeses: garantiaMeses,
  garantiaHasta: garantiaHasta,
  garantiaAlcance: alcance,
);

Future<void> _pintar(WidgetTester tester, Registro r) => tester.pumpWidget(
  MaterialApp(
    theme: buildReparaLightTheme(),
    home: Scaffold(body: GarantiaTrabajoPro(registro: r)),
  ),
);

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));

  testWidgets('enseña la garantía declarada en el evento', (tester) async {
    await _pintar(
      tester,
      _registro(garantiaMeses: 12, garantiaHasta: DateTime(2027, 12, 1), alcance: 'Mano de obra'),
    );
    expect(find.text('1 año · Mano de obra'), findsOneWidget);
    expect(find.text('1 diciembre 2027'), findsOneWidget);
  });

  testWidgets('«Sin garantía» si el profesional la declaró a 0', (tester) async {
    await _pintar(tester, _registro(garantiaMeses: 0));
    expect(find.text('Sin garantía'), findsOneWidget);
  });

  testWidgets('nada si el trabajo aún no se ha terminado en Pro', (tester) async {
    // Un garantiaHasta sin garantiaMeses no lo declaró el profesional.
    await _pintar(tester, _registro(garantiaHasta: DateTime(2027, 1, 1)));
    expect(find.text('Garantía'), findsNothing);
  });
}
