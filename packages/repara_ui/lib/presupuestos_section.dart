// packages/repara_ui/lib/presupuestos_section.dart
//
// Sección de presupuestos formales (secciones 15-18 del spec), reutilizada
// tanto en la ficha de registro de Hogar (rol propietario: aceptar/rechazar)
// como en la de Pro (rol profesional: crear, enviar, versionar). Los totales
// mostrados aquí son solo para revisión visual -- los que cuentan de verdad
// son los que calcula el servidor en Cloud Functions.
//
// Rediseño de fidelidad visual (octubre 2026), misma identidad "REPARA
// Professional" que pagos_section.dart/cambio_alcance_section.dart (la
// pantalla hermana recién revisada): espaciados y radio de la hoja
// tokenizados, mismo padding de tarjeta (ReparaSpace.s4) que _CambioCard.
// PresupuestoCard se mantiene como Card (no IosRow): título+estado,
// líneas de detalle, divisor, subtotal/IVA/total y botones de enviar o
// aceptar/rechazar -- mucho más contenido del que un IosRow (icono+título+
// subtítulo+trailing) puede representar; mismo criterio ya aplicado a
// _CambioCard en cambio_alcance_section.dart.
import 'dart:async';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/conceptos_frecuentes_service.dart';
import 'package:repara_core/documento.dart'
    show Documento, OrigenDocumento, TipoDocumento;
import 'package:repara_core/documento_service.dart'
    show DocumentoService, PaginaDocumento, SugerenciaIA;
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/importe_entrada.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/registro.dart' show RolEnTrabajo;
import 'package:shared_preferences/shared_preferences.dart';

import 'abrir_protegido.dart';
import 'adjunto_ia.dart';
import 'app_dialog.dart';
import 'app_error.dart';
import 'aviso_en_linea.dart';
import 'package:repara_core/design_tokens.dart';
import 'documento_ficha.dart' show archivosDelDocumento, esUrlPdf;
import 'ficha_trabajo/revisar_hoja.dart' show textoNoSePuedeDeshacer;
import 'foto_ampliada_screen.dart';
import 'importe_se_guardara.dart';
import 'presupuesto_pdf.dart';

// Plantilla de presupuesto (auditoría de producto, octubre 2026): recuerda
// en este dispositivo las líneas del último presupuesto creado desde cero
// por este profesional, para no volver a teclear lo mismo en cada trabajo
// parecido. Local, no por Firestore -- evita abrir una vía de lectura
// entre casas distintas solo para esto.
const _claveUltimaPlantilla = 'repara_ultima_plantilla_presupuesto';

class PresupuestosSection extends StatelessWidget {
  const PresupuestosSection({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
    required this.rol,
    this.registroTitulo,
    this.elementoNombre,
    this.casaNombre,
    this.profesionalNombre,
    this.verificarAcceso,
    this.accionEnCabecera = true,
    super.key,
  });

  final String casaId;
  final String elementoId;
  final String registroId;
  final RolEnTrabajo rol;

  /// false en la ficha común de Pro (CEO, 2026-12-23): se crea solo desde
  /// el botón fijo de abajo, sin enlace en el estado vacío (CEO,
  /// 2026-12-24).
  final bool accionEnCabecera;

  /// Gate antes de abrir un PDF adjunto al presupuesto (biometría en la app
  /// real, mismo que PagosSection). null: se abre sin gate.
  final VerificarAccesoDocumento? verificarAcceso;

  /// Contexto para "Descargar PDF" (ampliación Fase 3, noviembre 2026) --
  /// opcionales porque el lado profesional no tiene acceso de lectura a la
  /// casa (ver registro_pro_detail_screen.dart), así que [casaNombre] no
  /// siempre está disponible. Un PDF sin alguno de estos campos simplemente
  /// omite esa línea, nunca inventa un valor de relleno.
  final String? registroTitulo;
  final String? elementoNombre;
  final String? casaNombre;
  final String? profesionalNombre;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Presupuesto>>(
      stream: PresupuestoService.streamPresupuestos(
        casaId,
        elementoId,
        registroId,
      ),
      builder: (context, snapshot) {
        final presupuestos = snapshot.data ?? [];
        final ultimo = presupuestos.isEmpty ? null : presupuestos.first;
        final puedeCrearNuevo =
            rol == RolEnTrabajo.profesional &&
            (ultimo == null || ultimo.estado == EstadoPresupuesto.rechazado);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Presupuestos',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (puedeCrearNuevo && accionEnCabecera)
                  TextButton.icon(
                    onPressed: () => _abrirEditor(
                      context,
                      presupuestoAnteriorId:
                          ultimo?.estado == EstadoPresupuesto.rechazado
                          ? ultimo!.id
                          : null,
                    ),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(
                      ultimo != null ? 'Nueva versión' : 'Crear presupuesto',
                    ),
                  ),
              ],
            ),
            if (presupuestos.isEmpty)
              const EmptyHint(
                message: 'Sin presupuestos todavía.',
                icon: Icons.request_quote_outlined,
              )
            else
              ...presupuestos.map(
                (p) => PresupuestoCard(
                  casaId: casaId,
                  elementoId: elementoId,
                  registroId: registroId,
                  presupuesto: p,
                  rol: rol,
                  registroTitulo: registroTitulo,
                  elementoNombre: elementoNombre,
                  casaNombre: casaNombre,
                  profesionalNombre: profesionalNombre,
                  verificarAcceso: verificarAcceso,
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _abrirEditor(
    BuildContext context, {
    String? presupuestoAnteriorId,
  }) => mostrarEditorPresupuesto(
    context,
    casaId: casaId,
    elementoId: elementoId,
    registroId: registroId,
    presupuestoAnteriorId: presupuestoAnteriorId,
  );
}

/// Abre el editor de presupuesto del profesional. Es la misma hoja desde la
/// ficha del trabajo y desde la pantalla Presupuestos de Pro (diseño
/// 2026-12-22, sección 1.2: cada acción de una sola manera).
/// [presupuestoAnteriorId]: el rechazado del que esta es nueva versión.
Future<void> mostrarEditorPresupuesto(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required String registroId,
  String? presupuestoAnteriorId,
  Presupuesto? borrador,
}) {
  // El presupuesto ya hecho (foto o PDF) se adjunta DENTRO de la hoja con
  // «Añadir foto o documento» y la IA rellena las líneas (CEO, diciembre
  // 2026) -- sustituye al antiguo «Subir PDF del presupuesto», que lo
  // enviaba sin dejar revisar las líneas.
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(ReparaRadius.lg),
      ),
    ),
    builder: (_) => _EditorPresupuestoSheet(
      casaId: casaId,
      elementoId: elementoId,
      registroId: registroId,
      presupuestoAnteriorId: presupuestoAnteriorId,
      borrador: borrador,
    ),
  );
}

