// packages/repara_ui/lib/ficha_trabajo/revisar_hoja.dart
//
// Hoja «Revisar» de la ficha de un trabajo (diseño aprobado por el CEO,
// 2026-12-30; revisión de usabilidad H03): el propietario ve qué le piden
// y cuánto ANTES de decir que sí, con «Rechazar» y «Aceptar» grandes y
// separados, y una confirmación antes de cada respuesta («Quedará
// registrado y no se puede deshacer»). Sirve para un presupuesto, un
// cambio de presupuesto y una cita propuesta. Responde con las mismas
// Cloud Functions y el mismo tratamiento de errores que las tarjetas de
// siempre (PresupuestoCard, CambioAlcanceCard, CitaCard).
import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/presupuesto_service.dart';

import '../app_dialog.dart';
import '../app_error.dart';
import 'ficha_trabajo_principal.dart';

enum TipoRevision { presupuesto, cambio, cita }

/// Una línea de lo que se revisa: concepto, detalle opcional e importe.
class LineaRevision {
  const LineaRevision(this.concepto, {this.detalle, this.importe});

  final String concepto;
  final String? detalle;
  final double? importe;
}

/// Lo que el propietario tiene que aceptar o rechazar, ya con los textos
/// de la hoja y de las confirmaciones.
class RevisionPendiente {
  const RevisionPendiente({
    required this.tipo,
    required this.id,
    required this.etiqueta,
    required this.titulo,
    required this.preguntaAceptar,
    required this.preguntaRechazar,
    required this.mensajeError,
    this.subtitulo,
    this.lineas = const [],
    this.total,
    this.casaId = '',
    this.elementoId = '',
    this.registroId = '',
    this.profesionalUid = '',
  });

  /// Presupuesto enviado por el profesional.
  factory RevisionPendiente.presupuesto(
    Presupuesto p, {
    required String casaId,
    required String elementoId,
    required String registroId,
    String? profesional,
  }) {
    final importe = '${p.total.euros} €';
    return RevisionPendiente(
      tipo: TipoRevision.presupuesto,
      id: p.id,
      etiqueta: 'Presupuesto por revisar',
      titulo: 'Presupuesto de $importe',
      subtitulo: _quienLoManda(profesional),
      lineas: [
        for (final l in p.lineas)
          LineaRevision(
            l.descripcion.trim().isEmpty ? 'Concepto' : l.descripcion.trim(),
            detalle: l.cantidad == 1
                ? null
                : '${numeroCantidad(l.cantidad)} × ${l.precioUnitario.euros} €',
            importe: l.importeSinIva,
          ),
        if (p.iva > 0) LineaRevision('IVA', importe: p.iva),
      ],
      total: p.total,
      preguntaAceptar: '¿Aceptar el presupuesto de $importe?',
      preguntaRechazar: '¿Rechazar el presupuesto de $importe?',
      mensajeError: 'No se pudo responder al presupuesto.',
      casaId: casaId,
      elementoId: elementoId,
      registroId: registroId,
    );
  }

  /// Cambio de presupuesto pedido por el profesional.
  factory RevisionPendiente.cambio(
    CambioAlcance c, {
    required String casaId,
    required String elementoId,
    required String registroId,
    String? profesional,
  }) {
    final importe = c.importeAdicional;
    final cuanto = importe == null ? '' : ' de ${importeConSigno(importe)}';
    final detalle = [c.descripcion, c.motivo]
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .join(' · ');
    return RevisionPendiente(
      tipo: TipoRevision.cambio,
      id: c.id,
      etiqueta: 'Cambio de presupuesto por revisar',
      titulo: 'Cambio de presupuesto$cuanto',
      subtitulo: _quienLoManda(profesional),
      lineas: [
        LineaRevision(
          c.titulo.trim().isEmpty ? 'Cambio' : c.titulo.trim(),
          detalle: detalle.isEmpty ? null : detalle,
          importe: importe,
        ),
      ],
      preguntaAceptar: '¿Aceptar el cambio de presupuesto$cuanto?',
      preguntaRechazar: '¿Rechazar el cambio de presupuesto$cuanto?',
      mensajeError: 'No se pudo responder a la solicitud.',
      casaId: casaId,
      elementoId: elementoId,
      registroId: registroId,
    );
  }

