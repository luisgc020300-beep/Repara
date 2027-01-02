// packages/repara_ui/lib/documento_adjunto.dart
//
// Un formulario para cada cosa (CEO, 2027-01-02): un elemento o un evento se
// crean, se editan y se crean escaneando con EL MISMO formulario. Al
// escanear, el formulario llega relleno con lo que propone la IA y con el
// documento adjunto arriba; los campos que rellenó la IA llevan la insignia
// «Revísalo» hasta que el usuario los toca, y los datos propios de la
// factura (número, NIF, base, impuestos...) van en la sección plegada
// «Datos del documento» al final. Nada se guarda sin que el propietario
// pulse «Guardar» (la IA propone, el propietario confirma).
//
// Aquí vive lo común a los dos formularios de Hogar (nuevo_elemento_screen
// y nuevo_registro_screen): el documento escaneado, la sección «Datos del
// documento», la cabecera con la miniatura y el guardado del documento en
// el mismo orden y con los mismos servicios que la revisión del documento
// (nuevo_documento_flow.dart).
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/importe_entrada.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';

import 'app_dialog.dart';
import 'app_error.dart';
import 'nuevo_documento_flow.dart';

/// Documento escaneado que acompaña al formulario de un elemento o de un
/// evento. Todavía no está guardado: las páginas son archivos locales.
class DocumentoAdjunto {
  DocumentoAdjunto({
    required this.paginas,
    required this.sugerencia,
    this.contactos = const [],
    this.elementos = const [],
    bool? creadoPorIA,
    this.marcarRevisar = true,
    this.tipoRegistro,
  }) : creadoPorIA = creadoPorIA ?? sugerencia != null;

  final List<PaginaDocumento> paginas;

  /// Lo que propuso la IA (null si falló o no se usó).
  final SugerenciaIA? sugerencia;
  final List<ContactoResumen> contactos;
  final List<ElementoResumen> elementos;

  /// Se guarda en el Documento (creadoPorIA).
  final bool creadoPorIA;

  /// Marcar con «Revísalo» los campos que rellena la IA. false cuando el
  /// usuario ya los revisó en la pantalla de revisión del documento.
  final bool marcarRevisar;

  /// «Aparecerá en el historial como» ya elegido en la revisión.
  final TipoRegistro? tipoRegistro;

  bool get revisar => marcarRevisar && sugerencia != null;

  /// Elemento de la casa que la IA reconoce en el documento, o null.
  ElementoResumen? get elementoExistenteSugerido {
    final nombre = sugerencia?.elementoSugerido?.trim().toLowerCase();
    if (nombre == null || nombre.isEmpty) return null;
    for (final e in elementos) {
      if (e.nombre.trim().toLowerCase() == nombre) return e;
    }
    return null;
  }

  /// Nombre del aparato que la IA lee en el documento y no está en la casa
  /// (elementoNuevo o, con un servidor antiguo, un elementoSugerido que no
  /// está en la lista). Sin la marca ni el modelo: van en sus campos.
  String? get nombreElementoSugerido {
    final nuevo = sugerencia?.elementoNuevo;
    if (nuevo != null) return nuevo.nombre;
    final sugerido = sugerencia?.elementoSugerido;
    if (sugerido != null &&
        sugerido.trim().isNotEmpty &&
        elementoExistenteSugerido == null) {
      return sugerido;
    }
    return null;
  }

  /// Contacto de la casa que coincide con el emisor, o null.
  ContactoResumen? get contactoSugerido =>
      buscarContactoSugerido(contactos, sugerencia?.proveedorSugerido);

  /// Quién emite el documento: el contacto reconocido o el texto leído.
  String? get emisor => contactoSugerido?.nombre ?? sugerencia?.proveedor;