/// Tarjeta de un presupuesto (estado, líneas, subtotal, IVA, total,
/// observaciones, adjuntos y acciones según el rol). La usa la sección de
/// la ficha y el detalle de presupuesto de Pro.
class PresupuestoCard extends StatefulWidget {
  const PresupuestoCard({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
    required this.presupuesto,
    required this.rol,
    this.registroTitulo,
    this.elementoNombre,
    this.casaNombre,
    this.profesionalNombre,
    this.verificarAcceso,
    this.registroCerrado = false,
    super.key,
  });

  final String casaId;
  final String elementoId;
  final String registroId;
  final Presupuesto presupuesto;
  final RolEnTrabajo rol;

  /// Trabajo pendiente de confirmar, de pago, terminado o archivado: el
  /// servidor ya no admite responder ni enviar (QA 2027-01-01, B-02/D-07).
  final bool registroCerrado;
  final String? registroTitulo;
  final String? elementoNombre;
  final String? casaNombre;
  final String? profesionalNombre;
  final VerificarAccesoDocumento? verificarAcceso;

  @override
  State<PresupuestoCard> createState() => PresupuestoCardState();
}

class PresupuestoCardState extends State<PresupuestoCard> {
  // Sin esto, un doble toque en una conexión lenta podía disparar dos
  // llamadas a responderPresupuesto/enviarPresupuesto antes de que el
  // StreamBuilder de arriba repintara con el nuevo estado y ocultara estos
  // botones -- el servidor ya lo bloquea (transacción con comprobación de
  // estado), pero la segunda llamada le enseñaba al usuario un error
  // confuso por una acción que en realidad ya se había completado bien.
  bool _procesando = false;

  // warningText, no warning -- el ámbar base no llega a 4.5:1 de contraste
  // como texto (auditoría de accesibilidad, octubre 2026), solo vale como
  // icono o como fondo tenue.
  Color _colorEstado(BuildContext context) =>
      switch (widget.presupuesto.estado) {
        EstadoPresupuesto.borrador => context.colors.inkMuted,
        EstadoPresupuesto.enviado => context.colors.warningText,
        EstadoPresupuesto.aceptado => context.colors.successText,
        EstadoPresupuesto.rechazado => context.colors.errorText,
        EstadoPresupuesto.cancelado => context.colors.inkMuted,
      };

