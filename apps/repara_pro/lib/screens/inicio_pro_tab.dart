// apps/repara_pro/lib/screens/inicio_pro_tab.dart
//
// Dashboard profesional (ampliación funcional REPARA Pro, Fase 1 -- CEO,
// noviembre 2026): deja de ser solo "invitaciones pendientes" para
// convertirse en un centro de control real -- KPIs con jerarquía visual,
// "Necesita tu atención" (lo accionable de verdad), actividad reciente y
// accesos rápidos. Todo calculado a partir de datos que ya existen (ver
// trabajo_pro_agregado.dart) -- sin tocar Cloud Functions, reglas ni
// modelos en esta fase.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/historial_evento.dart';
import 'package:repara_core/historial_service.dart';
import 'package:repara_core/invitacion.dart';
import 'package:repara_core/invitacion_service.dart';
import 'package:repara_core/profesional.dart';

import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/canjear_codigo_trabajo.dart';
import '../widgets/boton_ajustes_pro.dart';
import '../widgets/boton_notificaciones_pro.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/scroll_to_top_button.dart';
import 'citas_pro_screen.dart';
import 'registro_pro_detail_screen.dart';
import 'documentos_pro_screen.dart';
import 'pagos_pro_screen.dart';
import 'presupuestos_pro_screen.dart';
import 'trabajo_pro_agregado.dart';

/// Mensaje tras canjear con éxito un código de invitación -- compartido con
/// Ajustes (ajustes_pro_screen.dart). Canjear no vincula todavía: deja una
/// invitación pendiente que hay que aceptar en Inicio.
String mensajeExitoCanjePro(
  ({String casaNombre, String registroTitulo}) resultado,
) {
  final trabajo = resultado.registroTitulo.isNotEmpty
      ? '"${resultado.registroTitulo}"'
      : 'el trabajo';
  final casa = resultado.casaNombre.isNotEmpty
      ? ' en ${resultado.casaNombre}'
      : '';
  return 'Código canjeado: $trabajo$casa. '
      'Acéptalo en "Invitaciones pendientes", en Inicio.';
}

class InicioProTab extends StatefulWidget {
  const InicioProTab({super.key});

  @override
  State<InicioProTab> createState() => _InicioProTabState();
}

class _InicioProTabState extends State<InicioProTab> {
  final _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  // Canje del código que comparte el propietario cuando invita a un
  // profesional sin cuenta (diciembre 2026) -- antes solo existía en Hogar.
  // Canjear crea una invitación pendiente que aparece sola en la lista de
  // justo encima (streamPendientesParaMi), lista para aceptar.
  Future<void> _canjearCodigo() async {
    final resultado = await pedirYCanjearCodigoTrabajo(context);
    if (resultado == null || !mounted) return;
    AppError.showSuccess(context, mensajeExitoCanjePro(resultado));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'MODO PROFESIONAL',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 11,
                color: Colors.white70,
              ),
            ),
            Text(
              'Repara Pro',
              style: Theme.of(context).textTheme.displayMedium?.copyWith(
                fontSize: 26,
                color: Colors.white,
              ),
            ),
          ],
        ),
        actions: const [BotonNotificacionesPro(), BotonAjustesPro()],
      ),
      body: Stack(
        children: [
          TrabajosProAgregadosBuilder(
            builder: (context, trabajos, cargando) => ListView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.fromLTRB(16, ReparaSpace.s4, 16, 24),
              children: [
                _KpisHero(trabajos: trabajos),
                const SizedBox(height: ReparaSpace.s4),
                _MenuAccesos(trabajos: trabajos),
                const SizedBox(height: ReparaSpace.s5),
                // Sin invitaciones, la sección entera se oculta (antes
                // ocupaba sitio para decir que no había); el acceso al
                // código se queda siempre debajo.
                StreamBuilder<List<Invitacion>>(
                  stream: InvitacionService.streamPendientesParaMi(),
                  builder: (context, snapshot) {
                    final invitaciones = snapshot.data ?? [];
                    if (invitaciones.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Invitaciones pendientes',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 8),
                        ...invitaciones.map(
                          (i) => _InvitacionCard(invitacion: i),
                        ),
                      ],
                    );
                  },
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _canjearCodigo,
                    icon: const Icon(Icons.vpn_key_outlined, size: 18),
                    label: const Text('¿Un cliente te ha dado un código?'),
                  ),
                ),
                const SizedBox(height: ReparaSpace.s5),
                Text(
                  'Necesita tu atención',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                _NecesitaAtencion(trabajos: trabajos, cargando: cargando),
                const SizedBox(height: ReparaSpace.s5),
                Text(
                  'Actividad reciente',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                _ActividadReciente(trabajos: trabajos),
              ],
            ),
          ),
          ScrollToTopButton(scrollController: _scrollCtrl),
        ],
      ),
    );
  }
}