  /// Garantía de un elemento: la fecha «Válida hasta» de una garantía, o la
  /// fecha del documento más los meses de garantía que indica. Null si no se
  /// puede deducir.
  DateTime? get garantiaHastaDeducida {
    final s = sugerencia;
    if (s == null) return null;
    if (s.tipo == TipoDocumento.garantia && s.fechaVencimiento != null) {
      return s.fechaVencimiento;
    }
    final meses = s.garantiaMeses;
    final fecha = s.fecha;
    if (meses != null && fecha != null) {
      return DateTime(fecha.year, fecha.month + meses, fecha.day);
    }
    return null;
  }

  /// Tipo de evento por defecto, el mismo que proponía la revisión.
  TipoRegistro get tipoRegistroSugerido =>
      tipoRegistro ?? tipoRegistroPorDefectoDeDocumento(sugerencia?.tipo);

  TipoDocumento get tipoDocumento => sugerencia?.tipo ?? TipoDocumento.otro;

  /// Título del evento: el que propone la IA o, como hasta ahora,
  /// «Factura · nº».
  String get tituloEventoSugerido {
    final titulo = sugerencia?.titulo?.trim();
    if (titulo != null && titulo.isNotEmpty) return titulo;
    return tituloEventoDeDocumento(
      tipoDocumento,
      sugerencia?.numeroReferencia,
    );
  }
}

/// Tipo de evento por defecto según el documento.
TipoRegistro tipoRegistroPorDefectoDeDocumento(TipoDocumento? t) =>
    switch (t) {
      TipoDocumento.factura ||
      TipoDocumento.presupuesto => TipoRegistro.reparacion,
      _ => TipoRegistro.nota,
    };

/// «Factura · 123» o «Factura»: el título del evento que nace de un
/// documento.
String tituloEventoDeDocumento(TipoDocumento tipo, String? numero) {
  final n = numero?.trim() ?? '';
  return n.isNotEmpty
      ? '${nombreTipoDocumento(tipo)} · $n'
      : nombreTipoDocumento(tipo);
}

/// Campos de «Datos del documento»: lo propio del papel, que no es del
/// elemento ni del evento. Se guarda en el Documento, como hasta ahora.
class DatosDocumentoForm {
  DatosDocumentoForm(DocumentoAdjunto adjunto)
    : tipo = adjunto.tipoDocumento,
      fechaVencimiento = adjunto.sugerencia?.fechaVencimiento,
      numeroCtrl = TextEditingController(
        text: adjunto.sugerencia?.numeroReferencia ?? '',
      ),
      nifCtrl = TextEditingController(text: adjunto.sugerencia?.nifCif ?? ''),
      baseCtrl = TextEditingController(
        text: _importe(adjunto.sugerencia?.baseImponible),
      ),
      impuestosCtrl = TextEditingController(
        text: _importe(adjunto.sugerencia?.impuestos),
      ),
      descripcionCtrl = TextEditingController(
        text: adjunto.sugerencia?.descripcionTrabajo ?? '',
      ),
      garantiaCtrl = TextEditingController(
        text: adjunto.sugerencia?.garantiaTexto ?? '',
      ),
      observacionesCtrl = TextEditingController(
        text: adjunto.sugerencia?.observaciones ?? '',
      ),
      revisar = adjunto.revisar;

  TipoDocumento tipo;
  DateTime? fechaVencimiento;
  final TextEditingController numeroCtrl;
  final TextEditingController nifCtrl;
  final TextEditingController baseCtrl;
  final TextEditingController impuestosCtrl;

  /// Solo se muestra en el formulario de elemento (en el de evento, la
  /// descripción es un campo propio del evento).
  final TextEditingController descripcionCtrl;
  final TextEditingController garantiaCtrl;
  final TextEditingController observacionesCtrl;

  /// La sección empieza plegada.
  bool expandida = false;

  /// «Revísalo» en la cabecera hasta que se despliega.
  bool revisar;
  String? errorBase;
  String? errorImpuestos;

  static String _importe(double? v) => v == null ? '' : importeParaEditar(v);

  /// Factura, presupuesto o justificante: tiene NIF, base e impuestos.
  bool get esFactura =>
      tipo == TipoDocumento.factura ||
      tipo == TipoDocumento.presupuesto ||
      tipo == TipoDocumento.justificante;

