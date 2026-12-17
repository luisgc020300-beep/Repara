// lib/services/habitacion_service.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:repara_core/stream_error_logging.dart';

import '../models/habitacion.dart';

class HabitacionService {
  /// Seam de solo test -- nunca se asigna en código de producción. Ver
  /// casa_service.dart para el criterio general.
  @visibleForTesting
  static FirebaseFirestore? debugFirestoreOverride;

  static FirebaseFirestore get _db => debugFirestoreOverride ?? FirebaseFirestore.instance;

  static CollectionReference<Map<String, dynamic>> _col(String casaId) =>
      _db.collection('casas').doc(casaId).collection('habitaciones');

  static Stream<List<Habitacion>> streamHabitaciones(String casaId) {
    return _col(casaId)
        .orderBy('orden')
        .snapshots()
        .map((s) => s.docs.map(Habitacion.fromDoc).toList())
        .conRegistroDeErrores();
  }

  /// Devuelve el id de la habitación creada (lo necesita, p. ej., aceptar
  /// una solicitud de un profesional creando el elemento en una habitación
  /// nueva, ver home_tab.dart).
  static Future<String> crear(String casaId, String nombre, {String? icono, required int orden}) async {
    final ref = await _col(casaId).add(Habitacion(id: '', nombre: nombre, orden: orden, icono: icono).toMap());
    return ref.id;
  }

  static Future<void> renombrar(
    String casaId,
    String habitacionId,
    String nuevoNombre,
  ) async {
    await _col(casaId).doc(habitacionId).update({'nombre': nuevoNombre});
  }

  /// Solo se llama con la habitación ya vacía (comprobado en la UI, misma
  /// vía que el resto de borrados de este servicio: sin Cloud Function,
  /// sin subcolecciones propias) -- una habitación con elementos dentro no
  /// se deja eliminar para no dejarlos huérfanos con un `habitacionId` que
  /// ya no existe.
  static Future<void> eliminar(String casaId, String habitacionId) async {
    await _col(casaId).doc(habitacionId).delete();
  }
}
