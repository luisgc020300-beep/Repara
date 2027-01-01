// apps/repara_pro/lib/screens/inicio_pro_tab.dart
//
// Inicio de Repara Pro -- rediseño según la referencia del CEO
// (2026-12-23): cabecera alta con la foto de una casa y un velo oscuro,
// tarjeta «Resumen de actividad» montada sobre ella (presupuestado,
// cobrado y pendiente, con selector de periodo), rejilla 2×2 de botones
// azul marino (Presupuestos, Citas, Pagos, Documentos), la fila del código
// de un cliente, invitaciones pendientes, «Necesita tu atención» y la
// actividad reciente. Todo calculado con los datos que ya existen (ver
// trabajo_pro_agregado.dart) -- sin tocar Cloud Functions, reglas ni
// modelos.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/historial_evento.dart';
import 'package:repara_core/historial_service.dart';
import 'package:repara_core/invitacion.dart';
import 'package:repara_core/invitacion_service.dart';
import 'package:repara_core/profesional.dart';
import 'package:repara_core/registro.dart';

import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/canjear_codigo_trabajo.dart';
import 'package:repara_ui/estado_registro_chip.dart' show estadoRegistroMostrado;
import '../widgets/boton_ajustes_pro.dart';
import '../widgets/boton_notificaciones_pro.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/scroll_to_top_button.dart';
import 'citas_pro_screen.dart';
import 'registro_pro_detail_screen.dart';
import 'documentos_pro_screen.dart';
import 'pagos_pro_screen.dart';
import 'presupuestos_pro_screen.dart';
import 'repara_pro_shell_screen.dart';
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

/// Trabajos activos del Resumen de Inicio (CEO, 2026-12-24): no
/// archivados y abiertos, o terminados que aún tienen saldo por cobrar. Lo
/// de otros meses se ve en Económico.
List<TrabajoProAgregado> trabajosActivosInicioPro(
  List<TrabajoProAgregado> trabajos,
) => trabajos
    .where(
      (t) =>
          t.registro != null &&
          t.columna != ColumnaTableroPro.archivado &&
          (t.columna != ColumnaTableroPro.terminado ||
              (t.saldoPendiente ?? 0) > 0),
    )
    .toList();

/// Cifras del «Resumen» de Inicio, sobre los trabajos activos
/// ([trabajosActivosInicioPro]):
/// - [presupuestado]: lo acordado (presupuesto aceptado + cambios
///   aprobados, TrabajoProAgregado.montoDebido).
/// - [cobrado]: lo pagado de esos trabajos.
/// - [pendiente]: lo mismo que el botón Pagos y Pagos > Pendiente
///   (trabajosConSaldoPro): la suma de los saldos por cobrar.
class ResumenActividadPro {
  const ResumenActividadPro({
    required this.trabajos,
    required this.presupuestado,
    required this.cobrado,
    required this.pendiente,
  });

  factory ResumenActividadPro.de(List<TrabajoProAgregado> todos) {
    final activos = trabajosActivosInicioPro(todos);
    return ResumenActividadPro(
      trabajos: activos.length,
      presupuestado: activos.fold<double>(
        0,
        (acc, t) => acc + (t.montoDebido ?? 0),
      ),
      cobrado: activos.fold<double>(0, (acc, t) => acc + t.totalPagado),
      pendiente: trabajosConSaldoPro(
        todos,
      ).fold<double>(0, (acc, t) => acc + t.saldoPendiente!),
    );
  }

  final int trabajos;
  final double presupuestado;
  final double cobrado;
  final double pendiente;
}

/// Subtítulo vivo del botón Citas: «Hoy: N · próxima HH:MM», «Hoy: N» si
/// ya no queda ninguna por llegar, o «Sin citas hoy». Sin las completadas
/// ni las rechazadas.
String subtituloCitasInicioPro(List<Cita> citas, DateTime ahora) {
  final deHoy = citas
      .where(
        (c) =>
            !c.completada &&
            c.estado != EstadoCita.rechazada &&
            c.fecha.year == ahora.year &&
            c.fecha.month == ahora.month &&
            c.fecha.day == ahora.day,
      )
      .toList();
  if (deHoy.isEmpty) return 'Sin citas hoy';
  final proximas =
      deHoy.where((c) => !c.todoElDia && c.fecha.isAfter(ahora)).toList()
        ..sort((a, b) => a.fecha.compareTo(b.fecha));
  final base = 'Hoy: ${deHoy.length}';
  if (proximas.isEmpty) return base;
  return '$base · próxima ${DateFormat('HH:mm').format(proximas.first.fecha)}';
}

