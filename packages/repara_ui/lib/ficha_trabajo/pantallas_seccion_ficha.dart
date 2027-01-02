// packages/repara_ui/lib/ficha_trabajo/pantallas_seccion_ficha.dart
//
// Contenido de las pantallas Presupuestos y Citas de la ficha, igual en
// Hogar y en Pro (parte B, CEO 2026-12-30): cabecera con resumen, botones
// de añadir que pasa cada app según el papel, lista con lo pendiente
// primero y resaltado. En Hogar, tocar lo pendiente abre la hoja «Revisar»
// (con confirmación); lo demás abre el detalle de siempre (PresupuestoCard,
// CambioAlcanceCard, CitaCard). Mismas consultas que las secciones de
// antes (PresupuestoService, CambioAlcanceService, CitaService).
import 'package:flutter/material.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/registro.dart';

import '../abrir_protegido.dart' show VerificarAccesoDocumento;
import '../cambio_alcance_section.dart' show CambioAlcanceCard;
import '../cita_section.dart' show CitaCard;
import '../presupuestos_section.dart' show PresupuestoCard;
import 'ficha_trabajo_principal.dart';
import 'revisar_hoja.dart';
import 'secciones_ficha.dart';

/// El elemento de [lista] con ese id (null si no está o aún no ha llegado).
T? _porId<T>(List<T>? lista, String id, String Function(T) idDe) {
  if (lista == null) return null;
  for (final e in lista) {
    if (idDe(e) == id) return e;
  }
  return null;
}

/// Abre una pantalla de detalle sencilla (AppBar + contenido con scroll).
Future<void> abrirDetalleFicha(
  BuildContext context, {
  required String titulo,
  required Widget hijo,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (ctx) => Scaffold(
        backgroundColor: ctx.colors.background,
        appBar: AppBar(title: Text(titulo)),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(ReparaSpace.s5),
          child: SafeArea(top: false, child: hijo),
        ),
      ),
    ),
  );
}

/// Pantalla Presupuestos: presupuestos y cambios juntos.
class SeccionPresupuestosFicha extends StatelessWidget {
  const SeccionPresupuestosFicha({
    required this.rol,
    required this.casaId,
    required this.elementoId,
    required this.registro,
    this.acciones = const [],
    this.casaNombre,
    this.verificarAcceso,
    this.debajo,
    this.textoVacio = 'Sin presupuestos todavía.',
    super.key,
  });

  final RolEnTrabajo rol;
  final String casaId;
  final String elementoId;
  final Registro registro;

  /// Botones de añadir (Pro; Hogar sin profesional: «+ Añadir
  /// presupuesto»).
  final List<Widget> acciones;

  /// Bajo la lista: los presupuestos en documento que pinta cada app.
  final Widget? debajo;

  /// Sin presupuestos formales; null: no se dice nada ([debajo] ya lo dice).
  final String? textoVacio;
  final String? casaNombre;
  final VerificarAccesoDocumento? verificarAcceso;

  /// Con el trabajo pendiente de confirmar, de pago, terminado o archivado
  /// el servidor ya no admite respuestas ni envíos (QA 2027-01-01, B-02 y
  /// D-07): no se ofrecen.
  bool get _cerrado => !admiteCambiosDeDinero(registro.estado);

