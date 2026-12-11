// packages/repara_ui/test/registro_resumen_pdf_test.dart
//
// Informe de intervención compartido Hogar/Pro (2026-12-11): prueba de humo
// -- construye bytes de verdad sin lanzar, con casa (Hogar) y sin casa
// (Pro, que no tiene lectura de la casa), con un trabajo completo
// (presupuesto, cambios, fotos de inicio y final, documentos) y con todo
// vacío. Qué secciones salen se comprueba con PlanInformeTrabajo (el PDF va
// comprimido). Las fotos apuntan a URLs que el binding de test responde con
// error: se comprueba que una foto caída no impide generar el informe. La
// verificación visual completa sigue en
// apps/repara_hogar/test/screens/registro_resumen_pdf_visual_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_ui/registro_resumen_pdf.dart';

const _proUid = 'pro-1';

Registro _registro({
  String elementoNombre = 'Caldera',
  double? presupuesto = 500,
  List<String> fotos = const [],
  List<String> fotosFinal = const [],
  bool conGarantia = false,
}) => Registro(
  id: 'reg-1',
  elementoNombre: elementoNombre,
  tipo: TipoRegistro.reparacion,
  esConProfesional: true,
  titulo: 'Revisión de la caldera',
  estado: EstadoRegistro.enCurso,
  fecha: DateTime(2026, 12, 1),
  descripcion: 'Cambio del termostato.',
  presupuesto: presupuesto,
  profesionalUid: _proUid,
  profesionalNombre: 'Fontanería García',
  profesionales: const [
    ProfesionalRegistro(nombre: 'Fontanería García', telefono: '611222333'),
  ],
  fotoUrls: fotos,
  fotosFinalizacion: fotosFinal,
  garantiaMeses: conGarantia ? 24 : null,
  garantiaHasta: conGarantia ? DateTime(2028, 12, 10) : null,
  garantiaAlcance: conGarantia ? 'Mano de obra' : null,
  revisionMeses: conGarantia ? 12 : null,
  proximaRevision: conGarantia ? DateTime(2027, 12, 10) : null,
  garantiaDeclaradaPor: conGarantia
      ? const DeclaracionProfesional(nombre: 'Fontanería García', uid: _proUid)
      : null,
);

final _pagos = [
  Pago(
    id: 'p1',
    fecha: DateTime(2026, 12, 2),
    importe: 200,
    concepto: 'Señal',
    metodo: MetodoPago.transferencia,
  ),
];

Presupuesto _presupuesto({
  required String id,
  required EstadoPresupuesto estado,
  int version = 1,
  double total = 450,
}) => Presupuesto(
  id: id,
  numero: 1,
  version: version,
  estado: estado,
  lineas: const [
    LineaPresupuesto(
      descripcion: 'Termostato digital programable con sonda exterior y conexión wifi',
      cantidad: 1,
      precioUnitario: 300,
      ivaPorcentaje: 21,
    ),
    LineaPresupuesto(
      descripcion: 'Mano de obra',
      cantidad: 2,
      precioUnitario: 40,
      ivaPorcentaje: 21,
    ),
  ],
  subtotal: 380,
  iva: 79.8,
  total: total,
  fechaCreacion: DateTime(2026, 11, 28 + version),
  fechaEnvio: DateTime(2026, 11, 28 + version),
);

final _cambios = [
  CambioAlcance(
    id: 'c1',
    titulo: 'Válvula de seguridad',
    estado: EstadoCambioAlcance.aprobado,
    descripcion: 'La válvula estaba picada y perdía agua.',
    importeAdicional: 80,
    createdAt: DateTime(2026, 12, 3),
  ),
  CambioAlcance(
    id: 'c2',
    titulo: 'Quitar la limpieza del radiador',
    estado: EstadoCambioAlcance.aprobado,
    importeAdicional: -30,
    createdAt: DateTime(2026, 12, 4),
  ),
  CambioAlcance(
    id: 'c3',
    titulo: 'Purgador nuevo',
    estado: EstadoCambioAlcance.pendiente,
    importeAdicional: 25,
    createdAt: DateTime(2026, 12, 5),
  ),
  CambioAlcance(
    id: 'c4',
    titulo: 'Bomba de recirculación',
    estado: EstadoCambioAlcance.rechazado,
    importeAdicional: 210,
    createdAt: DateTime(2026, 12, 6),
  ),
];