  bool get muestraNumero => tipo != TipoDocumento.manual;
  bool get muestraGarantiaTexto =>
      tipo == TipoDocumento.factura ||
      tipo == TipoDocumento.presupuesto ||
      tipo == TipoDocumento.garantia;
  bool get muestraVencimiento =>
      tipo != TipoDocumento.manual && tipo != TipoDocumento.justificante;

  /// «¿Ya está pagada?»: solo una factura o un justificante con importe.
  bool preguntarSiPagada(double? importe) =>
      (tipo == TipoDocumento.factura || tipo == TipoDocumento.justificante) &&
      (importe ?? 0) > 0;

  /// Valida la base y los impuestos; si algo falla, despliega la sección.
  bool validarImportes() {
    errorBase = esFactura ? validarImporte(baseCtrl.text) : null;
    errorImpuestos = esFactura ? validarImporte(impuestosCtrl.text) : null;
    final ok = errorBase == null && errorImpuestos == null;
    if (!ok) expandida = true;
    return ok;
  }

  static String? _texto(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  String? get numero => muestraNumero ? _texto(numeroCtrl) : null;
  String? get descripcion => _texto(descripcionCtrl);

  /// El Documento a guardar, con lo que aplica a su tipo.
  Documento construir({
    required List<String> urls,
    required List<PaginaDocumento> paginas,
    required DateTime? fecha,
    required String? proveedor,
    required double? importe,
    required String? descripcion,
    required String elementoId,
    required String registroId,
    required String? habitacionId,
    required bool creadoPorIA,
    DateTime? fechaVencimientoForzada,
  }) => Documento(
    id: '',
    url: urls.isEmpty ? '' : urls.first,
    nombreArchivo: paginas.isEmpty
        ? nombreTipoDocumento(tipo)
        : paginas.first.nombre,
    tipo: tipo,
    fecha: fecha,
    proveedor: proveedor,
    importe: importe,
    numeroReferencia: numero,
    fechaVencimiento:
        fechaVencimientoForzada ??
        (muestraVencimiento ? fechaVencimiento : null),
    nifCif: esFactura ? _texto(nifCtrl) : null,
    baseImponible: esFactura ? importeDe(baseCtrl.text) : null,
    impuestos: esFactura ? importeDe(impuestosCtrl.text) : null,
    descripcionTrabajo: descripcion,
    garantiaTexto: muestraGarantiaTexto ? _texto(garantiaCtrl) : null,
    observaciones: _texto(observacionesCtrl),
    archivosAdicionales: urls.skip(1).toList(),
    elementoId: elementoId,
    registroId: registroId,
    habitacionId: habitacionId,
    estadoIA: EstadoIA.confirmado,
    creadoPorIA: creadoPorIA,
  );

  void dispose() {
    numeroCtrl.dispose();
    nifCtrl.dispose();
    baseCtrl.dispose();
    impuestosCtrl.dispose();
    descripcionCtrl.dispose();
    garantiaCtrl.dispose();
    observacionesCtrl.dispose();
  }
}

/// Insignia discreta de un campo que ha rellenado la IA y el usuario aún
/// no ha tocado.
class InsigniaRevisalo extends StatelessWidget {
  const InsigniaRevisalo({super.key});

  static const texto = 'Revísalo';

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: context.colors.warning.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(ReparaRadius.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.auto_awesome_outlined,
            size: 12,
            color: context.colors.warningText,
          ),
          const SizedBox(width: 3),
          Text(
            texto,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: context.colors.warningText,
            ),
          ),
        ],
      ),
    );
  }
}

/// Insignia «Revísalo» como sufijo de un TextField, o null si no toca.
Widget? sufijoRevisalo(bool mostrar) => mostrar
    ? const Padding(
        padding: EdgeInsets.only(right: ReparaSpace.s2),
        child: InsigniaRevisalo(),
      )
    : null;

/// Un hijo con la insignia «Revísalo» a la derecha (botones de fecha,
/// chips...).
class ConRevisalo extends StatelessWidget {
  const ConRevisalo({required this.mostrar, required this.child, super.key});

