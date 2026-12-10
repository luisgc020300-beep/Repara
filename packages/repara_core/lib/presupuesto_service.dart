// lib/services/presupuesto_service.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/stream_error_logging.dart';
import 'package:repara_core/stream_sharing.dart';

class PresupuestoService {
  /// Seam de solo test -- nunca se asigna en código de producción. Ver
  /// casa_service.dart para el criterio general. Las escrituras siguen
  /// yendo siempre por Cloud Functions (sin seam propio -- no hay forma de
  /// fakear FirebaseFunctions en este repo todavía).
  @visibleForTesting
  static FirebaseFirestore? debugFirestoreOverride;

  static FirebaseFirestore get _db => debugFirestoreOverride ?? FirebaseFirestore.instance;
  static const _region = 'europe-west1';

  static CollectionReference<Map<String, dynamic>> _col(String casaId, String elementoId, String registroId) => _db
      .collection('casas')
      .doc(casaId)
      .collection('elementos')
      .doc(elementoId)
      .collection('registros')
      .doc(registroId)
      .collection('presupuestos');

  static Stream<List<Presupuesto>> streamPresupuestos(String casaId, String elementoId, String registroId) {
    return _col(casaId, elementoId, registroId)
        .orderBy('fechaCreacion', descending: true)
        .snapshots()
        .map((s) => s.docs.map(Presupuesto.fromDoc).toList())
        .conRegistroDeErrores()
        .compartido('presupuestos:$casaId:$elementoId:$registroId');
  }

  /// Todas las escrituras pasan por Cloud Functions -- ver
  /// functions/index.js, sección "PRESUPUESTOS". Los totales siempre se
  /// recalculan en servidor, nunca se confía en lo que mande el cliente.
  /// Devuelve el id del presupuesto creado (borrador), para poder enviarlo
  /// justo después sin pasar por su tarjeta (presupuestos_section.dart,
  /// «Enviar al propietario» en un paso). Null solo si el servidor no lo
  /// devolviera.
  static Future<String?> crear({
    required String casaId,
    required String elementoId,
    required String registroId,
    required List<LineaPresupuesto> lineas,
    String? notas,
    int? garantiaMesesSugerida,
    int? revisionMesesSugerida,
  }) async {
    final callable = FirebaseFunctions.instanceFor(region: _region).httpsCallable('crearPresupuesto');
    final result = await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
      'lineas': lineas.map((l) => l.toMap()).toList(),
      'notas': notas,
      'garantiaMesesSugerida': ?garantiaMesesSugerida,
      'revisionMesesSugerida': ?revisionMesesSugerida,
    });
    return result.data['presupuestoId'] as String?;
  }

  static Future<void> actualizarLineas({
    required String casaId,
    required String elementoId,
    required String registroId,
    required String presupuestoId,
    required List<LineaPresupuesto> lineas,
    String? notas,
  }) async {
    final callable = FirebaseFunctions.instanceFor(region: _region).httpsCallable('actualizarLineasPresupuesto');
    await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
      'presupuestoId': presupuestoId,
      'lineas': lineas.map((l) => l.toMap()).toList(),
      'notas': notas,
    });
  }

  static Future<void> enviar({
    required String casaId,
    required String elementoId,
    required String registroId,
    required String presupuestoId,
  }) async {
    final callable = FirebaseFunctions.instanceFor(region: _region).httpsCallable('enviarPresupuesto');
    await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
      'presupuestoId': presupuestoId,
    });
  }

  static Future<void> responder({
    required String casaId,
    required String elementoId,
    required String registroId,
    required String presupuestoId,
    required bool aceptar,
  }) async {
    final callable = FirebaseFunctions.instanceFor(region: _region).httpsCallable('responderPresupuesto');
    await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
      'presupuestoId': presupuestoId,
      'aceptar': aceptar,
    });
  }

  /// Igual que [crear]: devuelve el id de la nueva versión (borrador).
  static Future<String?> crearNuevaVersion({
    required String casaId,
    required String elementoId,
    required String registroId,
    required String presupuestoAnteriorId,
    required List<LineaPresupuesto> lineas,
    String? notas,
    int? garantiaMesesSugerida,
    int? revisionMesesSugerida,
  }) async {
    final callable = FirebaseFunctions.instanceFor(region: _region).httpsCallable('crearNuevaVersionPresupuesto');
    final result = await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
      'presupuestoAnteriorId': presupuestoAnteriorId,
      'lineas': lineas.map((l) => l.toMap()).toList(),
      'notas': notas,
      'garantiaMesesSugerida': ?garantiaMesesSugerida,
      'revisionMesesSugerida': ?revisionMesesSugerida,
    });
    return result.data['presupuestoId'] as String?;
  }
}
