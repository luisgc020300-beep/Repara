// apps/repara_hogar/lib/widgets/garantia_documento.dart
//
// Garantías que no vienen del profesional (prueba del CEO, 2026-12-23):
// el propietario sube a un trabajo el documento de garantía de algo que
// compró. Hasta ahora no guardaba «válida hasta», no se veía en la ficha y
// no actualizaba el elemento (eso solo lo hacía finalizarTrabajoPro).
//
// - El documento guarda la fecha en fechaVencimiento («Válida hasta» en el
//   formulario; la IA la propone y el usuario la confirma al guardar).
// - La ficha del trabajo enseña «Garantía hasta X», del profesional o del
//   documento, la que llegue más lejos.
// - Si es posterior a la del elemento, se pregunta antes de actualizarlo
//   (nunca se escribe sola). Las reglas actuales lo permiten: un miembro
//   puede escribir garantiaHasta/garantiaDeclaradaPor del elemento.
// - La ficha del elemento enseña la vigente, de qué trabajo viene, y las
//   anteriores.
import 'package:cloud_firestore/cloud_firestore.dart' hide Type;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/ios_list.dart';

import '../models/elemento.dart';
import '../services/elemento_service.dart';

String _fecha(DateTime d) => DateFormat('d MMMM yyyy', 'es_ES').format(d);

/// Una garantía de un elemento, con de dónde sale.
class GarantiaConOrigen {
  const GarantiaConOrigen({
    required this.hasta,
    required this.origen,
    this.registroId,
  });

  final DateTime hasta;

  /// «del profesional», «del documento Ferretería Sol»…
  final String origen;
  final String? registroId;
}

bool _mismoDia(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Garantías de un trabajo: la que declaró el profesional al terminar
/// (registro.garantiaHasta) y las de sus documentos de garantía.
List<GarantiaConOrigen> garantiasDeTrabajo(
  Registro registro,
  List<Documento> documentos,
) {
  return [
    if (registro.garantiaHasta != null)
      GarantiaConOrigen(
        hasta: registro.garantiaHasta!,
        origen: registro.profesionalUid != null || registro.esConProfesional
            ? 'del profesional'
            : 'del trabajo',
        registroId: registro.id,
      ),
    for (final d in documentos)
      if (d.tipo == TipoDocumento.garantia &&
          d.fechaVencimiento != null &&
          (d.registroId == null || d.registroId == registro.id))
        GarantiaConOrigen(
          hasta: d.fechaVencimiento!,
          origen: 'del documento ${tituloVisibleDocumento(d)}',
          registroId: registro.id,
        ),
  ]..sort((a, b) => b.hasta.compareTo(a.hasta));
}

/// La que llega más lejos, o null.
GarantiaConOrigen? garantiaVigenteDeTrabajo(
  Registro registro,
  List<Documento> documentos,
) {
  final todas = garantiasDeTrabajo(registro, documentos);
  return todas.isEmpty ? null : todas.first;
}

/// Historial de garantías de un elemento: las de cada trabajo (profesional
/// o documento) de la más lejana a la más antigua, sin repetir fechas.
List<GarantiaConOrigen> historialGarantiasElemento(
  List<Registro> registros,
  List<Documento> documentos,
) {
  final lista = <GarantiaConOrigen>[];
  for (final r in registros) {
    for (final g in garantiasDeTrabajo(
      r,
      documentos.where((d) => d.registroId == r.id).toList(),
    )) {
      lista.add(
        GarantiaConOrigen(
          hasta: g.hasta,
          origen: '${g.origen} · ${r.titulo}',
          registroId: r.id,
        ),
      );
    }
  }
  lista.sort((a, b) => b.hasta.compareTo(a.hasta));
  final resultado = <GarantiaConOrigen>[];
  for (final g in lista) {
    if (resultado.any((v) => _mismoDia(v.hasta, g.hasta))) continue;
    resultado.add(g);
  }
  return resultado;
}

/// true si [nueva] es posterior a la garantía actual del elemento (o este
/// no tiene ninguna).
bool garantiaMejoraLaDelElemento(DateTime nueva, DateTime? actual) =>
    actual == null || nueva.isAfter(actual) && !_mismoDia(nueva, actual);

/// Tras guardar un documento de garantía en un trabajo: si su «válida
/// hasta» es posterior a la del elemento, pregunta si actualizarla y solo
/// si se confirma la escribe (con de qué trabajo y documento viene).
Future<void> ofrecerActualizarGarantiaElemento(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required Registro registro,
  required String documentoId,
  required Documento documento,
}) async {
  final nueva = documento.fechaVencimiento;
  if (documento.tipo != TipoDocumento.garantia || nueva == null) return;
  final Elemento? elemento;
  try {
    elemento = await ElementoService.streamElemento(casaId, elementoId).first;
  } catch (e, st) {
    AppError.registrar(e, st);
    return;
  }
  if (elemento == null || !context.mounted) return;
  final actual = elemento.garantiaHasta;
  if (!garantiaMejoraLaDelElemento(nueva, actual)) return;
  final actualizar = await AppDialog.confirm(
    context,
    title: '¿Actualizar la garantía de ${elemento.nombre}?',
    message: actual == null
        ? 'Hasta ahora no tenía garantía. Ahora: hasta ${_fecha(nueva)}.'
        : 'Antes: hasta ${_fecha(actual)}. Ahora: hasta ${_fecha(nueva)}.',
    cancelLabel: 'No',
    confirmLabel: 'Actualizar',
  );
  if (!actualizar || !context.mounted) return;
  try {
    await ElementoService.actualizarGarantia(
      casaId,
      elementoId,
      hasta: nueva,
      declaradaPor: {
        'nombre': (documento.proveedor?.trim().isNotEmpty ?? false)
            ? documento.proveedor!.trim()
            : registro.titulo,
        'registroId': registro.id,
        'hasta': Timestamp.fromDate(nueva),
        'origen': 'documento',
        'documentoId': documentoId,
      },
    );
    if (context.mounted) {
      AppError.showSuccess(context, 'Garantía de ${elemento.nombre} actualizada.');
    }
  } catch (e, st) {
    if (context.mounted) {
      AppError.show(
        context,
        'No se ha podido actualizar la garantía.',
        error: e,
        stackTrace: st,
      );
    }
  }
}