  Future<void> _responder(BuildContext context, bool aceptar) async {
    // Con confirmación, igual que la hoja «Revisar» (QA 2027-01-01, MB-06):
    // un toque accidental aceptaba o rechazaba dinero.
    final importe = '${widget.presupuesto.total.euros} €';
    final confirmado = await AppDialog.confirm(
      context,
      title: aceptar
          ? '¿Aceptar el presupuesto de $importe?'
          : '¿Rechazar el presupuesto de $importe?',
      message: textoNoSePuedeDeshacer,
      cancelLabel: 'Volver',
      confirmLabel: aceptar ? 'Sí, aceptar' : 'Sí, rechazar',
      destructive: !aceptar,
    );
    if (!confirmado || !context.mounted) return;
    setState(() => _procesando = true);
    try {
      await PresupuestoService.responder(
        casaId: widget.casaId,
        elementoId: widget.elementoId,
        registroId: widget.registroId,
        presupuestoId: widget.presupuesto.id,
        aceptar: aceptar,
      );
      unawaited(
        aceptar
            ? AnalyticsService.quoteAccepted()
            : AnalyticsService.quoteRejected(),
      );
    } on FirebaseFunctionsException catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          e.message ?? 'No se pudo responder al presupuesto.',
          error: e,
          stackTrace: st,
        );
      }
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo responder al presupuesto.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  Future<void> _enviar(BuildContext context) async {
    final confirmado = await AppDialog.confirm(
      context,
      title:
          '¿Enviar el presupuesto de ${widget.presupuesto.total.euros} € a tu cliente?',
      message: 'Después ya no podrás corregirlo: solo mandar otra versión '
          'si lo rechaza.',
      cancelLabel: 'Volver',
      confirmLabel: 'Sí, enviar',
    );
    if (!confirmado || !context.mounted) return;
    setState(() => _procesando = true);
    try {
      await PresupuestoService.enviar(
        casaId: widget.casaId,
        elementoId: widget.elementoId,
        registroId: widget.registroId,
        presupuestoId: widget.presupuesto.id,
      );
      if (context.mounted) {
        AppError.showSuccess(context, 'Presupuesto enviado.');
      }
    } on FirebaseFunctionsException catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          e.message ?? 'No se pudo enviar el presupuesto.',
          error: e,
          stackTrace: st,
        );
      }
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo enviar el presupuesto.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  Future<void> _descargarPdf(BuildContext context) async {
    try {
      await PresupuestoPdf.descargar(
        context,
        presupuesto: widget.presupuesto,
        registroTitulo: widget.registroTitulo ?? 'Presupuesto',
        elementoNombre: widget.elementoNombre,
        casaNombre: widget.casaNombre,
        profesionalNombre: widget.profesionalNombre,
      );
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo generar el PDF.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final presupuesto = widget.presupuesto;
    final fecha = presupuesto.fechaEnvio ?? presupuesto.fechaCreacion;
    return Card(
      margin: const EdgeInsets.only(bottom: ReparaSpace.s2),
      child: Padding(
        padding: const EdgeInsets.all(ReparaSpace.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Presupuesto #${presupuesto.numero} · v${presupuesto.version}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Descargar PDF',
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _descargarPdf(context),
                ),
                Container(
                  // Mismas dimensiones (10/4) que la píldora gemela de
                  // cambio_alcance_section.dart y estado_registro_chip.dart --
                  // no se tokenizan a propósito para que las tres píldoras
                  // de estado de la app sigan midiendo exactamente lo mismo.
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _colorEstado(context).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(ReparaRadius.pill),
                  ),
                  child: Text(
                    _nombreEstado(presupuesto.estado).toUpperCase(),
                    style: TextStyle(
                      color: _colorEstado(context),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ],
            ),
            if (fecha != null) ...[
              const SizedBox(height: 2),
              Text(
                DateFormat('d MMM yyyy', 'es_ES').format(fecha),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: ReparaSpace.s3),
            ...presupuesto.lineas.map(
              (l) => Padding(
                padding: const EdgeInsets.symmetric(vertical: ReparaSpace.s1),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        '${l.descripcion} (${numeroEs(l.cantidad)})',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    const SizedBox(width: ReparaSpace.s2),
                    Text(
                      '${l.importeSinIva.euros} €',
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: ReparaSpace.s3),
              child: Divider(height: 1, color: context.colors.border),
            ),
            Text(
              'Subtotal ${presupuesto.subtotal.euros} € · IVA ${presupuesto.iva.euros} €',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: ReparaSpace.s1),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Total',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: context.colors.inkMuted,
                  ),
                ),
                Text(
                  '${presupuesto.total.euros} €',
                  style: ReparaText.amount(context, large: true),
                ),
              ],
            ),
            if (presupuesto.notas != null &&
                presupuesto.notas!.trim().isNotEmpty) ...[
              const SizedBox(height: ReparaSpace.s3),
              Text(
                'Observaciones',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: context.colors.inkMuted,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                presupuesto.notas!.trim(),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
            // Vista previa del documento o las fotos del presupuesto, como
            // ya tenían los cambios (prueba del padre del CEO, diciembre
            // 2026).
            _AdjuntosPresupuesto(
              casaId: widget.casaId,
              elementoId: widget.elementoId,
              registroId: widget.registroId,
              presupuesto: presupuesto,
              verificarAcceso: widget.verificarAcceso,
            ),
            if (presupuesto.estado == EstadoPresupuesto.borrador &&
                widget.rol == RolEnTrabajo.profesional &&
                !widget.registroCerrado) ...[
              const SizedBox(height: ReparaSpace.s3),
              OutlinedButton.icon(
                key: const ValueKey('presupuesto-corregir-borrador'),
                onPressed: _procesando
                    ? null
                    : () => mostrarEditorPresupuesto(
                        context,
                        casaId: widget.casaId,
                        elementoId: widget.elementoId,
                        registroId: widget.registroId,
                        borrador: presupuesto,
                      ),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Corregir'),
              ),
              const SizedBox(height: ReparaSpace.s2),
              FilledButton(
                onPressed: _procesando ? null : () => _enviar(context),
                child: _procesando
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Enviar al propietario'),
              ),
            ],
            if (presupuesto.estado == EstadoPresupuesto.enviado &&
                widget.rol == RolEnTrabajo.propietario &&
                !widget.registroCerrado) ...[
              const SizedBox(height: ReparaSpace.s3),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _procesando
                          ? null
                          : () => _responder(context, false),
                      child: const Text('Rechazar'),
                    ),
                  ),
                  const SizedBox(width: ReparaSpace.s2),
                  Expanded(
                    child: FilledButton(
                      onPressed: _procesando
                          ? null
                          : () => _responder(context, true),
                      child: _procesando
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Aceptar'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Documentos del evento que son el adjunto de [p] (foto o PDF del
/// presupuesto): los guardados desde el editor (origen presupuesto con su
/// id) y el PDF subido desde Documentos y enviado luego como presupuesto
/// con «¿Enviarlo como presupuesto?» -- ese documento es manual (Pro no
/// puede editarlo después), pero las notas del presupuesto lo nombran
/// («Detalle completo en el documento adjunto «x.pdf»…», ver
/// presupuesto_desde_documento.dart).
@visibleForTesting
List<Documento> documentosDelPresupuesto(Presupuesto p, List<Documento> documentos) {
  final notas = p.notas ?? '';
  return documentos.where((d) {
    if (d.origen == OrigenDocumento.presupuesto) return d.origenId == p.id;
    return d.origen == OrigenDocumento.manual &&
        d.tipo == TipoDocumento.presupuesto &&
        d.nombreArchivo.isNotEmpty &&
        notas.contains('«${d.nombreArchivo}»');
  }).toList();
}

/// Tira de miniaturas (70×70, igual que las fotos de un cambio) con todas
/// las páginas de los documentos adjuntos al presupuesto. Una foto se
/// amplía; un PDF se abre con el visor protegido. Nada si no hay adjunto.
class _AdjuntosPresupuesto extends StatelessWidget {
  const _AdjuntosPresupuesto({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
    required this.presupuesto,
    this.verificarAcceso,
  });

  final String casaId;
  final String elementoId;
  final String registroId;
  final Presupuesto presupuesto;
  final VerificarAccesoDocumento? verificarAcceso;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Documento>>(
      // Mismo stream compartido que la lista de Documentos del evento
      // (elementoId + registroId: las reglas solo dejan listar al
      // profesional si la consulta fija los dos).
      stream: DocumentoService.streamDocumentos(
        casaId,
        elementoId: elementoId,
        registroId: registroId,
      ),
      builder: (context, snapshot) {
        final archivos = <({String url, bool pdf})>[
          for (final d in documentosDelPresupuesto(
            presupuesto,
            snapshot.data ?? const [],
          ))
            for (final url in archivosDelDocumento(d))
              (
                url: url,
                pdf: esUrlPdf(url) ||
                    (url == d.url &&
                        d.nombreArchivo.toLowerCase().endsWith('.pdf')),
              ),
        ];
        if (archivos.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: ReparaSpace.s3),
          child: SizedBox(
            height: 70,
            child: ListView.separated(
              key: ValueKey('presupuesto-adjuntos-${presupuesto.id}'),
              scrollDirection: Axis.horizontal,
              itemCount: archivos.length,
              separatorBuilder: (_, _) => const SizedBox(width: ReparaSpace.s2),
              itemBuilder: (context, i) {
                final a = archivos[i];
                return GestureDetector(
                  onTap: () => a.pdf
                      ? abrirArchivoProtegido(
                          context,
                          a.url,
                          verificarAcceso: verificarAcceso,
                        )
                      : Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FotoAmpliadaScreen(url: a.url),
                          ),
                        ),
                  child: Container(
                    width: 70,
                    height: 70,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: context.colors.surfaceMuted,
                      borderRadius: BorderRadius.circular(ReparaRadius.xs),
                      border: Border.all(color: context.colors.border),
                    ),
                    child: a.pdf
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.picture_as_pdf_outlined,
                                color: context.colors.inkMuted,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'PDF',
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(color: context.colors.inkMuted),
                              ),
                            ],
                          )
                        : CachedNetworkImage(
                            imageUrl: a.url,
                            fit: BoxFit.cover,
                            // ~3x el tamaño real, igual que en los cambios.
                            memCacheWidth: 210,
                            placeholder: (context, url) =>
                                Container(color: context.colors.surfaceMuted),
                            errorWidget: (context, url, error) => Icon(
                              Icons.broken_image_outlined,
                              color: context.colors.inkFaint,
                            ),
                          ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _EditorPresupuestoSheet extends StatefulWidget {
  const _EditorPresupuestoSheet({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
    this.presupuestoAnteriorId,
    this.borrador,
  });

  final String casaId;
  final String elementoId;
  final String registroId;
  final String? presupuestoAnteriorId;

  /// Borrador que se corrige (QA 2027-01-01, D-04: un importe mal puesto
  /// en un borrador no tenía marcha atrás). null = presupuesto nuevo.
  final Presupuesto? borrador;

  @override
  State<_EditorPresupuestoSheet> createState() =>
      _EditorPresupuestoSheetState();
}

class _LineaEnEdicion {
  final descripcionCtrl = TextEditingController();
  final cantidadCtrl = TextEditingController(text: '1');
  final precioCtrl = TextEditingController();
  final ivaCtrl = TextEditingController(text: '21');

  /// Error del campo Precio tras intentar guardar (null si no hay).
  String? precioError;

  /// Errores de Cantidad e IVA tras intentar guardar: antes «dos» o vacío
  /// se guardaba como 1 y «10%» como 21 sin avisar (QA 2027-01-01, B-03).
  String? cantidadError;
  String? ivaError;

  /// Error del campo Descripción tras intentar guardar sin ninguna línea
  /// descrita (null si no hay).
  String? descripcionError;
}

/// Precio de una línea tal como lo escribe el profesional ("180", "180,50",
/// "180.50 €"). Devuelve null si está vacío, no es un número o es negativo
/// -- antes un precio vacío se guardaba en silencio como 0 € (revisión de
/// Pro, 2026-12-04). Un 0 escrito a propósito sí vale (p. ej. "Desplazamiento
/// gratis").
double? parsearPrecioLinea(String texto) => _lecturaPrecio(texto).valor;

// Precio unitario: hasta 4 decimales (líneas leídas por la IA con
// precios por unidad muy pequeños); el resto, igual que cualquier importe.
LecturaImporte _lecturaPrecio(String texto) =>
    leerNumeroEs(texto, maxDecimales: 4);

/// Errores de una línea del presupuesto (null = vale). Nada se sustituye en
/// silencio: cantidad vacía o «dos», IVA «diez» o precio «1.200,5.0» dan un
/// mensaje en su campo (QA 2027-01-01, B-03 y J-08).
@visibleForTesting
({String? cantidad, String? precio, String? iva}) erroresLineaPresupuesto({
  required String cantidad,
  required String precio,
  required String iva,
}) {
  final c = leerCantidad(cantidad);
  final p = _lecturaPrecio(precio);
  final i = leerPorcentaje(iva);
  return (
    cantidad: c.vacio
        ? 'Pon la cantidad'
        : (c.error ?? (c.valor! <= 0 ? 'Mayor que 0' : null)),
    precio: p.vacio ? 'Pon un precio' : p.error,
    iva: i.vacio
        ? 'Pon el IVA (0 si no lleva)'
        : (i.error ?? (i.valor! > 100 ? 'Como mucho 100' : null)),
  );
}

/// Cómo terminó «Enviar al propietario» en el editor.
enum _ResultadoEnvio { enviado, soloBorrador }

class _EditorPresupuestoSheetState extends State<_EditorPresupuestoSheet> {
  final _notasCtrl = TextEditingController();
  final List<_LineaEnEdicion> _lineas = [_LineaEnEdicion()];
  bool _guardando = false;
  // Error al guardar, dentro de la hoja: un SnackBar saldría detrás de
  // ella y no se vería (prueba del CEO, 2026-12-05).
  String? _errorAccion;
  bool _desdePlantilla = false;
  List<ConceptoFrecuente> _conceptos = const [];

  // «Añadir foto o documento» (CEO, diciembre 2026): el presupuesto ya
  // hecho del profesional. La IA rellena las líneas y las notas; él las
  // revisa y nada se envía solo. Se guarda como Documento del evento al
  // guardar o enviar el presupuesto, no antes (si cierra la hoja, no queda
  // nada a medias).
  List<PaginaDocumento>? _adjunto;
  SugerenciaIA? _sugerencia;
  EstadoLecturaIA? _estadoLectura;
  String? _mensajeLectura;
  // Cada lectura tiene su número: si el profesional quita o cambia el
  // adjunto mientras la IA lee, la respuesta antigua se ignora.
  int _lecturaActual = 0;
  // Líneas que puso la IA con el adjunto anterior: si el profesional cambia
  // de documento, se sustituyen (no se duplican).
  Set<_LineaEnEdicion> _lineasDeLaIA = {};

  bool get _leyendo => _estadoLectura == EstadoLecturaIA.leyendo;

  Future<void> _anadirAdjunto() async {
    final paginas = await elegirFotoODocumento(context);
    if (!mounted || paginas == null || paginas.isEmpty) return;
    final lectura = ++_lecturaActual;
    setState(() {
      _adjunto = paginas;
      _sugerencia = null;
      _estadoLectura = EstadoLecturaIA.leyendo;
      _mensajeLectura = null;
      _errorAccion = null;
    });
    final resultado = await leerAdjuntoConIA(paginas);
    if (!mounted || lectura != _lecturaActual) return;
    final sugerencia = resultado.sugerencia;
    if (sugerencia == null) {
      setState(() {
        _estadoLectura = EstadoLecturaIA.error;
        _mensajeLectura = resultado.error;
      });
      return;
    }
    _aplicarSugerencia(sugerencia);
  }

  void _quitarAdjunto() {
    setState(() {
      _lecturaActual++;
      _adjunto = null;
      _sugerencia = null;
      _estadoLectura = null;
      _mensajeLectura = null;
    });
  }

  /// Vuelca lo que leyó la IA en el formulario, siempre editable. Las
  /// líneas sustituyen a las que hubiera si estaban vacías, venían de la
  /// plantilla o de un adjunto anterior; si el profesional ya había escrito
  /// alguna, se añaden detrás (nunca se pierde lo que tecleó). Las notas,
  /// solo si estaban vacías.
  void _aplicarSugerencia(SugerenciaIA s) {
    final lineas = lineasDesdeSugerencia(s);
    final notas = s.notas?.trim() ?? '';
    setState(() {
      _sugerencia = s;
      if (lineas.isEmpty) {
        _estadoLectura = EstadoLecturaIA.error;
        _mensajeLectura =
            'La IA no encontró partidas ni importe en el documento. '
            'Puedes rellenarlo a mano.';
        return;
      }
      final escritas = _lineas
          .where(
            (l) =>
                l.descripcionCtrl.text.trim().isNotEmpty &&
                !_lineasDeLaIA.contains(l),
          )
          .toList();
      final reemplazar = _desdePlantilla || escritas.isEmpty;
      final nuevas = lineas
          .map(
            (l) => _LineaEnEdicion()
              ..descripcionCtrl.text = l.descripcion
              ..cantidadCtrl.text = numeroParaCampo(l.cantidad, decimales: 3)
              ..precioCtrl.text = numeroParaCampo(
                l.precioUnitario,
                decimales: 4,
              )
              ..ivaCtrl.text = numeroParaCampo(l.ivaPorcentaje),
          )
          .toList();
      _lineas
        ..clear()
        ..addAll(reemplazar ? nuevas : [...escritas, ...nuevas]);
      _lineasDeLaIA = nuevas.toSet();
      _desdePlantilla = false;
      if (notas.isNotEmpty && _notasCtrl.text.trim().isEmpty) {
        _notasCtrl.text = notas;
      }
      _estadoLectura = EstadoLecturaIA.leido;
      _mensajeLectura = s.lineas == null
          ? 'El documento no trae partidas: la IA ha creado una línea con '
                'su total. Revísala antes de enviar.'
          : 'La IA ha rellenado ${lineas.length == 1 ? 'una línea' : '${lineas.length} líneas'}. '
                'Revísalas antes de enviar.';
    });
  }

  /// Tras crear el presupuesto: guarda el adjunto (fotos o PDF, todas sus
  /// páginas) como Documento del evento, tipo Presupuesto y con su importe
  /// (es el documento del propio presupuesto). Si falla, el presupuesto ya
  /// está creado y se sigue: el documento es un extra, no puede tumbar el
  /// envío (el fallo queda registrado, ver guardarDocumentoDelEvento).
  Future<void> _guardarAdjuntoComoDocumento(
    List<String> urls, {
    required String? presupuestoId,
  }) async {
    final paginas = _adjunto;
    if (paginas == null || urls.isEmpty) return;
    await guardarDocumentoDelEvento(
      casaId: widget.casaId,
      elementoId: widget.elementoId,
      registroId: widget.registroId,
      urls: urls,
      nombreArchivo: paginas.first.nombre,
      tipo: TipoDocumento.presupuesto,
      sugerencia: _sugerencia,
      descripcionTrabajo: descripcionDocumentoPresupuesto(_sugerencia),
      origen: OrigenDocumento.presupuesto,
      origenId: presupuestoId,
      conImporte: true,
    );
  }

  @override
  void initState() {
    super.initState();
    // Solo tiene sentido ofrecer la plantilla en un presupuesto desde cero
    // -- una nueva versión ya parte de las líneas del anterior.
    final borrador = widget.borrador;
    if (borrador != null) {
      _lineas
        ..clear()
        ..addAll(
          borrador.lineas.map(
            (l) => _LineaEnEdicion()
              ..descripcionCtrl.text = l.descripcion
              ..cantidadCtrl.text = numeroParaCampo(l.cantidad, decimales: 3)
              ..precioCtrl.text = numeroParaCampo(
                l.precioUnitario,
                decimales: 4,
              )
              ..ivaCtrl.text = numeroParaCampo(l.ivaPorcentaje),
          ),
        );
      if (_lineas.isEmpty) _lineas.add(_LineaEnEdicion());
      _notasCtrl.text = borrador.notas ?? '';
    } else if (widget.presupuestoAnteriorId == null) {
      _cargarPlantilla();
    }
    // Los conceptos frecuentes, en cambio, son útiles siempre -- también al
    // crear una nueva versión tras un rechazo.
    _cargarConceptos();
  }

  Future<void> _cargarConceptos() async {
    final conceptos = await ConceptosFrecuentesService.listar();
    if (mounted) setState(() => _conceptos = conceptos);
  }

  void _insertarConcepto(ConceptoFrecuente c) {
    setState(
      () => _lineas.add(
        _LineaEnEdicion()
          ..descripcionCtrl.text = c.nombre
          ..precioCtrl.text = numeroParaCampo(c.precioUnitario)
          ..ivaCtrl.text = c.ivaPorcentaje.toStringAsFixed(0),
      ),
    );
  }

  Future<void> _eliminarConcepto(ConceptoFrecuente c) async {
    final confirmar = await AppDialog.confirm(
      context,
      title: '¿Quitar "${c.nombre}" de tus conceptos frecuentes?',
      confirmLabel: 'Quitar',
      destructive: true,
    );
    if (!confirmar) return;
    await ConceptosFrecuentesService.eliminar(c.nombre);
    await _cargarConceptos();
  }

  Future<void> _abrirNuevoConcepto() async {
    final nombreCtrl = TextEditingController();
    final precioCtrl = TextEditingController();
    final ivaCtrl = TextEditingController(text: '21');
    final guardado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: AppDialog.shape(),
        title: const Text('Nuevo concepto frecuente'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nombreCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Nombre (p.ej. Desplazamiento)',
              ),
            ),
            const SizedBox(height: ReparaSpace.s2),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: precioCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'Precio (€)'),
                  ),
                ),
                const SizedBox(width: ReparaSpace.s2),
                Expanded(
                  child: TextField(
                    controller: ivaCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(labelText: 'IVA %'),
                  ),
                ),
              ],
            ),
            ImporteSeGuardara(controller: precioCtrl),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );
    if (guardado != true || nombreCtrl.text.trim().isEmpty) return;
    await ConceptosFrecuentesService.guardar(
      ConceptoFrecuente(
        nombre: nombreCtrl.text.trim(),
        precioUnitario: parsearPrecioLinea(precioCtrl.text) ?? 0,
        ivaPorcentaje: leerPorcentaje(ivaCtrl.text).valor ?? 21,
      ),
    );
    await _cargarConceptos();
  }

  Future<void> _cargarPlantilla() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final json = prefs.getString(_claveUltimaPlantilla);
      if (json == null || !mounted) return;
      final lineas = (jsonDecode(json) as List).cast<Map<String, dynamic>>();
      if (lineas.isEmpty) return;
      setState(() {
        _lineas
          ..clear()
          ..addAll(
            lineas.map(
              (l) => _LineaEnEdicion()
                ..descripcionCtrl.text = l['descripcion'] as String? ?? ''
                ..cantidadCtrl.text = l['cantidad'] as String? ?? '1'
                ..precioCtrl.text = l['precio'] as String? ?? ''
                ..ivaCtrl.text = l['iva'] as String? ?? '21',
            ),
          );
        _desdePlantilla = true;
      });
    } catch (e) {
      // Plantilla local corrupta o ausente -- se sigue con una línea vacía,
      // nunca bloquea la creación de un presupuesto por esto.
    }
  }

  Future<void> _guardarPlantilla(List<_LineaEnEdicion> lineas) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final json = jsonEncode(
        lineas
            .map(
              (l) => {
                'descripcion': l.descripcionCtrl.text.trim(),
                'cantidad': l.cantidadCtrl.text.trim(),
                'precio': l.precioCtrl.text.trim(),
                'iva': l.ivaCtrl.text.trim(),
              },
            )
            .toList(),
      );
      await prefs.setString(_claveUltimaPlantilla, json);
    } catch (e) {
      // Guardar la plantilla es una comodidad, no algo crítico -- un fallo
      // aquí nunca debe impedir que el presupuesto ya guardado se vea bien.
    }
  }

  @override
  void dispose() {
    _notasCtrl.dispose();
    super.dispose();
  }

  double get _totalEstimado {
    var total = 0.0;
    for (final l in _lineas) {
      final cantidad = leerCantidad(l.cantidadCtrl.text).valor ?? 0;
      final precio = parsearPrecioLinea(l.precioCtrl.text) ?? 0;
      final iva = leerPorcentaje(l.ivaCtrl.text).valor ?? 0;
      total += cantidad * precio * (1 + iva / 100);
    }
    return total;
  }

  /// Guarda el presupuesto y, si [enviar], lo envía al propietario en el
  /// mismo paso (revisión de Pro, 2026-12-04: con "Guardar como borrador"
  /// como único botón, el profesional creía que lo había mandado y el
  /// cliente nunca lo recibía). "Guardar como borrador" sigue existiendo
  /// como acción secundaria.
  Future<void> _guardar({required bool enviar}) async {
    final lineasValidas = _lineas
        .where((l) => l.descripcionCtrl.text.trim().isNotEmpty)
        .toList();
    if (lineasValidas.isEmpty) {
      // En el campo, no con AppError.show: el SnackBar sale detrás de la
      // hoja modal y no se ve (prueba del CEO, 2026-12-05).
      setState(
        () => _lineas.first.descripcionError =
            'Añade al menos una línea con descripción.',
      );
      return;
    }
    var hayErrores = false;
    setState(() {
      for (final l in _lineas) {
        final conDescripcion = l.descripcionCtrl.text.trim().isNotEmpty;
        final errores = erroresLineaPresupuesto(
          cantidad: l.cantidadCtrl.text,
          precio: l.precioCtrl.text,
          iva: l.ivaCtrl.text,
        );
        l.precioError = conDescripcion ? errores.precio : null;
        l.cantidadError = conDescripcion ? errores.cantidad : null;
        l.ivaError = conDescripcion ? errores.iva : null;
        if (l.precioError != null ||
            l.cantidadError != null ||
            l.ivaError != null) {
          hayErrores = true;
        }
      }
    });
    if (hayErrores) return;

    setState(() {
      _guardando = true;
      _errorAccion = null;
    });
    try {
      // El archivo se sube ANTES de crear el presupuesto (si falla, no queda
      // un presupuesto sin su documento); el Documento se crea DESPUÉS (si
      // el presupuesto falla, no queda un documento huérfano). Mismo orden
      // que el PDF de un cambio de alcance.
      var urlsAdjunto = const <String>[];
      if (_adjunto != null) {
        try {
          urlsAdjunto = await subirPaginasDelRegistro(
            casaId: widget.casaId,
            elementoId: widget.elementoId,
            registroId: widget.registroId,
            paginas: _adjunto!,
          );
        } catch (e, st) {
          AppError.registrar(e, st);
          if (mounted) {
            setState(
              () => _errorAccion =
                  'No se pudo subir el documento. Inténtalo de nuevo o '
                  'quítalo para enviar el presupuesto sin él.',
            );
          }
          return;
        }
      }
      final lineas = lineasValidas
          .map(
            (l) => LineaPresupuesto(
              descripcion: l.descripcionCtrl.text.trim(),
              cantidad: leerCantidad(l.cantidadCtrl.text).valor!,
              precioUnitario: parsearPrecioLinea(l.precioCtrl.text)!,
              ivaPorcentaje: leerPorcentaje(l.ivaCtrl.text).valor!,
            ),
          )
          .toList();
      final notas = _notasCtrl.text.trim().isEmpty
          ? null
          : _notasCtrl.text.trim();
      final String? presupuestoId;
      if (widget.borrador != null) {
        await PresupuestoService.actualizarLineas(
          casaId: widget.casaId,
          elementoId: widget.elementoId,
          registroId: widget.registroId,
          presupuestoId: widget.borrador!.id,
          lineas: lineas,
          notas: notas,
        );
        presupuestoId = widget.borrador!.id;
      } else if (widget.presupuestoAnteriorId != null) {
        presupuestoId = await PresupuestoService.crearNuevaVersion(
          casaId: widget.casaId,
          elementoId: widget.elementoId,
          registroId: widget.registroId,
          presupuestoAnteriorId: widget.presupuestoAnteriorId!,
          lineas: lineas,
          notas: notas,
          garantiaMesesSugerida: _sugerencia?.garantiaMeses,
          revisionMesesSugerida: _sugerencia?.revisionMeses,
        );
      } else {
        presupuestoId = await PresupuestoService.crear(
          casaId: widget.casaId,
          elementoId: widget.elementoId,
          registroId: widget.registroId,
          lineas: lineas,
          notas: notas,
          garantiaMesesSugerida: _sugerencia?.garantiaMeses,
          revisionMesesSugerida: _sugerencia?.revisionMeses,
        );
      }
      await _guardarAdjuntoComoDocumento(
        urlsAdjunto,
        presupuestoId: presupuestoId,
      );
      if (widget.borrador == null) {
        unawaited(
          AnalyticsService.quoteCreated(numLineas: lineasValidas.length),
        );
      }
      if (widget.presupuestoAnteriorId == null && widget.borrador == null) {
        await _guardarPlantilla(lineasValidas);
      }

      if (!enviar) {
        if (mounted) {
          AppError.showSuccess(context, 'Presupuesto guardado como borrador.');
          Navigator.pop(context);
        }
        return;
      }

      // Ya está guardado: pase lo que pase con el envío, la hoja se cierra
      // para no crear un segundo borrador al reintentar. Si el envío falla,
      // el borrador queda con su botón «Enviar al propietario» en la tarjeta.
      final resultado = await _enviarRecienCreado(presupuestoId);
      if (!mounted) return;
      if (resultado == _ResultadoEnvio.enviado) {
        AppError.showSuccess(
          context,
          'Presupuesto enviado. Te avisaremos cuando responda.',
        );
      }
      Navigator.pop(context);
    } on FirebaseFunctionsException catch (e, st) {
      if (mounted) {
        AppError.registrar(e, st);
        setState(() => _errorAccion = e.message ?? 'No se pudo guardar el presupuesto.');
      }
    } catch (e, st) {
      if (mounted) {
        AppError.registrar(e, st);
        setState(() => _errorAccion = 'No se pudo guardar el presupuesto.');
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<_ResultadoEnvio> _enviarRecienCreado(String? presupuestoId) async {
    const aviso =
        'Presupuesto guardado como borrador, pero no se pudo enviar. '
        'Envíalo con el botón «Enviar al propietario» de su tarjeta.';
    if (presupuestoId == null) {
      if (mounted) AppError.show(context, aviso);
      return _ResultadoEnvio.soloBorrador;
    }
    try {
      await PresupuestoService.enviar(
        casaId: widget.casaId,
        elementoId: widget.elementoId,
        registroId: widget.registroId,
        presupuestoId: presupuestoId,
      );
      return _ResultadoEnvio.enviado;
    } on FirebaseFunctionsException catch (e, st) {
      if (mounted) {
        final motivo = e.message?.trim() ?? '';
        AppError.show(
          context,
          motivo.isEmpty ? aviso : 'Presupuesto guardado como borrador, pero no se pudo enviar: $motivo',
          error: e,
          stackTrace: st,
        );
      }
    } catch (e, st) {
      if (mounted) AppError.show(context, aviso, error: e, stackTrace: st);
    }
    return _ResultadoEnvio.soloBorrador;
  }

  @override
  Widget build(BuildContext context) {
    // GestureDetector para poder cerrar el teclado tocando en cualquier hueco
    // vacío de la hoja (auditoría de producto, octubre 2026): el teclado
    // numérico de Cant./Precio/IVA no siempre trae un botón visible para
    // cerrarlo, y sin esto se quedaba tapando el botón de guardar sin forma
    // de quitarlo salvo cerrando la hoja entera.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => FocusScope.of(context).unfocus(),
      child: Padding(
        padding: EdgeInsets.only(
          left: ReparaSpace.s5,
          right: ReparaSpace.s5,
          top: ReparaSpace.s5,
          bottom: ReparaSpace.s5 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.borrador == null
                    ? 'Nuevo presupuesto'
                    : 'Corregir presupuesto',
                style: Theme.of(context).textTheme.displaySmall,
              ),
              if (_desdePlantilla) ...[
                const SizedBox(height: ReparaSpace.s1),
                Row(
                  children: [
                    Icon(
                      Icons.history_outlined,
                      size: 14,
                      color: context.colors.inkMuted,
                    ),
                    const SizedBox(width: ReparaSpace.s1),
                    Expanded(
                      child: Text(
                        'Rellenado con las líneas de tu último presupuesto. Edítalas o bórralas libremente.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: ReparaSpace.s3),
              Text(
                'Conceptos frecuentes',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: context.colors.inkMuted,
                ),
              ),
              const SizedBox(height: ReparaSpace.s1),
              Wrap(
                spacing: ReparaSpace.s2,
                runSpacing: ReparaSpace.s1,
                children: [
                  for (final c in _conceptos)
                    InputChip(
                      label: Text(c.nombre),
                      onPressed: () => _insertarConcepto(c),
                      onDeleted: () => _eliminarConcepto(c),
                      deleteIconColor: context.colors.inkMuted,
                    ),
                  ActionChip(
                    avatar: Icon(
                      Icons.add,
                      size: 16,
                      color: context.colors.brand,
                    ),
                    label: const Text('Nuevo'),
                    onPressed: _abrirNuevoConcepto,
                  ),
                ],
              ),
              const SizedBox(height: ReparaSpace.s4),
              ..._lineas.asMap().entries.map((entry) {
                final i = entry.key;
                final l = entry.value;
                return Padding(
                  padding: const EdgeInsets.only(bottom: ReparaSpace.s3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: l.descripcionCtrl,
                              minLines: 1,
                              maxLines: 3,
                              onChanged: (_) {
                                if (l.descripcionError != null) {
                                  setState(() => l.descripcionError = null);
                                }
                              },
                              decoration: InputDecoration(
                                labelText: 'Descripción',
                                errorText: l.descripcionError,
                                errorMaxLines: 2,
                              ),
                            ),
                          ),
                          if (_lineas.length > 1)
                            IconButton(
                              icon: const Icon(Icons.close, size: 18),
                              tooltip: 'Quitar línea',
                              onPressed: () =>
                                  setState(() => _lineas.removeAt(i)),
                            ),
                        ],
                      ),
                      const SizedBox(height: ReparaSpace.s2),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: l.cantidadCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) {
                                if (l.cantidadError != null) {
                                  setState(() => l.cantidadError = null);
                                }
                              },
                              decoration: InputDecoration(
                                labelText: 'Cant.',
                                isDense: true,
                                errorText: l.cantidadError,
                                errorMaxLines: 3,
                              ),
                            ),
                          ),
                          const SizedBox(width: ReparaSpace.s2),
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: l.precioCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) {
                                if (l.precioError != null) {
                                  setState(() => l.precioError = null);
                                }
                              },
                              decoration: InputDecoration(
                                labelText: 'Precio (€)',
                                isDense: true,
                                errorText: l.precioError,
                                errorMaxLines: 3,
                              ),
                            ),
                          ),
                          const SizedBox(width: ReparaSpace.s2),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: l.ivaCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) {
                                if (l.ivaError != null) {
                                  setState(() => l.ivaError = null);
                                }
                              },
                              decoration: InputDecoration(
                                labelText: 'IVA %',
                                isDense: true,
                                errorText: l.ivaError,
                                errorMaxLines: 3,
                              ),
                            ),
                          ),
                        ],
                      ),
                      ImporteSeGuardara(controller: l.precioCtrl),
                    ],
                  ),
                );
              }),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () =>
                      setState(() => _lineas.add(_LineaEnEdicion())),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Añadir línea'),
                ),
              ),
              const SizedBox(height: ReparaSpace.s2),
              TextField(
                controller: _notasCtrl,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Notas (opcional)',
                ),
              ),
              const SizedBox(height: ReparaSpace.s3),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    'Total estimado: ',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Text(
                    '${_totalEstimado.euros} €',
                    style: ReparaText.amount(context),
                  ),
                ],
              ),
              const SizedBox(height: ReparaSpace.s3),
              // Misma estructura que «Añadir fotos» en «Solicitar cambio del
              // evento»: adjunto encima y botón contorneado ancho justo
              // encima de la acción principal.
              if (_adjunto != null) ...[
                AdjuntoIATile(
                  key: const ValueKey('presupuesto-adjunto'),
                  paginas: _adjunto!,
                  estado: _estadoLectura ?? EstadoLecturaIA.leido,
                  mensaje: _mensajeLectura,
                  onQuitar: _guardando ? null : _quitarAdjunto,
                ),
                const SizedBox(height: ReparaSpace.s2),
              ],
              OutlinedButton.icon(
                key: const ValueKey('presupuesto-anadir-adjunto'),
                onPressed: _guardando || _leyendo ? null : _anadirAdjunto,
                icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                label: Text(
                  _adjunto == null ? textoBotonAdjuntoIA : 'Cambiar foto o documento',
                ),
              ),
              const SizedBox(height: ReparaSpace.s4),
              if (_errorAccion != null) ...[
                AvisoEnLinea(mensaje: _errorAccion!),
                const SizedBox(height: ReparaSpace.s3),
              ],
              FilledButton(
                // Mientras la IA lee, no se envía: las líneas aún pueden
                // cambiar y el profesional tiene que verlas antes.
                onPressed: _guardando || _leyendo
                    ? null
                    : () => _guardar(enviar: true),
                child: _guardando
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: context.colors.brandOn,
                        ),
                      )
                    : const Text('Enviar al propietario'),
              ),
              const SizedBox(height: ReparaSpace.s2),
              OutlinedButton(
                onPressed: _guardando || _leyendo
                    ? null
                    : () => _guardar(enviar: false),
                child: const Text('Guardar como borrador'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _nombreEstado(EstadoPresupuesto e) => switch (e) {
  EstadoPresupuesto.borrador => 'Borrador',
  EstadoPresupuesto.enviado => 'Enviado',
  EstadoPresupuesto.aceptado => 'Aceptado',
  EstadoPresupuesto.rechazado => 'Rechazado',
  EstadoPresupuesto.cancelado => 'Cancelado',
};
