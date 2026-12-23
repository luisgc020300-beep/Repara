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
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/historial_evento.dart';
import 'package:repara_core/historial_service.dart';
import 'package:repara_core/invitacion.dart';
import 'package:repara_core/invitacion_service.dart';
import 'package:repara_core/profesional.dart';

import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/canjear_codigo_trabajo.dart';
import 'package:repara_ui/filtros_lista.dart';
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

/// Foto de la cabecera de Inicio (claro / oscuro). Recortes de las fotos de
/// la cabecera de Hogar: el profesional no puede leer la foto de las casas
/// de sus clientes, así que se usa una casa genérica de la app.
const fotoCabeceraInicioPro = 'assets/images/cabecera_inicio_pro.jpg';
const fotoCabeceraInicioProNoche = 'assets/images/cabecera_inicio_pro_noche.jpg';

/// Periodos del «Resumen de actividad» -- los mismos rangos que Económico
/// (control_economico_pro_tab.dart), sin «Este año».
enum PeriodoInicioPro { esteMes, mesAnterior, ultimosTresMeses, todo }

String nombrePeriodoInicioPro(PeriodoInicioPro p) => switch (p) {
  PeriodoInicioPro.esteMes => 'Este mes',
  PeriodoInicioPro.mesAnterior => 'Mes anterior',
  PeriodoInicioPro.ultimosTresMeses => 'Últimos 3 meses',
  PeriodoInicioPro.todo => 'Todo',
};

/// Rango [desde, hasta) del periodo; null en los dos extremos = sin límite.
(DateTime?, DateTime?) rangoPeriodoInicioPro(
  PeriodoInicioPro p,
  DateTime ahora,
) {
  final inicioMes = DateTime(ahora.year, ahora.month);
  return switch (p) {
    PeriodoInicioPro.esteMes => (
      inicioMes,
      DateTime(ahora.year, ahora.month + 1),
    ),
    PeriodoInicioPro.mesAnterior => (
      DateTime(ahora.year, ahora.month - 1),
      inicioMes,
    ),
    PeriodoInicioPro.ultimosTresMeses => (
      DateTime(ahora.year, ahora.month - 2),
      DateTime(ahora.year, ahora.month + 1),
    ),
    PeriodoInicioPro.todo => (null, null),
  };
}

/// Texto bajo el selector: deja claro que las tres cifras son de los
/// trabajos del periodo.
String etiquetaPeriodoInicioPro(PeriodoInicioPro p) => switch (p) {
  PeriodoInicioPro.esteMes => 'Trabajos de este mes',
  PeriodoInicioPro.mesAnterior => 'Trabajos del mes anterior',
  PeriodoInicioPro.ultimosTresMeses => 'Trabajos de los últimos 3 meses',
  PeriodoInicioPro.todo => 'Todos tus trabajos',
};

/// Cifras del «Resumen de actividad» de Inicio (CEO, 2026-12-23: las tres
/// tienen que cuadrar siempre con el periodo). Se calculan sobre el mismo
/// conjunto: los trabajos con fecha dentro del periodo («Todo» = todos los
/// no archivados).
/// - [presupuestado]: lo acordado de esos trabajos (presupuesto aceptado +
///   cambios aprobados, TrabajoProAgregado.montoDebido).
/// - [cobrado]: todo lo pagado de esos trabajos.
/// - [pendiente]: presupuestado − cobrado, nunca negativo.
/// Los trabajos privados (sin vincular) no llevan presupuesto aceptado ni
/// pagos dentro de Repara: no suman. Pagos > Pendiente no cambia.
class ResumenActividadPro {
  const ResumenActividadPro({
    required this.presupuestado,
    required this.cobrado,
  });

  factory ResumenActividadPro.de(
    List<TrabajoProAgregado> trabajos,
    PeriodoInicioPro periodo,
    DateTime ahora,
  ) {
    final (desde, hasta) = rangoPeriodoInicioPro(periodo, ahora);
    bool dentro(DateTime f) =>
        (desde == null || !f.isBefore(desde)) &&
        (hasta == null || f.isBefore(hasta));
    final delPeriodo = trabajos.where(
      (t) =>
          t.registro != null &&
          t.columna != ColumnaTableroPro.archivado &&
          dentro(t.registro!.fecha),
    );
    return ResumenActividadPro(
      presupuestado: delPeriodo.fold<double>(
        0,
        (acc, t) => acc + (t.montoDebido ?? 0),
      ),
      cobrado: delPeriodo.fold<double>(0, (acc, t) => acc + t.totalPagado),
    );
  }

  final double presupuestado;
  final double cobrado;
  double get pendiente {
    final p = presupuestado - cobrado;
    return p > 0.009 ? p : 0;
  }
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
  PeriodoInicioPro _periodo = PeriodoInicioPro.esteMes;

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

