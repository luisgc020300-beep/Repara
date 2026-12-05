// packages/repara_ui/lib/canjear_codigo_trabajo.dart
//
// Canje del código de invitación a un trabajo (diciembre 2026): cuando un
// propietario invita a un profesional que todavía no tiene cuenta, el
// texto que comparte le dice que introduzca el código tras crear su cuenta
// -- pero ese canje solo existía en Hogar (Gestionar vivienda), no en
// REPARA Pro, que es justo donde lo busca el profesional. Aquí vive solo
// el armazón de UI (pedir el código + traducir los errores): la regla de
// negocio sigue entera en la Cloud Function canjearCodigoInvitacion, vía
// InvitacionService.canjearCodigo de repara_core, igual que en Hogar.
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/codigo_invitacion.dart';
import 'package:repara_core/invitacion_service.dart';

import 'app_dialog.dart';
import 'app_error.dart';

/// Códigos de error que devuelve canjearCodigoInvitacion por un fallo
/// "normal" del usuario (código mal escrito, caducado, ya usado...) -- no
/// se registran en Crashlytics, no son errores de la app.
const _codigosEsperados = {
  'not-found',
  'failed-precondition',
  'invalid-argument',
  'resource-exhausted',
  'unavailable',
  'deadline-exceeded',
  'unauthenticated',
};

/// Mensaje para el usuario según el `code` de FirebaseFunctionsException
/// que devuelve canjearCodigoInvitacion (ver functions/index.js). Para
/// 'failed-precondition' e 'invalid-argument' el servidor ya distingue el
/// caso exacto en castellano ("Este código ya se ha usado.", "Este código
/// ha caducado. Pide uno nuevo.", "No puedes canjear tu propia
/// invitación.") -- se muestra tal cual si viene.
String mensajeErrorCanjeCodigo(String? code, String? mensajeServidor) {
  // '' cuando no hay mensaje -- String no nulo para no depender de la
  // promoción de tipos a través de una variable booleana aparte.
  final servidor = mensajeServidor?.trim() ?? '';
  final hayMensajeServidor = servidor.isNotEmpty;
  switch (code) {
    case 'not-found':
      return 'Ese código no existe. Revisa que esté bien escrito.';
    case 'failed-precondition':
      return hayMensajeServidor
          ? servidor
          : 'Ese código ya no es válido. Pide uno nuevo a tu cliente.';
    case 'invalid-argument':
      return hayMensajeServidor ? servidor : 'Ese código no es válido.';
    case 'resource-exhausted':
      return 'Demasiados intentos. Inténtalo de nuevo mañana.';
    case 'unavailable':
    case 'deadline-exceeded':
      return 'Sin conexión. Revisa tu internet e inténtalo de nuevo.';
    case 'unauthenticated':
      return 'Tu sesión ha caducado. Vuelve a iniciar sesión.';
    default:
      return 'No se pudo canjear el código. Inténtalo de nuevo.';
  }
}

/// Pide el código, lo canjea y muestra el error si falla. Devuelve el
/// resultado del canje si ha ido bien (para que quien llama muestre su
/// propio mensaje de éxito) o null si se cancela o falla.
///
/// Canjear no vincula todavía nada: crea una invitación "pendiente" que el
/// profesional sigue teniendo que aceptar desde Inicio en REPARA Pro.
Future<({String casaNombre, String registroTitulo})?>
pedirYCanjearCodigoTrabajo(BuildContext context) async {
  final bruto = await AppDialog.promptText(
    context,
    title: 'Código de invitación',
    hint: 'Ej. AB12CD',
    confirmLabel: 'Canjear',
    textCapitalization: TextCapitalization.characters,
  );
  if (bruto == null || !context.mounted) return null;
  // Pegado desde WhatsApp: espacios, guiones o minúsculas -- ver
  // repara_core/codigo_invitacion.dart.
  final codigo = normalizarCodigo(bruto);
  if (codigo.isEmpty) return null;
  try {
    return await InvitacionService.canjearCodigo(codigo);
  } on FirebaseFunctionsException catch (e, st) {
    if (!_codigosEsperados.contains(e.code)) {
      await FirebaseCrashlytics.instance.recordError(e, st);
    }
    if (context.mounted) {
      AppError.show(context, mensajeErrorCanjeCodigo(e.code, e.message));
    }
  } catch (e, st) {
    await FirebaseCrashlytics.instance.recordError(e, st);
    if (context.mounted) {
      AppError.show(context, mensajeErrorCanjeCodigo(null, null));
    }
  }
  return null;
}