final _documentos = [
  Documento(
    id: 'd1',
    url: 'https://example.invalid/presupuesto.pdf',
    nombreArchivo: 'image_picker_33821.jpg',
    tipo: TipoDocumento.presupuesto,
    fecha: DateTime(2026, 11, 29),
    importe: 450,
    createdBy: _proUid,
    origen: OrigenDocumento.presupuesto,
    descripcionTrabajo: 'Presupuesto: Termostato',
  ),
  Documento(
    id: 'd2',
    url: 'https://example.invalid/justificante.jpg',
    nombreArchivo: 'justificante.jpg',
    tipo: TipoDocumento.justificante,
    fecha: DateTime(2026, 12, 2),
    importe: 200,
    createdBy: 'owner-1',
    origen: OrigenDocumento.pago,
    descripcionTrabajo: 'Pago: Señal',
  ),
  Documento(
    id: 'd3',
    url: 'https://example.invalid/manual.pdf',
    nombreArchivo: 'Manual del termostato.pdf',
    tipo: TipoDocumento.manual,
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

  testWidgets(
    'trabajo completo: presupuesto, cambios, garantía, fotos de inicio y final y documentos',
    (tester) async {
      final registro = _registro(
        // 450 aceptado + 80 − 30 de cambios aprobados.
        presupuesto: 500,
        fotos: const ['https://example.invalid/inicio.jpg'],
        fotosFinal: const ['https://example.invalid/final.jpg'],
        conGarantia: true,
      );
      final presupuestos = [
        _presupuesto(id: 'v1', estado: EstadoPresupuesto.rechazado, total: 520),
        _presupuesto(id: 'v2', estado: EstadoPresupuesto.aceptado, version: 2),
      ];
      final bytes = await tester.runAsync(
        () => RegistroResumenPdf.construirBytes(
          registro: registro,
          casaNombre: null,
          pagos: _pagos,
          totalPagado: 200,
          presupuestos: presupuestos,
          cambios: _cambios,
          documentos: _documentos,
          notaCierre: RegistroResumenPdf.notaCierreTrabajo,
        ),
      );
      expect(bytes, isNotEmpty);

      final plan = PlanInformeTrabajo(
        registro: registro,
        pagos: _pagos,
        presupuestos: presupuestos,
        cambios: _cambios,
        documentos: _documentos,
        totalPagado: 200,
      );
      expect(plan.titulosDeSecciones, [
        tituloInformePresupuesto,
        tituloInformeCambios,
        tituloInformeResumenEconomico,
        tituloInformePagos,
        tituloInformeGarantia,
        tituloInformeFotos,
        tituloInformeFotosInicio,
        tituloInformeFotosFinal,
        tituloInformeDocumentos,
      ]);
      expect(plan.presupuestoPrincipal?.id, 'v2');
      expect(plan.totalCambiosAprobados, 50);
      // El coste es el de la app (registro.presupuesto, que ya incluye los
      // cambios aprobados) y el desglose cuadra con él.
      expect(plan.costeTotal, 500);
      expect(plan.desgloseCuadra, isTrue);
      expect(plan.saldoPendiente, 300);
      expect(plan.subidoPor(_documentos[0]), textoInformeSubidoProfesional);
      expect(plan.subidoPor(_documentos[1]), textoInformeSubidoPropietario);
      expect(plan.subidoPor(_documentos[2]), isNull);
    },
  );

  testWidgets('todo vacío: no sale ninguna sección vacía', (tester) async {
    final registro = _registro(elementoNombre: '', presupuesto: null);
    final bytes = await RegistroResumenPdf.construirBytes(
      registro: registro,
      casaNombre: null,
      pagos: const [],
      totalPagado: 0,
    );
    expect(bytes, isNotEmpty);
    final plan = PlanInformeTrabajo(
      registro: registro,
      pagos: const [],
      presupuestos: const [],
      cambios: const [],
      documentos: const [],
      totalPagado: 0,
    );
    expect(plan.titulosDeSecciones, isEmpty);
  });

  test('sin aceptado: el principal es el último enviado; los borradores no cuentan', () {
    final plan = PlanInformeTrabajo(
      registro: _registro(presupuesto: null),
      pagos: const [],
      presupuestos: [
        _presupuesto(id: 'v1', estado: EstadoPresupuesto.rechazado),
        _presupuesto(id: 'v2', estado: EstadoPresupuesto.enviado, version: 2),
        _presupuesto(id: 'v3', estado: EstadoPresupuesto.borrador, version: 3),
      ],
      cambios: const [],
      documentos: const [],
      totalPagado: 0,
    );
    expect(plan.presupuestoPrincipal?.id, 'v2');
    expect(plan.presupuestos.map((p) => p.id), ['v1', 'v2']);
    expect(plan.desgloseCuadra, isFalse);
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
