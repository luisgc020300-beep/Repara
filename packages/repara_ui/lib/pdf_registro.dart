// packages/repara_ui/lib/pdf_registro.dart
//
// Piezas de los PDF de un trabajo (Registro) compartidas por Hogar y Pro:
// nombre legible del método de pago y color del estado. Movidas desde
// apps/repara_hogar/lib/widgets/pdf_trabajo.dart sin cambios (2026-12-11)
// para que Pro genere el mismo Informe de intervención que Hogar.
import 'package:pdf/pdf.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/registro.dart';

import 'pdf_estilo.dart';

String nombreMetodoPagoPdf(MetodoPago? m) => switch (m) {
  MetodoPago.bizum => 'Bizum',
  MetodoPago.transferencia => 'Transferencia',
  MetodoPago.efectivo => 'Efectivo',
  MetodoPago.tarjeta => 'Tarjeta',
  MetodoPago.otro => 'Otro',
  null => '',
};

/// Tres grupos de estado (CEO, noviembre 2026: "debe poder distinguirse
/// rápidamente entre un trabajo terminado, uno en curso y uno que todavía
/// requiere alguna actuación") -- nunca un estado nuevo, solo una
/// agrupación visual de los ya existentes en [EstadoRegistro]. Mismo
/// criterio que [montoDebidoRegistro]: una sola función, nunca un switch
/// repetido en cada sitio que pinta un estado.
PdfColor colorEstadoRegistroPdf(EstadoRegistro e) => switch (e) {
  EstadoRegistro.terminado || EstadoRegistro.archivado => pdfSuccess,
  EstadoRegistro.pendienteConfirmacion ||
  EstadoRegistro.pendientePago => pdfWarningText,
  EstadoRegistro.nuevo ||
  EstadoRegistro.presupuestado ||
  EstadoRegistro.enCurso => pdfBrand,
};
