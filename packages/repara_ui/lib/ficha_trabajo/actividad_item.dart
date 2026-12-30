// packages/repara_ui/lib/ficha_trabajo/actividad_item.dart
//
// Compartido por Hogar y Pro (ficha común, CEO 2026-12-22).
//
// «Actividad reciente» de la ficha de un trabajo con profesional (rediseño
// visual aprobado por el CEO, 2026-12-21). Traduce los MISMOS datos que ya
// pinta el historial (_SeccionHistorial en registro_detail_screen.dart:
// eventos reales de historial + el cierre sintetizado para registros
// antiguos) a filas con icono, título, subtítulo, importe, fecha y chip de
// estado. Lógica pura (sin BuildContext) para poder probarla sin montar la
// pantalla; los colores se resuelven al pintar a partir de [TonoActividad].
import 'package:flutter/material.dart';
import 'package:repara_core/historial_evento.dart';
import 'package:repara_core/registro.dart';

/// A qué parte de la ficha lleva tocar una fila (si lleva a alguna).
enum CategoriaActividad {
  presupuesto,
  cambio,
  pago,
  cita,
  documento,
  registro,
  invitacion,
  otro,
}

/// Tono semántico del chip -- se traduce a colores de design_tokens.dart.
enum TonoActividad { exito, aviso, error, info, neutro }

class ActividadItem {
  const ActividadItem({
    required this.titulo,
    required this.icono,
    required this.categoria,
    this.subtitulo,
    this.importe,
    this.fecha,
    this.chip,
    this.tono = TonoActividad.neutro,
  });

  final String titulo;
  final String? subtitulo;
  final double? importe;
  final DateTime? fecha;
  final IconData icono;
  final String? chip;
  final TonoActividad tono;
  final CategoriaActividad categoria;
}

/// Mismo criterio que _SeccionHistorial: el cierre del registro solo se
/// sintetiza a partir del estado si no existe ya un evento real de entidad
/// «registro» (registros cerrados antes de noviembre 2026). Los eventos
/// llegan ordenados del más reciente al más antiguo (HistorialService).
///
/// [rol]: el aviso sintetizado de pago pendiente se escribe desde quien
/// paga (propietario, «Queda por pagar») o quien cobra (profesional).
List<ActividadItem> construirActividad(
  Registro registro,
  List<HistorialEvento> eventos, {
  RolEnTrabajo rol = RolEnTrabajo.profesional,
}) {
  final yaTieneEventoDeRegistro = eventos.any(
    (e) => e.entidad == EntidadHistorial.registro,
  );
  return [
    if (!yaTieneEventoDeRegistro &&
        (registro.estado == EstadoRegistro.terminado ||
            registro.estado == EstadoRegistro.archivado))
      ActividadItem(
        titulo: registro.estado == EstadoRegistro.archivado
            ? 'Trabajo archivado'
            : 'Trabajo finalizado',
        subtitulo: 'Marcado como terminado',
        icono: Icons.task_alt,
        categoria: CategoriaActividad.registro,
        chip: registro.estado == EstadoRegistro.archivado
            ? 'Archivado'
            : 'Terminado',
        tono: TonoActividad.exito,
      ),
    if (!yaTieneEventoDeRegistro &&
        registro.estado == EstadoRegistro.pendientePago)
      ActividadItem(
        titulo: 'Trabajo confirmado',
        subtitulo: rol == RolEnTrabajo.propietario
            ? 'Queda por pagar'
            : 'Pendiente de cobrar del todo',
        icono: Icons.hourglass_top_outlined,
        categoria: CategoriaActividad.registro,
        chip: 'Pago pendiente',
        tono: TonoActividad.aviso,
      ),
    ...eventos.map(actividadDesdeEvento),
  ];
}

