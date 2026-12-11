// lib/services/trabajo_profesional_service.dart
//
// Trabajos privados del profesional (Fase 1, noviembre 2026). Escritura
// directa a Firestore, sin Cloud Function -- mismo criterio que
// CitaService/ClienteProfesionalService. invitarAHogar/cancelarInvitacionHogar
// (Fase 2) sí pasan por Cloud Function -- vinculan con una cuenta real de
// otra persona, igual de sensible que invitarProfesional.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:repara_core/mensajes_error.dart';
import 'package:repara_core/profesional.dart';
import 'package:repara_core/stream_error_logging.dart';

import '../models/trabajo_profesional.dart';

/// Resultado de invitarAHogar -- mismo shape que ResultadoInvitacion
/// (invitacion_service.dart), duplicado a propósito: son conceptos
/// distintos (invitar a un profesional vs. invitar a un propietario) que no
/// deben acoplarse solo porque hoy compartan forma.
class ResultadoInvitacionHogar {
  const ResultadoInvitacionHogar({required this.esDirecta, this.codigo});
  final bool esDirecta;
  final String? codigo;
}

class TrabajoProfesionalService {
  /// Seams de solo test -- nunca se asignan en código de producción. Ver
  /// casa_service.dart para el criterio general.
  @visibleForTesting
  static FirebaseFirestore? debugFirestoreOverride;
  @visibleForTesting
  static String? debugUidOverride;

  static FirebaseFirestore get _db =>
      debugFirestoreOverride ?? FirebaseFirestore.instance;
  static String? get _uid => debugFirestoreOverride != null
      ? debugUidOverride
      : FirebaseAuth.instance.currentUser?.uid;

  static CollectionReference<Map<String, dynamic>>? _col() {
    final uid = _uid;
    if (uid == null) return null;
    return _db.collection('profesionales').doc(uid).collection('trabajosPro');
  }

  static Stream<List<TrabajoProfesional>> streamTrabajos() {
    final col = _col();
    if (col == null) return Stream.value(const []);
    return col
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((s) => s.docs.map(TrabajoProfesional.fromDoc).toList())
        .conRegistroDeErrores();
  }