/// Cabecera económica de Inicio (prueba del padre del CEO, diciembre
/// 2026): los datos son de los trabajos ACTIVOS (ni terminados ni
/// archivados) -- total presupuestado (presupuesto aceptado + cambios de
/// presupuesto aprobados, que es lo que el servidor guarda en
/// registro.presupuesto, ver TrabajoProAgregado.montoDebido), total cobrado
/// y la diferencia, lo que falta por cobrar. Las cifras pequeñas de
/// actividad que iban debajo se quitaron (diseño 2026-12-22): su dato pasa
/// al menú de accesos (_MenuAccesos) y a «Necesita tu atención».
class _KpisHero extends StatelessWidget {
  const _KpisHero({required this.trabajos});

  final List<TrabajoProAgregado> trabajos;

  @override
  Widget build(BuildContext context) {
    final activos = trabajosActivosPro(trabajos);
    final resumen = ResumenEconomicoActivos.de(activos);
    // «cobrado» y «falta por cobrar» llevan a Pagos, con la vista puesta.
    void irACobros({bool pendiente = false}) => Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PagosProScreen(pendiente: pendiente),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          activos.length == 1
              ? '1 trabajo activo'
              : '${activos.length} trabajos activos',
          key: const ValueKey('inicio-pro-trabajos-activos'),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: context.colors.inkMuted,
          ),
        ),
        const SizedBox(height: ReparaSpace.s2),
        Row(
          children: [
            Expanded(
              child: _TarjetaEconomica(
                key: const ValueKey('inicio-pro-presupuestado'),
                icon: Icons.request_quote_outlined,
                valor: '${resumen.presupuestado.euros} €',
                etiqueta: 'presupuestado',
              ),
            ),
            const SizedBox(width: ReparaSpace.s2),
            Expanded(
              child: _TarjetaEconomica(
                key: const ValueKey('inicio-pro-cobrado'),
                icon: Icons.payments_outlined,
                valor: '${resumen.cobrado.euros} €',
                etiqueta: 'cobrado',
                onTap: irACobros,
              ),
            ),
            const SizedBox(width: ReparaSpace.s2),
            Expanded(
              child: _TarjetaEconomica(
                key: const ValueKey('inicio-pro-falta'),
                icon: Icons.hourglass_bottom_outlined,
                valor: '${resumen.diferencia.euros} €',
                etiqueta: 'falta por cobrar',
                destacado: resumen.diferencia > 0.009,
                onTap: () => irACobros(pendiente: true),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Menú de accesos de Inicio (diseño Pro/Hogar homogéneo, CEO 2026-12-22):
/// Citas, Pagos, Presupuestos y Documentos en una rejilla de 2×2 (una
/// columna con el texto muy grande). Cada acceso abre su pantalla.
class _MenuAccesos extends StatefulWidget {
  const _MenuAccesos({required this.trabajos});

  final List<TrabajoProAgregado> trabajos;

  @override
  State<_MenuAccesos> createState() => _MenuAccesosState();
}

class _MenuAccesosState extends State<_MenuAccesos> {
  // Una sola suscripción, no una nueva cada vez que cambian los trabajos.
  late final Stream<List<Cita>> _citas = CitaService.streamCitas();

  @override
  Widget build(BuildContext context) {
    final trabajos = widget.trabajos;
    final resumen = ResumenEconomicoActivos.de(trabajosActivosPro(trabajos));
    final esperando = trabajos
        .where((t) => t.presupuestoEsperandoRespuesta)
        .length;

    final tarjetas = <Widget>[
      StreamBuilder<List<Cita>>(
        stream: _citas,
        builder: (context, snapshot) {
          final hoy = DateTime.now();
          final deHoy = (snapshot.data ?? const <Cita>[])
              .where(
                (c) =>
                    !c.completada &&
                    c.fecha.year == hoy.year &&
                    c.fecha.month == hoy.month &&
                    c.fecha.day == hoy.day,
              )
              .length;
          return _TarjetaAcceso(
            key: const ValueKey('inicio-pro-menu-citas'),
            icon: Icons.calendar_month_outlined,
            titulo: 'Citas',
            detalle: !snapshot.hasData
                ? ' '
                : (deHoy == 0 ? 'Nada para hoy' : 'Hoy: $deHoy'),
            onTap: () => Navigator.push<void>(
              context,
              MaterialPageRoute<void>(builder: (_) => const CitasProScreen()),
            ),
          );
        },
      ),
      _TarjetaAcceso(
        key: const ValueKey('inicio-pro-menu-pagos'),
        icon: Icons.euro_outlined,
        titulo: 'Pagos',
        detalle: resumen.diferencia > 0.009
            ? '${resumen.diferencia.euros} € pendiente'
            : 'Nada pendiente',
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute<void>(builder: (_) => const PagosProScreen()),
        ),
      ),
      _TarjetaAcceso(
        key: const ValueKey('inicio-pro-menu-presupuestos'),
        icon: Icons.request_quote_outlined,
        titulo: 'Presupuestos',
        detalle: esperando == 0
            ? 'Ninguno esperando'
            : '$esperando esperando respuesta',
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute<void>(builder: (_) => const PresupuestosProScreen()),
        ),
      ),
      _TarjetaAcceso(
        key: const ValueKey('inicio-pro-menu-documentos'),
        icon: Icons.folder_outlined,
        titulo: 'Documentos',
        detalle: 'De tus trabajos',
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute<void>(builder: (_) => const DocumentosProScreen()),
        ),
      ),
    ];

    // Con el texto a más del 150 %, una sola columna.
    final unaColumna = MediaQuery.textScalerOf(context).scale(10) > 15;
    if (unaColumna) {
      return Column(
        children: [
          for (final t in tarjetas) ...[
            t,
            const SizedBox(height: ReparaSpace.s2),
          ],
        ],
      );
    }
    return Column(
      children: [
        for (var i = 0; i < tarjetas.length; i += 2) ...[
          if (i > 0) const SizedBox(height: ReparaSpace.s2),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tarjetas[i]),
                const SizedBox(width: ReparaSpace.s2),
                Expanded(child: tarjetas[i + 1]),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _TarjetaAcceso extends StatelessWidget {
  const _TarjetaAcceso({
    required this.icon,
    required this.titulo,
    required this.detalle,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String titulo;
  final String detalle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$titulo. $detalle',
      onTap: onTap,
      excludeSemantics: true,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 88),
            child: Padding(
              padding: const EdgeInsets.all(ReparaSpace.s3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Icon(icon, size: 22, color: context.colors.brand),
                      const SizedBox(width: ReparaSpace.s2),
                      Expanded(
                        child: Text(
                          titulo,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: ReparaSpace.s1),
                  Text(
                    detalle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.colors.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Totales económicos de un conjunto de trabajos (Inicio de Pro).
/// [presupuestado]: presupuesto aceptado + cambios aprobados de cada uno
/// (TrabajoProAgregado.montoDebido; un trabajo sin presupuesto aceptado
/// todavía no suma). [diferencia] = presupuestado − cobrado.
class ResumenEconomicoActivos {
  const ResumenEconomicoActivos({
    required this.presupuestado,
    required this.cobrado,
  });

  factory ResumenEconomicoActivos.de(List<TrabajoProAgregado> trabajos) =>
      ResumenEconomicoActivos(
        presupuestado: trabajos.fold<double>(
          0,
          (acc, t) => acc + (t.montoDebido ?? 0),
        ),
        cobrado: trabajos.fold<double>(0, (acc, t) => acc + t.totalPagado),
      );

  final double presupuestado;
  final double cobrado;
  double get diferencia => presupuestado - cobrado;
}

class _TarjetaEconomica extends StatelessWidget {
  const _TarjetaEconomica({
    required this.icon,
    required this.valor,
    required this.etiqueta,
    this.destacado = false,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String valor;
  final String etiqueta;
  final bool destacado;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = destacado ? context.colors.warningText : context.colors.brand;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: ReparaSpace.s3,
            horizontal: ReparaSpace.s3,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(height: ReparaSpace.s2),
              ReparaText.amountFit(
                valor,
                style: Theme.of(
                  context,
                ).textTheme.displayMedium?.copyWith(fontSize: 18, color: color),
              ),
              const SizedBox(height: 2),
              Text(etiqueta, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// Reúne lo que de verdad requiere una acción del profesional -- sin
/// duplicar avisos: cada trabajo aparece como mucho una vez, con el motivo
/// más urgente (ver el orden de comprobación abajo).
class _NecesitaAtencion extends StatelessWidget {
  const _NecesitaAtencion({required this.trabajos, required this.cargando});

  final List<TrabajoProAgregado> trabajos;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    if (cargando) return const SizedBox.shrink();

    final filas = <IosRow>[];
    for (final t in trabajos) {
      final String? motivo;
      final IconData icono;
      final Color color;
      if (t.presupuestoEsperandoRespuesta) {
        motivo = 'Presupuesto esperando respuesta del cliente';
        icono = Icons.hourglass_top_outlined;
        color = context.colors.brand;
      } else if (t.columna == ColumnaTableroPro.aprobadoPorEmpezar) {
        motivo = 'Aprobado, todavía sin empezar';
        icono = Icons.play_circle_outline;
        color = context.colors.brand;
      } else if (t.columna == ColumnaTableroPro.pendienteConfirmacion) {
        motivo = 'Esperando que el propietario confirme el final';
        icono = Icons.fact_check_outlined;
        color = context.colors.warningText;
      } else if (t.columna == ColumnaTableroPro.pendienteCobro) {
        final saldo = t.saldoPendiente ?? 0;
        motivo = 'Pendiente de cobro: ${saldo.euros} €';
        icono = Icons.payments_outlined;
        color = context.colors.warningText;
      } else {
        motivo = null;
        icono = Icons.circle;
        color = context.colors.inkMuted;
      }
      if (motivo == null) continue;
      filas.add(
        IosRow(
          icon: icono,
          iconColor: color,
          title: t.ref.registroTitulo,
          subtitle: '${t.ref.casaNombre} · $motivo',
          imageUrl: t.ref.fotoUrl,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => RegistroProDetailScreen(
                casaId: t.ref.casaId,
                elementoId: t.ref.elementoId,
                registroId: t.ref.registroId,
              ),
            ),
          ),
        ),
      );
    }

    if (filas.isEmpty) {
      return const EmptyHint(
        message: 'Nada pendiente de tu atención ahora mismo.',
        icon: Icons.check_circle_outline,
      );
    }
    return IosSection(rows: filas);
  }
}

class _EventoActividad {
  const _EventoActividad({
    required this.titulo,
    required this.subtitulo,
    required this.timestamp,
    required this.icon,
  });

  final String titulo;
  final String subtitulo;
  final DateTime timestamp;
  final IconData icon;
}

/// Historial real (no inventado): combina el log append-only de cada
/// trabajo (HistorialService, ya existente) con las invitaciones aceptadas
/// recientes. Fan-out propio, igual que TrabajosProAgregadosController,
/// pero solo mientras este widget está visible -- no merece vivir en el
/// controlador compartido porque Trabajos/Clientes no lo necesitan.
class _ActividadReciente extends StatefulWidget {
  const _ActividadReciente({required this.trabajos});

  final List<TrabajoProAgregado> trabajos;

  @override
  State<_ActividadReciente> createState() => _ActividadRecienteState();
}

class _ActividadRecienteState extends State<_ActividadReciente> {
  final Map<String, StreamSubscription<List<HistorialEvento>>> _subs = {};
  final Map<String, List<HistorialEvento>> _eventosPorTrabajo = {};
  final Map<String, RegistroProRef> _refsPorTrabajo = {};
  StreamSubscription<List<Invitacion>>? _invitacionesSub;
  List<Invitacion> _invitacionesAceptadas = const [];

  @override
  void initState() {
    super.initState();
    _invitacionesSub = InvitacionService.streamAceptadasRecientes().listen((
      lista,
    ) {
      if (!mounted) return;
      setState(() => _invitacionesAceptadas = lista);
    });
    _sincronizar();
  }

  @override
  void didUpdateWidget(covariant _ActividadReciente oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sincronizar();
  }

  void _sincronizar() {
    final idsActuales = widget.trabajos.map((t) => t.ref.registroId).toSet();
    for (final id in _subs.keys.toList()) {
      if (!idsActuales.contains(id)) {
        _subs.remove(id)?.cancel();
        _eventosPorTrabajo.remove(id);
        _refsPorTrabajo.remove(id);
      }
    }
    for (final t in widget.trabajos) {
      _refsPorTrabajo[t.ref.registroId] = t.ref;
      _subs.putIfAbsent(t.ref.registroId, () {
        return HistorialService.streamHistorial(
          t.ref.casaId,
          t.ref.elementoId,
          t.ref.registroId,
        ).listen((lista) {
          if (!mounted) return;
          setState(() => _eventosPorTrabajo[t.ref.registroId] = lista);
        });
      });
    }
  }

  @override
  void dispose() {
    _invitacionesSub?.cancel();
    for (final s in _subs.values) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eventos = <_EventoActividad>[];
    _eventosPorTrabajo.forEach((registroId, lista) {
      final ref = _refsPorTrabajo[registroId];
      if (ref == null) return;
      for (final h in lista) {
        final cuando = h.timestamp;
        if (cuando == null) continue;
        eventos.add(
          _EventoActividad(
            titulo: _tituloHistorial(h),
            subtitulo: ref.registroTitulo,
            timestamp: cuando,
            icon: _iconoHistorial(h.entidad),
          ),
        );
      }
    });
    for (final inv in _invitacionesAceptadas) {
      final cuando = inv.createdAt;
      if (cuando == null) continue;
      eventos.add(
        _EventoActividad(
          titulo: 'Invitación aceptada',
          subtitulo: '${inv.registroTitulo} · ${inv.casaNombre}',
          timestamp: cuando,
          icon: Icons.handshake_outlined,
        ),
      );
    }
    eventos.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final recientes = eventos.take(8).toList();

    if (recientes.isEmpty) {
      return const EmptyHint(
        message: 'Todavía no hay actividad registrada.',
        icon: Icons.history_outlined,
      );
    }
    return IosSection(
      rows: recientes
          .map(
            (e) => IosRow(
              icon: e.icon,
              iconColor: context.colors.brand,
              title: e.titulo,
              subtitle:
                  '${e.subtitulo} · ${DateFormat('d MMM', 'es_ES').format(e.timestamp)}',
              showChevron: false,
            ),
          )
          .toList(),
    );
  }
}

String _tituloHistorial(HistorialEvento h) {
  final importe = h.importe != null
      ? ' (${h.importe!.euros} €)'
      : '';
  return switch (h.entidad) {
    EntidadHistorial.presupuesto => 'Presupuesto ${h.accion}$importe',
    EntidadHistorial.cambioAlcance => 'Cambio de presupuesto ${h.accion}$importe',
    EntidadHistorial.pago => 'Pago ${h.accion}$importe',
    EntidadHistorial.registro => switch (h.accion) {
      'confirmado' => 'Trabajo confirmado',
      'pendienteConfirmacion' => 'Marcado como terminado',
      'finalizacionRechazada' => 'Finalización rechazada',
      'elementoArchivado' => 'Elemento archivado',
      'elementoRestaurado' => 'Elemento restaurado',
      _ => 'Trabajo actualizado',
    },
    EntidadHistorial.invitacion =>
      h.accion == 'aceptada' ? 'Invitación aceptada' : 'Invitación rechazada',
    EntidadHistorial.documento => 'Documento añadido',
    EntidadHistorial.cita => switch (h.accion) {
      'modificada' => 'Cita modificada',
      'cancelada' => 'Cita cancelada',
      _ => 'Cita programada',
    },
    EntidadHistorial.desconocida => h.accion,
  };
}

IconData _iconoHistorial(EntidadHistorial e) => switch (e) {
  EntidadHistorial.presupuesto => Icons.request_quote_outlined,
  EntidadHistorial.cambioAlcance => Icons.swap_horiz,
  EntidadHistorial.pago => Icons.payments_outlined,
  EntidadHistorial.registro => Icons.task_alt,
  EntidadHistorial.invitacion => Icons.person_add_alt_outlined,
  EntidadHistorial.documento => Icons.description_outlined,
  EntidadHistorial.cita => Icons.event_outlined,
  EntidadHistorial.desconocida => Icons.info_outline,
};

class _InvitacionCard extends StatefulWidget {
  const _InvitacionCard({required this.invitacion});

  final Invitacion invitacion;

  @override
  State<_InvitacionCard> createState() => _InvitacionCardState();
}

class _InvitacionCardState extends State<_InvitacionCard> {
  bool _respondiendo = false;

  Future<void> _responder(bool aceptar) async {
    setState(() => _respondiendo = true);
    try {
      await InvitacionService.responder(widget.invitacion.id, aceptar: aceptar);
      if (aceptar) unawaited(AnalyticsService.professionalInvitationAccepted());
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo responder a la invitación.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _respondiendo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: ReparaSpace.s2),
      child: Padding(
        padding: const EdgeInsets.all(ReparaSpace.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.invitacion.registroTitulo,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: ReparaSpace.s1),
            Text(
              'en ${widget.invitacion.casaNombre}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: ReparaSpace.s3),
            _respondiendo
                ? const Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _responder(false),
                          child: const Text('Rechazar'),
                        ),
                      ),
                      const SizedBox(width: ReparaSpace.s2),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => _responder(true),
                          child: const Text('Aceptar'),
                        ),
                      ),
                    ],
                  ),
          ],
        ),
      ),
    );
  }
}