  Future<void> _elegirPeriodo() async {
    final o = await elegirOpcionFiltro<PeriodoInicioPro>(
      context,
      titulo: 'Periodo',
      actual: _periodo,
      opciones: [
        for (final p in PeriodoInicioPro.values)
          OpcionFiltro(p, nombrePeriodoInicioPro(p)),
      ],
    );
    final elegido = o?.valor;
    if (elegido == null || !mounted) return;
    setState(() => _periodo = elegido);
  }

  @override
  Widget build(BuildContext context) {
    // La foto ocupa toda la cabecera, barra de estado incluida; la tarjeta
    // del resumen empieza dentro de la zona donde la foto ya se funde con el
    // fondo (sin línea de corte).
    final arriba = MediaQuery.paddingOf(context).top;
    final altoCabecera = 250.0 + arriba;
    final inicioTarjeta = 122.0 + arriba;
    // Iconos de la barra de estado en blanco sobre la foto.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Stack(
          children: [
            TrabajosProAgregadosBuilder(
              builder: (context, trabajos, cargando) => ListView(
                controller: _scrollCtrl,
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: altoCabecera,
                        child: const _CabeceraInicioPro(),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          inicioTarjeta,
                          16,
                          0,
                        ),
                        child: _ResumenActividad(
                          resumen: ResumenActividadPro.de(
                            trabajos,
                            _periodo,
                            DateTime.now(),
                          ),
                          periodo: _periodo,
                          onElegirPeriodo: _elegirPeriodo,
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, ReparaSpace.s4, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _MenuAccesos(
                          trabajos: trabajos,
                          cargando: cargando,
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
            ScrollToTopButton(scrollController: _scrollCtrl),
          ],
        ),
      ),
    );
  }
}

/// Si es false, la cabecera de Inicio no lleva foto: degradado azul
/// marino de marca (con el mismo fundido al fondo).
const usarFotoCabeceraInicioPro = true;

/// Cabecera de Inicio como la referencia del CEO (2026-12-23): la foto de
/// una casa a sangre (también bajo la barra de estado), un degradado
/// oscuro arriba para que se lean el título, la campana y los ajustes, y
/// abajo un fundido suave al color de fondo de la pantalla, sin línea.
/// Si la foto no carga, degradado azul marino de marca.
class _CabeceraInicioPro extends StatelessWidget {
  const _CabeceraInicioPro();

  @override
  Widget build(BuildContext context) {
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final c = context.colors;
    final fondo = Theme.of(context).scaffoldBackgroundColor;
    final fondoMarca = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.brandStrong, Color.lerp(c.brandStrong, c.brand, 0.45)!],
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (usarFotoCabeceraInicioPro)
          Image.asset(
            oscuro ? fotoCabeceraInicioProNoche : fotoCabeceraInicioPro,
            fit: BoxFit.cover,
            alignment: Alignment.center,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (context, error, stackTrace) => fondoMarca,
          )
        else
          fondoMarca,
        // Arriba: velo oscuro para el texto blanco (más denso a la
        // izquierda, donde va el título).
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [Color(0x590B1A2B), Color(0x000B1A2B)],
              stops: [0.0, 0.7],
            ),
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x990B1A2B), Color(0x4D0B1A2B), Color(0x000B1A2B)],
              stops: [0.0, 0.3, 0.5],
            ),
          ),
        ),
        // Abajo: fundido suave al fondo de la pantalla.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                fondo.withValues(alpha: 0),
                fondo.withValues(alpha: 0.55),
                fondo.withValues(alpha: 0.9),
                fondo,
              ],
              stops: const [0.42, 0.62, 0.82, 1.0],
            ),
          ),
        ),
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, ReparaSpace.s3, 8, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Modo Profesional',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(color: Colors.white, fontSize: 13),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Repara Pro',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.displayMedium
                            ?.copyWith(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ],
                  ),
                ),
                IconButtonTheme(
                  data: IconButtonThemeData(
                    style: IconButton.styleFrom(foregroundColor: Colors.white),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [BotonNotificacionesPro(), BotonAjustesPro()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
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
  const _ResumenActividad({
    required this.resumen,
    required this.periodo,
    required this.onElegirPeriodo,
  });

  final ResumenActividadPro resumen;
  final PeriodoInicioPro periodo;
  final VoidCallback onElegirPeriodo;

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
                  'Resumen de actividad',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: c.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: ReparaSpace.s2),
              Material(
                color: c.surfaceMuted,
                borderRadius: BorderRadius.circular(ReparaRadius.pill),
                child: InkWell(
                  key: const ValueKey('inicio-pro-periodo'),
                  borderRadius: BorderRadius.circular(ReparaRadius.pill),
                  onTap: onElegirPeriodo,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          nombrePeriodoInicioPro(periodo),
                          maxLines: 1,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: c.ink),
                        ),
                        Icon(Icons.expand_more, size: 18, color: c.ink),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 28, top: 2),
            child: Text(
              etiquetaPeriodoInicioPro(periodo),
              key: const ValueKey('inicio-pro-periodo-etiqueta'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: c.inkMuted),
            ),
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
  const _MenuAccesos({required this.trabajos, required this.cargando});

  final List<TrabajoProAgregado> trabajos;
  final bool cargando;

  @override
  State<_MenuAccesos> createState() => _MenuAccesosState();
}

