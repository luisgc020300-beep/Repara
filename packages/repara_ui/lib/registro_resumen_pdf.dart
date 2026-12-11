// packages/repara_ui/lib/registro_resumen_pdf.dart
//
// PDF de un evento individual (CEO, octubre 2026 -- rediseño documental,
// noviembre 2026: "Informe de intervención") -- el más acotado de los tres
// documentos de REPARA: se centra solo en ESTA intervención y su
// trazabilidad, nunca reproduce el historial completo del elemento ni de la
// vivienda -- eso ya lo cubren sus hermanos mayores
// (elemento_resumen_pdf.dart / expediente_vivienda_pdf.dart). Mismo sistema
// visual que esos dos (pdf_estilo.dart + pdf_registro.dart para el color de
// estado/nombre de método de pago + pdf_imagenes.dart para las fotos).
//
// Compartido Hogar/Pro (2026-12-11): Hogar y Pro reciben exactamente los
// mismos datos (ver informe_trabajo_datos.dart); la única diferencia es el
// nombre de la casa (Pro no la puede leer: pasa null y esa parte de la
// línea se omite, igual que en presupuesto_pdf.dart) y la nota de cierre.
// No es una factura (Pro no emite facturas): nunca «Factura» como título ni
// numeración de factura.
//
// Informe completo (CEO, 2026-12-11: «perfectos, ordenados, limpios y sobre
// todo completos»). Orden de secciones, y cualquiera vacía se omite entera
// (sin títulos huérfanos):
//   1. Cabecera y datos del trabajo · 2. Profesional(es) · 3. Presupuesto ·
//   4. Cambios de alcance · 5. Resumen económico · 6. Historial de pagos ·
//   7. Garantía y próxima revisión · 8. Fotos (al empezar / al terminar) ·
//   9. Documentos (solo la lista) · 10. Nota de cierre.
//
// Paquetes `pdf` (construye el documento) + `printing` (vista previa +
// guardar/compartir con los mecanismos propios de cada plataforma). Todos
// los datos vienen del modelo real -- nunca un número escrito a mano aquí.
import 'dart:typed_data';

import 'package:flutter/material.dart' show BuildContext;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/finalizacion_pro.dart' show textoMeses;
import 'package:repara_core/pago.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/registro.dart';

import 'estado_registro_chip.dart' show nombreEstadoRegistro;
import 'pdf_estilo.dart';
import 'pdf_fuente_unicode.dart';
import 'pdf_imagenes.dart';
import 'pdf_registro.dart';
import 'presupuesto_pdf.dart' show colorEstadoPresupuestoPdf, nombreEstadoPresupuestoPdf;

/// Títulos de las secciones del informe, públicos para los tests.
const tituloInformePresupuesto = 'Presupuesto';
const tituloInformeCambios = 'Cambios de alcance';
const tituloInformeResumenEconomico = 'Resumen económico';
const tituloInformePagos = 'Historial de pagos';
const tituloInformeGarantia = 'Garantía y próxima revisión';
const tituloInformeFotos = 'Documentación fotográfica';
const tituloInformeFotosInicio = 'Al empezar';
const tituloInformeFotosFinal = 'Al terminar';
const tituloInformeDocumentos = 'Documentos';

/// Quién subió un documento, visto desde el informe (no desde quien lo
/// mira: el PDF se comparte, así que nunca «Subido por ti»).
const textoInformeSubidoProfesional = 'Profesional';
const textoInformeSubidoPropietario = 'Propietario';

String nombreEstadoCambioAlcancePdf(EstadoCambioAlcance e) => switch (e) {
  EstadoCambioAlcance.pendiente => 'Pendiente',
  EstadoCambioAlcance.aprobado => 'Aprobado',
  EstadoCambioAlcance.rechazado => 'Rechazado',
  EstadoCambioAlcance.cancelado => 'Cancelado',
};

PdfColor _colorEstadoCambioPdf(EstadoCambioAlcance e) => switch (e) {
  EstadoCambioAlcance.pendiente => pdfWarningText,
  EstadoCambioAlcance.aprobado => pdfSuccess,
  EstadoCambioAlcance.rechazado => pdfErrorText,
  EstadoCambioAlcance.cancelado => pdfInkMuted,
};

/// Qué secciones lleva el informe y con qué datos ya ordenados -- calculado
/// una sola vez y usado tanto por el generador como por los tests (el PDF
/// va comprimido y no se puede inspeccionar su texto).
class PlanInformeTrabajo {
  PlanInformeTrabajo({
    required this.registro,
    required List<Pago> pagos,
    required List<Presupuesto> presupuestos,
    required List<CambioAlcance> cambios,
    required List<Documento> documentos,
    required this.totalPagado,
  }) : pagos = [...pagos]..sort((a, b) => a.fecha.compareTo(b.fecha)),
       // Un borrador nunca se envió: no forma parte del trabajo.
       presupuestos = [
         for (final p in presupuestos)
           if (p.estado != EstadoPresupuesto.borrador) p,
       ]..sort((a, b) => _fechaPresupuesto(a).compareTo(_fechaPresupuesto(b))),
       cambios = [...cambios]..sort((a, b) => _fechaOMinimo(a.createdAt).compareTo(_fechaOMinimo(b.createdAt))),
       documentos = [...documentos]
         ..sort((a, b) => _fechaOMinimo(a.fecha ?? a.createdAt).compareTo(_fechaOMinimo(b.fecha ?? b.createdAt)));

