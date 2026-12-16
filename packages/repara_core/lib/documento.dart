// lib/models/documento.dart
//
// Un documento nunca es solo "factura.pdf" (sección 22 del spec): siempre
// puede colgar de una casa, un elemento o un registro concreto de ese
// elemento. El estado
// de IA distingue "hemos clasificado esto automáticamente y falta que el
// propietario lo confirme" de "el propietario ya lo confirmó" -- nunca se da
// por buena una clasificación de la IA sin paso de confirmación explícito.
import 'package:cloud_firestore/cloud_firestore.dart';

// justificante (CEO, 2026-12-10): el comprobante de un pago también va a
// Documentos, «tan importante como presupuestos o facturas».
enum TipoDocumento { factura, presupuesto, garantia, manual, contrato, justificante, otro }

TipoDocumento tipoDocumentoFromString(String? s) => TipoDocumento.values.firstWhere(
      (t) => t.name == s,
      orElse: () => TipoDocumento.otro,
    );

String nombreTipoDocumento(TipoDocumento t) => switch (t) {
      TipoDocumento.factura => 'Factura',
      TipoDocumento.presupuesto => 'Presupuesto',
      TipoDocumento.garantia => 'Garantía',
      TipoDocumento.manual => 'Manual',
      TipoDocumento.contrato => 'Contrato',
      TipoDocumento.justificante => 'Justificante de pago',
      TipoDocumento.otro => 'Otro',
    };

/// pendiente: guardado como borrador, sin revisar ni volcar al historial.
/// sugerido: la IA propuso datos pero el usuario aún no los confirmó (no
/// debería persistir así -- se usa solo en memoria, ver SugerenciaIA).
/// confirmado: el usuario revisó y confirmó los datos (venían de IA o no).
/// manual: el usuario lo rellenó a mano sin pasar por la IA.
enum EstadoIA { pendiente, sugerido, confirmado, manual }

EstadoIA estadoIAFromString(String? s) => EstadoIA.values.firstWhere(
      (t) => t.name == s,
      orElse: () => EstadoIA.manual,
    );

/// De qué acción viene un Documento (CEO, 2026-12-10: todo adjunto de un
/// evento va a Documentos, con un solo aviso por acción). [manual]: subido
/// a mano desde Documentos. El resto son adjuntos de una acción que ya
/// avisa por su cuenta; onDocumentoCreado (functions) lo comprueba contra
/// la acción real antes de no avisar.
enum OrigenDocumento { manual, cambio, presupuesto, finTrabajo, pago }

OrigenDocumento origenDocumentoFromString(String? s) => OrigenDocumento.values.firstWhere(
      (o) => o.name == s,
      orElse: () => OrigenDocumento.manual,
    );

class Documento {
  const Documento({
    required this.id,
    required this.url,
    required this.nombreArchivo,
    required this.tipo,
    this.fecha,
    this.proveedor,
    this.importe,
    this.numeroReferencia,
    this.fechaVencimiento,
    this.nifCif,
    this.baseImponible,
    this.impuestos,
    this.moneda,
    this.descripcionTrabajo,
    this.garantiaTexto,
    this.observaciones,
    this.archivosAdicionales = const [],
    this.elementoId,
    this.registroId,
    this.habitacionId,
    this.estadoIA = EstadoIA.manual,
    this.creadoPorIA = false,
    this.createdAt,
    this.createdBy,
    this.origen = OrigenDocumento.manual,
    this.origenId,
  });

  final OrigenDocumento origen;

  /// Id del cambio, presupuesto o pago de origen (null en manual y en
  /// finTrabajo, que se comprueba con el propio registro).
  final String? origenId;

  final String id;
  final String url;
  final String nombreArchivo;
  final TipoDocumento tipo;
  final DateTime? fecha;
  final String? proveedor;
  final double? importe;
  final String? numeroReferencia;
  final DateTime? fechaVencimiento;
  final String? nifCif;
  final double? baseImponible;
  final double? impuestos;
  final String? moneda;
  final String? descripcionTrabajo;
  final String? garantiaTexto;
  final String? observaciones;
  // Páginas adicionales de un mismo documento (fotos o archivos) -- la
  // primera página es [url]/[nombreArchivo], el resto son estas URLs.
  final List<String> archivosAdicionales;
  final String? elementoId;
  final String? registroId;
  final String? habitacionId;
  final EstadoIA estadoIA;
  final bool creadoPorIA;
  final DateTime? createdAt;
  final String? createdBy;

