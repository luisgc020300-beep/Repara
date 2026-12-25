// packages/repara_ui/lib/ficha_trabajo/ficha_trabajo_widgets.dart
//
// Ficha común de un trabajo, la misma en Hogar y en Pro (CEO, 2026-12-22:
// «que se vean las dos como la de Hogar»). Antes vivía en Hogar
// (registro_pro/ficha_pro_widgets.dart); la cabecera se generalizó para que
// Pro, que no lee la casa, la use con un fondo neutro.
//
// Piezas visuales de la ficha de un trabajo con profesional
// (rediseño visual aprobado por el CEO, 2026-12-21, sobre su demo): foto de
// la vivienda a todo el ancho con el título del trabajo, hoja crema montada
// encima con Presupuesto / Pagado / Pendiente, control segmentado
// Actividad · Citas · Pagos · Documentos, línea de tiempo de actividad,
// tarjetas de último pago / último documento y el botón fijo «Añadir
// actualización». SOLO presentación: ningún widget de aquí lee ni escribe
// datos por su cuenta -- todo llega ya calculado de _CuerpoConProfesional
// (registro_detail_screen.dart), con las mismas consultas de siempre.
// Colores, radios y tipografía solo de design_tokens.dart.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:intl/intl.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/registro.dart';
import '../app_error.dart';
import '../estado_registro_chip.dart';
import '../ios_list.dart';
import '../referencia_trabajo.dart';
import 'actividad_item.dart';

/// Pestañas de la ficha con profesional, en el orden del control segmentado.
enum PestanaFichaPro { actividad, citas, pagos, documentos }

const _etiquetasPestanas = ['Actividad', 'Citas', 'Pagos', 'Documentos'];
const _iconosPestanas = [
  Icons.show_chart,
  Icons.calendar_today_outlined,
  Icons.payments_outlined,
  Icons.description_outlined,
];

/// Pestaña a la que lleva tocar una fila de «Actividad reciente» (null: se
/// queda en Actividad, donde ya viven presupuesto y cambios de alcance).
PestanaFichaPro? pestanaDeActividad(CategoriaActividad c) => switch (c) {
  CategoriaActividad.cita => PestanaFichaPro.citas,
  CategoriaActividad.pago => PestanaFichaPro.pagos,
  CategoriaActividad.documento => PestanaFichaPro.documentos,
  _ => null,
};

/// Filas que se pueden tocar: las que llevan a otra pestaña y las de
/// presupuesto y cambios de alcance, que llevan a su sección en Actividad.
bool actividadNavegable(CategoriaActividad c) =>
    pestanaDeActividad(c) != null ||
    c == CategoriaActividad.presupuesto ||
    c == CategoriaActividad.cambio;

String _fechaCorta(DateTime f) => DateFormat('d MMM yyyy', 'es_ES').format(f);
String _fechaHora(DateTime f) =>
    DateFormat('d MMM yyyy · HH:mm', 'es_ES').format(f);

BoxDecoration _decoracionTarjeta(BuildContext context) => BoxDecoration(
  color: context.colors.surface,
  borderRadius: BorderRadius.circular(ReparaRadius.md),
  border: Border.all(color: context.colors.border),
);

// ---------------------------------------------------------------------------
// Cabecera con foto
// ---------------------------------------------------------------------------

/// Cabecera de la ficha: una foto a todo el ancho ([fondoAsset]; en Hogar,
/// la de la vivienda de Inicio según el tema) con flecha atrás, [titular]
/// (casa en Hogar), el menú ⋮ ([menu]), la ruta «Elemento · Tipo», el
/// título, el estado mostrado ([estadoRegistroMostrado]), la fecha y la
/// referencia T-xxxx. Sin foto (Pro no lee la casa), un fondo neutro de
/// marca con el mismo layout. Al hacer scroll se queda fijada como la
/// barra azul de siempre, así atrás y el menú nunca desaparecen.
class CabeceraTrabajo extends StatelessWidget {
  const CabeceraTrabajo({
    required this.registro,
    required this.titular,
    required this.menu,
    this.iconoTitular = Icons.home_outlined,
    this.fondoAsset,
    this.onElegirPortada,
    super.key,
  });

  final Registro registro;
  final String titular;
  final IconData iconoTitular;
  final Widget menu;
  final String? fondoAsset;

