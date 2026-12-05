// lib/services/canje_codigo_hogar.dart
//
// Un único «Tengo un código» en el onboarding de Hogar (revisión de Pro del
// 2026-12-04, mejora 1): el mensaje que comparte un profesional desde
// REPARA Pro le dice a su cliente que meta el código al abrir la app, y lo
// primero que le pedía un código era el onboarding... que solo aceptaba
// códigos de casa. Resultado: «Código no válido», un intento gastado y el
// bucle Pro -> Hogar roto en el primer minuto.
//
// Los dos tipos de código tienen el mismo formato (6 caracteres de
// JOIN_CODE_CHARS / CODIGO_INVITACION_CHARS, ver functions/index.js) y el
// cliente no puede leer ni joinCodes ni invitacionesHogarAbiertas
// (firestore.rules: read false), así que la única forma de saber de qué tipo
// es un código es intentar canjearlo. Orden elegido: primero el de
// profesional (es el caso del bucle viral, y el que llega a usuarios que
// todavía no tienen casa) y solo si NO existe ("not-found"), el de casa.
// Cualquier otro error del primer intento (ya usado, caducado, demasiados
// intentos, sin conexión...) se muestra tal cual y NO se prueba el segundo:
// el código sí existía como invitación, o el fallo no depende del tipo.
//
// Límite diario: cada función tiene su propio contador
// (verificarYRegistrarIntentoCodigo por acción), así que un código de casa
// gasta un intento en el contador de invitaciones y otro en el de casas, y
// un código que no existe en ninguno, uno en cada uno. Evitarlo del todo
// requiere una Cloud Function única de canje (pendiente de decisión: exige
// desplegar functions).
import 'package:firebase_core/firebase_core.dart';
import 'package:repara_core/codigo_invitacion.dart';

import 'casa_service.dart';
import 'invitacion_hogar_service.dart';

enum TipoCodigoHogar { profesional, casa }

class ResultadoCanjeHogar {
  const ResultadoCanjeHogar.profesional({this.titulo, this.profesionalNombre})
    : tipo = TipoCodigoHogar.profesional,
      casaId = null;

  const ResultadoCanjeHogar.casa(String this.casaId)
    : tipo = TipoCodigoHogar.casa,
      titulo = null,
      profesionalNombre = null;

  final TipoCodigoHogar tipo;

  /// Solo en [TipoCodigoHogar.profesional]: título del trabajo y nombre del
  /// profesional que invita (pueden venir nulos del servidor).
  final String? titulo;
  final String? profesionalNombre;

  /// Solo en [TipoCodigoHogar.casa].
  final String? casaId;
}

typedef CanjearCodigoProfesional =
    Future<({String? titulo, String? profesionalNombre})> Function(
      String codigo,
    );
typedef UnirseACasaConCodigo = Future<String> Function(String codigo);

/// Canjea [codigoBruto] (se limpia antes con [normalizarCodigo]) como
/// invitación de un profesional y, si no existe ninguna con ese código, como
/// código de casa. Lanza la excepción del servidor si falla (ver
/// [mensajeErrorCodigoHogar]); [ArgumentError] si el código queda vacío.
///
/// [canjearProfesional] y [unirseACasa] solo se sustituyen en tests.
Future<ResultadoCanjeHogar> canjearCodigoHogar(
  String codigoBruto, {
  CanjearCodigoProfesional? canjearProfesional,
  UnirseACasaConCodigo? unirseACasa,
}) async {
  final codigo = normalizarCodigo(codigoBruto);
  if (codigo.isEmpty) {
    throw ArgumentError.value(codigoBruto, 'codigo', 'Código vacío');
  }
  final pro = canjearProfesional ?? InvitacionHogarService.canjearCodigo;
  final casa = unirseACasa ?? CasaService.joinCasa;
  try {
    final r = await pro(codigo);
    return ResultadoCanjeHogar.profesional(
      titulo: r.titulo,
      profesionalNombre: r.profesionalNombre,
    );
  } on FirebaseException catch (e) {
    if (e.code != 'not-found') rethrow;
  }
  final casaId = await casa(codigo);
  return ResultadoCanjeHogar.casa(casaId);
}

/// Errores "normales" del usuario (código mal escrito, caducado, ya usado,
/// sin conexión...): se muestran pero no se registran en Crashlytics, no
/// son fallos de la app. Mismo criterio que canjear_codigo_trabajo.dart.
const codigosErrorEsperadosCanjeHogar = {
  'not-found',
  'failed-precondition',
  'invalid-argument',
  'resource-exhausted',
  'unavailable',
  'deadline-exceeded',
  'unauthenticated',
};

/// Mensaje para el usuario según el `code` del error de
/// [canjearCodigoHogar]. "not-found" llega solo cuando el código no existe
/// ni como invitación ni como casa: el mensaje no habla de ninguno de los
/// dos. Los demás casos (ya usado, caducado, casa llena, casa borrándose,
/// tu propia invitación) ya vienen redactados por el servidor.
String mensajeErrorCodigoHogar(String? code, String? mensajeServidor) {
  final servidor = mensajeServidor?.trim() ?? '';
  switch (code) {
    case 'not-found':
      return 'Ese código no existe. Revisa que esté bien escrito.';
    case 'resource-exhausted':
      return 'Demasiados intentos. Inténtalo de nuevo mañana.';
    case 'unavailable':
    case 'deadline-exceeded':
      return 'Sin conexión. Revisa tu internet e inténtalo de nuevo.';
    case 'unauthenticated':
      return 'Tu sesión ha caducado. Vuelve a iniciar sesión.';
    case 'failed-precondition':
    case 'invalid-argument':
      if (servidor.isNotEmpty) return servidor;
      return 'Ese código ya no es válido. Pide uno nuevo.';
    default:
      return 'No se pudo usar el código. Inténtalo de nuevo.';
  }
}

/// Texto que se enseña tras canjear el código de un profesional en el
/// onboarding, encima del campo para nombrar la casa.
String textoCodigoProfesionalAceptado({
  String? titulo,
  String? profesionalNombre,
}) {
  final quien = (profesionalNombre?.trim().isNotEmpty ?? false)
      ? profesionalNombre!.trim()
      : 'tu profesional';
  final que = (titulo?.trim().isNotEmpty ?? false)
      ? '«${titulo!.trim()}»'
      : 'su trabajo';
  return 'Código correcto: $quien quiere compartir $que contigo. '
      'Ponle nombre a tu vivienda y lo tendrás en Inicio para aceptarlo.';
}
