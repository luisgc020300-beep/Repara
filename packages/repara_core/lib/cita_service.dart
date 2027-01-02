// lib/services/cita_service.dart
//
// Agenda del profesional (ampliación funcional REPARA Pro, Fase 4 --
// CEO, noviembre 2026). Escritura directa a Firestore, sin Cloud
// Function -- a diferencia de presupuestos/pagos/cambios de alcance, una
// cita nunca mueve dinero ni afecta a otro usuario (ver firestore.rules:
// solo el propio profesional puede leer o escribir su subcolección de
// citas), así que no hay nada que proteger con una transacción de
// servidor. Mismo criterio ya usado en
// ProfesionalService.actualizarPerfil (perfil profesional, escritura
// directa también).
//
// EXCEPCIÓN (noviembre 2026, "que el propietario pueda responder de
// verdad"): `responderComoPropietario`/`proponerOtraFecha`, al final de
// este archivo, SÍ cruzan de la cuenta del propietario a un documento del
// profesional -- esas dos SÍ son Cloud Functions
// (`responderCitaPropietario`/`proponerOtraFechaCita`), mismo principio
// que CambioAlcanceService. `responderContrapropuesta` sigue siendo
// escritura directa porque es el profesional respondiendo sobre su propio
// documento.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/stream_error_logging.dart';
import 'package:repara_core/stream_sharing.dart';