  /// Solo Hogar (el propietario elige la portada): icono de cámara en la
  /// barra. null en Pro, que solo la ve.
  final VoidCallback? onElegirPortada;

  static const double alturaExpandida = 280;

  static const _sombraTexto = [
    Shadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 1)),
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorBarra =
        Theme.of(context).appBarTheme.backgroundColor ??
        context.colors.brandStrong;
    return SliverAppBar(
      key: const ValueKey('ficha-pro-cabecera'),
      pinned: true,
      expandedHeight: alturaExpandida,
      backgroundColor: colorBarra,
      foregroundColor: Colors.white,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      titleSpacing: 0,
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(iconoTitular, size: 18, color: Colors.white),
          const SizedBox(width: ReparaSpace.s2),
          Flexible(
            child: Text(
              titular,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                shadows: _sombraTexto,
              ),
            ),
          ),
        ],
      ),
      actions: [
        if (onElegirPortada != null)
          IconButton(
            key: const ValueKey('ficha-elegir-portada'),
            tooltip: 'Elegir fotos de portada',
            icon: const Icon(Icons.photo_camera_outlined),
            onPressed: onElegirPortada,
          ),
        menu,
      ],
      flexibleSpace: FlexibleSpaceBar(
        collapseMode: CollapseMode.parallax,
        background: Stack(
          fit: StackFit.expand,
          children: [
            if (registro.fotosCabecera != null)
              PortadaTrabajo(
                key: const ValueKey('ficha-portada'),
                fotos: registro.fotosCabecera!,
                colorFondo: colorBarra,
              )
            else if (fondoAsset != null)
              Image.asset(
                fondoAsset!,
                fit: BoxFit.cover,
                alignment: Alignment.center,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                // Sin el recurso (p. ej. en tests), el azul de marca -- nunca
                // una cabecera rota.
                errorBuilder: (context, error, stackTrace) =>
                    ColoredBox(color: colorBarra),
              )
            else
              // Fondo neutro (Pro): degradado de marca con el icono del tipo
              // de trabajo, sin pedir acceso nuevo a la casa.
              DecoratedBox(
                key: const ValueKey('ficha-cabecera-fondo-neutro'),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [colorBarra, context.colors.brand],
                  ),
                ),
                child: Align(
                  alignment: const Alignment(0.85, -0.2),
                  child: Icon(
                    iconoTipoRegistro(registro.tipo),
                    size: 96,
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
              ),
            // Sombra arriba (hora, atrás, menú) y abajo (título y chip),
            // para que se lean sobre cualquier foto.
            // IgnorePointer: que la portada de dos fotos se pueda deslizar.
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x66000000),
                      Color(0x00000000),
                      Color(0x00000000),
                      Color(0x8C000000),
                    ],
                    stops: [0.0, 0.3, 0.45, 1.0],
                  ),
                ),
              ),
            ),
            Positioned(
              left: ReparaSpace.s5,
              right: ReparaSpace.s5,
              bottom: ReparaRadius.lg + ReparaSpace.s3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${registro.elementoNombre} · ${nombreTipoRegistro(registro.tipo)}'
                        .toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelSmall?.copyWith(
                      color: Colors.white70,
                      shadows: _sombraTexto,
                    ),
                  ),
                  const SizedBox(height: ReparaSpace.s1),
                  Text(
                    registro.titulo,
                    key: const ValueKey('ficha-pro-titulo'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.displayMedium?.copyWith(
                      color: Colors.white,
                      shadows: _sombraTexto,
                    ),
                  ),
                  const SizedBox(height: ReparaSpace.s3),
                  Row(
                    children: [
                      // Fondo de superficie bajo el chip: su fondo de
                      // tinte translúcido no se leería sobre la foto.
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: context.colors.surface,
                          borderRadius: BorderRadius.circular(
                            ReparaRadius.pill,
                          ),
                        ),
                        child: EstadoRegistroChip(
                          estado: estadoRegistroMostrado(registro),
                        ),
                      ),
                      const SizedBox(width: ReparaSpace.s2),
                      Flexible(
                        child: Text(
                          '${_fechaCorta(registro.fecha)} · ${referenciaTrabajo(registro.id)}',
                          key: const ValueKey('ficha-cabecera-fecha'),
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: Colors.white,
                            shadows: _sombraTexto,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            // Arranque redondeado de la hoja crema, que se monta sobre la
            // foto (mismo recurso que la cabecera de Inicio).
            Positioned(
              left: 0,
              right: 0,
              bottom: -1,
              height: ReparaRadius.lg + 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.colors.background,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(ReparaRadius.lg),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Portada elegida por el propietario (CEO, 2026-12-22): una foto, o
/// «Antes» y «Después» deslizando, con una etiqueta pequeña y puntos.
class PortadaTrabajo extends StatefulWidget {
  const PortadaTrabajo({
    required this.fotos,
    required this.colorFondo,
    super.key,
  });

  final FotosCabecera fotos;
  final Color colorFondo;

  /// Seam de solo test: pinta la foto sin red ni caché.
  @visibleForTesting
  static Widget Function(String url)? debugImagen;

  @override
  State<PortadaTrabajo> createState() => _PortadaTrabajoState();
}

class _PortadaTrabajoState extends State<PortadaTrabajo> {
  int _indice = 0;

  List<({String url, String etiqueta})> get _paginas => [
    if (widget.fotos.antes != null)
      (url: widget.fotos.antes!, etiqueta: 'Antes'),
    if (widget.fotos.despues != null)
      (url: widget.fotos.despues!, etiqueta: 'Después'),
  ];

  Widget _foto(String url) =>
      PortadaTrabajo.debugImagen?.call(url) ??
      CachedNetworkImage(
    imageUrl: url,
    fit: BoxFit.cover,
    memCacheWidth: 1200,
    placeholder: (context, url) => ColoredBox(color: widget.colorFondo),
    errorWidget: (context, url, error) => ColoredBox(color: widget.colorFondo),
  );

  @override
  Widget build(BuildContext context) {
    final paginas = _paginas;
    if (paginas.length == 1) return _foto(paginas.first.url);
    final textTheme = Theme.of(context).textTheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        PageView(
          key: const ValueKey('ficha-portada-paginas'),
          onPageChanged: (i) => setState(() => _indice = i),
          children: [for (final p in paginas) _foto(p.url)],
        ),
        // Etiqueta «Antes»/«Después» arriba a la izquierda, bajo la barra.
        Positioned(
          left: ReparaSpace.s5,
          top: kToolbarHeight + MediaQuery.paddingOf(context).top + 4,
          child: IgnorePointer(
            child: Container(
              key: const ValueKey('ficha-portada-etiqueta'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(ReparaRadius.pill),
              ),
              child: Text(
                paginas[_indice].etiqueta,
                style: textTheme.labelSmall?.copyWith(color: context.colors.ink),
              ),
            ),
          ),
        ),
        Positioned(
          right: ReparaSpace.s5,
          top: kToolbarHeight + MediaQuery.paddingOf(context).top + 8,
          child: IgnorePointer(
            child: Row(
              children: [
                for (var i = 0; i < paginas.length; i++)
                  Container(
                    width: 7,
                    height: 7,
                    margin: const EdgeInsets.only(left: 5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == _indice
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.45),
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

// ---------------------------------------------------------------------------
// Presupuesto / Pagado / Pendiente
// ---------------------------------------------------------------------------

/// Mismos cálculos que la antigua _TarjetaEconomica: saldo = presupuesto -
/// pagado (nunca negativo), «Completado» cuando lo pagado cubre el total y
/// barra de progreso mientras no.
class ResumenEconomicoPro extends StatelessWidget {
  const ResumenEconomicoPro({
    required this.presupuesto,
    required this.pagado,
    super.key,
  });

  final double presupuesto;
  final double pagado;

  @override
  Widget build(BuildContext context) {
    final saldo = (presupuesto - pagado).clamp(0, double.infinity).toDouble();
    final completo = pagado >= presupuesto;
    final porcentaje = presupuesto <= 0
        ? 0.0
        : (pagado / presupuesto).clamp(0, 1).toDouble();
    final textTheme = Theme.of(context).textTheme;

    TextStyle importe({Color? color}) => ReparaText.amount(
      context,
    ).copyWith(fontSize: 16, fontWeight: FontWeight.w700, color: color);

    Widget columna({
      required IconData icono,
      required Color colorIcono,
      required String etiqueta,
      required Widget valor,
    }) => Expanded(
      child: Column(
        children: [
          Icon(icono, size: 20, color: colorIcono),
          const SizedBox(height: ReparaSpace.s1),
          Text(
            etiqueta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 2),
          valor,
        ],
      ),
    );

    Widget divisor() =>
        Container(width: 1, height: 44, color: context.colors.border);

    return Container(
      key: const ValueKey('ficha-pro-resumen-economico'),
      padding: const EdgeInsets.fromLTRB(
        ReparaSpace.s2,
        ReparaSpace.s3,
        ReparaSpace.s2,
        ReparaSpace.s3,
      ),
      decoration: _decoracionTarjeta(context),
      child: Column(
        children: [
          Row(
            children: [
              columna(
                icono: Icons.receipt_long_outlined,
                colorIcono: context.colors.brand,
                etiqueta: 'Presupuesto',
                valor: ReparaText.amountFit(
                  '${presupuesto.euros} €',
                  style: importe(),
                  alignment: Alignment.center,
                ),
              ),
              divisor(),
              columna(
                icono: Icons.check_circle_outline,
                colorIcono: context.colors.success,
                etiqueta: 'Pagado',
                valor: ReparaText.amountFit(
                  '${pagado.euros} €',
                  style: importe(color: context.colors.successText),
                  alignment: Alignment.center,
                ),
              ),
              divisor(),
              completo
                  ? columna(
                      icono: Icons.task_alt,
                      colorIcono: context.colors.success,
                      etiqueta: 'Estado',
                      valor: ReparaText.amountFit(
                        'Completado',
                        style: importe(color: context.colors.successText),
                        alignment: Alignment.center,
                      ),
                    )
                  : columna(
                      icono: Icons.hourglass_empty_outlined,
                      colorIcono: context.colors.inkMuted,
                      etiqueta: 'Pendiente',
                      valor: ReparaText.amountFit(
                        '${saldo.euros} €',
                        style: importe(),
                        alignment: Alignment.center,
                      ),
                    ),
            ],
          ),
          if (!completo) ...[
            const SizedBox(height: ReparaSpace.s3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(ReparaRadius.pill),
                child: LinearProgressIndicator(
                  value: porcentaje,
                  minHeight: 4,
                  backgroundColor: context.colors.surfaceSunken,
                  color: context.colors.success,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Control segmentado
// ---------------------------------------------------------------------------

class SegmentadoFichaPro extends StatelessWidget {
  const SegmentadoFichaPro({
    required this.seleccionada,
    required this.onCambiar,
    super.key,
  });

  final PestanaFichaPro seleccionada;
  final ValueChanged<PestanaFichaPro> onCambiar;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('ficha-pro-segmentado'),
      padding: const EdgeInsets.all(ReparaSpace.s1),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(ReparaRadius.pill),
        border: Border.all(color: context.colors.border),
      ),
      child: Row(
        children: [
          for (final p in PestanaFichaPro.values)
            Expanded(
              child: _Segmento(
                key: ValueKey('segmento-${p.name}'),
                etiqueta: _etiquetasPestanas[p.index],
                icono: _iconosPestanas[p.index],
                seleccionado: p == seleccionada,
                onTap: () => onCambiar(p),
              ),
            ),
        ],
      ),
    );
  }
}

class _Segmento extends StatelessWidget {
  const _Segmento({
    required this.etiqueta,
    required this.icono,
    required this.seleccionado,
    required this.onTap,
    super.key,
  });

  final String etiqueta;
  final IconData icono;
  final bool seleccionado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = seleccionado ? context.colors.brandOn : context.colors.ink;
    return Semantics(
      button: true,
      selected: seleccionado,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(
              vertical: 9,
              horizontal: ReparaSpace.s1,
            ),
            decoration: BoxDecoration(
              color: seleccionado
                  ? context.colors.brandStrong
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(ReparaRadius.pill),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icono, size: 15, color: color),
                  const SizedBox(width: 5),
                  Text(
                    etiqueta,
                    style: TextStyle(
                      fontFamily: ReparaText.fontFamily,
                      fontSize: 13,
                      fontWeight: seleccionado
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: color,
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

// ---------------------------------------------------------------------------
// Actividad reciente
// ---------------------------------------------------------------------------

(Color, Color) _coloresTono(BuildContext context, TonoActividad tono) =>
    switch (tono) {
      TonoActividad.exito => (
        context.colors.successText,
        context.colors.success.withValues(alpha: 0.12),
      ),
      TonoActividad.aviso => (
        context.colors.warningText,
        context.colors.warning.withValues(alpha: 0.14),
      ),
      TonoActividad.error => (
        context.colors.errorText,
        context.colors.error.withValues(alpha: 0.10),
      ),
      TonoActividad.info => (context.colors.brand, context.colors.brandTint),
      TonoActividad.neutro => (
        context.colors.inkMuted,
        context.colors.surfaceMuted,
      ),
    };

/// Cabecera de sección con enlace a la derecha («Ver todo →»...).
class _CabeceraSeccion extends StatelessWidget {
  const _CabeceraSeccion({required this.titulo, this.enlace, this.onEnlace});

  final String titulo;
  final String? enlace;
  final VoidCallback? onEnlace;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            titulo,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        if (enlace != null && onEnlace != null)
          TextButton(onPressed: onEnlace, child: Text(enlace!)),
      ],
    );
  }
}

/// «Actividad reciente»: las [maximo] filas más recientes del historial
/// en línea de tiempo; «Ver todo →» abre el historial completo de siempre.
class ActividadRecientePro extends StatelessWidget {
  const ActividadRecientePro({
    required this.items,
    required this.onVerTodo,
    required this.onTapItem,
    this.cargando = false,
    this.maximo = 3,
    this.mostrarVerTodo = true,
    super.key,
  });

  final List<ActividadItem> items;
  final VoidCallback onVerTodo;
  final ValueChanged<ActividadItem> onTapItem;
  final bool cargando;
  final int maximo;

  /// false en la propia pantalla del historial completo.
  final bool mostrarVerTodo;

  @override
  Widget build(BuildContext context) {
    final visibles = items.take(maximo).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CabeceraSeccion(
          titulo: 'Actividad reciente',
          enlace: mostrarVerTodo ? 'Ver todo →' : null,
          onEnlace: mostrarVerTodo ? onVerTodo : null,
        ),
        const SizedBox(height: ReparaSpace.s1),
        if (visibles.isEmpty)
          cargando
              ? const SizedBox(height: 48)
              : const EmptyHint(
                  message: 'Sin actividad registrada todavía.',
                  icon: Icons.show_chart,
                )
        else
          Container(
            padding: const EdgeInsets.fromLTRB(
              ReparaSpace.s3,
              ReparaSpace.s4,
              ReparaSpace.s3,
              ReparaSpace.s4,
            ),
            decoration: _decoracionTarjeta(context),
            child: Column(
              children: [
                for (var i = 0; i < visibles.length; i++)
                  _FilaActividad(
                    item: visibles[i],
                    esUltima: i == visibles.length - 1,
                    onTap: actividadNavegable(visibles[i].categoria)
                        ? () => onTapItem(visibles[i])
                        : null,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _FilaActividad extends StatelessWidget {
  const _FilaActividad({
    required this.item,
    required this.esUltima,
    this.onTap,
  });

  final ActividadItem item;
  final bool esUltima;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final detalles = <String>[
      if (item.importe != null) '${item.importe!.euros} €',
      if (item.fecha != null) _fechaHora(item.fecha!),
    ];
    final fila = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 36,
            child: Column(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: context.colors.brandTint,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(item.icono, size: 18, color: context.colors.brand),
                ),
                if (!esUltima)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: context.colors.border,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: ReparaSpace.s3),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: esUltima ? 0 : ReparaSpace.s4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.titulo, style: textTheme.titleMedium),
                        if (item.subtitulo != null &&
                            item.subtitulo!.isNotEmpty)
                          Text(
                            item.subtitulo!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyLarge?.copyWith(
                              color: context.colors.inkMuted,
                              fontSize: 13.5,
                            ),
                          ),
                        if (detalles.isNotEmpty)
                          Text(detalles.join(' · '), style: textTheme.bodySmall),
                      ],
                    ),
                  ),
                  if (item.chip != null) ...[
                    const SizedBox(width: ReparaSpace.s2),
                    ChipActividad(texto: item.chip!, tono: item.tono),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return fila;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ReparaRadius.sm),
      child: fila,
    );
  }
}

class ChipActividad extends StatelessWidget {
  const ChipActividad({required this.texto, required this.tono, super.key});

  final String texto;
  final TonoActividad tono;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = _coloresTono(context, tono);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(ReparaRadius.pill),
      ),
      child: Text(
        texto,
        style: TextStyle(
          fontFamily: ReparaText.fontFamily,
          color: fg,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tarjetas de último pago / último documento / fotos
// ---------------------------------------------------------------------------

class _EnlaceTarjeta extends StatelessWidget {
  const _EnlaceTarjeta({required this.texto, required this.onPressed});

  final String texto;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(texto),
          const Icon(Icons.chevron_right, size: 18),
        ],
      ),
    );
  }
}

Widget _iconoCircular(BuildContext context, IconData icono, {Color? fondo}) =>
    Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: fondo ?? context.colors.brandTint,
        shape: BoxShape.circle,
      ),
      child: Icon(icono, size: 20, color: context.colors.brand),
    );

/// «Último pago» con «Ver pagos» -- [pago] es el primero de la lista que ya
/// alimenta el resumen económico (ordenada por fecha, del más reciente).
class TarjetaUltimoPagoPro extends StatelessWidget {
  const TarjetaUltimoPagoPro({
    required this.pago,
    required this.onVerPagos,
    super.key,
  });

  final Pago pago;
  final VoidCallback onVerPagos;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey('ficha-pro-ultimo-pago'),
      padding: const EdgeInsets.fromLTRB(
        ReparaSpace.s3,
        ReparaSpace.s3,
        ReparaSpace.s1,
        ReparaSpace.s3,
      ),
      decoration: BoxDecoration(
        color: context.colors.brandTint,
        borderRadius: BorderRadius.circular(ReparaRadius.md),
      ),
      child: Row(
        children: [
          _iconoCircular(
            context,
            Icons.credit_card_outlined,
            fondo: context.colors.surface,
          ),
          const SizedBox(width: ReparaSpace.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Último pago', style: textTheme.titleMedium),
                Text(
                  '${_fechaCorta(pago.fecha)} · ${pago.importe.euros} €',
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          ),
          _EnlaceTarjeta(texto: 'Ver pagos', onPressed: onVerPagos),
        ],
      ),
    );
  }
}

/// Último documento del trabajo con «Ver documento» (abre la misma ficha
/// del documento que la pestaña Documentos).
class TarjetaUltimoDocumentoPro extends StatelessWidget {
  const TarjetaUltimoDocumentoPro({
    required this.documento,
    required this.onVer,
    super.key,
  });

  final Documento documento;
  final VoidCallback onVer;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final fecha = documento.fecha ?? documento.createdAt;
    final detalles = <String>[
      if (fecha != null) _fechaCorta(fecha),
      if (documento.importe != null) '${documento.importe!.euros} €',
    ];
    final esPdf = documento.nombreArchivo.toLowerCase().endsWith('.pdf');
    return Container(
      key: const ValueKey('ficha-pro-ultimo-documento'),
      padding: const EdgeInsets.fromLTRB(
        ReparaSpace.s3,
        ReparaSpace.s3,
        ReparaSpace.s1,
        ReparaSpace.s3,
      ),
      decoration: _decoracionTarjeta(context),
      child: Row(
        children: [
          _iconoCircular(
            context,
            esPdf
                ? Icons.picture_as_pdf_outlined
                : Icons.insert_drive_file_outlined,
          ),
          const SizedBox(width: ReparaSpace.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tituloVisibleDocumento(documento),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleMedium,
                ),
                if (detalles.isNotEmpty)
                  Text(detalles.join(' · '), style: textTheme.bodySmall),
              ],
            ),
          ),
          _EnlaceTarjeta(texto: 'Ver documento', onPressed: onVer),
        ],
      ),
    );
  }
}

/// Fotos del trabajo -- antes vivían en la miniatura de la cabecera; con la
/// foto de la vivienda arriba, se ven (ampliar/borrar) y se añaden aquí.
class TarjetaFotosTrabajoPro extends StatelessWidget {
  const TarjetaFotosTrabajoPro({
    required this.fotos,
    required this.onAbrir,
    required this.onAnadir,
    super.key,
  });

  final List<String> fotos;
  final ValueChanged<int> onAbrir;
  final VoidCallback onAnadir;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('ficha-pro-fotos'),
      padding: const EdgeInsets.fromLTRB(
        ReparaSpace.s3,
        ReparaSpace.s1,
        ReparaSpace.s1,
        ReparaSpace.s3,
      ),
      decoration: _decoracionTarjeta(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Fotos del trabajo',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TextButton.icon(
                onPressed: onAnadir,
                icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                label: const Text('Añadir'),
              ),
            ],
          ),
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: fotos.length,
              separatorBuilder: (_, _) => const SizedBox(width: ReparaSpace.s2),
              itemBuilder: (context, i) => GestureDetector(
                onTap: () => onAbrir(i),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(ReparaRadius.xs),
                  child: CachedNetworkImage(
                    imageUrl: fotos[i],
                    width: 64,
                    height: 64,
                    fit: BoxFit.cover,
                    memCacheWidth: 200,
                    placeholder: (context, url) => Container(
                      width: 64,
                      height: 64,
                      color: context.colors.surfaceMuted,
                    ),
                    errorWidget: (context, url, error) => Container(
                      width: 64,
                      height: 64,
                      color: context.colors.surfaceMuted,
                      child: Icon(
                        Icons.broken_image_outlined,
                        size: 20,
                        color: context.colors.inkFaint,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Botón fijo «Añadir pago, documento o foto» y su hoja de acciones
// ---------------------------------------------------------------------------

class BotonAnadirActualizacion extends StatelessWidget {
  const BotonAnadirActualizacion({
    required this.onPressed,
    this.texto = textoBotonAnadirFicha,
    super.key,
  });

  final VoidCallback onPressed;

  /// Hogar: «Añadir pago, documento o foto»; Pro: [textoBotonAnadirFichaPro].
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.colors.background,
      padding: const EdgeInsets.fromLTRB(
        ReparaSpace.s5,
        ReparaSpace.s2,
        ReparaSpace.s5,
        ReparaSpace.s2,
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const ValueKey('ficha-pro-anadir-actualizacion'),
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: context.colors.brandStrong,
              foregroundColor: context.colors.brandOn,
              minimumSize: const Size.fromHeight(52),
              shape: const StadiumBorder(),
            ),
            icon: const Icon(Icons.add, size: 20),
            // Nombra lo que se puede añadir (diseño 2026-12-22): «Añadir
            // actualización» no decía qué hacía. Puede ocupar dos líneas.
            label: Text(texto, textAlign: TextAlign.center),
          ),
        ),
      ),
    );
  }
}

const textoBotonAnadirFicha = 'Añadir pago, documento o foto';
const textoBotonAnadirFichaPro = 'Añadir presupuesto, cita o foto';
const textoHojaAnadir = '¿Qué quieres añadir?';

class AccionAnadir {
  const AccionAnadir({
    required this.icono,
    required this.titulo,
    required this.onTap,
    this.subtitulo,
  });

  final IconData icono;
  final String titulo;
  final String? subtitulo;
  final VoidCallback onTap;
}

/// Hoja con las acciones de añadir que ya existían en la ficha (no inventa
/// ninguna): cierra la hoja y lanza la acción con el contexto de la ficha.
Future<void> mostrarHojaAnadirActualizacion(
  BuildContext context, {
  required List<AccionAnadir> acciones,
  String? nota,
}) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          ReparaSpace.s4,
          ReparaSpace.s2,
          ReparaSpace.s4,
          ReparaSpace.s4,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: ReparaSpace.s3),
              child: Text(
                textoHojaAnadir,
                style: Theme.of(ctx).textTheme.headlineSmall,
              ),
            ),
            IosSection(
              rows: [
                for (final a in acciones)
                  IosRow(
                    icon: a.icono,
                    iconColor: ctx.colors.brand,
                    title: a.titulo,
                    subtitle: a.subtitulo,
                    onTap: () {
                      Navigator.pop(ctx);
                      a.onTap();
                    },
                  ),
              ],
            ),
            if (nota != null)
              Padding(
                padding: const EdgeInsets.only(top: ReparaSpace.s3),
                child: Text(
                  nota,
                  style: Theme.of(
                    ctx,
                  ).textTheme.bodySmall?.copyWith(color: ctx.colors.ink),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