  factory Documento.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return Documento(
      id: doc.id,
      url: data['url'] as String? ?? '',
      nombreArchivo: data['nombreArchivo'] as String? ?? '',
      tipo: tipoDocumentoFromString(data['tipo'] as String?),
      fecha: (data['fecha'] as Timestamp?)?.toDate(),
      proveedor: data['proveedor'] as String?,
      importe: (data['importe'] as num?)?.toDouble(),
      numeroReferencia: data['numeroReferencia'] as String?,
      fechaVencimiento: (data['fechaVencimiento'] as Timestamp?)?.toDate(),
      nifCif: data['nifCif'] as String?,
      baseImponible: (data['baseImponible'] as num?)?.toDouble(),
      impuestos: (data['impuestos'] as num?)?.toDouble(),
      moneda: data['moneda'] as String?,
      descripcionTrabajo: data['descripcionTrabajo'] as String?,
      garantiaTexto: data['garantiaTexto'] as String?,
      observaciones: data['observaciones'] as String?,
      archivosAdicionales: List<String>.from(data['archivosAdicionales'] as List? ?? []),
      elementoId: data['elementoId'] as String?,
      registroId: data['registroId'] as String?,
      habitacionId: data['habitacionId'] as String?,
      estadoIA: estadoIAFromString(data['estadoIA'] as String?),
      creadoPorIA: data['creadoPorIA'] as bool? ?? false,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      createdBy: data['createdBy'] as String?,
      origen: origenDocumentoFromString(data['origen'] as String?),
      origenId: data['origenId'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'url': url,
        'nombreArchivo': nombreArchivo,
        'tipo': tipo.name,
        if (fecha != null) 'fecha': Timestamp.fromDate(fecha!),
        if (proveedor != null) 'proveedor': proveedor,
        if (importe != null) 'importe': importe,
        if (numeroReferencia != null) 'numeroReferencia': numeroReferencia,
        if (fechaVencimiento != null) 'fechaVencimiento': Timestamp.fromDate(fechaVencimiento!),
        if (nifCif != null) 'nifCif': nifCif,
        if (baseImponible != null) 'baseImponible': baseImponible,
        if (impuestos != null) 'impuestos': impuestos,
        if (moneda != null) 'moneda': moneda,
        if (descripcionTrabajo != null) 'descripcionTrabajo': descripcionTrabajo,
        if (garantiaTexto != null) 'garantiaTexto': garantiaTexto,
        if (observaciones != null) 'observaciones': observaciones,
        'archivosAdicionales': archivosAdicionales,
        if (elementoId != null) 'elementoId': elementoId,
        if (registroId != null) 'registroId': registroId,
        if (habitacionId != null) 'habitacionId': habitacionId,
        'estadoIA': estadoIA.name,
        'creadoPorIA': creadoPorIA,
        'createdAt': FieldValue.serverTimestamp(),
        if (origen != OrigenDocumento.manual) 'origen': origen.name,
        if (origenId != null) 'origenId': origenId,
      };
}

/// Título legible de un documento que viene de una acción (CEO,
/// 2026-12-11: en iOS el selector nombra las fotos «image_picker_3382…» y
/// eso salía como título). Se saca de la descripción que ya se guarda
/// («Pago: Señal», «Cambio: Válvula»…), sin tocar el dato guardado:
/// «Justificante · Señal», «Cambio · Válvula», «Presupuesto»,
/// «Fin de trabajo». null para un documento manual.
///
/// El presupuesto lleva SOLO su tipo de documento (prueba del padre del
/// CEO, diciembre 2026): su descripción es lo que leyó la IA del trabajo
/// («Reparación de la caldera con sustitución de…») y como título se leía
/// como si fuera otra cosa. La descripción sigue en la ficha (y como
/// subtítulo en Pro, ver [detalleDeOrigenDocumento]).
String? tituloDeOrigenDocumento(Documento d) {
  String conDetalle(String etiqueta, String prefijo) {
    final descripcion = d.descripcionTrabajo?.trim() ?? '';
    final detalle = descripcion.startsWith(prefijo)
        ? descripcion.substring(prefijo.length).trim()
        : '';
    return detalle.isEmpty ? etiqueta : '$etiqueta · $detalle';
  }

  return switch (d.origen) {
    OrigenDocumento.manual => null,
    OrigenDocumento.pago => conDetalle('Justificante', 'Pago:'),
    OrigenDocumento.cambio => conDetalle('Cambio', 'Cambio:'),
    // Sin tipo elegido («Otro») sigue siendo un presupuesto: nunca «Otro».
    OrigenDocumento.presupuesto =>
      d.tipo == TipoDocumento.otro ? 'Presupuesto' : nombreTipoDocumento(d.tipo),
    OrigenDocumento.finTrabajo => 'Fin de trabajo',
  };
}

/// Lo que va detrás del prefijo de origen en la descripción guardada
/// («Presupuesto: Reforma baño» -> «Reforma baño»). Vacío si no hay
/// detalle o el documento es manual.
String detalleDeOrigenDocumento(Documento d) {
  final prefijo = switch (d.origen) {
    OrigenDocumento.manual => null,
    OrigenDocumento.pago => 'Pago:',
    OrigenDocumento.cambio => 'Cambio:',
    OrigenDocumento.presupuesto => 'Presupuesto:',
    OrigenDocumento.finTrabajo => null,
  };
  final descripcion = d.descripcionTrabajo?.trim() ?? '';
  if (prefijo == null || !descripcion.startsWith(prefijo)) return '';
  return descripcion.substring(prefijo.length).trim();
}

/// Título de un documento en listas y en su ficha, el mismo en Hogar y Pro:
/// el proveedor si lo hay; si no, el de su origen ([tituloDeOrigenDocumento]);
/// si no, el nombre del archivo si lo escribió una persona; si es un nombre
/// técnico («image_picker_…», «IMG_1234», un UUID…), «<Tipo> · <fecha>»
/// (CEO, 2026-12-11: que no se vea «image_picker_…» en ningún sitio).
String tituloVisibleDocumento(Documento d) {
  final proveedor = d.proveedor?.trim() ?? '';
  if (proveedor.isNotEmpty) return proveedor;
  final deOrigen = tituloDeOrigenDocumento(d);
  if (deOrigen != null) return deOrigen;
  return nombreDocumentoLegible(
    d.nombreArchivo,
    nombreTipoDocumento(d.tipo),
    fechaTexto: d.fecha == null ? null : fechaCortaEs(d.fecha!),
  );
}

// Un archivo capturado con la cámara o el selector llega con el nombre
// técnico que le puso el sistema («image_picker_3382…», «IMG_1234», un
// UUID…) en vez de uno escrito por el usuario. Nunca se modifica el dato
// guardado: esto solo decide qué texto se muestra (listas, ficha y el
// expediente PDF, ver nombreDocumentoLegiblePdf en repara_ui).
final RegExp _patronNombreTecnico = RegExp(
  r'^(image_picker|scaled_|trimmed_|cache|file_picker|tmp|img_\d+|[0-9a-f]{8}-[0-9a-f]{4}-|[0-9a-f]{16,}|[0-9]{10,})',
  caseSensitive: false,
);

/// true si [nombreArchivo] no parece escrito por una persona (o está vacío).
bool esNombreArchivoTecnico(String nombreArchivo) {
  final base = nombreArchivo.split('.').first.trim();
  return base.isEmpty || _patronNombreTecnico.hasMatch(base);
}

/// [nombreArchivo] si es legible; si no, «<etiquetaTipo> · <fechaTexto>» o
/// solo la etiqueta sin fecha.
String nombreDocumentoLegible(
  String nombreArchivo,
  String etiquetaTipo, {
  String? fechaTexto,
}) {
  if (!esNombreArchivoTecnico(nombreArchivo)) return nombreArchivo;
  return fechaTexto != null ? '$etiquetaTipo · $fechaTexto' : etiquetaTipo;
}

const _mesesCortosEs = [
  'ene', 'feb', 'mar', 'abr', 'may', 'jun',
  'jul', 'ago', 'sept', 'oct', 'nov', 'dic',
];

/// «9 dic 2026», sin depender de intl (repara_core no lo usa).
String fechaCortaEs(DateTime d) => '${d.day} ${_mesesCortosEs[d.month - 1]} ${d.year}';
