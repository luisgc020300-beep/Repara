// Presupuesto desde documento (CEO, diciembre 2026: "añadir presupuesto se
// podría hacer añadiendo documento, agilizaría todo"). El profesional ya
// trae su presupuesto hecho en PDF -- obligarle a reescribirlo línea a línea
// en PresupuestosSection era la fricción. Al guardar un documento de tipo
// Presupuesto con importe en un trabajo de Pro, se le ofrece enviarlo al
// propietario como presupuesto FORMAL (el que se acepta o rechaza).
//
// Nada nuevo en servidor: usa crearPresupuesto + enviarPresupuesto tal cual,
// así que todas sus reglas siguen valiendo (totales recalculados en Cloud
// Functions, nada de autoaprobación, bloqueo si ya hay uno aceptado o el
// evento está cerrado). El PDF queda en Documentos, visible para los dos.
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/presupuesto_service.dart';

import 'app_dialog.dart';
import 'app_error.dart';

double _r2(double n) => (n * 100).roundToDouble() / 100;

/// Mismo cálculo que calcularTotales() en functions/index.js -- para
/// comprobar en cliente que la línea propuesta da EXACTAMENTE el importe del
/// documento una vez el servidor la recalcule.
double _totalServidor(LineaPresupuesto l) {
  final base = l.cantidad * l.precioUnitario;
  return _r2(base + base * (l.ivaPorcentaje / 100));
}

/// Una sola línea cuyo total (recalculado en servidor) coincide al céntimo
/// con [Documento.importe]. Null si el documento no sirve como presupuesto
/// (sin importe o importe no positivo).
@visibleForTesting
LineaPresupuesto? lineaDesdeDocumento(Documento d) {
  final concepto = (d.descripcionTrabajo?.trim().isNotEmpty ?? false)
      ? d.descripcionTrabajo!.trim()
      : 'Presupuesto según documento adjunto';
  return lineaDesdeImporte(
    importe: d.importe,
    baseImponible: d.baseImponible,
    impuestos: d.impuestos,
    descripcion: concepto,
  );
}

/// Una sola línea con [descripcion] cuyo total (recalculado en servidor)
/// coincide al céntimo con [importe]. Null si no hay importe positivo.
/// También la usa «Añadir foto o documento» cuando la IA lee el total pero
/// no las partidas (ver adjunto_ia.dart).
///
/// Orden de preferencia:
/// 1. Base imponible + impuestos del propio documento (o solo impuestos:
///    la base es el resto), con el tipo legal más cercano o el exacto.
/// 2. IVA general (21 %), buscando la base que da el total exacto.
/// 3. Sin desglose: una línea "IVA incluido" al 0 % -- nunca se inventa un
///    total distinto del que firmó el profesional.
LineaPresupuesto? lineaDesdeImporte({
  required double? importe,
  double? baseImponible,
  double? impuestos,
  required String descripcion,
}) {
  if (importe == null || !importe.isFinite || importe <= 0) return null;
  final total = _r2(importe);
  final concepto = descripcion.trim().isEmpty
      ? 'Presupuesto según documento adjunto'
      : descripcion.trim();
  final desc = concepto.length > 180 ? concepto.substring(0, 180) : concepto;

  // Sin base pero con impuestos: la base es lo que queda del total.
  final base = baseImponible ??
      (impuestos != null && impuestos >= 0 && impuestos < total ? total - impuestos : null);
  if (base != null && base > 0 && impuestos != null && impuestos >= 0) {
    final iva = _r2(impuestos / base * 100);
    // Si el desglose del documento suma el total, primero el tipo legal más
    // cercano (un 9,98 % por redondeos es un 10 %): es lo que el
    // profesional espera ver en el campo IVA.
    if ((base + impuestos - total).abs() <= 0.05) {
      for (final legal in const [0.0, 4.0, 10.0, 21.0]) {
        if ((iva - legal).abs() > 0.6) continue;
        final l = _lineaConIva(total, legal, desc);
        if (l != null) return l;
      }
    }
    final l = LineaPresupuesto(
      descripcion: desc,
      cantidad: 1,
      precioUnitario: _r2(base),
      ivaPorcentaje: iva,
    );
    if (iva <= 100 && _totalServidor(l) == total) return l;
  }

  final general = _lineaConIva(total, 21, desc);
  if (general != null) return general;

  return LineaPresupuesto(
    descripcion: '$desc (IVA incluido)',
    cantidad: 1,
    precioUnitario: total,
    ivaPorcentaje: 0,
  );
}

/// Una línea de cantidad 1 al [iva] dado cuyo total recalculado en servidor
/// es exactamente [total]. Primero con base a céntimos; si ningún céntimo
/// da el total exacto (pasa con ~1 de cada 6 importes), con 4 decimales --
/// el servidor no redondea el precio unitario, solo los totales.
LineaPresupuesto? _lineaConIva(double total, double iva, String desc) {
  for (final decimales in const [2, 4]) {
    final f = decimales == 2 ? 100.0 : 10000.0;
    double rd(double n) => (n * f).roundToDouble() / f;
    final baseAprox = rd(total / (1 + iva / 100));
    for (final paso in const [0, -1, 1, -2, 2]) {
      final l = LineaPresupuesto(
        descripcion: desc,
        cantidad: 1,
        precioUnitario: rd(baseAprox + paso / f),
        ivaPorcentaje: iva,
      );
      if (_totalServidor(l) == total) return l;
    }
  }
  return null;
}