  /// Cita propuesta por el profesional.
  factory RevisionPendiente.cita(
    Cita c, {
    required String profesionalUid,
    String? profesional,
  }) {
    final cuando = fechaCitaLarga(c);
    final descripcion = c.descripcion?.trim();
    return RevisionPendiente(
      tipo: TipoRevision.cita,
      id: c.id,
      etiqueta: 'Cita por confirmar',
      titulo: 'Cita ${cuando.replaceFirst('el ', 'del ')}',
      subtitulo: profesional == null || profesional.trim().isEmpty
          ? 'Te la ha propuesto tu profesional'
          : 'Te la ha propuesto ${profesional.trim()}',
      lineas: [
        LineaRevision(
          c.titulo.trim().isEmpty ? 'Visita' : c.titulo.trim(),
          detalle: descripcion == null || descripcion.isEmpty
              ? null
              : descripcion,
        ),
      ],
      preguntaAceptar: '¿Aceptar la cita ${cuando.replaceFirst('el ', 'del ')}?',
      preguntaRechazar:
          '¿Rechazar la cita ${cuando.replaceFirst('el ', 'del ')}?',
      mensajeError: 'No se pudo completar la acción.',
      profesionalUid: profesionalUid,
    );
  }

  final TipoRevision tipo;
  final String id;
  final String etiqueta;
  final String titulo;
  final String? subtitulo;
  final List<LineaRevision> lineas;

  /// Total en grande (solo presupuestos).
  final double? total;
  final String preguntaAceptar;
  final String preguntaRechazar;
  final String mensajeError;

  final String casaId;
  final String elementoId;
  final String registroId;
  final String profesionalUid;
}

/// Texto de la confirmación: lo mismo al aceptar que al rechazar.
const textoNoSePuedeDeshacer = 'Quedará registrado y no se puede deshacer.';

String _quienLoManda(String? profesional) =>
    profesional == null || profesional.trim().isEmpty
    ? 'Te lo ha mandado tu profesional'
    : 'Te lo ha mandado ${profesional.trim()}';

/// «+85,00 €» / «-20,00 €».
String importeConSigno(double v) =>
    v < 0 ? '-${(-v).euros} €' : '+${v.euros} €';

/// «2» o «1,5» para la cantidad de una línea.
String numeroCantidad(double v) => v == v.roundToDouble()
    ? v.toInt().toString()
    : v.toString().replaceAll('.', ',');

/// Responde con la Cloud Function de siempre de cada tipo.
Future<void> responderRevisionPendiente(
  RevisionPendiente r,
  bool aceptar,
) async {
  switch (r.tipo) {
    case TipoRevision.presupuesto:
      await PresupuestoService.responder(
        casaId: r.casaId,
        elementoId: r.elementoId,
        registroId: r.registroId,
        presupuestoId: r.id,
        aceptar: aceptar,
      );
      unawaited(
        aceptar
            ? AnalyticsService.quoteAccepted()
            : AnalyticsService.quoteRejected(),
      );
    case TipoRevision.cambio:
      await CambioAlcanceService.responder(
        casaId: r.casaId,
        elementoId: r.elementoId,
        registroId: r.registroId,
        cambioAlcanceId: r.id,
        aprobar: aceptar,
      );
      unawaited(
        aceptar
            ? AnalyticsService.scopeChangeAccepted()
            : AnalyticsService.scopeChangeRejected(),
      );
    case TipoRevision.cita:
      await CitaService.responderComoPropietario(
        profesionalUid: r.profesionalUid,
        citaId: r.id,
        confirmar: aceptar,
      );
  }
}

/// Abre la hoja «Revisar». [responder] solo se cambia en tests; por
/// defecto, [responderRevisionPendiente]. [accionSecundaria]: un enlace
/// opcional bajo los botones (p. ej. «Proponer otra fecha» en una cita).
Future<void> mostrarHojaRevisar(
  BuildContext context, {
  required RevisionPendiente revision,
  Future<void> Function(bool aceptar)? responder,
  ({String texto, VoidCallback onTap})? accionSecundaria,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(ReparaRadius.lg),
      ),
    ),
    builder: (_) => HojaRevisar(
      revision: revision,
      responder:
          responder ??
          ((aceptar) => responderRevisionPendiente(revision, aceptar)),
      accionSecundaria: accionSecundaria,
    ),
  );
}

class HojaRevisar extends StatefulWidget {
  const HojaRevisar({
    required this.revision,
    required this.responder,
    this.accionSecundaria,
    super.key,
  });

  final RevisionPendiente revision;
  final Future<void> Function(bool aceptar) responder;
  final ({String texto, VoidCallback onTap})? accionSecundaria;