/// «Garantía hasta X · del profesional / del documento…» en la ficha del
/// trabajo. Nada si el trabajo no tiene ninguna.
class FilaGarantiaTrabajo extends StatelessWidget {
  const FilaGarantiaTrabajo({
    required this.registro,
    required this.documentos,
    super.key,
  });

  final Registro registro;
  final List<Documento> documentos;

  @override
  Widget build(BuildContext context) {
    final g = garantiaVigenteDeTrabajo(registro, documentos);
    if (g == null) return const SizedBox.shrink();
    return IosSection(
      rows: [
        IosRow(
          key: const ValueKey('trabajo-garantia-hasta'),
          icon: Icons.verified_user_outlined,
          iconColor: context.colors.success,
          title: 'Garantía hasta ${_fecha(g.hasta)}',
          subtitle: g.origen,
          showChevron: false,
        ),
      ],
    );
  }
}

/// En la ficha del elemento: la garantía vigente con de qué trabajo viene y,
/// debajo, las anteriores.
class HistorialGarantiasElemento extends StatelessWidget {
  const HistorialGarantiasElemento({
    required this.elemento,
    required this.registros,
    required this.documentos,
    super.key,
  });

  final Elemento elemento;
  final List<Registro> registros;
  final List<Documento> documentos;

  @override
  Widget build(BuildContext context) {
    final historial = historialGarantiasElemento(registros, documentos);
    final actual = elemento.garantiaHasta;
    if (actual == null && historial.isEmpty) return const SizedBox.shrink();
    String? tituloOrigen;
    final regId = elemento.garantiaDeclaradaPor?.registroId;
    if (regId != null) {
      for (final r in registros) {
        if (r.id == regId) tituloOrigen = r.titulo;
      }
    }
    final anteriores = historial
        .where((g) => actual == null || !_mismoDia(g.hasta, actual))
        .toList();
    return IosSection(
      header: 'Garantía',
      rows: [
        if (actual != null)
          IosRow(
            key: const ValueKey('elemento-garantia-vigente'),
            icon: Icons.verified_user_outlined,
            iconColor: context.colors.success,
            title: 'Garantía hasta ${_fecha(actual)}',
            subtitle: tituloOrigen == null ? null : 'del trabajo $tituloOrigen',
            showChevron: false,
          ),
        for (final g in anteriores)
          IosRow(
            icon: Icons.history,
            iconColor: context.colors.inkMuted,
            title: 'Antes: hasta ${_fecha(g.hasta)}',
            subtitle: g.origen,
            showChevron: false,
          ),
      ],
    );
  }
}
