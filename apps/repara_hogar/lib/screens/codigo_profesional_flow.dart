// apps/repara_hogar/lib/screens/codigo_profesional_flow.dart
//
// «Código de un profesional» (CEO, 2026-12-23): el código que manda un
// profesional por WhatsApp ya no hay que ir a buscarlo a Ajustes. Se puede
// meter desde:
// - «Añadir trabajo» dentro de un elemento: el trabajo se guarda ahí mismo
//   (responderInvitacionHogar ya admite elementoId).
// - el menú «+» general y «Tus accesos rápidos» de Inicio: queda como
//   invitación pendiente en Inicio y el elemento se elige al aceptarla,
//   como hasta ahora.
// Sin funciones nuevas: canjearCodigoInvitacionHogar crea la invitación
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
import 'registro_detail_screen.dart';

const textoCodigoProfesional = 'Código de un profesional';

/// Seams de solo test (nunca en producción): sustituyen a las llamadas a
/// las Cloud Functions y a la lectura de invitaciones pendientes.
@visibleForTesting
CanjearCodigoProfesional? debugCanjearCodigoProfesional;
@visibleForTesting
Future<List<InvitacionHogar>> Function()? debugPendientesHogar;
@visibleForTesting
Future<VinculoTrabajoHogar?> Function(String invitacionId, String elementoId)?
debugAceptarEnElemento;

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

/// Pide el código y lo canjea. Con [elementoId], ofrece guardar el trabajo
/// en ese elemento y abre su ficha; sin él, deja la invitación en Inicio.
Future<void> anadirTrabajoConCodigo(
  BuildContext context, {
  required Casa casa,
  String? elementoId,
  String? elementoNombre,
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

  final quien = (canje.profesionalNombre?.trim().isNotEmpty ?? false)
      ? canje.profesionalNombre!.trim()
      : 'Tu profesional';
  final que = (canje.titulo?.trim().isNotEmpty ?? false)
      ? '«${canje.titulo!.trim()}»'
      : 'un trabajo';

  // Sin elemento (menú «+» o Inicio): la invitación queda en Inicio y el
  // elemento se elige al aceptarla, como hasta ahora.
  if (elementoId == null) {
    AppError.showSuccess(
      context,
      '$quien te invita a $que. La tienes en Inicio para aceptarla.',
    );
    return;
  }

  final guardar = await AppDialog.confirm(
    context,
    title: '$quien te invita a $que',
    message: '¿Lo guardamos en ${elementoNombre ?? 'este elemento'}?',
    cancelLabel: 'Ahora no',
    confirmLabel: 'Guardar aquí',
  );
  if (!context.mounted) return;
  if (!guardar) {
    AppError.showSuccess(context, 'La invitación queda en Inicio.');
    return;
  }
  try {
    final pendientes = await (debugPendientesHogar ??
        () => InvitacionHogarService.streamPendientesParaMi().first)();
    final inv = invitacionDelCanje(
      pendientes,
      titulo: canje.titulo,
      profesionalNombre: canje.profesionalNombre,
    );
    if (inv == null) {
      if (context.mounted) {
        AppError.show(
          context,
          'No encontramos la invitación. La tienes en Inicio para aceptarla.',
        );
      }
      return;
    }
    final vinculo = debugAceptarEnElemento != null
        ? await debugAceptarEnElemento!(inv.id, elementoId)
        : await InvitacionHogarService.responder(
            inv.id,
            aceptar: true,
            casaId: casa.id,
            elementoId: elementoId,
          );
    if (vinculo == null || !context.mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RegistroDetailScreen(
          casa: casa,
          elementoId: vinculo.elementoId,
          registroId: vinculo.registroId,
        ),
      ),
    );
  } catch (e, st) {
    if (context.mounted) {
      AppError.show(
        context,
        'No se pudo guardar el trabajo. Lo tienes en Inicio para aceptarlo.',
        error: e,
        stackTrace: st,
      );
    }
  }
}
