// lib/mensajes_error.dart
//
// Traduce los errores de Firebase (Auth y Storage) a mensajes en español
// que entienda cualquier usuario. Antes la app enseñaba el texto crudo de
// Firebase en inglés (diciembre 2026, prueba real: "The supplied auth
// credential is malformed or has expired." en la pantalla de login).
//
// Regla: nunca mostrar e.message de Firebase Auth/Storage al usuario.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

/// Mensaje en español para un error de inicio de sesión / registro.
String mensajeErrorAuth(Object error, {String porDefecto = 'No se pudo iniciar sesión. Inténtalo de nuevo.'}) {
  if (error is! FirebaseAuthException) return porDefecto;
  switch (error.code) {
    // Con la protección contra enumeración de correos activada, Firebase
    // devuelve invalid-credential tanto si la contraseña es incorrecta como
    // si la cuenta no existe o se creó solo con Google.
    case 'invalid-credential':
    case 'invalid-login-credentials':
    case 'wrong-password':
    case 'user-not-found':
      return 'Correo o contraseña incorrectos. Si creaste la cuenta con Google, '
          'usa "Continuar con Google".';
    case 'invalid-email':
      return 'El correo no tiene un formato válido.';
    case 'user-disabled':
      return 'Esta cuenta está desactivada. Escríbenos a soporte.';
    case 'too-many-requests':
      return 'Demasiados intentos seguidos. Espera unos minutos y vuelve a probar.';
    case 'network-request-failed':
      return 'Sin conexión. Revisa tu internet y vuelve a intentarlo.';
    case 'email-already-in-use':
      return 'Ya existe una cuenta con este correo. Inicia sesión o recupera la contraseña.';
    case 'weak-password':
      return 'La contraseña es demasiado débil: usa al menos 6 caracteres.';
    case 'account-exists-with-different-credential':
      return 'Ya tienes una cuenta con este correo usando otro método de acceso.';
    case 'missing-email':
      return 'Escribe tu correo.';
    case 'operation-not-allowed':
      return 'Este método de acceso no está disponible ahora mismo.';
    default:
      return porDefecto;
  }
}

/// Mensaje en español para un error de subida/descarga de archivos.
String mensajeErrorStorage(Object error, {String porDefecto = 'No se pudo subir el archivo. Inténtalo de nuevo.'}) {
  if (error is! FirebaseException || error.plugin != 'firebase_storage') return porDefecto;
  switch (error.code) {
    case 'unauthorized':
    case 'unauthenticated':
      return 'No tienes permiso para guardar archivos en esta vivienda. '
          'Cierra sesión y vuelve a entrar; si sigue igual, avisa a soporte.';
    case 'canceled':
      return 'Subida cancelada.';
    case 'retry-limit-exceeded':
      return 'La conexión es muy lenta y la subida no terminó. Inténtalo con mejor cobertura.';
    case 'quota-exceeded':
      return 'Ahora mismo no se pueden guardar más archivos. Inténtalo más tarde.';
    default:
      return porDefecto;
  }
}

/// true si el error de lectura de Firestore significa que el documento ya
/// no está disponible para este usuario: se borró (not-found) o se perdió
/// el acceso (permission-denied; las reglas de un registro evalúan
/// resource.data, así que un registro borrado que el profesional ya no
/// puede ver llega como permission-denied, no como "no existe"). Trabajos
/// fantasma en Pro, prueba del CEO 2026-12-09.
bool esErrorDeDocumentoNoDisponible(Object? error) {
  if (error is! FirebaseException) return false;
  return error.code == 'permission-denied' || error.code == 'not-found';
}