class _MenuAccesosState extends State<_MenuAccesos> {
  // Una sola suscripción, no una nueva cada vez que cambian los trabajos.
  late final Stream<List<Cita>> _citas = CitaService.streamCitas();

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
      StreamBuilder<List<Cita>>(
        stream: _citas,
        builder: (context, snapshot) => _BotonAcceso(
          key: const ValueKey('inicio-pro-menu-citas'),
          icon: Icons.event_available_outlined,
          titulo: 'Citas',
          subtitulo: snapshot.hasData
              ? subtituloCitasInicioPro(snapshot.data!, DateTime.now())
              : 'Consulta y organiza tus citas',
          onTap: () => abrir(const CitasProScreen()),
        ),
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

/// Reúne lo que de verdad requiere una acción del profesional -- sin
/// duplicar avisos: cada trabajo aparece como mucho una vez, con el motivo
/// más urgente (ver el orden de comprobación abajo). Se ven los 3 primeros
/// y, si hay saldo pendiente, la tarjeta «Pago pendiente» con el total de
/// Pagos > Pendiente. «Ver todo» lleva a Trabajos.
class _NecesitaAtencion extends StatelessWidget {
  const _NecesitaAtencion({required this.trabajos, required this.cargando});

  static const maxTrabajosVisibles = 3;

  final List<TrabajoProAgregado> trabajos;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final avisosTrabajo = <_Aviso>[];
    _Aviso? avisoPago;
    if (!cargando) {
      for (final t in trabajos) {
        final String? motivo;
        final IconData icono;
        if (t.presupuestoEsperandoRespuesta) {
          motivo = 'Presupuesto esperando respuesta del cliente';
          icono = Icons.hourglass_top_outlined;
        } else if (t.columna == ColumnaTableroPro.aprobadoPorEmpezar) {
          motivo = 'Aprobado, todavía sin empezar';
          icono = Icons.build_outlined;
        } else if (t.columna == ColumnaTableroPro.pendienteConfirmacion) {
          motivo = 'Esperando que el propietario confirme el final';
          icono = Icons.fact_check_outlined;
        } else if (t.columna == ColumnaTableroPro.pendienteCobro) {
          final saldo = t.saldoPendiente ?? 0;
          motivo = 'Pendiente de cobro: ${saldo.euros} €';
          icono = Icons.payments_outlined;
        } else {
          motivo = null;
          icono = Icons.circle;
        }
        if (motivo == null) continue;
        avisosTrabajo.add(
          _Aviso(
            icon: icono,
            titulo: t.ref.registroTitulo,
            subtitulo: '${t.ref.casaNombre} · $motivo',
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

      final conSaldo = trabajosConSaldoPro(trabajos);
      if (conSaldo.isNotEmpty) {
        final total = conSaldo.fold<double>(
          0,
          (acc, t) => acc + t.saldoPendiente!,
        );
        // «Desde»: el trabajo con saldo más antiguo (fecha en que se marcó
        // como terminado o, si no, la fecha del trabajo).
        final desde = conSaldo
            .map((t) => t.registro!.fechaFinalizacionPro ?? t.registro!.fecha)
            .reduce((a, b) => a.isBefore(b) ? a : b);
        avisoPago = _Aviso(
          clave: const ValueKey('inicio-pro-aviso-pago'),
          icon: Icons.receipt_long_outlined,
          titulo: 'Pago pendiente',
          subtitulo:
              '${total.euros} € · Desde el '
              '${DateFormat('d MMM y', 'es_ES').format(desde)}',
          onTap: () => Navigator.push<void>(
            context,
            MaterialPageRoute<void>(
              builder: (_) => const PagosProScreen(pendiente: true),
            ),
          ),
        );
      }
    }

    final visibles = [
      ...avisosTrabajo.take(maxTrabajosVisibles),
      ?avisoPago,
    ];
    final total = avisosTrabajo.length + (avisoPago == null ? 0 : 1);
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
