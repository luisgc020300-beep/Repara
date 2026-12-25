// apps/repara_pro/lib/services/notificacion_router_pro.dart
//
// Versión Pro de lib/services/notificacion_router.dart (monolito) -- no se
// puede compartir entre apps porque cada una importa pantallas exclusivas
// de su lado (allí RegistroDetailScreen de Hogar, aquí RegistroProDetailScreen).
// Solo cubre los destinos que existen en REPARA Pro.
import 'package:flutter/material.dart';
import 'package:repara_core/documento_gate.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_ui/pago_detail_screen.dart';

import '../screens/registro_pro_detail_screen.dart';
import '../screens/repara_pro_shell_screen.dart';

Future<void> abrirDestinoNotificacionPro(
  BuildContext context, {
  required String tipo,
  String? casaId,
  String? elementoId,
  String? registroId,
  String? pagoId,
}) async {
  if (!context.mounted) return;
  // El propietario ha rechazado la vinculación -- no hay ningún registro
  // real al que ir (el vínculo nunca llegó a crearse), así que se lleva al
  // profesional a la pestaña Trabajos, donde sigue viendo su trabajo
  // privado (ahora ya no pendiente de vincular).
  //
  // QA 2026-12-21 (M-1): antes se hacía pushAndRemoveUntil(shell nuevo,
  // (r) => false), que borraba también la ruta raíz (StreamBuilder de
  // sesión, aviso legal y gate de activación): al cerrar sesión después no
  // volvía el login y quedaba el shell sin usuario. Ahora se vuelve a la
  // raíz -- donde ya vive el shell -- y se le pide la pestaña.
  if (tipo == 'invitacion_hogar_rechazada') {
    _volverAlShell(context, pestana: ReparaProShellScreen.pestanaTrabajos);
    return;
  }
  // Invitación directa del propietario (BUG-06, diciembre 2026): todavía no
  // hay acceso al registro (el profesional aún no ha aceptado), así que la
  // notificación no trae casaId/elementoId/registroId -- se lleva a Inicio,
  // donde están las invitaciones pendientes para aceptar o rechazar.
  if (tipo == 'invitacion_recibida') {
    _volverAlShell(context, pestana: ReparaProShellScreen.pestanaInicio);
    return;
  }
  if (casaId == null || elementoId == null || registroId == null) return;

  // Avisos de citas (confirmada, rechazada, otra fecha, recordatorio...):
  // caen aquí abajo y abren la ficha del trabajo, donde está su cita. No
  // dependen de la antigua pestaña Agenda (retirada el 2026-12-22).

  // "Te han registrado un pago" lleva directo al detalle de ESE pago, no
  // solo al registro -- mismo criterio que notificacion_router.dart.
  if (tipo == 'pago_registrado' && pagoId != null) {
    final registro = await RegistroService.streamRegistro(casaId, elementoId, registroId).first;
    final pago = await PagoService.obtenerPago(casaId, elementoId, registroId, pagoId);
    if (!context.mounted || registro == null || pago == null) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => PagoDetailScreen(
          casaId: casaId,
          elementoId: elementoId,
          registroId: registroId,
          registroTitulo: registro.titulo,
          presupuesto: registro.presupuesto,
          editable: false,
          pago: pago,
          verificarAcceso: verificarAccesoDocumento,
        ),
      ),
    );
    return;
  }

  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => RegistroProDetailScreen(casaId: casaId, elementoId: elementoId, registroId: registroId),
    ),
  );
}

void _volverAlShell(BuildContext context, {required int pestana}) {
  Navigator.of(context).popUntil((route) => route.isFirst);
  ReparaProShellScreen.irAPestana(pestana);
}
