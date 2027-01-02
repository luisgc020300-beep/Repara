// lib/models/cita.dart
//
// Agenda del profesional (ampliación funcional REPARA Pro, Fase 4 -- CEO,
// noviembre 2026): una cita es trabajo programado, una visita, una tarea
// pendiente o cualquier otra fecha importante -- puramente personal del
// profesional, nunca un dato del propietario. Vive en
// profesionales/{uid}/citas, nunca en una casa (ver firestore.rules).
//
// [fecha] es la fecha/hora PROGRAMADA -- nunca se confunde con
// [createdAt], que es cuándo se creó esta cita (CEO: "no confundas la
// fecha de creación de un trabajo con la fecha en la que está
// programado"). [todoElDia] decide si se enseña una hora concreta o solo
// el día.
import 'package:cloud_firestore/cloud_firestore.dart';

// [estado] (CEO, noviembre 2026: "que el propietario pueda responder de
// verdad, no solo aceptar la fecha que ponga el profesional") -- solo
// tiene sentido cuando la cita está compartida y enlaza un trabajo; el
// profesional sigue escribiendo su propia cita directamente (crear,
// editar, completar, eliminar), pero la respuesta del propietario
// (confirmar/rechazar/proponer otra fecha) pasa SIEMPRE por una Cloud
// Function con Admin SDK -- nunca una escritura directa cruzando de la
// cuenta del propietario a un documento del profesional (mismo principio
// que CambioAlcance). Por eso no hace falta ninguna regla nueva en
// firestore.rules: el propietario sigue sin tener ningún `allow write`
// sobre `citas`, las Cloud Functions ya saltan las reglas con Admin SDK.
enum EstadoCita { pendienteConfirmacion, confirmada, rechazada, contrapropuestaPropietario }

EstadoCita estadoCitaFromString(String? s) => EstadoCita.values.firstWhere(
      (e) => e.name == s,
      // Default a "confirmada", nunca a "pendienteConfirmacion": así
      // ninguna cita creada antes de este campo existir aparece de
      // pronto como si necesitara una respuesta que nadie le pidió.
      orElse: () => EstadoCita.confirmada,
    );

class Cita {
  const Cita({
    required this.id,
    required this.titulo,
    required this.fecha,
    this.todoElDia = false,
    this.horaFin,
    this.descripcion,
    this.casaId,
    this.elementoId,
    this.registroId,
    this.registroTitulo,
    this.casaNombre,
    this.completada = false,
    this.compartida = false,
    this.estado = EstadoCita.confirmada,
    this.fechaPropuestaPropietario,
    this.horaFinPropuestaPropietario,
    this.createdAt,
    this.propia = false,
    this.creadaPor,
  });

  final String id;
  final String titulo;
  final String? descripcion;
  final DateTime fecha;
  final bool todoElDia;

  /// Hora de fin (opcional, CEO noviembre 2026: "mismo diseño que
  /// oficio-ai", que muestra un rango "21:14 -- 22:44" en cada cita).
  /// Comparte fecha con [fecha] -- solo la hora/minuto importan. Null
  /// cuando la cita no tiene una duración conocida, o es "todo el día".
  final DateTime? horaFin;

  /// Trabajo al que enlaza esta cita, si lo hay -- los tres van siempre
  /// juntos o ninguno. Null cuando es una cita suelta (p.ej. "visita de
  /// presupuesto" antes de que exista ningún trabajo todavía).
  final String? casaId;
  final String? elementoId;
  final String? registroId;

  /// Denormalizados en el momento de enlazar -- mismo criterio que
  /// RegistroProRef: el profesional nunca necesita volver a leer la casa
  /// solo para mostrar estos dos nombres en la agenda.
  final String? registroTitulo;
  final String? casaNombre;

  final bool completada;

  /// Visible de solo lectura para el propietario del trabajo al que enlaza
  /// (noviembre 2026, "avisos inteligentes + registro de actividad
  /// compartido") -- solo tiene efecto cuando [enlazaTrabajo] es true; una
  /// cita suelta nunca es compartible porque no hay ningún trabajo al que
  /// asociar el permiso de lectura (ver firestore.rules). El profesional
  /// sigue siendo el único que la crea/edita/cancela.
  final bool compartida;

