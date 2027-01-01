// apps/repara_hogar/lib/screens/codigo_profesional_flow.dart
//
// «Código de un profesional» (CEO, 2026-12-23): el código que manda un
// profesional por WhatsApp ya no hay que ir a buscarlo a Ajustes. Se puede
// meter desde:
// - «Añadir trabajo» dentro de un elemento: se propone ese elemento.
// - el menú «+» general y «Tus accesos rápidos» de Inicio.
// Desde 2026-12-30 los dos siguen trabajo_recibido_flow.dart: primero se
// enseña el trabajo y después «¿Dónde lo guardo?» con la respuesta ya
// propuesta. Sin funciones nuevas: canjearCodigoInvitacionHogar crea la invitación
// pendiente (no devuelve su id, así que se busca entre las pendientes la
// más reciente con ese título) y responderInvitacionHogar la acepta.
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/codigo_invitacion.dart';
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/app_error.dart';

import '../models/casa.dart';
import '../models/invitacion_hogar.dart';
import '../services/canje_codigo_hogar.dart';
import '../services/invitacion_hogar_service.dart';
import 'trabajo_recibido_flow.dart';

const textoCodigoProfesional = 'Código de un profesional';

/// Seams de solo test (nunca en producción): sustituyen a las llamadas a
/// las Cloud Functions y a la lectura de invitaciones pendientes.
@visibleForTesting
CanjearCodigoProfesional? debugCanjearCodigoProfesional;
@visibleForTesting
Future<List<InvitacionHogar>> Function()? debugPendientesHogar;

/// La invitación pendiente que acaba de crear el canje: la más reciente con
/// ese título (y profesional, si viene).
@visibleForTesting
InvitacionHogar? invitacionDelCanje(
  List<InvitacionHogar> pendientes, {
  String? titulo,
  String? profesionalNombre,
}) {
  final candidatas = pendientes.where((i) {
    final mismoTitulo = titulo == null || i.titulo == titulo;
    final mismoPro =
        profesionalNombre == null || i.profesionalNombre == profesionalNombre;
    return mismoTitulo && mismoPro;
  }).toList()
    ..sort((a, b) {
      final fa = a.createdAt, fb = b.createdAt;
      if (fa == null && fb == null) return 0;
      if (fa == null) return -1;
      if (fb == null) return 1;
      return fb.compareTo(fa);
    });
  return candidatas.isEmpty ? null : candidatas.first;
}

/// Pide el código, lo canjea y sigue con [colocarTrabajoRecibido]: primero
/// el trabajo, luego dónde guardarlo. Con [elementoId] (desde «Añadir
/// trabajo» de un elemento), la propuesta es ese elemento.
Future<void> anadirTrabajoConCodigo(
  BuildContext context, {
  required Casa casa,
  String? elementoId,
}) async {
  final escrito = await AppDialog.promptText(
    context,
    title: textoCodigoProfesional,
    hint: 'El que te ha mandado por WhatsApp',
    confirmLabel: 'Continuar',
    textCapitalization: TextCapitalization.characters,
  );
  if (escrito == null || !context.mounted) return;
  final codigo = normalizarCodigo(escrito);
  if (codigo.isEmpty) return;

  final ({String? titulo, String? profesionalNombre}) canje;
  try {
    canje = await (debugCanjearCodigoProfesional ??
        InvitacionHogarService.canjearCodigo)(codigo);
  } on FirebaseFunctionsException catch (e) {
    if (context.mounted) {
      AppError.show(context, mensajeErrorCodigoHogar(e.code, e.message));
    }
    return;
  } catch (e, st) {
    if (context.mounted) {
      AppError.show(
        context,
        'No se pudo usar el código. Inténtalo de nuevo.',
        error: e,
        stackTrace: st,
      );
    }
    return;
  }
  if (!context.mounted) return;

  // El canje solo devuelve título y profesional; el resto (descripción,
  // importe estimado, cita) está en la invitación pendiente que acaba de
  // crear.
  InvitacionHogar? inv;
  try {
    final pendientes = await (debugPendientesHogar ??
        () => InvitacionHogarService.streamPendientesParaMi().first)();
    inv = invitacionDelCanje(
      pendientes,
      titulo: canje.titulo,
      profesionalNombre: canje.profesionalNombre,
    );
  } catch (_) {
    inv = null;
  }
  if (!context.mounted) return;
  if (inv == null) {
    final que = (canje.titulo?.trim().isNotEmpty ?? false)
        ? '«${canje.titulo!.trim()}»'
        : 'un trabajo';
    AppError.showSuccess(
      context,
      '${quienMandaTrabajo(canje.profesionalNombre)} te ha mandado $que. '
      '$textoQuedaEnInicio',
    );
    return;
  }
  await colocarTrabajoRecibido(
    context,
    casa: casa,
    invitacion: inv,
    elementoFijadoId: elementoId,
  );
}
