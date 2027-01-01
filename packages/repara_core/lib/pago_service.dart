// lib/services/pago_service.dart
//
// crear()/actualizar() pasan por Cloud Function (registrarPago/
// actualizarPago) desde la corrección DATA-1 de integridad económica
// (octubre 2026): antes se escribía directo a Firestore, comprobando el
// total pagado contra el presupuesto en el cliente ANTES de escribir --
// esa lectura y esa escritura nunca eran una operación atómica, así que dos
// pagos simultáneos podían sumar entre los dos más que el presupuesto. Las
// Cloud Functions repiten esa comprobación dentro de una transacción en
// servidor, donde sí es atómica. eliminar() pasó a Cloud Function
// (eliminarPago) en la auditoría R8 (octubre 2026, hallazgo H4): el
// supuesto de que "borrar un pago nunca puede hacer que la suma supere el
// presupuesto" dejó de ser cierto en cuanto existió el archivado de
// elementos -- borrar un pago SÍ puede dejar un saldo pendiente en un
// elemento que se archivó con el saldo cubierto.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/stream_error_logging.dart';
import 'package:repara_core/stream_sharing.dart';

class PagoService {
  /// Seam de solo test -- nunca se asigna en código de producción. Ver
  /// casa_service.dart para el criterio general. crear()/actualizar() no
  /// tienen seam propio: no hay forma de fakear FirebaseFunctions en este
  /// repo todavía (mismo criterio que presupuesto_service.dart).
  @visibleForTesting
  static FirebaseFirestore? debugFirestoreOverride;

  static FirebaseFirestore get _db =>
      debugFirestoreOverride ?? FirebaseFirestore.instance;
  static const _region = 'europe-west1';

  /// Seam de solo test para [uidActual]: solo cuenta con
  /// [debugFirestoreOverride] puesto (un test nunca toca FirebaseAuth).
  @visibleForTesting
  static String? debugUidOverride;

  /// Uid de quien usa la app.
  static String? get uidActual => debugFirestoreOverride != null
      ? debugUidOverride
      : FirebaseAuth.instance.currentUser?.uid;

  /// Solo quien registró un pago puede editarlo o adjuntarle comprobante
  /// (el servidor lo exige): a otro miembro no se le ofrece (QA 2027-01-01,
  /// J-05).
  static bool esPagoPropio(Pago pago, String? uid) =>
      uid != null && uid.isNotEmpty && pago.createdBy == uid;

  static CollectionReference<Map<String, dynamic>> _col(
    String casaId,
    String elementoId,
    String registroId,
  ) => _db
      .collection('casas')
      .doc(casaId)
      .collection('elementos')
      .doc(elementoId)
      .collection('registros')
      .doc(registroId)
      .collection('pagos');

  static Stream<List<Pago>> streamPagos(
    String casaId,
    String elementoId,
    String registroId,
  ) {
    return _col(casaId, elementoId, registroId)
        .orderBy('fecha', descending: true)
        .snapshots()
        .map((s) => s.docs.map(Pago.fromDoc).toList())
        .conRegistroDeErrores()
        .compartido('pagos:$casaId:$elementoId:$registroId');
  }

  /// [clientRequestId]: generado UNA SOLA VEZ por intento lógico de guardado
  /// (ver lib/core/idempotency.dart) -- un reintento de red que reutilice el
  /// mismo valor no duplica el pago en servidor.
  ///
  /// Devuelve el id del pago (o el ya existente en un reintento); null si el
  /// servidor no lo devuelve.
  static Future<String?> crear(
    String casaId,
    String elementoId,
    String registroId,
    Pago pago, {
    String? clientRequestId,
  }) async {
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('registrarPago');
    final resultado = await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
      'importe': pago.importe,
      'fecha': pago.fecha.millisecondsSinceEpoch,
      'concepto': pago.concepto,
      'descripcion': pago.descripcion,
      'metodo': pago.metodo?.name,
      'comprobante': pago.comprobante,
      // ignore: use_null_aware_elements
      if (clientRequestId != null) 'clientRequestId': clientRequestId,
    });
    return resultado.data['pagoId'] as String?;
  }

  static Future<void> actualizar(
    String casaId,
    String elementoId,
    String registroId,
    String pagoId,
    Pago pago,
  ) async {
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('actualizarPago');
    await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
      'pagoId': pagoId,
      'importe': pago.importe,
      'fecha': pago.fecha.millisecondsSinceEpoch,
      'concepto': pago.concepto,
      'descripcion': pago.descripcion,
      'metodo': pago.metodo?.name,
      'comprobante': pago.comprobante,
    });
  }

  /// Adjuntar o sustituir el comprobante de un pago ya existente (CEO,
  /// noviembre 2026: un pago apuntado a mano puede recibir su PDF/foto
  /// después). Usa la misma Cloud Function que actualizar() -- así sigue
  /// pasando por la validación de servidor -- reenviando el resto de campos
  /// del pago exactamente como estaban: solo cambia el comprobante.
  static Future<void> actualizarComprobante(
    String casaId,
    String elementoId,
    String registroId,
    Pago pago,
    String comprobanteUrl,
  ) async {
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('actualizarPago');
    await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
      'pagoId': pago.id,
      'importe': pago.importe,
      'fecha': pago.fecha.millisecondsSinceEpoch,
      'concepto': pago.concepto,
      'descripcion': pago.descripcion,
      'metodo': pago.metodo?.name,
      'comprobante': comprobanteUrl,
    });
  }

  static Future<void> eliminar(
    String casaId,
    String elementoId,
    String registroId,
    String pagoId,
  ) async {
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('eliminarPago');
    await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
      'pagoId': pagoId,
    });
  }

  /// Lectura puntual (no stream) usada antes de finalizar un registro, para
  /// avisar si falta algo por pagar sin tener que mantener un segundo campo
  /// cacheado en el propio registro que pudiera desincronizarse.
  static Future<double> totalPagado(
    String casaId,
    String elementoId,
    String registroId,
  ) async {
    final snap = await _col(casaId, elementoId, registroId).get();
    return snap.docs.fold<double>(
      0,
      (acc, d) => acc + ((d.data()['importe'] as num?)?.toDouble() ?? 0),
    );
  }

  /// Lectura puntual de un pago concreto -- usada al abrir la notificación
  /// de "te han registrado un pago" (ver notificaciones_screen.dart).
  static Future<Pago?> obtenerPago(
    String casaId,
    String elementoId,
    String registroId,
    String pagoId,
  ) async {
    final doc = await _col(casaId, elementoId, registroId).doc(pagoId).get();
    return doc.exists ? Pago.fromDoc(doc) : null;
  }
}