class CitaService {
  static const _region = 'europe-west1';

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
    return _db.collection('profesionales').doc(uid).collection('citas');
  }

  /// Todas las citas del profesional -- el filtrado por día/semana/mes de
  /// la agenda se hace en el cliente (ver citas_pro_screen.dart en Pro), no aquí:
  /// una cita por trabajo, nunca muchas por usuario, así que no hace falta
  /// paginar ni acotar por rango en la propia consulta.
  static Stream<List<Cita>> streamCitas() {
    final col = _col();
    if (col == null) return Stream.value(const []);
    return col
        .orderBy('fecha')
        .snapshots()
        .map((s) => s.docs.map(Cita.fromDoc).toList())
        .conRegistroDeErrores();
  }

  /// Lado Hogar (noviembre 2026): lee la agenda de UN profesional concreto
  /// -- no la del uid autenticado, por eso no usa [_col] -- filtrando solo
  /// las citas de este trabajo.
  ///
  /// CORRECCIÓN (noviembre 2026, "la cita no aparece en su apartado aunque
  /// sí en el historial"): `compartida`/`casaId` tienen que ir en el propio
  /// `where()`, no filtrarse después en el cliente. La regla de
  /// firestore.rules (`resource.data.compartida == true && resource.data.
  /// casaId != null && isMember(...)`) depende de campos del documento que
  /// esta consulta no acotaba -- y para una consulta de lista (a diferencia
  /// de un `get()` de un documento suelto) Firestore no evalúa la regla
  /// documento a documento: exige que la propia consulta demuestre
  /// estructuralmente que ningún resultado posible puede incumplirla, o
  /// deniega la petición ENTERA con permission-denied. Sin estos dos
  /// `where`, esa demostración era imposible y la consulta se denegaba por
  /// completo (nunca se filtraba solo el documento problemático) -- el
  /// `StreamBuilder` de CitaSeccion no comprueba `snapshot.hasError`, así
  /// que ese error se traducía en una lista vacía silenciosa. Demostrado
  /// contra el emulador real, no solo por lectura de la regla.
  static Stream<List<Cita>> streamCitasCompartidas({
    required String profesionalUid,
    required String casaId,
    required String registroId,
  }) {
    return _db
        .collection('profesionales')
        .doc(profesionalUid)
        .collection('citas')
        .where('registroId', isEqualTo: registroId)
        .where('compartida', isEqualTo: true)
        .where('casaId', isEqualTo: casaId)
        .snapshots()
        .map(
          (s) => s.docs.map(Cita.fromDoc).toList()
            ..sort((a, b) => a.fecha.compareTo(b.fecha)),
        )
        .conRegistroDeErrores()
        .compartido('citasCompartidas:$profesionalUid:$registroId');
  }

  static Future<void> crear(Cita cita) async {
    final col = _col();
    if (col == null) return;
    await col.add({...cita.toMap(), 'createdAt': FieldValue.serverTimestamp()});
  }

  static Future<void> actualizar(String citaId, Cita cita) async {
    final col = _col();
    if (col == null) return;
    // toMap() omite los campos vacíos: sin esto, quitar la hora de fin, la
    // descripción o el trabajo enlazado no los borraba (QA 2027-01-01, X8).
    await col.doc(citaId).update(datosParaActualizarCita(cita));
  }

  /// Mapa de `update()` de una cita editada: lo que falte se borra.
  @visibleForTesting
  static Map<String, dynamic> datosParaActualizarCita(Cita cita) {
    final datos = cita.toMap();
    for (final clave in const [
      'descripcion',
      'horaFin',
      'casaId',
      'elementoId',
      'registroId',
      'registroTitulo',
      'casaNombre',
      'fechaPropuesta',
      'horaFinPropuesta',
    ]) {
      datos.putIfAbsent(clave, () => FieldValue.delete());
    }
    return datos;
  }

  static Future<void> marcarCompletada(String citaId, bool completada) async {
    final col = _col();
    if (col == null) return;
    await col.doc(citaId).update({'completada': completada});
  }

  static Future<void> eliminar(String citaId) async {
    final col = _col();
    if (col == null) return;
    await col.doc(citaId).delete();
  }

  /// Respuesta del PROFESIONAL a la contrapropuesta de fecha del
  /// propietario (`EstadoCita.contrapropuestaPropietario`) -- sigue siendo
  /// su propio documento, así que es escritura directa, sin Cloud
  /// Function, igual que el resto de este archivo. Las acciones del
  /// PROPIETARIO (confirmar/rechazar/proponer otra fecha) SÍ pasan por
  /// Cloud Functions -- ver `responderCitaPropietario`/
  /// `proponerOtraFechaCita` en functions/index.js -- porque esas cruzan
  /// de la cuenta del propietario a un documento del profesional.
  ///
  /// `FieldValue.delete()` explícito en vez de depender de `toMap()`: esa
  /// función omite las claves null en vez de limpiarlas, así que un
  /// `.update()` con ella nunca borraría `fechaPropuesta`/`horaFinPropuesta`
  /// ya guardadas.
  static Future<void> responderContrapropuesta({
    required String citaId,
    required bool aceptar,
  }) async {
    final col = _col();
    if (col == null) return;
    if (aceptar) {
      final snap = await col.doc(citaId).get();
      final data = snap.data();
      final fechaPropuesta = (data?['fechaPropuesta'] as Timestamp?)?.toDate();
      if (fechaPropuesta == null) return;
      final horaFinPropuesta = (data?['horaFinPropuesta'] as Timestamp?)?.toDate();
      await col.doc(citaId).update({
        'fecha': Timestamp.fromDate(fechaPropuesta),
        if (horaFinPropuesta != null)
          'horaFin': Timestamp.fromDate(horaFinPropuesta)
        else
          'horaFin': FieldValue.delete(),
        'fechaPropuesta': FieldValue.delete(),
        'horaFinPropuesta': FieldValue.delete(),
        // La fecha propuesta por el cliente lleva hora: una cita «todo el
        // día» deja de serlo, o la hora aceptada desaparecía (MB-02).
        'todoElDia': false,
        'estado': EstadoCita.confirmada.name,
      });
    } else {
      await col.doc(citaId).update({
        'fechaPropuesta': FieldValue.delete(),
        'horaFinPropuesta': FieldValue.delete(),
        'estado': EstadoCita.pendienteConfirmacion.name,
      });
    }
  }

  // -------------------------------------------------------------------------
  // Citas propias del propietario (CEO, 2027-01-02)
  // -------------------------------------------------------------------------
  //
  // En un trabajo sin profesional de Repara, el propietario apunta él mismo
  // la cita que le dieron por teléfono o WhatsApp. Viven en
  // casas/{casaId}/citas (nunca en la agenda de un profesional): las leen y
  // gestionan los miembros de la casa (firestore.rules) y el recordatorio
  // lo manda enviarRecordatorios igual que el de las demás citas. Escritura
  // directa: no mueven dinero ni cruzan a la cuenta de nadie.

  static CollectionReference<Map<String, dynamic>> _colPropias(
    String casaId,
  ) => _db.collection('casas').doc(casaId).collection('citas');

  /// Citas propias de un trabajo, por fecha.
  static Stream<List<Cita>> streamCitasPropias({
    required String casaId,
    required String registroId,
  }) {
    return _colPropias(casaId)
        .where('registroId', isEqualTo: registroId)
        .snapshots()
        .map(
          (s) => s.docs.map(Cita.fromDoc).toList()
            ..sort((a, b) => a.fecha.compareTo(b.fecha)),
        )
        .conRegistroDeErrores()
        .compartido('citasPropias:$casaId:$registroId');
  }

  /// Todas las citas propias de la casa (Inicio, «Citas»).
  static Future<List<Cita>> citasPropiasDeCasa(String casaId) async {
    final snap = await _colPropias(casaId).get();
    return snap.docs.map(Cita.fromDoc).toList()
      ..sort((a, b) => a.fecha.compareTo(b.fecha));
  }

  /// Apunta una cita propia en un trabajo. [nota]: «El fontanero viene a
  /// revisar» (opcional).
  static Future<void> crearPropia({
    required String casaId,
    required String elementoId,
    required String registroId,
    required String registroTitulo,
    required DateTime fecha,
    bool todoElDia = false,
    String? nota,
  }) async {
    final uid = _uid;
    if (uid == null) return;
    await _colPropias(casaId).add({
      ...datosCitaPropia(
        casaId: casaId,
        elementoId: elementoId,
        registroId: registroId,
        registroTitulo: registroTitulo,
        fecha: fecha,
        todoElDia: todoElDia,
        nota: nota,
        creadaPor: uid,
      ),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Datos de una cita propia nueva, como los admiten las reglas.
  @visibleForTesting
  static Map<String, dynamic> datosCitaPropia({
    required String casaId,
    required String elementoId,
    required String registroId,
    required String registroTitulo,
    required DateTime fecha,
    required bool todoElDia,
    required String creadaPor,
    String? nota,
  }) => Cita(
    id: '',
    titulo: nota?.trim() ?? '',
    fecha: todoElDia ? DateTime(fecha.year, fecha.month, fecha.day) : fecha,
    todoElDia: todoElDia,
    casaId: casaId,
    elementoId: elementoId,
    registroId: registroId,
    registroTitulo: registroTitulo,
    propia: true,
    creadaPor: creadaPor,
  ).toMapPropia();

  /// Cambia la fecha, la hora o la nota de una cita propia. Nunca toca
  /// quién la creó ni el trabajo al que pertenece.
  static Future<void> actualizarPropia({
    required String casaId,
    required String citaId,
    required DateTime fecha,
    bool todoElDia = false,
    String? nota,
  }) async {
    await _colPropias(casaId).doc(citaId).update({
      'titulo': nota?.trim() ?? '',
      'fecha': Timestamp.fromDate(
        todoElDia ? DateTime(fecha.year, fecha.month, fecha.day) : fecha,
      ),
      'todoElDia': todoElDia,
    });
  }

  static Future<void> eliminarPropia({
    required String casaId,
    required String citaId,
  }) => _colPropias(casaId).doc(citaId).delete();

  /// Lado Hogar: confirmar o rechazar la fecha que el profesional ha
  /// propuesto. Cloud Function -- ver comentario de cabecera.
  static Future<void> responderComoPropietario({
    required String profesionalUid,
    required String citaId,
    required bool confirmar,
  }) async {
    final callable = FirebaseFunctions.instanceFor(region: _region).httpsCallable('responderCitaPropietario');
    await callable.call<Map<String, dynamic>>({
      'profesionalUid': profesionalUid,
      'citaId': citaId,
      'respuesta': confirmar ? 'confirmar' : 'rechazar',
    });
  }

  /// Lado Hogar: proponer una fecha/hora distinta a la del profesional.
  /// Cloud Function -- ver comentario de cabecera.
  static Future<void> proponerOtraFecha({
    required String profesionalUid,
    required String citaId,
    required DateTime fecha,
    DateTime? horaFin,
  }) async {
    final callable = FirebaseFunctions.instanceFor(region: _region).httpsCallable('proponerOtraFechaCita');
    await callable.call<Map<String, dynamic>>({
      'profesionalUid': profesionalUid,
      'citaId': citaId,
      // Instante absoluto (UTC con `Z`): sin zona, Cloud Functions (en UTC)
      // desplazaba la hora 1-2 h (auditoría 2026-12-21, B2).
      'fecha': fecha.toUtc().toIso8601String(),
      if (horaFin != null) 'horaFin': horaFin.toUtc().toIso8601String(),
    });
  }
}
