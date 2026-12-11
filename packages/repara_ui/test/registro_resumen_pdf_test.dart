// packages/repara_ui/test/registro_resumen_pdf_test.dart
//
// Informe de intervención compartido Hogar/Pro (2026-12-11): prueba de humo
// -- construye bytes de verdad sin lanzar, con casa (Hogar) y sin casa
// (Pro, que no tiene lectura de la casa). Sin fotos: no toca la red. La
// verificación visual completa sigue en
// apps/repara_hogar/test/screens/registro_resumen_pdf_visual_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_ui/registro_resumen_pdf.dart';

Registro _registro({String elementoNombre = 'Caldera'}) => Registro(
  id: 'reg-1',
  elementoNombre: elementoNombre,
  tipo: TipoRegistro.reparacion,
  esConProfesional: true,
  titulo: 'Revisión de la caldera',
  estado: EstadoRegistro.enCurso,
  fecha: DateTime(2026, 12, 1),
  descripcion: 'Cambio del termostato.',
  presupuesto: 500,
  profesionalNombre: 'Fontanería García',
  profesionales: const [
    ProfesionalRegistro(nombre: 'Fontanería García', telefono: '611222333'),
  ],
);

final _pagos = [
  Pago(
    id: 'p1',
    fecha: DateTime(2026, 12, 2),
    importe: 200,
    concepto: 'Señal',
    metodo: MetodoPago.bizum,
  ),
];

void main() {
  // testWidgets: cargarTemaPdfUnicode() lee la fuente con rootBundle, que
  // exige el binding de Flutter (mismo motivo que presupuesto_pdf_test.dart).
  setUpAll(() => initializeDateFormatting('es_ES'));

  testWidgets('con casa (Hogar): genera un PDF no vacío', (tester) async {
    final bytes = await RegistroResumenPdf.construirBytes(
      registro: _registro(),
      casaNombre: 'Casa Norte',
      pagos: _pagos,
      totalPagado: 200,
    );
    expect(bytes, isNotEmpty);
  });

  testWidgets('sin casa (Pro): no lanza y usa el cierre del trabajo', (
    tester,
  ) async {
    final bytes = await RegistroResumenPdf.construirBytes(
      registro: _registro(),
      casaNombre: null,
      pagos: _pagos,
      totalPagado: 200,
      notaCierre: RegistroResumenPdf.notaCierreTrabajo,
    );
    expect(bytes, isNotEmpty);
  });

  testWidgets('sin casa ni elemento ni pagos: no lanza', (tester) async {
    final bytes = await RegistroResumenPdf.construirBytes(
      registro: _registro(elementoNombre: ''),
      casaNombre: null,
      pagos: const [],
      totalPagado: 0,
    );
    expect(bytes, isNotEmpty);
  });

  test('ningún texto de cierre presenta el informe como factura', () {
    for (final nota in [
      RegistroResumenPdf.notaCierrePropietario,
      RegistroResumenPdf.notaCierreTrabajo,
    ]) {
      expect(nota.toLowerCase(), isNot(contains('factura')));
    }
  });
}