  final Registro registro;
  final double totalPagado;

  /// Más antiguos primero en todas las listas: el informe se lee como una
  /// cronología del trabajo.
  final List<Pago> pagos;
  final List<Presupuesto> presupuestos;
  final List<CambioAlcance> cambios;
  final List<Documento> documentos;

  static final _minimo = DateTime.fromMillisecondsSinceEpoch(0);
  static DateTime _fechaOMinimo(DateTime? d) => d ?? _minimo;
  static DateTime _fechaPresupuesto(Presupuesto p) => p.fechaEnvio ?? p.fechaCreacion ?? _minimo;

  /// El aceptado; si no hay, el último enviado (con su estado).
  Presupuesto? get presupuestoPrincipal {
    for (final p in presupuestos) {
      if (p.estado == EstadoPresupuesto.aceptado) return p;
    }
    return presupuestos.isEmpty ? null : presupuestos.last;
  }

  Presupuesto? get presupuestoAceptado {
    final p = presupuestoPrincipal;
    return p?.estado == EstadoPresupuesto.aceptado ? p : null;
  }

  double get totalCambiosAprobados => cambios
      .where((c) => c.estado == EstadoCambioAlcance.aprobado)
      .fold<double>(0, (acc, c) => acc + (c.importeAdicional ?? 0));

  bool get hayCambiosAprobados => cambios.any((c) => c.estado == EstadoCambioAlcance.aprobado);

  /// El mismo cálculo que la app (montoDebidoRegistro; en servidor,
  /// montoDebido): registro.presupuesto ya incluye los cambios aprobados,
  /// que responderCambioAlcance le suma con FieldValue.increment.
  double? get costeTotal => montoDebidoRegistro(registro);

  /// Pendiente con el mismo redondeo que Pro (TrabajoProAgregado.saldoPendiente).
  double? get saldoPendiente {
    final coste = costeTotal;
    if (coste == null) return null;
    final saldo = coste - totalPagado;
    return saldo < 0.01 ? 0 : saldo;
  }

  /// Desglose «presupuesto aceptado + cambios aprobados» solo si cuadra con
  /// el coste real (un trabajo antiguo podría no cuadrar: entonces se
  /// enseña solo el total, nunca dos cifras que se contradicen).
  bool get desgloseCuadra {
    final aceptado = presupuestoAceptado;
    final coste = costeTotal;
    if (aceptado == null || coste == null) return false;
    return (aceptado.total + totalCambiosAprobados - coste).abs() < 0.01;
  }

  bool get hayGarantia => registro.garantiaHasta != null;
  bool get hayRevision => (registro.revisionMeses ?? 0) > 0 && registro.proximaRevision != null;

  List<String> get fotosInicio => registro.fotos;
  List<String> get fotosFinal => registro.fotosFinalizacion;

  bool get hayPresupuesto => presupuestoPrincipal != null;
  bool get hayCambios => cambios.isNotEmpty;
  bool get hayResumenEconomico => costeTotal != null || totalPagado > 0;
  bool get hayPagos => pagos.isNotEmpty;
  bool get hayGarantiaORevision => hayGarantia || hayRevision;
  bool get hayFotos => fotosInicio.isNotEmpty || fotosFinal.isNotEmpty;
  bool get hayDocumentos => documentos.isNotEmpty;

  /// Títulos de sección que llevará el informe, en orden (las fotos, si
  /// alguna no se puede descargar, pueden acabar omitiéndose al generar).
  List<String> get titulosDeSecciones => [
    if (hayPresupuesto) tituloInformePresupuesto,
    if (hayCambios) tituloInformeCambios,
    if (hayResumenEconomico) tituloInformeResumenEconomico,
    if (hayPagos) tituloInformePagos,
    if (hayGarantiaORevision) tituloInformeGarantia,
    if (hayFotos) tituloInformeFotos,
    if (fotosInicio.isNotEmpty) tituloInformeFotosInicio,
    if (fotosFinal.isNotEmpty) tituloInformeFotosFinal,
    if (hayDocumentos) tituloInformeDocumentos,
  ];

  /// «Profesional» si lo subió el profesional vinculado al trabajo;
  /// «Propietario» si lo subió otra cuenta (un miembro de la casa); null si
  /// no se sabe (documento antiguo sin createdBy).
  String? subidoPor(Documento d) {
    final autor = d.createdBy;
    if (autor == null || autor.isEmpty) return null;
    final pro = registro.profesionalUid;
    return (pro != null && autor == pro) ? textoInformeSubidoProfesional : textoInformeSubidoPropietario;
  }
}

