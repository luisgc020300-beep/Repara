// packages/repara_core/lib/aceptacion_legal.dart
//
// Aceptación de los Términos de uso y la Política de privacidad
// (feat/legal-nativo, diciembre 2026). Se guarda en users/{uid}:
//
//   terminosVersion     'AAAA-MM-DD' -- versión aceptada de los términos
//   privacidadVersion   'AAAA-MM-DD' -- versión leída de la privacidad
//   terminosAceptadosEn serverTimestamp (las reglas exigen request.time)
//   app                 'hogar' | 'pro' -- desde qué app se aceptó
//
// Quien no tiene la versión vigente (cuentas anteriores a esto, o textos
// actualizados después) ve una pantalla bloqueante de aceptación al abrir
// la app (AceptacionLegalGate, en repara_ui).
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Versión mínima que hay que tener aceptada (la de docs/legal/terminos.md):
/// quien tenga una anterior ve la pantalla de aceptación al abrir la app.
/// Súbela solo cuando un cambio obligue a aceptar de nuevo. La de
/// 2027-01-02 añade la compra Fundador con su garantía de 14 días (§7).
const String kVersionLegalVigente = '2027-01-02';

/// Versión de la política de privacidad que se muestra en la app (la línea
/// «Versión:» de docs/legal/privacidad.md) y que se guarda al aceptar.
/// La de 2026-12-25 (responsable, plazos de borrado y textos públicos para
/// Google Play) no obligaba a aceptar de nuevo: necesitaAceptarLegal
/// compara con [kVersionLegalVigente]. La de 2027-01-02 añade los datos de
/// la compra Fundador y sale a la vez que los términos.
const String kVersionPrivacidadVigente = '2027-01-02';

/// App desde la que se aceptan los textos (campo `app` de users/{uid}).
enum AppRepara { hogar, pro }

enum EstadoAceptacionLegal {
  /// Todavía no se sabe (primera lectura, o caché vacía sin respuesta del
  /// servidor aún): no hay que mostrar nada todavía.
  cargando,
  aceptada,
  pendiente,
}

/// true si con estos datos de users/{uid} hay que pedir la aceptación:
/// falta alguna de las dos versiones o es anterior a la vigente. Las
/// versiones son fechas ISO, así que se comparan como texto.
bool necesitaAceptarLegal(
  Map<String, dynamic>? datos, {
  String vigente = kVersionLegalVigente,
}) {
  bool anticuada(Object? v) => v is! String || v.compareTo(vigente) < 0;
  return anticuada(datos?['terminosVersion']) ||
      anticuada(datos?['privacidadVersion']);
}

class AceptacionLegalService {
  AceptacionLegalService._();

  /// Seams de solo test -- nunca se asignan en código de producción (mismo
  /// criterio que ProfesionalService).
  @visibleForTesting
  static FirebaseFirestore? debugFirestoreOverride;
  @visibleForTesting
  static String? debugUidOverride;

  static FirebaseFirestore get _db =>
      debugFirestoreOverride ?? FirebaseFirestore.instance;
  static String? get _uid => debugFirestoreOverride != null
      ? debugUidOverride
      : FirebaseAuth.instance.currentUser?.uid;

  /// Marcada en la pantalla de registro (casilla aceptada) justo antes de
  /// crear la cuenta o entrar con Google: AceptacionLegalGate la consume y
  /// guarda la aceptación en cuanto existe el usuario, sin volver a
  /// preguntar. Solo vive en memoria.
  static AppRepara? aceptadaAlRegistrarse;

  /// Nombre de Google de una cuenta nueva que aún no ha aceptado los
  /// textos: el perfil (nombre) se crea solo después de aceptarlos.
  static String? nombrePendienteDeGoogle;

  /// Campos que se escriben en users/{uid} al aceptar.
  static Map<String, Object> datosAceptacion(AppRepara app) => {
    'terminosVersion': kVersionLegalVigente,
    'privacidadVersion': kVersionPrivacidadVigente,
    'terminosAceptadosEn': FieldValue.serverTimestamp(),
    'app': app.name,
  };

  /// Guarda la aceptación de la versión vigente (merge: no toca el resto
  /// del perfil). Con la caché de Firestore activa, el cambio se ve al
  /// instante en [streamEstado] aunque el servidor tarde en confirmarlo.
  static Future<void> registrarAceptacion(AppRepara app) async {
    final uid = _uid;
    if (uid == null) return;
    await _db
        .collection('users')
        .doc(uid)
        .set(datosAceptacion(app), SetOptions(merge: true));
  }

  /// Estado de aceptación del usuario actual. Un documento inexistente que
  /// viene solo de la caché local (instalación nueva) se trata como
  /// [EstadoAceptacionLegal.cargando] hasta que conteste el servidor, para
  /// no enseñar la pantalla de aceptación a quien ya aceptó en otro móvil.
  static Stream<EstadoAceptacionLegal> streamEstado() {
    final uid = _uid;
    if (uid == null) return Stream.value(EstadoAceptacionLegal.cargando);
    return _db
        .collection('users')
        .doc(uid)
        .snapshots(includeMetadataChanges: true)
        .map((doc) {
          if (!necesitaAceptarLegal(doc.data())) {
            return EstadoAceptacionLegal.aceptada;
          }
          if (!doc.exists && doc.metadata.isFromCache) {
            return EstadoAceptacionLegal.cargando;
          }
          return EstadoAceptacionLegal.pendiente;
        })
        .distinct();
  }
}