/// Por qué no se puede mandar otro presupuesto (null = sí se puede). La
/// lista llega del más reciente al más antiguo (PresupuestoService).
@visibleForTesting
String? motivoNoEnviarOtroPresupuesto(List<Presupuesto> presupuestos) {
  if (presupuestos.isEmpty) return null;
  return switch (presupuestos.first.estado) {
    EstadoPresupuesto.rechazado || EstadoPresupuesto.cancelado => null,
    EstadoPresupuesto.enviado =>
      'El documento se guardó. Tu cliente aún tiene que responder al '
          'presupuesto que ya le enviaste.',
    EstadoPresupuesto.aceptado =>
      'El documento se guardó. Este trabajo ya tiene un presupuesto '
          'aceptado: para cambiar el precio, manda un cambio de presupuesto.',
    EstadoPresupuesto.borrador =>
      'El documento se guardó. Tienes un presupuesto sin enviar: envíalo o '
          'corrígelo en Presupuestos.',
  };
}

/// Tras guardar un documento en un trabajo de Pro: si es un presupuesto con
/// importe, pregunta si enviarlo al propietario como presupuesto formal y,
/// si dice que sí, lo crea y lo envía en un paso. Cualquier otro documento
/// (o un borrador sin confirmar) no pregunta nada.
Future<void> ofrecerEnviarComoPresupuesto(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required String registroId,
  required Documento documento,
  // false cuando el profesional ya eligió expresamente "Subir PDF del
  // presupuesto" -- volver a preguntar sería redundante.
  bool preguntar = true,
  // Si el último presupuesto fue rechazado, el nuevo es una versión suya
  // (mismo criterio que "Nueva versión" en PresupuestosSection).
  String? presupuestoAnteriorId,
}) async {
  if (documento.tipo != TipoDocumento.presupuesto) return;
  if (documento.estadoIA == EstadoIA.pendiente) return;
  final linea = lineaDesdeDocumento(documento);
  if (linea == null) {
    if (!preguntar && context.mounted) {
      AppError.show(
        context,
        'El documento se guardó, pero sin importe no se puede enviar como '
        'presupuesto. Edítalo en Documentos y añade el importe.',
      );
    }
    return;
  }
  if (!context.mounted) return;

  // Solo si se puede crear uno nuevo: ninguno todavía o el último
  // rechazado (QA 2027-01-01, D-02: antes quedaban dos presupuestos
  // esperando respuesta y aceptar el segundo daba error).
  List<Presupuesto> existentes = const [];
  try {
    existentes = await PresupuestoService.streamPresupuestos(
      casaId,
      elementoId,
      registroId,
    ).first;
  } catch (e, st) {
    AppError.registrar(e, st);
  }
  if (!context.mounted) return;
  final motivo = motivoNoEnviarOtroPresupuesto(existentes);
  if (motivo != null) {
    if (!preguntar) AppError.show(context, motivo);
    return;
  }
  final ultimo = existentes.isEmpty ? null : existentes.first;
  if (ultimo?.estado == EstadoPresupuesto.rechazado) {
    presupuestoAnteriorId ??= ultimo!.id;
  }

  final enviar = !preguntar || await AppDialog.confirm(
    context,
    title: '¿Enviarlo como presupuesto?',
    message:
        'Tu cliente recibirá un presupuesto de ${_r2(documento.importe!).euros} € '
        'para aceptarlo o rechazarlo en la app. El PDF queda adjunto en Documentos.',
    cancelLabel: 'Ahora no',
    confirmLabel: 'Enviar al cliente',
  );
  if (!enviar || !context.mounted) return;

  try {
    final notas = 'Detalle completo en el documento adjunto '
        '«${documento.nombreArchivo}» (pestaña Documentos).';
    final presupuestoId = presupuestoAnteriorId != null
        ? await PresupuestoService.crearNuevaVersion(
            casaId: casaId,
            elementoId: elementoId,
            registroId: registroId,
            presupuestoAnteriorId: presupuestoAnteriorId,
            lineas: [linea],
            notas: notas,
          )
        : await PresupuestoService.crear(
            casaId: casaId,
            elementoId: elementoId,
            registroId: registroId,
            lineas: [linea],
            notas: notas,
          );
    if (presupuestoId == null) {
      throw StateError('crearPresupuesto no devolvió presupuestoId');
    }
    await PresupuestoService.enviar(
      casaId: casaId,
      elementoId: elementoId,
      registroId: registroId,
      presupuestoId: presupuestoId,
    );
    if (context.mounted) {
      AppError.showSuccess(context, 'Presupuesto enviado a tu cliente.');
    }
  } on FirebaseFunctionsException catch (e, st) {
    // failed-precondition trae el motivo exacto del servidor (ya hay uno
    // aceptado, evento cerrado...) -- mejor que un mensaje genérico.
    if (context.mounted) {
      AppError.show(
        context,
        e.message ?? 'No se pudo enviar el presupuesto. El documento sí se guardó.',
        error: e,
        stackTrace: st,
      );
    }
  } catch (e, st) {
    if (context.mounted) {
      AppError.show(
        context,
        'No se pudo enviar el presupuesto. El documento sí se guardó.',
        error: e,
        stackTrace: st,
      );
    }
  }
}