  final bool mostrar;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!mostrar) return SizedBox(width: double.infinity, child: child);
    return Row(
      children: [
        Expanded(child: child),
        const SizedBox(width: ReparaSpace.s2),
        const InsigniaRevisalo(),
      ],
    );
  }
}

/// Cabecera del formulario con el documento adjunto: miniatura, «Documento
/// adjunto» y «Ver».
class CabeceraDocumentoAdjunto extends StatelessWidget {
  const CabeceraDocumentoAdjunto({required this.documento, super.key});

  final DocumentoAdjunto documento;

  @override
  Widget build(BuildContext context) {
    final paginas = documento.paginas;
    final primera = paginas.isEmpty ? null : paginas.first;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          key: const ValueKey('documento-adjunto'),
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(ReparaSpace.s3),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 66,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: context.colors.surfaceMuted,
                    borderRadius: BorderRadius.circular(ReparaRadius.sm),
                    border: Border.all(color: context.colors.border),
                  ),
                  child: primera == null || _esPdfPagina(primera)
                      ? Icon(
                          primera == null
                              ? Icons.description_outlined
                              : Icons.picture_as_pdf_outlined,
                          color: context.colors.inkMuted,
                        )
                      : Image.file(
                          primera.archivo,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Icon(
                            Icons.image_outlined,
                            color: context.colors.inkMuted,
                          ),
                        ),
                ),
                const SizedBox(width: ReparaSpace.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Documento adjunto', style: textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        primera == null
                            ? nombreTipoDocumento(documento.tipoDocumento)
                            : paginas.length > 1
                            ? '${paginas.length} páginas'
                            : primera.nombre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (primera != null)
                  TextButton(
                    key: const ValueKey('documento-adjunto-ver'),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PaginasDocumentoScreen(paginas: paginas),
                      ),
                    ),
                    child: const Text('Ver'),
                  ),
              ],
            ),
          ),
        ),
        if (documento.sugerencia?.confianza == 'baja') ...[
          const SizedBox(height: ReparaSpace.s3),
          Container(
            padding: const EdgeInsets.all(ReparaSpace.s3),
            decoration: BoxDecoration(
              color: context.colors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(ReparaRadius.sm),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 18,
                  color: context.colors.warning,
                ),
                const SizedBox(width: ReparaSpace.s2),
                Expanded(
                  child: Text(
                    'La IA no está muy segura de estos datos. Revísalos con más cuidado.',
                    style: textTheme.bodyLarge?.copyWith(
                      color: context.colors.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

bool _esPdfPagina(PaginaDocumento p) => p.mediaType == 'application/pdf';

/// Las páginas del documento escaneado a pantalla completa (aún no está
/// subido: se leen los archivos locales).
class PaginasDocumentoScreen extends StatelessWidget {
  const PaginasDocumentoScreen({required this.paginas, super.key});

  final List<PaginaDocumento> paginas;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          paginas.length > 1 ? '${paginas.length} páginas' : 'Documento',
          style: const TextStyle(color: Colors.white),
        ),
      ),
      body: PageView.builder(
        itemCount: paginas.length,
        itemBuilder: (context, i) {
          final p = paginas[i];
          if (_esPdfPagina(p)) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.picture_as_pdf_outlined,
                    size: 56,
                    color: Colors.white70,
                  ),
                  const SizedBox(height: ReparaSpace.s2),
                  Text(
                    p.nombre,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
            );
          }
          return Center(
            child: InteractiveViewer(
              maxScale: 4,
              child: Image.file(p.archivo, fit: BoxFit.contain),
            ),
          );
        },
      ),
    );
  }
}

/// «Datos del documento»: sección plegada al final del formulario, con lo
/// que aplica al tipo de documento.
class SeccionDatosDocumento extends StatelessWidget {
  const SeccionDatosDocumento({
    required this.datos,
    required this.onChanged,
    this.mostrarDescripcion = false,
    this.mostrarVencimiento = true,
    this.extra = const [],
    super.key,
  });