/// Subtítulo vivo del botón Pagos: lo mismo que Pagos > Pendiente.
String subtituloPagosInicioPro(List<TrabajoProAgregado> trabajos) {
  final total = trabajosConSaldoPro(
    trabajos,
  ).fold<double>(0, (acc, t) => acc + t.saldoPendiente!);
  return total > 0.009 ? '${total.euros} € pendiente' : 'Todo cobrado';
}

/// Subtítulo vivo del botón Presupuestos.
String subtituloPresupuestosInicioPro(List<TrabajoProAgregado> trabajos) {
  final n = trabajos.where((t) => t.presupuestoEsperandoRespuesta).length;
  return n == 0 ? 'Ninguno esperando' : '$n esperando respuesta';
}

/// Subtítulo vivo del botón Documentos.
String subtituloDocumentosInicioPro(int n) =>
    n == 1 ? '1 documento' : '$n documentos';

class InicioProTab extends StatefulWidget {
  const InicioProTab({super.key});

  @override
  State<InicioProTab> createState() => _InicioProTabState();
}

class _InicioProTabState extends State<InicioProTab> {
  final _scrollCtrl = ScrollController();
  // Una sola suscripción a la agenda para el botón Citas y para «Necesita
  // tu atención».
  late final Stream<List<Cita>> _citas = CitaService.streamCitas();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  // Canje del código que comparte el propietario cuando invita a un
  // profesional sin cuenta (diciembre 2026) -- antes solo existía en Hogar.
  // Canjear crea una invitación pendiente que aparece sola en la lista de
  // justo debajo (streamPendientesParaMi), lista para aceptar.
  Future<void> _canjearCodigo() async {
    final resultado = await pedirYCanjearCodigoTrabajo(context);
    if (resultado == null || !mounted) return;
    AppError.showSuccess(context, mensajeExitoCanjePro(resultado));
  }

  @override
  Widget build(BuildContext context) {
    // Cabecera azul marino compacta, la misma que Trabajos, Clientes y
    // Económico (CEO, 2026-12-24: sin foto).
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'MODO PROFESIONAL',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 11,
                color: Colors.white70,
              ),
            ),
            Text(
              'Repara Pro',
              key: const ValueKey('inicio-pro-titulo'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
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
            builder: (context, trabajos, cargando) => StreamBuilder<List<Cita>>(
            stream: _citas,
            builder: (context, citasSnapshot) => ListView(
              controller: _scrollCtrl,
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, ReparaSpace.s4, 16, 0),
                  child: _ResumenActividad(
                    resumen: ResumenActividadPro.de(trabajos),
                  ),
                ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, ReparaSpace.s4, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _MenuAccesos(
                          trabajos: trabajos,
                          cargando: cargando,
                          citas: citasSnapshot.data,
                        ),
                        const SizedBox(height: ReparaSpace.s4),
                        _FilaCodigoCliente(onTap: _canjearCodigo),
                        // Sin invitaciones, la sección entera se oculta.
                        StreamBuilder<List<Invitacion>>(
                          stream: InvitacionService.streamPendientesParaMi(),
                          builder: (context, snapshot) {
                            final invitaciones = snapshot.data ?? [];
                            if (invitaciones.isEmpty) {
                              return const SizedBox.shrink();
                            }
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: ReparaSpace.s5),
                                Text(
                                  'Invitaciones pendientes',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.headlineSmall,
                                ),
                                const SizedBox(height: 8),
                                ...invitaciones.map(
                                  (i) => _InvitacionCard(invitacion: i),
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: ReparaSpace.s5),
                        _NecesitaAtencion(
                          trabajos: trabajos,
                          cargando: cargando,
                          citas: citasSnapshot.data ?? const [],
                        ),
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
                ],
              ),
            ),
            ),
            ScrollToTopButton(scrollController: _scrollCtrl),
          ],
        ),
    );
  }
}