/// Títulos e iconos idénticos a los del historial completo; el chip resume
/// la acción del propio evento (nunca un estado que el evento no diga).
ActividadItem actividadDesdeEvento(HistorialEvento e) {
  switch (e.entidad) {
    case EntidadHistorial.presupuesto: {
      final (titulo, chip, tono) = switch (e.accion) {
        'aceptado' => ('Presupuesto aceptado', 'Aceptado', TonoActividad.exito),
        'rechazado' => (
          'Presupuesto rechazado',
          'Rechazado',
          TonoActividad.error,
        ),
        'enviado' => ('Presupuesto enviado', 'Enviado', TonoActividad.info),
        'nueva_version' => (
          'Nueva versión de presupuesto',
          'Nueva versión',
          TonoActividad.info,
        ),
        'editado' => ('Presupuesto editado', 'Editado', TonoActividad.neutro),
        _ => ('Presupuesto creado', 'Creado', TonoActividad.neutro),
      };
      return ActividadItem(
        titulo: titulo,
        subtitulo: e.motivo,
        importe: e.importe,
        fecha: e.timestamp,
        icono: Icons.request_quote_outlined,
        categoria: CategoriaActividad.presupuesto,
        chip: chip,
        tono: tono,
      );
    }
    case EntidadHistorial.cambioAlcance: {
      final (titulo, chip, tono) = switch (e.accion) {
        'aprobado' => (
          'Cambio de presupuesto aprobado',
          'Aprobado',
          TonoActividad.exito,
        ),
        'rechazado' => (
          'Cambio de presupuesto rechazado',
          'Rechazado',
          TonoActividad.error,
        ),
        'cancelado' => (
          'Cambio de presupuesto cancelado',
          'Cancelado',
          TonoActividad.error,
        ),
        _ => ('Cambio de presupuesto solicitado', 'Solicitado', TonoActividad.aviso),
      };
      return ActividadItem(
        titulo: titulo,
        subtitulo: e.motivo,
        importe: e.importe,
        fecha: e.timestamp,
        icono: Icons.rule_outlined,
        categoria: CategoriaActividad.cambio,
        chip: chip,
        tono: tono,
      );
    }
    case EntidadHistorial.pago: {
      final (titulo, chip, tono) = switch (e.accion) {
        'eliminado' => ('Pago eliminado', 'Eliminado', TonoActividad.error),
        'editado' => ('Pago editado', 'Editado', TonoActividad.neutro),
        _ => ('Pago registrado', 'Registrado', TonoActividad.exito),
      };
      return ActividadItem(
        titulo: titulo,
        importe: e.importe,
        fecha: e.timestamp,
        icono: Icons.payments_outlined,
        categoria: CategoriaActividad.pago,
        chip: chip,
        tono: tono,
      );
    }
    case EntidadHistorial.registro: {
      final (String titulo, String? chip, TonoActividad tono) =
          switch (e.accion) {
            'confirmado' => (
              'Trabajo confirmado',
              'Confirmado',
              TonoActividad.exito,
            ),
            'pendienteConfirmacion' => (
              'Profesional marca como terminado',
              'Por confirmar',
              TonoActividad.aviso,
            ),
            'finalizacionRechazada' => (
              'Finalización rechazada',
              'Rechazada',
              TonoActividad.error,
            ),
            'elementoArchivado' => (
              'Elemento archivado',
              'Archivado',
              TonoActividad.neutro,
            ),
            'elementoRestaurado' => (
              'Elemento restaurado',
              'Restaurado',
              TonoActividad.neutro,
            ),
            _ => ('Trabajo actualizado', null, TonoActividad.neutro),
          };
      return ActividadItem(
        titulo: titulo,
        fecha: e.timestamp,
        icono: e.accion == 'finalizacionRechazada'
            ? Icons.undo_outlined
            : Icons.task_alt,
        categoria: CategoriaActividad.registro,
        chip: chip,
        tono: tono,
      );
    }
    case EntidadHistorial.invitacion: {
      final aceptada = e.accion == 'aceptada';
      return ActividadItem(
        titulo: aceptada ? 'Invitación aceptada' : 'Invitación rechazada',
        fecha: e.timestamp,
        icono: Icons.person_add_alt_outlined,
        categoria: CategoriaActividad.invitacion,
        chip: aceptada ? 'Aceptada' : 'Rechazada',
        tono: aceptada ? TonoActividad.exito : TonoActividad.error,
      );
    }
    case EntidadHistorial.documento: {
      return ActividadItem(
        titulo: 'Documento añadido',
        fecha: e.timestamp,
        icono: Icons.description_outlined,
        categoria: CategoriaActividad.documento,
        chip: 'Añadido',
        tono: TonoActividad.info,
      );
    }
    case EntidadHistorial.cita: {
      final (titulo, chip, tono) = switch (e.accion) {
        'modificada' => ('Cita modificada', 'Modificada', TonoActividad.info),
        'cancelada' => ('Cita cancelada', 'Cancelada', TonoActividad.error),
        'confirmada' => ('Cita confirmada', 'Confirmada', TonoActividad.exito),
        'rechazada' => ('Cita rechazada', 'Rechazada', TonoActividad.error),
        'contrapropuesta' => (
          'Propuesta de nueva fecha',
          'Nueva fecha',
          TonoActividad.aviso,
        ),
        'contrapropuestaRechazada' => (
          'Nueva fecha no aceptada',
          'No aceptada',
          TonoActividad.error,
        ),
        _ => ('Cita programada', 'Programada', TonoActividad.info),
      };
      return ActividadItem(
        titulo: titulo,
        fecha: e.timestamp,
        icono: Icons.event_outlined,
        categoria: CategoriaActividad.cita,
        chip: chip,
        tono: tono,
      );
    }
    case EntidadHistorial.desconocida: {
      return ActividadItem(
        titulo: e.accion,
        fecha: e.timestamp,
        icono: Icons.circle_outlined,
        categoria: CategoriaActividad.otro,
      );
    }
  }
}