  final DatosDocumentoForm datos;

  /// Se llama tras cualquier cambio (para que el formulario se repinte).
  final VoidCallback onChanged;
  final bool mostrarDescripcion;
  final bool mostrarVencimiento;

  /// Campos del formulario que también van aquí (p. ej. «Aparecerá en el
  /// historial como»).
  final List<Widget> extra;

  Future<void> _elegirVencimiento(BuildContext context) async {
    final elegida = await showDatePicker(
      context: context,
      initialDate: datos.fechaVencimiento ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (elegida == null) return;
    datos.fechaVencimiento = elegida;
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final vencimiento = datos.fechaVencimiento;
    final etiquetaVencimiento = datos.tipo == TipoDocumento.garantia
        ? textoValidaHasta
        : 'Vencimiento';
    return Card(
      key: const ValueKey('seccion-datos-documento'),
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: const ValueKey('datos-documento-cabecera'),
            onTap: () {
              datos.expandida = !datos.expandida;
              datos.revisar = false;
              onChanged();
            },
            child: Padding(
              padding: const EdgeInsets.all(ReparaSpace.s4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Datos del documento',
                      style: textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: context.colors.brand,
                      ),
                    ),
                  ),
                  if (datos.revisar && !datos.expandida) ...[
                    const InsigniaRevisalo(),
                    const SizedBox(width: ReparaSpace.s2),
                  ],
                  Icon(
                    datos.expandida ? Icons.expand_less : Icons.expand_more,
                    color: context.colors.inkMuted,
                  ),
                ],
              ),
            ),
          ),
          if (datos.expandida)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ReparaSpace.s4,
                0,
                ReparaSpace.s4,
                ReparaSpace.s4,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<TipoDocumento>(
                    key: const ValueKey('datos-documento-tipo'),
                    initialValue: datos.tipo,
                    decoration: const InputDecoration(
                      labelText: 'Tipo de documento',
                    ),
                    items: TipoDocumento.values
                        .map(
                          (t) => DropdownMenuItem(
                            value: t,
                            child: Text(nombreTipoDocumento(t)),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      datos.tipo = v;
                      onChanged();
                    },
                  ),
                  if (datos.muestraNumero) ...[
                    const SizedBox(height: ReparaSpace.s3),
                    TextField(
                      controller: datos.numeroCtrl,
                      decoration: InputDecoration(
                        labelText: datos.esFactura
                            ? 'Número de factura/referencia'
                            : 'Número de referencia',
                      ),
                    ),
                  ],
                  if (datos.esFactura) ...[
                    const SizedBox(height: ReparaSpace.s3),
                    TextField(
                      controller: datos.nifCtrl,
                      decoration: const InputDecoration(
                        labelText: 'NIF/CIF (opcional)',
                      ),
                    ),
                    const SizedBox(height: ReparaSpace.s3),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: datos.baseCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) {
                              if (datos.errorBase != null) {
                                datos.errorBase = null;
                                onChanged();
                              }
                            },
                            decoration: InputDecoration(
                              labelText: 'Base imponible (€)',
                              errorText: datos.errorBase,
                              errorMaxLines: 3,
                            ),
                          ),
                        ),
                        const SizedBox(width: ReparaSpace.s3),
                        Expanded(
                          child: TextField(
                            controller: datos.impuestosCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            onChanged: (_) {
                              if (datos.errorImpuestos != null) {
                                datos.errorImpuestos = null;
                                onChanged();
                              }
                            },
                            decoration: InputDecoration(
                              labelText: 'Impuestos (€)',
                              errorText: datos.errorImpuestos,
                              errorMaxLines: 3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (mostrarVencimiento && datos.muestraVencimiento) ...[
                    const SizedBox(height: ReparaSpace.s3),
                    OutlinedButton.icon(
                      key: const ValueKey('datos-documento-vencimiento'),
                      onPressed: () => _elegirVencimiento(context),
                      icon: const Icon(Icons.event_outlined, size: 16),
                      label: Text(
                        vencimiento == null
                            ? etiquetaVencimiento
                            : '$etiquetaVencimiento ${vencimiento.day}/${vencimiento.month}/${vencimiento.year}',
                      ),
                    ),
                  ],
                  if (mostrarDescripcion) ...[
                    const SizedBox(height: ReparaSpace.s3),
                    TextField(
                      controller: datos.descripcionCtrl,
                      minLines: 1,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Descripción del servicio/reparación',
                      ),
                    ),
                  ],
                  if (datos.muestraGarantiaTexto) ...[
                    const SizedBox(height: ReparaSpace.s3),
                    TextField(
                      controller: datos.garantiaCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Garantía indicada (opcional)',
                      ),
                    ),
                  ],
                  const SizedBox(height: ReparaSpace.s3),
                  TextField(
                    controller: datos.observacionesCtrl,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Observaciones',
                    ),
                  ),
                  ...extra,
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// «Posible documento duplicado» antes de guardar, igual que la revisión
/// del documento. true = seguir guardando.
Future<bool> confirmarSiDocumentoDuplicado(
  BuildContext context, {
  required String casaId,
  required String? proveedor,
  required double? importe,
  required DateTime? fecha,
  String? elementoId,
}) async {
  final duplicado = await DocumentoService.posibleDuplicado(
    casaId,
    proveedor: proveedor,
    importe: importe,
    fecha: fecha,
    elementoId: elementoId,
  );
  if (!duplicado || !context.mounted) return true;
  return AppDialog.confirm(
    context,
    title: 'Posible documento duplicado',
    message:
        'Ya existe un documento del mismo proveedor, importe y fecha en esta casa. ¿Guardar de todas formas?',
    confirmLabel: 'Guardar igualmente',
  );
}