/// Texto en una sola línea que, si no cabe, se reduce en vez de partirse
/// (títulos de botones, etiquetas y cabeceras de Inicio).
class _UnaLinea extends StatelessWidget {
  const _UnaLinea(
    this.texto, {
    this.style,
    this.alignment = Alignment.centerLeft,
    super.key,
  });

  final String texto;
  final TextStyle? style;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text(texto, maxLines: 1, softWrap: false, style: style),
    );
  }
}

/// Decoración común de las tarjetas blancas de Inicio: sombra suave en
/// claro; en oscuro la sombra no se ve, así que lleva un borde fino.
BoxDecoration _decoracionTarjeta(BuildContext context) {
  final oscuro = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: context.colors.surface,
    borderRadius: BorderRadius.circular(ReparaRadius.md),
    border: oscuro ? Border.all(color: context.colors.border) : null,
    boxShadow: oscuro
        ? null
        : const [
            BoxShadow(
              color: Color(0x14203044),
              blurRadius: 16,
              offset: Offset(0, 4),
            ),
          ],
  );
}

/// Icono dentro de un círculo tintado de azul (tarjetas de Inicio).
class _IconoCirculo extends StatelessWidget {
  const _IconoCirculo(this.icon, {this.size = 40});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: context.colors.brandTint,
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: size * 0.5, color: context.colors.brand),
    );
  }
}

class _ResumenActividad extends StatelessWidget {
  const _ResumenActividad({required this.resumen});

  final ResumenActividadPro resumen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    void irACobros({bool pendiente = false}) => Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PagosProScreen(pendiente: pendiente),
      ),
    );
    final divisor = VerticalDivider(width: 1, thickness: 1, color: c.border);

    return Container(
      decoration: _decoracionTarjeta(context),
      padding: const EdgeInsets.fromLTRB(
        ReparaSpace.s4,
        ReparaSpace.s3,
        ReparaSpace.s3,
        ReparaSpace.s3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.trending_up, size: 20, color: c.brand),
              const SizedBox(width: ReparaSpace.s2),
              Expanded(
                child: _UnaLinea(
                  'Trabajos activos (${resumen.trabajos})',
                  key: const ValueKey('inicio-pro-resumen-titulo'),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: c.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: ReparaSpace.s3),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _CifraResumen(
                    key: const ValueKey('inicio-pro-presupuestado'),
                    icon: Icons.request_quote_outlined,
                    valor: '${resumen.presupuestado.euros} €',
                    etiqueta: 'presupuestado',
                  ),
                ),
                divisor,
                Expanded(
                  child: _CifraResumen(
                    key: const ValueKey('inicio-pro-cobrado'),
                    icon: Icons.task_alt,
                    valor: '${resumen.cobrado.euros} €',
                    etiqueta: 'cobrado',
                    onTap: irACobros,
                  ),
                ),
                divisor,
                Expanded(
                  child: _CifraResumen(
                    key: const ValueKey('inicio-pro-falta'),
                    icon: Icons.schedule,
                    valor: '${resumen.pendiente.euros} €',
                    etiqueta: 'pendiente',
                    onTap: () => irACobros(pendiente: true),
                  ),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const ValueKey('inicio-pro-ver-economico'),
              onPressed: () => ReparaProShellScreen.irAPestana(
                ReparaProShellScreen.pestanaEconomico,
              ),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).brightness == Brightness.dark
                    ? c.ink
                    : c.brand,
                textStyle: Theme.of(context).textTheme.bodySmall,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Ver por meses en Económico'),
            ),
          ),
        ],
      ),
    );
  }
}