  /// Estado de la respuesta del propietario -- ver comentario de
  /// [EstadoCita] arriba. Solo relevante cuando [compartida] y
  /// [enlazaTrabajo] son true; en cualquier otro caso se ignora en la UI.
  final EstadoCita estado;

  /// Contrapropuesta del propietario (solo con sentido cuando [estado] es
  /// [EstadoCita.contrapropuestaPropietario]) -- nunca sobrescribe [fecha]/
  /// [horaFin] directamente, para no perder la propuesta original del
  /// profesional mientras este no responda.
  final DateTime? fechaPropuestaPropietario;
  final DateTime? horaFinPropuestaPropietario;

  final DateTime? createdAt;

  /// Cita propia del propietario (CEO, 2027-01-02): la apunta él mismo en
  /// un trabajo sin profesional de Repara («El fontanero viene a
  /// revisar»). Vive en casas/{casaId}/citas, nunca en la agenda de un
  /// profesional, y la gestionan los miembros de la casa. Siempre enlaza
  /// un trabajo y nunca se comparte ni espera respuesta de nadie.
  final bool propia;

  /// uid de quien apuntó la cita propia (null en las del profesional).
  final String? creadaPor;

  bool get enlazaTrabajo =>
      registroId != null && elementoId != null && casaId != null;

  factory Cita.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return Cita(
      id: doc.id,
      titulo: data['titulo'] as String? ?? '',
      descripcion: data['descripcion'] as String?,
      fecha: (data['fecha'] as Timestamp?)?.toDate() ?? DateTime.now(),
      todoElDia: data['todoElDia'] as bool? ?? false,
      horaFin: (data['horaFin'] as Timestamp?)?.toDate(),
      casaId: data['casaId'] as String?,
      elementoId: data['elementoId'] as String?,
      registroId: data['registroId'] as String?,
      registroTitulo: data['registroTitulo'] as String?,
      casaNombre: data['casaNombre'] as String?,
      completada: data['completada'] as bool? ?? false,
      compartida: data['compartida'] as bool? ?? false,
      estado: estadoCitaFromString(data['estado'] as String?),
      fechaPropuestaPropietario: (data['fechaPropuesta'] as Timestamp?)?.toDate(),
      horaFinPropuestaPropietario: (data['horaFinPropuesta'] as Timestamp?)?.toDate(),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      propia: data['propia'] as bool? ?? false,
      creadaPor: data['creadaPor'] as String?,
    );
  }

  /// Mapa de una cita propia: solo los campos que admiten las reglas
  /// (firestore.rules, casas/{cid}/citas). Sin estado ni «compartida»:
  /// nadie tiene que confirmarla.
  Map<String, dynamic> toMapPropia() => {
    'titulo': titulo,
    if (descripcion != null && descripcion!.isNotEmpty)
      'descripcion': descripcion,
    'fecha': Timestamp.fromDate(fecha),
    'todoElDia': todoElDia,
    if (horaFin != null) 'horaFin': Timestamp.fromDate(horaFin!),
    if (casaId != null) 'casaId': casaId,
    if (elementoId != null) 'elementoId': elementoId,
    if (registroId != null) 'registroId': registroId,
    if (registroTitulo != null) 'registroTitulo': registroTitulo,
    'completada': completada,
    'propia': true,
    if (creadaPor != null) 'creadaPor': creadaPor,
  };

  Map<String, dynamic> toMap() => {
    'titulo': titulo,
    if (descripcion != null && descripcion!.isNotEmpty)
      'descripcion': descripcion,
    'fecha': Timestamp.fromDate(fecha),
    'todoElDia': todoElDia,
    if (horaFin != null) 'horaFin': Timestamp.fromDate(horaFin!),
    if (casaId != null) 'casaId': casaId,
    if (elementoId != null) 'elementoId': elementoId,
    if (registroId != null) 'registroId': registroId,
    if (registroTitulo != null) 'registroTitulo': registroTitulo,
    if (casaNombre != null) 'casaNombre': casaNombre,
    'completada': completada,
    'compartida': compartida,
    'estado': estado.name,
    if (fechaPropuestaPropietario != null)
      'fechaPropuesta': Timestamp.fromDate(fechaPropuestaPropietario!),
    if (horaFinPropuestaPropietario != null)
      'horaFinPropuesta': Timestamp.fromDate(horaFinPropuestaPropietario!),
  };
}
