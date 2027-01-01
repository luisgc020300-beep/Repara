// lib/models/notificacion.dart
//
// Notificación interna persistente (sección 29 del spec: "si todavía no
// existe infraestructura push, empieza con notificaciones internas
// persistentes"). Sin push real todavía -- se consulta dentro de la app.
import 'package:cloud_firestore/cloud_firestore.dart';

/// Algunos tipos de notificación solo tienen sentido para quien actúa como
/// profesional en ESE trabajo (p.ej. que le acepten un presupuesto, o que
/// le registren un pago), nunca para el propietario -- y viceversa. Como la
/// misma cuenta puede ser propietaria de una casa y profesional en otra
/// (sección "modo dual" del spec), hay que separarlas: una notificación de
/// modo Pro no debe aparecer mientras se navega en modo Hogar, ni al revés.
/// Función de nivel superior (no solo getter del modelo) para que tanto
/// Notificacion.esParaProfesional como el manejador de toques en push de
/// FCM puedan usar la misma clasificación sin duplicarla.
const _tiposParaProfesional = {
  'presupuesto_aceptado',
  'presupuesto_rechazado',
  'cambio_alcance_aprobado',
  'cambio_alcance_rechazado',
  'pago_registrado',
  // Modelo de dos pasos para finalizar un registro (octubre 2026): el
  // propietario rechazando la finalización del profesional es, igual que
  // los de arriba, un aviso PARA el profesional -- sin esto se filtraba de
  // su lista de notificaciones en modo Pro, y una push de este tipo le
  // habría llevado a la pantalla del propietario (a la que no tiene acceso)
  // en vez de a la suya (hallazgo de auditoría, misión de seguridad).
  'trabajo_finalizacion_rechazada',
  // Avisos inteligentes (noviembre 2026): mismo criterio que arriba -- el
  // recordatorio/aviso va dirigido al profesional en estos dos casos
  // concretos, aunque el tipo hermano (recordatorio_cita_cliente/
  // documento_anadido_cliente) exista para la otra cuenta en la misma
  // situación.
  'recordatorio_cita_profesional',
  'documento_anadido_profesional',
  // Vincular Cliente/Trabajo privado a REPARA Hogar (Fase 2, noviembre
  // 2026): quien invita es el profesional, así que la respuesta del
  // propietario (aceptada/rechazada) es un aviso PARA él -- la invitación
  // en sí (invitacion_hogar_recibida) va al propietario, por eso no está
  // aquí.
  'invitacion_hogar_aceptada',
  'invitacion_hogar_rechazada',
  // Sistema de notificaciones activas (noviembre 2026): un pago que cierra o
  // reabre un trabajo avisa tanto a la casa como al profesional, pero con
  // "tipo" distinto para cada lado (mismo criterio que
  // recordatorio_cita_profesional/documento_anadido_profesional arriba) --
  // sin esto, la notificación al profesional no aparecería en su propia
  // lista en modo Pro.
  'trabajo_saldo_actualizado_profesional',
  // QA conexión Hogar-Pro (diciembre 2026): el propietario confirma el
  // trabajo (BUG-02) y la invitación directa del propietario al profesional
  // (BUG-06) -- los dos van dirigidos al profesional.
  'trabajo_finalizado_profesional',
  'invitacion_recibida',
  // Auditoría QA 2027-01-01 (B1): la respuesta del propietario a una cita
  // (confirmada, rechazada u otra fecha) va al profesional; sin estar aquí,
  // Pro no la veía ni en la campana ni en la lista. El aviso a la casa
  // cuando Pro acepta la otra fecha es `cita_contrapropuesta_aceptada`.
  'cita_confirmada',
  'cita_rechazada',
  'cita_contrapropuesta',
  // MB-05: el cliente ha canjeado el código; MB-11: valoración nueva;
  // el propietario quita al profesional del trabajo (CEO 2027-01-01).
  'invitacion_hogar_canjeada',
  'valoracion_recibida',
  'trabajo_profesional_quitado',
};

bool tipoEsParaProfesional(String tipo) => _tiposParaProfesional.contains(tipo);

class Notificacion {
  const Notificacion({
    required this.id,
    required this.tipo,
    required this.titulo,
    required this.cuerpo,
    required this.leida,
    this.casaId,
    this.elementoId,
    this.registroId,
    this.presupuestoId,
    this.cambioAlcanceId,
    this.pagoId,
    this.createdAt,
  });

  final String id;
  final String tipo;
  final String titulo;
  final String cuerpo;
  final bool leida;
  final String? casaId;
  final String? elementoId;
  final String? registroId;
  final String? presupuestoId;
  final String? cambioAlcanceId;
  final String? pagoId;
  final DateTime? createdAt;

  bool get esParaProfesional => tipoEsParaProfesional(tipo);

  factory Notificacion.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return Notificacion(
      id: doc.id,
      tipo: data['tipo'] as String? ?? '',
      titulo: data['titulo'] as String? ?? '',
      cuerpo: data['cuerpo'] as String? ?? '',
      leida: data['leida'] as bool? ?? false,
      casaId: data['casaId'] as String?,
      elementoId: data['elementoId'] as String?,
      registroId: data['registroId'] as String?,
      presupuestoId: data['presupuestoId'] as String?,
      cambioAlcanceId: data['cambioAlcanceId'] as String?,
      pagoId: data['pagoId'] as String?,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }
}