/// Sube las páginas del documento (misma carpeta que la revisión del
/// documento: sin evento todavía).
Future<List<String>> subirPaginasDocumento(
  String casaId,
  List<PaginaDocumento> paginas, {
  required String elementoId,
}) async {
  final urls = <String>[];
  for (final p in paginas) {
    urls.add(
      await DocumentoService.subirArchivo(
        casaId,
        p.archivo,
        p.nombre,
        elementoId: elementoId,
      ),
    );
  }
  return urls;
}

/// Guarda el Documento, lo enlaza a su evento y, si es una factura ya
/// pagada, apunta el pago con la propia factura como comprobante: mismo
/// orden y servicios que la revisión del documento. Si el pago falla, el
/// documento ya está guardado: se devuelve pagoFallido para avisar.
Future<({String documentoId, bool pagoFallido})> archivarDocumentoAdjunto({
  required String casaId,
  required String elementoId,
  required String registroId,
  required Documento documento,
  required bool registrarPago,
}) async {
  final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
  final documentoId = await DocumentoService.crear(
    casaId,
    documento,
    createdBy: uid,
  );
  unawaited(AnalyticsService.firstDocumentUploaded());
  unawaited(AnalyticsService.documentConfirmed(comoBorrador: false));
  await RegistroService.actualizar(casaId, elementoId, registroId, {
    'documentoIds': [documentoId],
  });
  var pagoFallido = false;
  final importe = documento.importe;
  if (registrarPago && importe != null) {
    try {
      await PagoService.crear(
        casaId,
        elementoId,
        registroId,
        Pago(
          id: '',
          fecha: fechaPagoFactura(documento.fecha),
          importe: importe,
          concepto: nombreTipoDocumento(documento.tipo),
          comprobante: documento.url.isEmpty ? null : documento.url,
        ),
        clientRequestId: 'factura-$documentoId',
      );
    } catch (e, st) {
      AppError.registrar(e, st);
      pagoFallido = true;
    }
  }
  return (documentoId: documentoId, pagoFallido: pagoFallido);
}

/// Mensaje al terminar de guardar un formulario con documento.
String mensajeDocumentoArchivado({required bool pagoFallido}) => pagoFallido
    ? 'Documento guardado, pero no se pudo apuntar el pago. '
          'Apúntalo desde el evento.'
    : 'Documento archivado en el historial.';
