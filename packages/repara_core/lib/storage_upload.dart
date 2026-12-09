// lib/storage_upload.dart
//
// Subidas a Storage con un reintento automático cuando Storage responde
// "unauthorized" (diciembre 2026, prueba real con un tester: no se podía
// subir ninguna foto ni guardar ningún documento).
//
// Por qué hace falta: storage.rules no puede leer Firestore (regiones
// distintas), así que los permisos de subida dependen de las custom claims
// casaIds/registrosProId del token de Auth, que calcula la Cloud Function
// sincronizarClaims. Si esas claims están desfasadas -- la llamada de
// arranque falló en silencio, el usuario acaba de entrar en una casa, o el
// token en caché es anterior al último cambio de membresía -- TODAS las
// subidas fallan aunque el usuario sea miembro de verdad. En vez de
// mostrar el error, se fuerza una resincronización de claims, se refresca
// el token y se reintenta UNA sola vez. Si sigue fallando, el permiso se
// deniega de verdad y el error sube al llamador como siempre.
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

/// Recalcula las claims en el servidor y refresca el token local.
typedef Resincronizador = Future<void> Function();

Future<void> _resincronizarClaims() async {
  await FirebaseFunctions.instanceFor(region: 'europe-west1')
      .httpsCallable('sincronizarClaims')
      .call<Map<String, dynamic>>();
  await FirebaseAuth.instance.currentUser?.getIdToken(true);
}

/// true si [error] es la denegación de permisos de Storage.
bool esErrorDePermisosStorage(Object error) =>
    error is FirebaseException &&
    error.plugin == 'firebase_storage' &&
    error.code == 'unauthorized';

/// Ejecuta [operacion]; si Storage la deniega por permisos, resincroniza
/// claims y la reintenta una única vez. [resincronizar] solo se sustituye
/// en tests.
Future<T> conReintentoDePermisos<T>(
  Future<T> Function() operacion, {
  Resincronizador? resincronizar,
}) async {
  try {
    return await operacion();
  } on FirebaseException catch (e) {
    if (!esErrorDePermisosStorage(e)) rethrow;
    await (resincronizar ?? _resincronizarClaims)();
    return operacion();
  }
}

/// Sube [archivo] a [ref] (con el reintento de arriba) y devuelve su URL.
Future<String> subirArchivoConReintento(Reference ref, File archivo) {
  return conReintentoDePermisos(() async {
    await ref.putFile(archivo);
    return ref.getDownloadURL();
  });
}
