// apps/repara_hogar/lib/services/fundador_service.dart
//
// Fundador de Repara Hogar (CEO, 2027-01-02): compra única en Google Play,
// 20 plazas. Aquí solo lo que habla con Firebase:
// - users/{uid}.fundador: la marca la escribe SOLO el servidor
//   (verificarCompraFundador) tras verificar la compra con Google Play.
// - config/fundador {plazasTotales, vendidas}: contador de plazas.
// - verificarCompraFundador: la Cloud Function que verifica y activa.
// La compra en sí (Play Billing) vive en compra_fundador.dart.
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:repara_core/stream_error_logging.dart';

/// Producto no consumible de Google Play (Play Console > Monetizar >
/// Productos integrados en la aplicación). Ver docs/FUNDADOR.md.
const String productoFundadorId = 'fundador_hogar';

/// Plazas si config/fundador aún no existe (el servidor asume lo mismo).
const int plazasFundadorPorDefecto = 20;

class PlazasFundador {
  const PlazasFundador({required this.total, required this.vendidas});

  final int total;
  final int vendidas;

  int get quedan => math.max(0, total - vendidas);
  bool get agotadas => quedan == 0;

  static const porDefecto = PlazasFundador(
    total: plazasFundadorPorDefecto,
    vendidas: 0,
  );

  factory PlazasFundador.desdeDatos(Map<String, dynamic>? datos) {
    final total = datos?['plazasTotales'];
    final vendidas = datos?['vendidas'];
    return PlazasFundador(
      total: total is int ? total : plazasFundadorPorDefecto,
      vendidas: vendidas is int ? vendidas : 0,
    );
  }
}

class FundadorService {
  FundadorService._();

  /// Seams de solo test (mismo patrón que CasaService).
  @visibleForTesting
  static FirebaseFirestore? debugFirestoreOverride;
  @visibleForTesting
  static String? debugUidOverride;

  static FirebaseFirestore get _db =>
      debugFirestoreOverride ?? FirebaseFirestore.instance;
  static String? get _uid => debugFirestoreOverride != null
      ? debugUidOverride
      : FirebaseAuth.instance.currentUser?.uid;

  static const _region = 'europe-west1';

  static bool _esFundadorDe(Map<String, dynamic>? datos) =>
      datos?['fundador'] != null;

  static Stream<bool> streamEsFundador() {
    final uid = _uid;
    if (uid == null) return Stream.value(false);
    return _db
        .collection('users')
        .doc(uid)
        .snapshots()
        .map((d) => _esFundadorDe(d.data()))
        .conRegistroDeErrores();
  }

  static Future<bool> esFundador() async {
    final uid = _uid;
    if (uid == null) return false;
    final doc = await _db.collection('users').doc(uid).get();
    return _esFundadorDe(doc.data());
  }

  static Stream<PlazasFundador> streamPlazas() => _db
      .collection('config')
      .doc('fundador')
      .snapshots()
      .map((d) => PlazasFundador.desdeDatos(d.data()))
      .conRegistroDeErrores();

  /// Lectura fresca del servidor justo antes de lanzar la compra.
  static Future<PlazasFundador> leerPlazas() async {
    final doc = await _db
        .collection('config')
        .doc('fundador')
        .get(const GetOptions(source: Source.server));
    return PlazasFundador.desdeDatos(doc.data());
  }

  /// Número de viviendas que creó esta cuenta (no cuenta las casas a las que
  /// se unió con código). Mismo criterio que createCasa en el servidor.
  static Future<int> viviendasPropias() async {
    final uid = _uid;
    if (uid == null) return 0;
    final snap = await _db
        .collection('casas')
        .where('members', arrayContains: uid)
        .get();
    return snap.docs.where((d) => d.data()['ownerUid'] == uid).length;
  }

  /// Devuelve el estado del servidor: 'ok', 'agotado', 'yaFundador' o
  /// 'pendiente'. Lanza FirebaseFunctionsException si la compra no vale
  /// (p. ej. 'already-exists': es de otra cuenta).
  static Future<String> verificarCompra({
    required String purchaseToken,
    required String productId,
  }) async {
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('verificarCompraFundador');
    final res = await callable.call<Map<String, dynamic>>({
      'purchaseToken': purchaseToken,
      'productId': productId,
    });
    return res.data['estado'] as String? ?? 'error';
  }
}