class RegistroResumenPdf {
  RegistroResumenPdf._();

  // Un solo evento rara vez tiene más fotos que esto -- tope generoso que
  // evita a la vez un documento desproporcionado y problemas de memoria.
  // Es el total entre «Al empezar» y «Al terminar».
  static const _maxFotos = 16;
  static const _margen = 36.0;

  // Hasta este número de filas, una tabla va entera junto a su título
  // (nunca un título solo al pie de página); con más, se parte entre
  // páginas por filas y repite la cabecera.
  static const _filasTablaInseparable = 8;

  /// Cierre documental de Hogar (el texto de siempre).
  static const notaCierrePropietario =
      'Informe generado con REPARA a partir de los datos registrados por el propietario.';

  /// Cierre documental de Pro: no todos los datos los registra el
  /// propietario (el profesional también añade pagos y fotos).
  static const notaCierreTrabajo =
      'Informe generado con REPARA a partir de los datos registrados en este trabajo.';

  /// Construye los bytes del PDF -- público para que [descargar] y las
  /// pruebas usen exactamente el mismo camino de generación.
  static Future<Uint8List> construirBytes({
    required Registro registro,
    required String? casaNombre,
    required List<Pago> pagos,
    required double totalPagado,
    List<Presupuesto> presupuestos = const [],
    List<CambioAlcance> cambios = const [],
    List<Documento> documentos = const [],
    String notaCierre = notaCierrePropietario,
  }) async {
    // Fuente Unicode empaquetada como asset (CEO, octubre 2026) -- sin
    // esto, el "€" de cada importe se veía como un hueco en blanco.
    final doc = pw.Document(theme: await cargarTemaPdfUnicode());
    final plan = PlanInformeTrabajo(
      registro: registro,
      pagos: pagos,
      presupuestos: presupuestos,
      cambios: cambios,
      documentos: documentos,
      totalPagado: totalPagado,
    );
    final formatoFecha = DateFormat('d MMMM yyyy', 'es_ES');
    final formatoFechaCorta = DateFormat('d MMM yyyy', 'es_ES');
    final profesionales = registro.listaProfesionales;

    // Descarga en lotes paralelos con timeout: una foto caída nunca cuelga
    // la generación. Las de inicio tienen prioridad dentro del tope.
    final imagenes = await descargarImagenesPdf(
      [...plan.fotosInicio, ...plan.fotosFinal],
      maxTotal: _maxFotos,
    );
    List<Uint8List> bytesDe(List<String> urls) => [
      for (final url in urls)
        if (imagenes[url] != null) imagenes[url]!,
    ];
    final fotosInicio = bytesDe(plan.fotosInicio);
    // Una misma URL en las dos listas sale solo en «Al empezar».
    final fotosFinal = bytesDe([
      for (final url in plan.fotosFinal)
        if (!plan.fotosInicio.contains(url)) url,
    ]);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(_margen, 28, _margen, 28),
        header: (context) => context.pageNumber == 1
            ? pw.SizedBox()
            : pw.Container(
                margin: const pw.EdgeInsets.only(bottom: 12),
                padding: const pw.EdgeInsets.only(bottom: 8),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(bottom: pw.BorderSide(color: pdfBorder, width: 0.5)),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'REPARA',
                      style: pw.TextStyle(
                        color: pdfBrandStrong,
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                        letterSpacing: 1,
                      ),
                    ),
                    pw.SizedBox(width: 12),
                    pw.Flexible(
                      child: pw.Text(
                        registro.titulo,
                        maxLines: 1,
                        textAlign: pw.TextAlign.right,
                        style: const pw.TextStyle(color: pdfInkMuted, fontSize: 9),
                      ),
                    ),
                  ],
                ),
              ),
        footer: (context) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 12),
          padding: const pw.EdgeInsets.only(top: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: pdfBorder, width: 0.5)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Flexible(
                child: pw.Text(
                  'REPARA · Informe de ${registro.titulo}',
                  maxLines: 1,
                  style: const pw.TextStyle(color: pdfInkMuted, fontSize: 8),
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Text(
                'Página ${context.pageNumber} de ${context.pagesCount}',
                style: const pw.TextStyle(color: pdfInkMuted, fontSize: 8),
              ),
            ],
          ),
        ),
        build: (context) => [
          // ============================================================
          // 1. Cabecera corporativa y datos del trabajo
          // ============================================================
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'REPARA',
                    style: pw.TextStyle(
                      fontSize: 20,
                      fontWeight: pw.FontWeight.bold,
                      color: pdfBrandStrong,
                      letterSpacing: 1,
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'Informe de intervención',
                    style: const pw.TextStyle(fontSize: 11, color: pdfInkMuted),
                  ),
                ],
              ),
              pw.Text(
                formatoFecha.format(DateTime.now()),
                style: const pw.TextStyle(fontSize: 10, color: pdfInkMuted),
              ),
            ],
          ),
          pw.SizedBox(height: 18),
          pw.Divider(color: pdfBorder),
          pw.SizedBox(height: 16),
          pw.Text(
            registro.titulo,
            style: pw.TextStyle(
              fontSize: 22,
              fontWeight: pw.FontWeight.bold,
              color: pdfInk,
            ),
          ),
          pw.SizedBox(height: 6),
          pw.Text(
            [
              // Sin casa (Pro), se omite también un elementoNombre vacío
              // para no dejar un "·" colgando.
              if (casaNombre != null) casaNombre,
              if (casaNombre != null || registro.elementoNombre.isNotEmpty)
                registro.elementoNombre,
              nombreTipoRegistro(registro.tipo),
            ].join(' · '),
            style: const pw.TextStyle(fontSize: 11, color: pdfInkMuted),
          ),
          pw.SizedBox(height: 10),
          pw.Row(
            children: [
              etiquetaPdf(
                nombreEstadoRegistro(registro.estado),
                colorEstadoRegistroPdf(registro.estado),
              ),
              pw.SizedBox(width: 10),
              pw.Text(
                formatoFecha.format(registro.fecha),
                style: const pw.TextStyle(fontSize: 10, color: pdfInkMuted),
              ),
            ],
          ),
          if (registro.descripcion != null && registro.descripcion!.trim().isNotEmpty)
            ..._seccion(
              'Descripción del trabajo',
              [
                pw.Text(
                  registro.descripcion!.trim(),
                  style: const pw.TextStyle(fontSize: 10.5, color: pdfInk, lineSpacing: 2),
                ),
              ],
            ),

          // ============================================================
          // 2. Profesional(es)
          // ============================================================
          if (profesionales.isNotEmpty)
            ..._seccion(
              profesionales.length > 1 ? 'Profesionales' : 'Profesional',
              [
                for (var i = 0; i < profesionales.length; i++) ...[
                  if (i > 0) pw.SizedBox(height: 8),
                  pw.Text(
                    profesionales[i].nombre,
                    style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
                  ),
                  if ((profesionales[i].telefono ?? '').isNotEmpty) ...[
                    pw.SizedBox(height: 2),
                    pw.Text(
                      profesionales[i].telefono!,
                      style: const pw.TextStyle(fontSize: 9.5, color: pdfInkMuted),
                    ),
                  ],
                ],
              ],
            ),

          // ============================================================
          // 3. Presupuesto
          // ============================================================
          if (plan.hayPresupuesto) ..._bloquePresupuesto(plan, formatoFechaCorta),

          // ============================================================
          // 4. Cambios de alcance
          // ============================================================
          if (plan.hayCambios) ..._bloqueCambios(plan, formatoFechaCorta),

          // ============================================================
          // 5. Resumen económico
          // ============================================================
          if (plan.hayResumenEconomico) ..._bloqueResumenEconomico(plan),

          // ============================================================
          // 6. Historial de pagos
          // ============================================================
          if (plan.hayPagos) ...[
            ..._seccion(
              tituloInformePagos,
              [
                _tabla(
                  cabeceras: const ['FECHA', 'CONCEPTO', 'MÉTODO', 'IMPORTE'],
                  // MÉTODO con ancho para «Transferencia» entero (antes se
                  // partía en «Transferenci/a»).
                  anchos: const {
                    0: pw.FixedColumnWidth(78),
                    1: pw.FlexColumnWidth(),
                    2: pw.FixedColumnWidth(98),
                    3: pw.FixedColumnWidth(84),
                  },
                  derecha: const {3},
                  filas: [
                    for (final p in plan.pagos)
                      [
                        _texto(formatoFechaCorta.format(p.fecha)),
                        _texto(_noVacio(p.concepto) ?? '--'),
                        _texto(p.metodo != null ? nombreMetodoPagoPdf(p.metodo) : '--'),
                        _texto(formatoImportePdf(p.importe), derecha: true),
                      ],
                  ],
                ),
              ],
              unirSoloTitulo: plan.pagos.length > _filasTablaInseparable,
            ),
            pw.SizedBox(height: 6),
            _lineaDerecha(
              '${plan.pagos.length} ${plan.pagos.length == 1 ? 'pago registrado' : 'pagos registrados'} · Total ${formatoImportePdf(plan.totalPagado)}',
            ),
          ],

          // ============================================================
          // 7. Garantía y próxima revisión
          // ============================================================
          if (plan.hayGarantiaORevision) ..._bloqueGarantia(plan, formatoFecha),

          // ============================================================
          // 8. Fotos (al empezar / al terminar)
          // ============================================================
          ..._bloqueFotos(fotosInicio, fotosFinal),

          // ============================================================
          // 9. Documentos (solo la lista, nunca el contenido)
          // ============================================================
          if (plan.hayDocumentos) ..._bloqueDocumentos(plan, formatoFechaCorta),

          // ============================================================
          // 10. Cierre documental
          // ============================================================
          pw.SizedBox(height: 26),
          pw.Divider(color: pdfBorder),
          pw.SizedBox(height: 6),
          pw.Text(
            notaCierre,
            style: const pw.TextStyle(fontSize: 9, color: pdfInkMuted),
          ),
        ],
      ),
    );
    return doc.save();
  }

  // -------------------------------------------------------------------
  // Piezas comunes
  // -------------------------------------------------------------------

  /// Separación + título + contenido. El título va siempre unido a lo
  /// primero que tenga debajo (pw.Inseparable) para que nunca se quede solo
  /// al pie de una página. [unirSoloTitulo]: para tablas largas (más de
  /// [_filasTablaInseparable] filas), el título va suelto y la tabla puede
  /// partirse entre páginas por filas (repite la cabecera).
  static List<pw.Widget> _seccion(
    String titulo,
    List<pw.Widget> contenido, {
    bool unirSoloTitulo = false,
  }) {
    if (unirSoloTitulo) {
      return [
        pw.SizedBox(height: 24),
        tituloBloquePdf(titulo),
        pw.SizedBox(height: 10),
        ...contenido,
      ];
    }
    return [
      pw.SizedBox(height: 24),
      pw.Inseparable(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            tituloBloquePdf(titulo),
            pw.SizedBox(height: 10),
            ...contenido,
          ],
        ),
      ),
    ];
  }

  static String? _noVacio(String? s) {
    final t = s?.trim() ?? '';
    return t.isEmpty ? null : t;
  }

  static pw.Widget _texto(
    String texto, {
    bool derecha = false,
    bool negrita = false,
    PdfColor color = pdfInk,
    double tamano = 9.5,
  }) => pw.Text(
    texto,
    textAlign: derecha ? pw.TextAlign.right : pw.TextAlign.left,
    style: pw.TextStyle(
      fontSize: tamano,
      color: color,
      fontWeight: negrita ? pw.FontWeight.bold : pw.FontWeight.normal,
    ),
  );

  /// Texto principal y, debajo, una línea secundaria en gris (si la hay).
  static pw.Widget _textoConDetalle(String principal, String? detalle) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      _texto(principal, negrita: true),
      if (detalle != null) ...[
        pw.SizedBox(height: 2),
        _texto(detalle, color: pdfInkMuted, tamano: 8.5),
      ],
    ],
  );

  static pw.Widget _lineaDerecha(String texto, {bool destacado = false}) => pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.end,
    children: [
      pw.Text(
        texto,
        style: destacado
            ? pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: pdfInk)
            : const pw.TextStyle(fontSize: 9, color: pdfInkMuted),
      ),
    ],
  );

  /// Tabla con el estilo del historial de pagos: cabecera con fondo de
  /// marca (que se repite si la tabla salta de página), filas separadas por
  /// una línea fina, textos largos que hacen wrap e importes a la derecha.
  static pw.Widget _tabla({
    required List<String> cabeceras,
    required Map<int, pw.TableColumnWidth> anchos,
    required List<List<pw.Widget>> filas,
    Set<int> derecha = const {},
  }) {
    return pw.Table(
      columnWidths: anchos,
      border: pw.TableBorder(
        horizontalInside: pw.BorderSide(color: pdfBorder, width: 0.5),
      ),
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: pdfBrandTint),
          children: [
            for (var i = 0; i < cabeceras.length; i++)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: pw.Text(
                  cabeceras[i],
                  textAlign: derecha.contains(i) ? pw.TextAlign.right : pw.TextAlign.left,
                  style: pw.TextStyle(
                    fontSize: 8.5,
                    fontWeight: pw.FontWeight.bold,
                    color: pdfBrandStrong,
                  ),
                ),
              ),
          ],
        ),
        for (final fila in filas)
          pw.TableRow(
            verticalAlignment: pw.TableCellVerticalAlignment.top,
            children: [
              for (var i = 0; i < fila.length; i++)
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: derecha.contains(i)
                      ? pw.Align(alignment: pw.Alignment.topRight, child: fila[i])
                      : fila[i],
                ),
            ],
          ),
      ],
    );
  }

  static String _numeroCorto(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2).replaceAll('.', ',');

  static String _importeConSigno(double? v) {
    if (v == null) return '--';
    if (v == 0) return formatoImportePdf(0);
    return '${v > 0 ? '+' : '−'}${formatoImportePdf(v.abs())}';
  }

  // -------------------------------------------------------------------
  // 3. Presupuesto
  // -------------------------------------------------------------------

  static List<pw.Widget> _bloquePresupuesto(PlanInformeTrabajo plan, DateFormat formatoFecha) {
    final p = plan.presupuestoPrincipal!;
    final fechas = [
      if (p.fechaEnvio != null) 'Enviado el ${formatoFecha.format(p.fechaEnvio!)}'
      else if (p.fechaCreacion != null) 'Creado el ${formatoFecha.format(p.fechaCreacion!)}',
      if (p.fechaRespuesta != null && p.estado == EstadoPresupuesto.aceptado)
        'Aceptado el ${formatoFecha.format(p.fechaRespuesta!)}',
      if (p.fechaRespuesta != null && p.estado == EstadoPresupuesto.rechazado)
        'Rechazado el ${formatoFecha.format(p.fechaRespuesta!)}',
    ];
    final cabecera = pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          children: [
            pw.Text(
              'Presupuesto nº${p.numero}${p.version > 1 ? ' · versión ${p.version}' : ''}',
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: pdfInk),
            ),
            pw.SizedBox(width: 10),
            etiquetaPdf(nombreEstadoPresupuestoPdf(p.estado), colorEstadoPresupuestoPdf(p.estado)),
          ],
        ),
        if (fechas.isNotEmpty) ...[
          pw.SizedBox(height: 3),
          pw.Text(fechas.join(' · '), style: const pw.TextStyle(fontSize: 9, color: pdfInkMuted)),
        ],
        pw.SizedBox(height: 10),
      ],
    );

    final lineas = p.lineas.where((l) => l.descripcion.trim().isNotEmpty || l.precioUnitario != 0).toList();
    final widgets = <pw.Widget>[
      // El título va unido a la cabecera del presupuesto; la tabla de
      // partidas puede partirse entre páginas por filas.
      ..._seccion(tituloInformePresupuesto, [cabecera]),
      if (lineas.isNotEmpty)
        _tabla(
          cabeceras: const ['CONCEPTO', 'CANT.', 'PRECIO', 'IVA', 'IMPORTE'],
          anchos: const {
            0: pw.FlexColumnWidth(),
            1: pw.FixedColumnWidth(48),
            2: pw.FixedColumnWidth(80),
            3: pw.FixedColumnWidth(48),
            4: pw.FixedColumnWidth(84),
          },
          derecha: const {1, 2, 3, 4},
          filas: [
            for (final l in lineas)
              [
                _texto(_noVacio(l.descripcion) ?? '--'),
                _texto(_numeroCorto(l.cantidad), derecha: true),
                _texto(formatoImportePdf(l.precioUnitario), derecha: true),
                _texto('${_numeroCorto(l.ivaPorcentaje)} %', derecha: true),
                _texto(formatoImportePdf(l.importeSinIva), derecha: true),
              ],
          ],
        ),
      pw.SizedBox(height: 8),
      pw.Inseparable(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            if (lineas.isNotEmpty) ...[
              _lineaDerecha('Subtotal: ${formatoImportePdf(p.subtotal)}'),
              _lineaDerecha('IVA: ${formatoImportePdf(p.iva)}'),
              pw.SizedBox(height: 2),
            ],
            _lineaDerecha('Total: ${formatoImportePdf(p.total)}', destacado: true),
          ],
        ),
      ),
      if (_noVacio(p.notas) != null) ...[
        pw.SizedBox(height: 10),
        pw.Text(
          'Observaciones: ${_noVacio(p.notas)}',
          style: const pw.TextStyle(fontSize: 9.5, color: pdfInkMuted, lineSpacing: 1.5),
        ),
      ],
    ];

    // Varios presupuestos (versiones, rechazados...): tabla breve con todos.
    if (plan.presupuestos.length > 1) {
      widgets.addAll([
        pw.SizedBox(height: 14),
        pw.Text(
          'Todos los presupuestos del trabajo',
          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: pdfInk),
        ),
        pw.SizedBox(height: 6),
        _tabla(
          cabeceras: const ['PRESUPUESTO', 'FECHA', 'ESTADO', 'TOTAL'],
          anchos: const {
            0: pw.FlexColumnWidth(),
            1: pw.FixedColumnWidth(78),
            2: pw.FixedColumnWidth(84),
            3: pw.FixedColumnWidth(84),
          },
          derecha: const {3},
          filas: [
            for (final x in plan.presupuestos)
              [
                _texto('Nº${x.numero}${x.version > 1 ? ' · versión ${x.version}' : ''}'),
                _texto(
                  (x.fechaEnvio ?? x.fechaCreacion) == null
                      ? '--'
                      : formatoFecha.format((x.fechaEnvio ?? x.fechaCreacion)!),
                ),
                _texto(
                  nombreEstadoPresupuestoPdf(x.estado),
                  color: colorEstadoPresupuestoPdf(x.estado),
                  negrita: true,
                ),
                _texto(formatoImportePdf(x.total), derecha: true),
              ],
          ],
        ),
      ]);
    }
    return widgets;
  }

  // -------------------------------------------------------------------
  // 4. Cambios de alcance
  // -------------------------------------------------------------------

  static List<pw.Widget> _bloqueCambios(PlanInformeTrabajo plan, DateFormat formatoFecha) {
    String? detalle(CambioAlcance c) {
      final partes = [?_noVacio(c.descripcion), if (_noVacio(c.motivo) != null) 'Motivo: ${_noVacio(c.motivo)}'];
      return partes.isEmpty ? null : partes.join('\n');
    }

    return [
      ..._seccion(
        tituloInformeCambios,
        [
          _tabla(
            cabeceras: const ['FECHA', 'CAMBIO', 'ESTADO', 'IMPORTE'],
            anchos: const {
              0: pw.FixedColumnWidth(78),
              1: pw.FlexColumnWidth(),
              2: pw.FixedColumnWidth(84),
              3: pw.FixedColumnWidth(84),
            },
            derecha: const {3},
            filas: [
              for (final c in plan.cambios)
                [
                  _texto(c.createdAt == null ? '--' : formatoFecha.format(c.createdAt!)),
                  _textoConDetalle(_noVacio(c.titulo) ?? 'Cambio de alcance', detalle(c)),
                  _texto(
                    nombreEstadoCambioAlcancePdf(c.estado),
                    color: _colorEstadoCambioPdf(c.estado),
                    negrita: true,
                  ),
                  _texto(_importeConSigno(c.importeAdicional), derecha: true),
                ],
            ],
          ),
        ],
        unirSoloTitulo: plan.cambios.length > _filasTablaInseparable,
      ),
      if (plan.hayCambiosAprobados) ...[
        pw.SizedBox(height: 6),
        _lineaDerecha(
          'Total de cambios aprobados: ${_importeConSigno(plan.totalCambiosAprobados)}',
          destacado: true,
        ),
      ],
    ];
  }

  // -------------------------------------------------------------------
  // 5. Resumen económico
  // -------------------------------------------------------------------

  static List<pw.Widget> _bloqueResumenEconomico(PlanInformeTrabajo plan) {
    final coste = plan.costeTotal;
    final saldo = plan.saldoPendiente;
    return _seccion(tituloInformeResumenEconomico, [
      franjaResumenPdf([
        if (coste != null)
          celdaDatoPdf(
            etiqueta: 'Coste total',
            valor: formatoImportePdf(coste),
            tamanoValor: 16,
          ),
        celdaDatoPdf(
          etiqueta: 'Pagado',
          valor: formatoImportePdf(plan.totalPagado),
          tamanoValor: 16,
          colorValor: pdfSuccess,
        ),
        if (saldo != null)
          celdaDatoPdf(
            etiqueta: 'Saldo pendiente',
            valor: formatoImportePdf(saldo),
            tamanoValor: 16,
            colorValor: saldo > 0 ? pdfWarningText : pdfInkMuted,
          ),
      ]),
      if (plan.desgloseCuadra && plan.hayCambiosAprobados) ...[
        pw.SizedBox(height: 6),
        pw.Text(
          'Coste total = presupuesto aceptado ${formatoImportePdf(plan.presupuestoAceptado!.total)} '
          '${plan.totalCambiosAprobados < 0 ? '−' : '+'} cambios aprobados '
          '${formatoImportePdf(plan.totalCambiosAprobados.abs())}',
          style: const pw.TextStyle(fontSize: 9, color: pdfInkMuted),
        ),
      ],
      // "Si el trabajo está completamente pagado, debe quedar visualmente
      // claro" -- una insignia discreta, no otra tarjeta.
      if (saldo != null && saldo <= 0 && (coste ?? 0) > 0) ...[
        pw.SizedBox(height: 8),
        etiquetaPdf('Pagado por completo', pdfSuccess),
      ],
    ]);
  }

  // -------------------------------------------------------------------
  // 7. Garantía y próxima revisión
  // -------------------------------------------------------------------

  static List<pw.Widget> _bloqueGarantia(PlanInformeTrabajo plan, DateFormat formatoFecha) {
    final r = plan.registro;
    final declaracion = r.garantiaDeclaradaPor;
    final mesesGarantia = (r.garantiaMeses ?? 0) > 0 ? textoMeses(r.garantiaMeses!) : null;
    final alcance = _noVacio(r.garantiaAlcance);
    final detalleGarantia = [?mesesGarantia, ?alcance];
    return _seccion(tituloInformeGarantia, [
      franjaResumenPdf([
        if (plan.hayGarantia)
          celdaDatoPdf(
            etiqueta: 'Garantía hasta',
            valor: formatoFecha.format(r.garantiaHasta!),
            tamanoValor: 13,
          ),
        if (plan.hayRevision)
          celdaDatoPdf(
            etiqueta: 'Próxima revisión',
            valor: formatoFecha.format(r.proximaRevision!),
            tamanoValor: 13,
          ),
      ]),
      if (plan.hayGarantia && detalleGarantia.isNotEmpty) ...[
        pw.SizedBox(height: 6),
        pw.Text(
          'Garantía: ${detalleGarantia.join(' · ')}',
          style: const pw.TextStyle(fontSize: 9.5, color: pdfInk),
        ),
      ],
      if (declaracion != null && (r.tieneGarantiaDeclarada || plan.hayRevision)) ...[
        pw.SizedBox(height: 4),
        pw.Text(
          r.tieneGarantiaDeclarada
              ? 'Declarada por ${declaracion.nombre}'
              : 'Recomendada por ${declaracion.nombre}',
          style: const pw.TextStyle(fontSize: 9, color: pdfInkMuted),
        ),
      ],
    ]);
  }

  // -------------------------------------------------------------------
  // 8. Fotos: cuadrícula de 2 columnas con proporciones naturales. Cada
  // fila es su propio elemento de nivel superior para que MultiPage parta
  // ENTRE filas, nunca dentro (ninguna foto queda cortada). Cada subtítulo
  // va unido a su primera fila.
  // -------------------------------------------------------------------

  static List<pw.Widget> _bloqueFotos(List<Uint8List> inicio, List<Uint8List> fin) {
    if (inicio.isEmpty && fin.isEmpty) return const [];
    final grupos = [
      if (inicio.isNotEmpty) (titulo: tituloInformeFotosInicio, fotos: inicio),
      if (fin.isNotEmpty) (titulo: tituloInformeFotosFinal, fotos: fin),
    ];
    final widgets = <pw.Widget>[pw.SizedBox(height: 24)];
    for (var g = 0; g < grupos.length; g++) {
      final filas = _filasFotos(grupos[g].fotos);
      final subtitulo = pw.Text(
        grupos[g].titulo,
        style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold, color: pdfInk),
      );
      widgets.add(
        pw.Inseparable(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (g == 0) ...[
                tituloBloquePdf(tituloInformeFotos),
                pw.SizedBox(height: 10),
              ] else
                pw.SizedBox(height: 16),
              subtitulo,
              pw.SizedBox(height: 8),
              filas.first,
            ],
          ),
        ),
      );
      widgets.addAll(filas.skip(1));
    }
    return widgets;
  }

  static List<pw.Widget> _filasFotos(List<Uint8List> fotos) {
    const espaciado = 14.0;
    final anchoContenido = PdfPageFormat.a4.width - _margen * 2;
    final anchoFoto = (anchoContenido - espaciado) / 2;
    final filas = <pw.Widget>[];
    for (var i = 0; i < fotos.length; i += 2) {
      final par = fotos.skip(i).take(2).toList();
      filas.add(
        pw.Padding(
          padding: pw.EdgeInsets.only(top: i == 0 ? 0 : espaciado),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              for (var j = 0; j < par.length; j++) ...[
                if (j > 0) pw.SizedBox(width: espaciado),
                fotoProporcionalPdf(par[j], anchoFoto),
              ],
            ],
          ),
        ),
      );
    }
    return filas;
  }

  // -------------------------------------------------------------------
  // 9. Documentos: solo la lista (título, tipo, fecha, importe y quién lo
  // subió), nunca el contenido de los archivos.
  // -------------------------------------------------------------------

  static List<pw.Widget> _bloqueDocumentos(PlanInformeTrabajo plan, DateFormat formatoFecha) {
    String detalle(Documento d) {
      final tipo = nombreTipoDocumento(d.tipo);
      final descripcion = d.origen == OrigenDocumento.manual ? _noVacio(d.descripcionTrabajo) : null;
      return [tipo, ?descripcion].join(' · ');
    }

    return [
      ..._seccion(
        tituloInformeDocumentos,
        [
          _tabla(
            cabeceras: const ['DOCUMENTO', 'FECHA', 'SUBIDO POR', 'IMPORTE'],
            anchos: const {
              0: pw.FlexColumnWidth(),
              1: pw.FixedColumnWidth(78),
              2: pw.FixedColumnWidth(84),
              3: pw.FixedColumnWidth(84),
            },
            derecha: const {3},
            filas: [
              for (final d in plan.documentos)
                [
                  _textoConDetalle(tituloVisibleDocumento(d), detalle(d)),
                  _texto(
                    (d.fecha ?? d.createdAt) == null ? '--' : formatoFecha.format((d.fecha ?? d.createdAt)!),
                  ),
                  _texto(plan.subidoPor(d) ?? '--'),
                  _texto(d.importe == null ? '--' : formatoImportePdf(d.importe!), derecha: true),
                ],
            ],
          ),
        ],
        unirSoloTitulo: plan.documentos.length > _filasTablaInseparable,
      ),
      pw.SizedBox(height: 6),
      _lineaDerecha(
        '${plan.documentos.length} ${plan.documentos.length == 1 ? 'documento' : 'documentos'} · los archivos se consultan en REPARA',
      ),
    ];
  }

  /// Abre la vista previa de impresión/guardado del propio sistema
  /// operativo (Printing.layoutPdf) -- desde ahí el usuario ya puede
  /// guardar, imprimir o compartir.
  static Future<void> descargar(
    BuildContext context, {
    required Registro registro,
    required String? casaNombre,
    required List<Pago> pagos,
    required double totalPagado,
    List<Presupuesto> presupuestos = const [],
    List<CambioAlcance> cambios = const [],
    List<Documento> documentos = const [],
    String notaCierre = notaCierrePropietario,
  }) async {
    await Printing.layoutPdf(
      name: 'Informe - ${registro.titulo}',
      onLayout: (_) => construirBytes(
        registro: registro,
        casaNombre: casaNombre,
        pagos: pagos,
        totalPagado: totalPagado,
        presupuestos: presupuestos,
        cambios: cambios,
        documentos: documentos,
        notaCierre: notaCierre,
      ),
    );
  }
}