class _CifraResumen extends StatelessWidget {
  const _CifraResumen({
    required this.icon,
    required this.valor,
    required this.etiqueta,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String valor;
  final String etiqueta;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ReparaRadius.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          children: [
            _IconoCirculo(icon, size: 36),
            const SizedBox(height: ReparaSpace.s2),
            ReparaText.amountFit(
              valor,
              alignment: Alignment.center,
              style: Theme.of(context).textTheme.displayMedium?.copyWith(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: context.colors.ink,
              ),
            ),
            const SizedBox(height: 2),
            _UnaLinea(
              etiqueta,
              alignment: Alignment.center,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: context.colors.inkMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Rejilla 2×2 de botones azul marino: Presupuestos, Citas, Pagos y
/// Documentos (una columna con el texto muy grande). Cada uno abre su
/// pantalla y lleva en el subtítulo un dato vivo; mientras ese dato no ha
/// cargado, la frase fija de la referencia.
class _MenuAccesos extends StatefulWidget {
  const _MenuAccesos({
    required this.trabajos,
    required this.cargando,
    required this.citas,
  });

  final List<TrabajoProAgregado> trabajos;
  final bool cargando;

  /// null mientras la agenda no ha cargado.
  final List<Cita>? citas;

  @override
  State<_MenuAccesos> createState() => _MenuAccesosState();
}

class _MenuAccesosState extends State<_MenuAccesos> {
  // Documentos: una consulta por trabajo, la misma que Documentos
  // (documentos_pro_screen.dart) -- el profesional no puede listar más.
  final Map<String, StreamSubscription<List<Documento>>> _docSubs = {};
  final Map<String, int> _docsPorTrabajo = {};
  final Set<String> _docsConError = {};

  @override
  void initState() {
    super.initState();
    _sincronizarDocumentos();
  }

  @override
  void didUpdateWidget(covariant _MenuAccesos oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sincronizarDocumentos();
  }

  List<TrabajoProAgregado> get _conRegistro =>
      widget.trabajos.where((t) => t.registro != null).toList();

  void _sincronizarDocumentos() {
    final trabajos = _conRegistro;
    final ids = trabajos.map((t) => t.ref.registroId).toSet();
    for (final id in _docSubs.keys.toList()) {
      if (!ids.contains(id)) {
        _docSubs.remove(id)?.cancel();
        _docsPorTrabajo.remove(id);
        _docsConError.remove(id);
      }
    }
    for (final t in trabajos) {
      final id = t.ref.registroId;
      _docSubs.putIfAbsent(
        id,
        () => DocumentoService.streamDocumentos(
          t.ref.casaId,
          elementoId: t.ref.elementoId,
          registroId: id,
        ).listen(
          (lista) {
            if (!mounted) return;
            setState(() {
              _docsPorTrabajo[id] = lista.length;
              _docsConError.remove(id);
            });
          },
          onError: (Object _) {
            if (!mounted) return;
            setState(() => _docsConError.add(id));
          },
        ),
      );
    }
  }

  @override
  void dispose() {
    for (final s in _docSubs.values) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    void abrir(Widget pantalla) => Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => pantalla),
    );
    final trabajos = widget.trabajos;
    final cargado = !widget.cargando;
    final docsCargados =
        cargado &&
        _conRegistro.every(
          (t) =>
              _docsPorTrabajo.containsKey(t.ref.registroId) ||
              _docsConError.contains(t.ref.registroId),
        );
    final totalDocs = _docsPorTrabajo.values.fold<int>(0, (a, n) => a + n);

    final botones = <Widget>[
      _BotonAcceso(
        key: const ValueKey('inicio-pro-menu-presupuestos'),
        icon: Icons.description_outlined,
        titulo: 'Presupuestos',
        subtitulo: cargado
            ? subtituloPresupuestosInicioPro(trabajos)
            : 'Gestiona tus presupuestos',
        onTap: () => abrir(const PresupuestosProScreen()),
      ),
      _BotonAcceso(
        key: const ValueKey('inicio-pro-menu-citas'),
        icon: Icons.event_available_outlined,
        titulo: 'Citas',
        subtitulo: widget.citas != null
            ? subtituloCitasInicioPro(widget.citas!, DateTime.now())
            : 'Consulta y organiza tus citas',
        onTap: () => abrir(const CitasProScreen()),
      ),
      _BotonAcceso(
        key: const ValueKey('inicio-pro-menu-pagos'),
        icon: Icons.credit_card_outlined,
        titulo: 'Pagos',
        subtitulo: cargado
            ? subtituloPagosInicioPro(trabajos)
            : 'Gestiona tus cobros y pagos',
        onTap: () => abrir(const PagosProScreen()),
      ),
      _BotonAcceso(
        key: const ValueKey('inicio-pro-menu-documentos'),
        icon: Icons.folder_outlined,
        titulo: 'Documentos',
        subtitulo: docsCargados
            ? subtituloDocumentosInicioPro(totalDocs)
            : 'Accede a tus documentos',
        onTap: () => abrir(const DocumentosProScreen()),
      ),
    ];

    // Con el texto a más del 150 %, una sola columna.
    final unaColumna = MediaQuery.textScalerOf(context).scale(10) > 15;
    if (unaColumna) {
      return Column(
        children: [
          for (final b in botones) ...[
            b,
            const SizedBox(height: ReparaSpace.s3),
          ],
        ],
      );
    }
    return Column(
      children: [
        for (var i = 0; i < botones.length; i += 2) ...[
          if (i > 0) const SizedBox(height: ReparaSpace.s3),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: botones[i]),
                const SizedBox(width: ReparaSpace.s3),
                Expanded(child: botones[i + 1]),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _BotonAcceso extends StatelessWidget {
  const _BotonAcceso({
    required this.icon,
    required this.titulo,
    required this.subtitulo,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String titulo;
  final String subtitulo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    // Navy con un degradado sutil; texto blanco por encima de 7:1 en los
    // dos modos (brandStrong claro 183650, oscuro 22426A).
    final claroDegradado = Color.lerp(c.brandStrong, c.brand, oscuro ? 0.2 : 0.3)!;
    final radio = BorderRadius.circular(ReparaRadius.md);
    return Semantics(
      button: true,
      label: '$titulo. $subtitulo',
      onTap: onTap,
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radio,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [c.brandStrong, claroDegradado],
          ),
          boxShadow: oscuro
              ? null
              : const [
                  BoxShadow(
                    color: Color(0x29183650),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radio,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 92),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
                child: Row(
                  children: [
                    Icon(icon, size: 24, color: c.brandOn),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // Nunca partir el título: una línea y, si no cabe,
                          // se reduce (iPhone de 375 pt, texto grande).
                          _UnaLinea(
                            titulo,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  color: c.brandOn,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitulo,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: c.brandOn.withValues(alpha: 0.85),
                                ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 20, color: c.brandOn),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fila tintada de azul que abre el canje del código de un cliente.
class _FilaCodigoCliente extends StatelessWidget {
  const _FilaCodigoCliente({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    // Texto: navy profundo en claro (~11:1 sobre el tinte); en oscuro, el
    // texto principal (el navy se perdería sobre el negro).
    final colorTexto = oscuro ? c.ink : c.brandStrong;
    final radio = BorderRadius.circular(ReparaRadius.md);
    return Material(
      color: c.brandTint,
      borderRadius: radio,
      child: InkWell(
        key: const ValueKey('inicio-pro-codigo'),
        onTap: onTap,
        borderRadius: radio,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(
            children: [
              Icon(Icons.info_outline, size: 22, color: colorTexto),
              const SizedBox(width: ReparaSpace.s3),
              Expanded(
                child: Text(
                  '¿Un cliente te ha dado un código?',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colorTexto,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(Icons.chevron_right, color: colorTexto),
            ],
          ),
        ),
      ),
    );
  }
}

/// Motivos de «Necesita tu atención», del más urgente al menos (CEO,
/// 2026-12-24). Cada uno dice qué falta y lleva a donde se resuelve.
enum TipoMotivoAtencionPro {
  citaSinConfirmar,
  finSinConfirmar,
  teDebenTerminado,
  cambioEnviado,
  presupuestoEsperando,
  aceptadoSinCita,
  teDeben,
}

class MotivoAtencionPro {
  const MotivoAtencionPro(this.tipo, this.texto, {this.cita});

  final TipoMotivoAtencionPro tipo;
  final String texto;

  /// La cita a confirmar ([TipoMotivoAtencionPro.citaSinConfirmar]).
  final Cita? cita;
}

DateTime _soloFecha(DateTime d) => DateTime(d.year, d.month, d.day);

/// Lo que necesita la atención del profesional en [t], del más urgente al
/// menos, con el estado DERIVADO de la ficha (estadoRegistroMostrado: con
/// presupuesto aceptado, «En curso» aunque el guardado siga en «Nuevo»).
/// - Una cita de este trabajo, de hoy en adelante, que el cliente aún no
///   ha confirmado (o a la que propuso otra fecha).
/// - Marcado como terminado y esperando que el cliente lo confirme.
/// - Terminado con saldo: «Te deben X €».
/// - Un cambio de presupuesto enviado sin respuesta.
/// - Un presupuesto enviado sin respuesta.
/// - Aceptado, sin pagos y sin ninguna cita por delante: hay que poner
///   fecha para empezar. Un trabajo con pagos nunca está «sin empezar».
/// - En curso con algún pago y aún saldo: «Te deben X €».
List<MotivoAtencionPro> motivosAtencionPro(
  TrabajoProAgregado t,
  List<Cita> citas,
  DateTime ahora,
) {
  final r = t.registro;
  if (r == null || t.columna == ColumnaTableroPro.archivado) return const [];
  final estado = estadoRegistroMostrado(r);
  final hoy = _soloFecha(ahora);
  final saldo = t.saldoPendiente ?? 0;
  final terminado =
      estado == EstadoRegistro.pendientePago ||
      estado == EstadoRegistro.terminado;
  final citasVivas =
      citas
          .where(
            (c) =>
                c.registroId == t.ref.registroId &&
                !c.completada &&
                c.estado != EstadoCita.rechazada &&
                !_soloFecha(c.fecha).isBefore(hoy),
          )
          .toList()
        ..sort((a, b) => a.fecha.compareTo(b.fecha));
  final motivos = <MotivoAtencionPro>[];

  final sinConfirmar = citasVivas.where(
    (c) =>
        c.estado == EstadoCita.pendienteConfirmacion ||
        c.estado == EstadoCita.contrapropuestaPropietario,
  );
  if (!terminado && sinConfirmar.isNotEmpty) {
    final c = sinConfirmar.first;
    motivos.add(
      MotivoAtencionPro(
        TipoMotivoAtencionPro.citaSinConfirmar,
        'Cita del ${DateFormat('d MMM', 'es_ES').format(c.fecha)} sin confirmar',
        cita: c,
      ),
    );
  }
  if (estado == EstadoRegistro.pendienteConfirmacion) {
    motivos.add(
      const MotivoAtencionPro(
        TipoMotivoAtencionPro.finSinConfirmar,
        'Esperando que el cliente confirme el final',
      ),
    );
  }
  if (terminado && saldo > 0.009) {
    motivos.add(
      MotivoAtencionPro(
        TipoMotivoAtencionPro.teDebenTerminado,
        'Te deben ${saldo.euros} €',
      ),
    );
  }
  if (!terminado &&
      t.cambiosAlcance.any((c) => c.estado == EstadoCambioAlcance.pendiente)) {
    motivos.add(
      const MotivoAtencionPro(
        TipoMotivoAtencionPro.cambioEnviado,
        'Esperando que el cliente acepte el cambio',
      ),
    );
  }
  if (t.presupuestoEsperandoRespuesta) {
    motivos.add(
      const MotivoAtencionPro(
        TipoMotivoAtencionPro.presupuestoEsperando,
        'Presupuesto esperando respuesta del cliente',
      ),
    );
  }
  final aceptado = t.presupuestoAceptado != null || r.presupuesto != null;
  final enMarcha =
      estado == EstadoRegistro.nuevo ||
      estado == EstadoRegistro.presupuestado ||
      estado == EstadoRegistro.enCurso;
  if (aceptado &&
      enMarcha &&
      t.pagos.isEmpty &&
      r.fechaFinalizacionPro == null &&
      citasVivas.isEmpty) {
    motivos.add(
      const MotivoAtencionPro(
        TipoMotivoAtencionPro.aceptadoSinCita,
        'Aceptado · pon fecha para empezar',
      ),
    );
  }
  if (!terminado && t.pagos.isNotEmpty && saldo > 0.009) {
    motivos.add(
      MotivoAtencionPro(TipoMotivoAtencionPro.teDeben, 'Te deben ${saldo.euros} €'),
    );
  }
  return motivos;
}

/// «Casa · motivo» y, si hay más, «+N más».
String subtituloAtencionPro(String casa, List<MotivoAtencionPro> motivos) {
  final partes = [
    if (casa.trim().isNotEmpty) casa.trim(),
    motivos.first.texto,
    if (motivos.length > 1) '+${motivos.length - 1} más',
  ];
  return partes.join(' · ');
}

/// Un aviso de «Necesita tu atención».
class _Aviso {
  const _Aviso({
    required this.icon,
    required this.titulo,
    required this.subtitulo,
    required this.onTap,
    this.clave,
  });

  final IconData icon;
  final String titulo;
  final String subtitulo;
  final VoidCallback onTap;
  final Key? clave;
}

IconData _iconoMotivo(TipoMotivoAtencionPro t) => switch (t) {
  TipoMotivoAtencionPro.citaSinConfirmar => Icons.event_busy_outlined,
  TipoMotivoAtencionPro.finSinConfirmar => Icons.fact_check_outlined,
  TipoMotivoAtencionPro.teDebenTerminado => Icons.payments_outlined,
  TipoMotivoAtencionPro.cambioEnviado => Icons.swap_horiz,
  TipoMotivoAtencionPro.presupuestoEsperando => Icons.hourglass_top_outlined,
  TipoMotivoAtencionPro.aceptadoSinCita => Icons.event_outlined,
  TipoMotivoAtencionPro.teDeben => Icons.payments_outlined,
};

/// Un aviso por trabajo, con su motivo más urgente y «+N más»; los
/// trabajos más urgentes primero. Se ven los [maxVisibles] primeros y
/// «Ver todo» lleva a Trabajos.
class _NecesitaAtencion extends StatelessWidget {
  const _NecesitaAtencion({
    required this.trabajos,
    required this.cargando,
    required this.citas,
  });

  static const maxVisibles = 5;

  final List<TrabajoProAgregado> trabajos;
  final bool cargando;
  final List<Cita> citas;

  void _resolver(
    BuildContext context,
    TrabajoProAgregado t,
    MotivoAtencionPro m,
  ) {
    switch (m.tipo) {
      case TipoMotivoAtencionPro.citaSinConfirmar:
        abrirCitaPro(context, m.cita!);
      case TipoMotivoAtencionPro.aceptadoSinCita:
        mostrarEditorCita(context, trabajo: t.ref);
      case TipoMotivoAtencionPro.teDebenTerminado:
      case TipoMotivoAtencionPro.teDeben:
        Navigator.push<void>(
          context,
          MaterialPageRoute<void>(
            builder: (_) =>
                PagosProScreen(pendiente: true, trabajoId: t.ref.registroId),
          ),
        );
      case TipoMotivoAtencionPro.finSinConfirmar:
      case TipoMotivoAtencionPro.cambioEnviado:
      case TipoMotivoAtencionPro.presupuestoEsperando:
        Navigator.push<void>(
          context,
          MaterialPageRoute<void>(
            builder: (_) => RegistroProDetailScreen(
              casaId: t.ref.casaId,
              elementoId: t.ref.elementoId,
              registroId: t.ref.registroId,
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ahora = DateTime.now();
    final conMotivos =
        <({TrabajoProAgregado t, List<MotivoAtencionPro> motivos})>[
          if (!cargando)
            for (final t in trabajos)
              if (motivosAtencionPro(t, citas, ahora) case final m
                  when m.isNotEmpty)
                (t: t, motivos: m),
        ]..sort(
          (a, b) =>
              a.motivos.first.tipo.index.compareTo(b.motivos.first.tipo.index),
        );
    final visibles = [
      for (final x in conMotivos.take(maxVisibles))
        _Aviso(
          clave: ValueKey('inicio-pro-aviso-${x.t.ref.registroId}'),
          icon: _iconoMotivo(x.motivos.first.tipo),
          titulo: x.t.ref.registroTitulo,
          subtitulo: subtituloAtencionPro(x.t.ref.casaNombre, x.motivos),
          onTap: () => _resolver(context, x.t, x.motivos.first),
        ),
    ];
    final total = conMotivos.length;
    final c = context.colors;
    final oscuro = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.notifications_none, color: c.ink, size: 24),
            const SizedBox(width: ReparaSpace.s2),
            // Título en una línea (se reduce si no cabe); el contador va
            // pegado a él y «Ver todo» a la derecha, sin empujarlo.
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: _UnaLinea(
                      'Necesita tu atención',
                      style: Theme.of(
                        context,
                      ).textTheme.headlineSmall?.copyWith(fontSize: 20),
                    ),
                  ),
                if (total > 0) ...[
                  const SizedBox(width: ReparaSpace.s2),
                  Container(
                    key: const ValueKey('inicio-pro-atencion-contador'),
                    constraints: const BoxConstraints(minWidth: 22),
                    height: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: oscuro ? c.brand : c.brandStrong,
                      borderRadius: BorderRadius.circular(ReparaRadius.pill),
                    ),
                    child: Text(
                      '$total',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: oscuro ? c.background : c.brandOn,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
                ],
              ),
            ),
            if (total > 0)
              TextButton(
                key: const ValueKey('inicio-pro-atencion-ver-todo'),
                onPressed: () => ReparaProShellScreen.irAPestana(
                  ReparaProShellScreen.pestanaTrabajos,
                ),
                style: TextButton.styleFrom(
                  foregroundColor: oscuro ? c.ink : c.brand,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Ver todo', maxLines: 1, softWrap: false),
                    Icon(Icons.chevron_right, size: 18),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: ReparaSpace.s2),
        if (cargando)
          const SizedBox.shrink()
        else if (visibles.isEmpty)
          const EmptyHint(
            message: 'Nada pendiente de tu atención ahora mismo.',
            icon: Icons.check_circle_outline,
          )
        else
          for (final a in visibles) ...[
            _TarjetaAviso(aviso: a),
            const SizedBox(height: ReparaSpace.s2),
          ],
      ],
    );
  }
}

class _TarjetaAviso extends StatelessWidget {
  const _TarjetaAviso({required this.aviso});

  final _Aviso aviso;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radio = BorderRadius.circular(ReparaRadius.md);
    return DecoratedBox(
      key: aviso.clave,
      decoration: _decoracionTarjeta(context),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: aviso.onTap,
          borderRadius: radio,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              children: [
                _IconoCirculo(aviso.icon, size: 44),
                const SizedBox(width: ReparaSpace.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        aviso.titulo,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: c.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        aviso.subtitulo,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: c.inkMuted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: c.inkMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Totales económicos de un conjunto de trabajos (antiguo Inicio de Pro;
/// lo conservan sus tests). [presupuestado]: presupuesto aceptado + cambios
/// aprobados de cada uno (TrabajoProAgregado.montoDebido; un trabajo sin
/// presupuesto aceptado todavía no suma). [diferencia] = presupuestado −
/// cobrado.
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
    // Con confirmación (QA 2027-01-01, MB-06): un toque accidental
    // rechazaba la invitación del cliente.
    final titulo = widget.invitacion.registroTitulo;
    final confirmado = await AppDialog.confirm(
      context,
      title: aceptar ? '¿Aceptar «$titulo»?' : '¿Rechazar «$titulo»?',
      message: aceptar
          ? 'Verás el trabajo y podrás mandar presupuestos y citas a tu cliente.'
          : 'Tu cliente verá que la has rechazado.',
      cancelLabel: 'Volver',
      confirmLabel: aceptar ? 'Sí, aceptar' : 'Sí, rechazar',
      destructive: !aceptar,
    );
    if (!confirmado || !mounted) return;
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
