// packages/repara_ui/lib/aviso_pendientes_al_terminar.dart
//
// Terminar un trabajo con un presupuesto o un cambio sin responder dejaba
// al cliente con un «Revisar» que ya no se podía contestar (QA 2027-01-01,
// B-02): con el trabajo cerrado el servidor rechaza cualquier respuesta.
// Antes de terminar, se avisa (no se bloquea: el profesional o el
// propietario pueden tener motivos para cerrar igualmente).
import 'package:flutter/material.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/registro.dart' show RolEnTrabajo;

import 'app_dialog.dart';
import 'app_error.dart';

/// Qué queda sin responder, en una frase («un presupuesto», «un cambio de
/// presupuesto», «un presupuesto y un cambio de presupuesto»), o null.
@visibleForTesting
String? pendientesSinResponder(
  List<Presupuesto> presupuestos,
  List<CambioAlcance> cambios,
) {
  final hayPresupuesto = presupuestos.any(
    (p) => p.estado == EstadoPresupuesto.enviado,
  );
  final hayCambio = cambios.any(
    (c) => c.estado == EstadoCambioAlcance.pendiente,
  );
  if (hayPresupuesto && hayCambio) {
    return 'un presupuesto y un cambio de presupuesto';
  }
  if (hayPresupuesto) return 'un presupuesto';
  if (hayCambio) return 'un cambio de presupuesto';
  return null;
}

/// true si se puede seguir terminando (no hay nada pendiente o el usuario
/// lo confirma). Si no se puede leer, no bloquea.
Future<bool> confirmarTerminarConPendientes(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required String registroId,
  required RolEnTrabajo rol,
}) async {
  String? pendiente;
  try {
    final presupuestos = await PresupuestoService.streamPresupuestos(
      casaId,
      elementoId,
      registroId,
    ).first;
    final cambios = await CambioAlcanceService.streamCambios(
      casaId,
      elementoId,
      registroId,
    ).first;
    pendiente = pendientesSinResponder(presupuestos, cambios);
  } catch (e, st) {
    AppError.registrar(e, st);
  }
  if (pendiente == null || !context.mounted) return true;
  final profesional = rol == RolEnTrabajo.profesional;
  return AppDialog.confirm(
    context,
    title: profesional
        ? 'Tu cliente no ha respondido a $pendiente'
        : 'Tienes sin responder $pendiente',
    message: profesional
        ? 'Si terminas ahora, ya no podrá aceptarlo. ¿Terminar igualmente?'
        : 'Si terminas ahora, ya no podrás aceptarlo. ¿Terminar igualmente?',
    cancelLabel: 'Volver',
    confirmLabel: 'Terminar igualmente',
  );
}

/// Pagado del todo, con la misma tolerancia de céntimo que el servidor
/// (QA 2027-01-01, J-04: «Llevas pagado 333,41 € de 333,41 €»).
bool estaPagadoDelTodo(double pagado, double debido) => pagado + 0.005 >= debido;