  void _abrir(BuildContext context, ElementoPresupuestos e) {
    final profesional = nombreProfesionalFicha(registro);
    final p = e.presupuesto;
    final c = e.cambio;
    if (rol == RolEnTrabajo.propietario && e.pendiente && !_cerrado) {
      final revision = p != null
          ? RevisionPendiente.presupuesto(
              p,
              casaId: casaId,
              elementoId: elementoId,
              registroId: registro.id,
              profesional: profesional,
            )
          : RevisionPendiente.cambio(
              c!,
              casaId: casaId,
              elementoId: elementoId,
              registroId: registro.id,
              profesional: profesional,
            );
      mostrarHojaRevisar(context, revision: revision);
      return;
    }
    if (p != null) {
      abrirDetalleFicha(
        context,
        titulo: 'Presupuesto',
        // En vivo (QA 2027-01-01, M-01): con una copia fija, los botones
        // seguían ahí después de responder y el segundo toque daba error.
        hijo: StreamBuilder<List<Presupuesto>>(
          stream: PresupuestoService.streamPresupuestos(
            casaId,
            elementoId,
            registro.id,
          ),
          builder: (context, snap) => PresupuestoCard(
            casaId: casaId,
            elementoId: elementoId,
            registroId: registro.id,
            presupuesto: _porId(snap.data, p.id, (x) => x.id) ?? p,
            rol: rol,
            registroTitulo: registro.titulo,
            elementoNombre: registro.elementoNombre,
            casaNombre: casaNombre,
            profesionalNombre: profesional,
            verificarAcceso: verificarAcceso,
            registroCerrado: _cerrado,
          ),
        ),
      );
    } else if (c != null) {
      abrirDetalleFicha(
        context,
        titulo: 'Cambio de presupuesto',
        hijo: StreamBuilder<List<CambioAlcance>>(
          stream: CambioAlcanceService.streamCambios(
            casaId,
            elementoId,
            registro.id,
          ),
          builder: (context, snap) => CambioAlcanceCard(
            casaId: casaId,
            elementoId: elementoId,
            registroId: registro.id,
            cambio: _porId(snap.data, c.id, (x) => x.id) ?? c,
            rol: rol,
            registroCerrado: _cerrado,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Presupuesto>>(
      stream: PresupuestoService.streamPresupuestos(
        casaId,
        elementoId,
        registro.id,
      ),
      builder: (context, presupuestosSnap) =>
          StreamBuilder<List<CambioAlcance>>(
            stream: CambioAlcanceService.streamCambios(
              casaId,
              elementoId,
              registro.id,
            ),
            builder: (context, cambiosSnap) {
              final elementos = ordenarPresupuestosYCambios(
                presupuestosSnap.data ?? const <Presupuesto>[],
                cambiosSnap.data ?? const <CambioAlcance>[],
                rol: rol,
              );
              final aceptado = registro.presupuesto;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CabeceraSeccionFicha(
                    titulo: 'Presupuestos',
                    resumen: aceptado == null ? null : '${aceptado.euros} €',
                    acciones: acciones,
                  ),
                  ListaPresupuestosFicha(
                    elementos: elementos,
                    rol: rol,
                    onTap: (e) => _abrir(context, e),
                    textoVacio: textoVacio,
                  ),
                  ?debajo,
                ],
              );
            },
          ),
    );
  }
}

/// Pantalla Citas. Sin detalle que repita la lista (CEO, 2026-12-31):
/// - Hogar: la cita que espera respuesta abre la hoja «Revisar» (aceptar o
///   rechazar con confirmación; desde ella, «Proponer otra fecha»). Las
///   demás no se tocan.
/// - Pro: las que tienen algo que hacer: responder a la fecha que propone
///   el cliente (tarjeta de siempre) o editar una cita futura
///   ([onEditarCita]). Las pasadas o completadas no se tocan.
class SeccionCitasFicha extends StatelessWidget {
  const SeccionCitasFicha({
    required this.rol,
    required this.casaId,
    required this.registro,
    this.acciones = const [],
    this.onEditarCita,
    this.ahora,
    super.key,
  });

  final RolEnTrabajo rol;
  final String casaId;
  final Registro registro;

  /// Botones de añadir (solo Pro).
  final List<Widget> acciones;

  /// Solo Pro: abre el editor de la cita (cambiar o cancelar).
  final ValueChanged<Cita>? onEditarCita;

  /// Solo tests.
  final DateTime? ahora;

  bool get _cerrado =>
      registro.estado == EstadoRegistro.terminado ||
      registro.estado == EstadoRegistro.archivado ||
      registro.estado == EstadoRegistro.pendientePago;

  bool _pasada(Cita c) {
    final hoy = ahora ?? DateTime.now();
    return c.fecha.isBefore(DateTime(hoy.year, hoy.month, hoy.day));
  }

  /// true si tocar la cita lleva a algo que hacer.
  bool esTocable(Cita c) {
    if (_cerrado || c.completada) return false;
    if (rol == RolEnTrabajo.propietario) {
      return c.estado == EstadoCita.pendienteConfirmacion;
    }
    if (c.estado == EstadoCita.contrapropuestaPropietario) return true;
    return onEditarCita != null &&
        c.estado != EstadoCita.rechazada &&
        !_pasada(c);
  }

  void _abrir(BuildContext context, String profesionalUid, Cita cita) {
    void tarjeta() => abrirDetalleFicha(
      context,
      titulo: 'Cita',
      // En vivo (M-01): tras responder, la tarjeta cambia de estado.
      hijo: StreamBuilder<List<Cita>>(
        stream: CitaService.streamCitasCompartidas(
          profesionalUid: profesionalUid,
          casaId: casaId,
          registroId: registro.id,
        ),
        builder: (context, snap) => CitaCard(
          profesionalUid: profesionalUid,
          cita: _porId(snap.data, cita.id, (x) => x.id) ?? cita,
          rol: rol,
          registroCerrado: _cerrado,
        ),
      ),
    );
    if (rol == RolEnTrabajo.propietario) {
      mostrarHojaRevisar(
        context,
        revision: RevisionPendiente.cita(
          cita,
          profesionalUid: profesionalUid,
          profesional: nombreProfesionalFicha(registro),
        ),
        accionSecundaria: (texto: 'Proponer otra fecha', onTap: tarjeta),
      );
      return;
    }
    if (cita.estado == EstadoCita.contrapropuestaPropietario) {
      tarjeta();
      return;
    }
    onEditarCita?.call(cita);
  }

  @override
  Widget build(BuildContext context) {
    final uid = registro.profesionalUid;
    // Cita vive bajo profesionales/{uid}/citas: con varios profesionales
    // (profesionalUid null) no hay un único profesional cuya agenda leer.
    if (uid == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CabeceraSeccionFicha(titulo: 'Citas'),
          Text(
            'La agenda de citas no está disponible cuando el trabajo lo hacen varios profesionales a la vez.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      );
    }
    return StreamBuilder<List<Cita>>(
      stream: CitaService.streamCitasCompartidas(
        profesionalUid: uid,
        casaId: casaId,
        registroId: registro.id,
      ),
      builder: (context, snap) {
        final citas = ordenarCitasFicha(snap.data ?? const <Cita>[]);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CabeceraSeccionFicha(
              titulo: 'Citas',
              resumen: citas.isEmpty ? null : '${citas.length}',
              acciones: acciones,
            ),
            ListaCitasFicha(
              citas: citas,
              rol: rol,
              esTocable: esTocable,
              onTap: (c) => _abrir(context, uid, c),
            ),
          ],
        );
      },
    );
  }
}