  @override
  State<HojaRevisar> createState() => _HojaRevisarState();
}

class _HojaRevisarState extends State<HojaRevisar> {
  // Evita una segunda llamada por doble toque en una conexión lenta (el
  // servidor ya lo bloquea; mismo guard que las tarjetas de siempre).
  bool _procesando = false;

  Future<void> _responder(BuildContext context, bool aceptar) async {
    final r = widget.revision;
    final confirmado = await AppDialog.confirm(
      context,
      title: aceptar ? r.preguntaAceptar : r.preguntaRechazar,
      message: textoNoSePuedeDeshacer,
      cancelLabel: 'Volver',
      confirmLabel: aceptar ? 'Sí, aceptar' : 'Sí, rechazar',
      destructive: !aceptar,
    );
    if (!confirmado || !context.mounted) return;
    setState(() => _procesando = true);
    try {
      await widget.responder(aceptar);
      if (context.mounted) Navigator.of(context).pop();
    } on FirebaseFunctionsException catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          e.message ?? r.mensajeError,
          error: e,
          stackTrace: st,
        );
      }
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(context, r.mensajeError, error: e, stackTrace: st);
      }
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.revision;
    final textTheme = Theme.of(context).textTheme;
    final secundaria = widget.accionSecundaria;
    return SingleChildScrollView(
      key: const ValueKey('hoja-revisar'),
      padding: const EdgeInsets.fromLTRB(
        ReparaSpace.s5,
        ReparaSpace.s4,
        ReparaSpace.s5,
        ReparaSpace.s5,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: context.colors.warning.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(ReparaRadius.pill),
                  ),
                  child: Text(
                    r.etiqueta.toUpperCase(),
                    style: textTheme.labelSmall?.copyWith(
                      color: context.colors.warningText,
                    ),
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Cerrar',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: ReparaSpace.s2),
          Text(
            r.titulo,
            key: const ValueKey('hoja-revisar-titulo'),
            style: textTheme.displaySmall,
          ),
          if (r.subtitulo != null) ...[
            const SizedBox(height: ReparaSpace.s1),
            Text(
              r.subtitulo!,
              style: textTheme.bodyLarge?.copyWith(
                color: context.colors.inkMuted,
              ),
            ),
          ],
          if (r.total != null) ...[
            const SizedBox(height: ReparaSpace.s4),
            Container(
              padding: const EdgeInsets.all(ReparaSpace.s4),
              decoration: BoxDecoration(
                color: context.colors.surfaceMuted,
                borderRadius: BorderRadius.circular(ReparaRadius.md),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Importe total', style: textTheme.bodyLarge),
                  ),
                  const SizedBox(width: ReparaSpace.s2),
                  Flexible(
                    child: ReparaText.amountFit(
                      '${r.total!.euros} €',
                      style: ReparaText.amount(context).copyWith(fontSize: 24),
                      alignment: Alignment.centerRight,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (r.lineas.isNotEmpty) ...[
            const SizedBox(height: ReparaSpace.s4),
            for (final l in r.lineas)
              Container(
                margin: const EdgeInsets.only(bottom: ReparaSpace.s2),
                padding: const EdgeInsets.all(ReparaSpace.s3),
                decoration: BoxDecoration(
                  color: context.colors.surface,
                  borderRadius: BorderRadius.circular(ReparaRadius.md),
                  border: Border.all(color: context.colors.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l.concepto, style: textTheme.titleMedium),
                          if (l.detalle != null)
                            Text(l.detalle!, style: textTheme.bodySmall),
                        ],
                      ),
                    ),
                    if (l.importe != null) ...[
                      const SizedBox(width: ReparaSpace.s2),
                      Text(
                        '${l.importe!.euros} €',
                        style: ReparaText.amount(context).copyWith(
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
          const SizedBox(height: ReparaSpace.s4),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const ValueKey('hoja-revisar-rechazar'),
                  onPressed: _procesando
                      ? null
                      : () => _responder(context, false),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: const Text('Rechazar'),
                ),
              ),
              const SizedBox(width: ReparaSpace.s4),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('hoja-revisar-aceptar'),
                  onPressed: _procesando ? null : () => _responder(context, true),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: context.colors.brandStrong,
                    foregroundColor: context.colors.brandOn,
                  ),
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
          if (secundaria != null) ...[
            const SizedBox(height: ReparaSpace.s2),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                secundaria.onTap();
              },
              child: Text(secundaria.texto, textAlign: TextAlign.center),
            ),
          ],
        ],
      ),
    );
  }
}