  static Stream<List<TrabajoProfesional>> streamTrabajosDeCliente(
    String clienteId,
  ) {
    final col = _col();
    if (col == null) return Stream.value(const []);
    return col
        .where('clienteId', isEqualTo: clienteId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((s) => s.docs.map(TrabajoProfesional.fromDoc).toList())
        .conRegistroDeErrores();
  }

  static Future<String?> crear(TrabajoProfesional trabajo) async {
    final col = _col();
    if (col == null) return null;
    final ref = await col.add({
      ...trabajo.toMap(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  static Future<void> actualizar(
    String trabajoId,
    TrabajoProfesional trabajo,
  ) async {
    final col = _col();
    if (col == null) return;
    await col.doc(trabajoId).update(trabajo.toMap());
  }

  static Future<void> actualizarEstado(
    String trabajoId,
    EstadoTrabajoProfesional estado,
  ) async {
    final col = _col();
    if (col == null) return;
    await col.doc(trabajoId).update({
      'estado': estado.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> eliminar(String trabajoId) async {
    final col = _col();
    if (col == null) return;
    await col.doc(trabajoId).delete();
  }

  /// Deshace el vínculo de un trabajo privado cuyo Registro de Hogar ya no
  /// existe (vínculo huérfano, prueba del CEO 2026-12-11): vuelve a ser un
  /// privado normal y conserva todos sus demás datos. Las reglas dejan al
  /// profesional escribir libremente en su propio trabajosPro/{id}.
  static Future<void> quitarVinculo(String trabajoId) async {
    final col = _col();
    if (col == null) return;
    await col.doc(trabajoId).update({
      'vinculo': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // ── Vínculo huérfano (prueba del CEO, 2026-12-11) ──────────────────────
  //
  // Si el propietario borra la casa (o su cuenta) en Hogar, el Registro al
  // que apunta `vinculo` desaparece, pero el privado seguía saliendo como
  // «Vinculado». No basta con que falte entre los compartidos (puede que
  // registrosProRefs aún no haya cargado): se lee el Registro. Para el
  // profesional, un Registro borrado llega como permission-denied (la regla
  // de registros evalúa resource.data sobre un documento inexistente y la de
  // la casa ya no le deja ser miembro), igual que en RegistroProDetailScreen.

  /// Seam de solo test: lectura del Registro vinculado. Devuelve si existe,
  /// null si no se puede saber, o lanza el error de Firestore.
  @visibleForTesting
  static Future<bool?> Function(RegistroProRef vinculo)?
  debugExisteRegistroVinculadoOverride;

  @visibleForTesting
  static void debugLimpiarComprobacionesVinculo() {
    _comprobaciones.clear();
    _huerfanos.clear();
  }

  /// Un Future por Registro: cada fila de la lista reutiliza el mismo en
  /// cada rebuild (FutureBuilder no relanza la lectura). Un huérfano lo es
  /// para siempre; lo demás (existe o no se pudo saber) se vuelve a
  /// comprobar como mucho cada [_validezComprobacion].
  static final _comprobaciones =
      <String, ({Future<bool> futuro, DateTime cuando})>{};
  static final _huerfanos = <String>{};
  static const _validezComprobacion = Duration(seconds: 30);
  static FirebaseFirestore? _dbDeLasComprobaciones;

  /// true solo si se ha confirmado que el Registro de [trabajo.vinculo] ya
  /// no existe (o el profesional ha perdido el acceso, que para él es lo
  /// mismo). Un error de red u otro error devuelve false: ante la duda, el
  /// trabajo sigue saliendo como vinculado.
  static Future<bool> vinculoHuerfano(TrabajoProfesional trabajo) {
    final vinculo = trabajo.vinculo;
    if (vinculo == null) return Future.value(false);
    final db = _db;
    if (!identical(db, _dbDeLasComprobaciones)) {
      debugLimpiarComprobacionesVinculo();
      _dbDeLasComprobaciones = db;
    }
    final clave =
        '${vinculo.casaId}/${vinculo.elementoId}/${vinculo.registroId}';
    final previa = _comprobaciones[clave];
    final ahora = DateTime.now();
    if (previa != null &&
        (_huerfanos.contains(clave) ||
            ahora.difference(previa.cuando) < _validezComprobacion)) {
      return previa.futuro;
    }
    final futuro = _comprobarHuerfano(vinculo).then((huerfano) {
      if (huerfano) _huerfanos.add(clave);
      return huerfano;
    });
    _comprobaciones[clave] = (futuro: futuro, cuando: ahora);
    return futuro;
  }

  static Future<bool> _comprobarHuerfano(RegistroProRef vinculo) async {
    try {
      final existe = await (debugExisteRegistroVinculadoOverride ??
          _existeRegistroVinculado)(vinculo);
      return existe == false;
    } catch (e) {
      return esErrorDeDocumentoNoDisponible(e);
    }
  }

  /// Mismo camino que RegistroService.streamRegistro, pero con get(): sin
  /// conexión y sin caché, get() falla (unavailable) en vez de dar un
  /// «no existe» falso. Un «no existe» sacado solo de la caché local
  /// tampoco se da por bueno.
  static Future<bool?> _existeRegistroVinculado(RegistroProRef v) async {
    final snap = await _db
        .collection('casas')
        .doc(v.casaId)
        .collection('elementos')
        .doc(v.elementoId)
        .collection('registros')
        .doc(v.registroId)
        .get();
    if (snap.exists) return true;
    if (snap.metadata.isFromCache) return null;
    return false;
  }

  static const _region = 'europe-west1';

  /// Seam de solo test para [invitarAHogar] (la llamada a la Cloud Function
  /// no se puede simular con FakeFirebaseFirestore).
  @visibleForTesting
  static Future<ResultadoInvitacionHogar> Function({
    required String trabajoProfesionalId,
    String? emailCliente,
  })?
  debugInvitarAHogarOverride;

  /// Sin [emailCliente] ni [telefonoCliente] la función genera directamente
  /// el código abierto para compartir (prueba del CEO, 2026-12-05).
  static Future<ResultadoInvitacionHogar> invitarAHogar({
    required String trabajoProfesionalId,
    String? emailCliente,
    String? telefonoCliente,
  }) async {
    final override = debugInvitarAHogarOverride;
    if (override != null) {
      return override(
        trabajoProfesionalId: trabajoProfesionalId,
        emailCliente: emailCliente,
      );
    }
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('invitarClienteAHogar');
    final result = await callable.call<Map<String, dynamic>>({
      'trabajoProfesionalId': trabajoProfesionalId,
      'emailCliente': ?emailCliente,
      'telefonoCliente': ?telefonoCliente,
    });
    final tipo = result.data['tipo'] as String?;
    return ResultadoInvitacionHogar(
      esDirecta: tipo == 'directa',
      codigo: result.data['codigo'] as String?,
    );
  }

  static Future<void> cancelarInvitacionHogar(String invitacionId) async {
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('cancelarInvitacionHogar');
    await callable.call<Map<String, dynamic>>({
      'invitacionId': invitacionId,
    });
  }
}
