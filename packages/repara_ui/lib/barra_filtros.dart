// packages/repara_ui/lib/barra_filtros.dart
//
// Barra de filtros común de las listas de Repara Pro (rediseño pedido por
// el CEO tras probar en iPhone, 2026-12-22): botones a ancho completo en
// rejilla de 2 columnas, con icono, nombre y -- si hay valor elegido -- el
// valor debajo en pequeño (nunca una pastilla oscura con el texto
// invisible). Debajo, «Filtros avanzados» despliega un panel tarjeta con
// estado, importe, fechas y método de pago, y «Limpiar filtros» los quita.
//
// Solo tokens del sistema de diseño (context.colors, ReparaSpace,
// ReparaRadius): nada de colores sueltos. Contraste: texto ink/inkMuted
// sobre surface y, si el filtro está activo, ink sobre brandTint con borde
// brand (cumple AA en claro y oscuro).
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/design_tokens.dart';

import 'filtros_lista.dart';

/// Un botón de filtro de la rejilla.
class BotonFiltro extends StatelessWidget {
  const BotonFiltro({
    required this.icono,
    required this.etiqueta,
    required this.onTap,
    this.valor,
    super.key,
  });

  final IconData icono;
  final String etiqueta;

  /// Valor elegido (null = sin filtrar).
  final String? valor;
  final VoidCallback onTap;

  bool get activo => valor != null;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final texto = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: activo ? '$etiqueta: $valor' : etiqueta,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: activo ? c.brandTint : c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ReparaRadius.md),
          side: BorderSide(color: activo ? c.brand : c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ReparaSpace.s3,
                vertical: ReparaSpace.s2,
              ),
              child: Row(
                children: [
                  Icon(icono, size: 20, color: activo ? c.brand : c.inkMuted),
                  const SizedBox(width: ReparaSpace.s2),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          etiqueta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: texto.bodyMedium?.copyWith(
                            color: c.ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (activo)
                          Text(
                            valor!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: texto.bodySmall?.copyWith(color: c.ink),
                          ),
                      ],
                    ),
                  ),
                  Icon(Icons.expand_more, size: 20, color: c.inkMuted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Filtros avanzados elegidos. Todo opcional: null = sin filtrar.
@immutable
class FiltrosAvanzados {
  const FiltrosAvanzados({
    this.estado,
    this.importeMin,
    this.importeMax,
    this.desde,
    this.hasta,
    this.metodo,
  });

  static const vacio = FiltrosAvanzados();

  /// Clave de la opción de estado elegida (null = todos).
  final String? estado;
  final double? importeMin;
  final double? importeMax;
  final DateTime? desde;

  /// Incluido: cuenta todo ese día.
  final DateTime? hasta;

  /// Clave del método de pago elegido (null = todos).
  final String? metodo;

  bool get vacios =>
      estado == null &&
      importeMin == null &&
      importeMax == null &&
      desde == null &&
      hasta == null &&
      metodo == null;

  /// Un importe desconocido no pasa si hay límite de importe.
  bool aceptaImporte(double? importe) {
    if (importeMin == null && importeMax == null) return true;
    if (importe == null) return false;
    if (importeMin != null && importe < importeMin! - 0.001) return false;
    if (importeMax != null && importe > importeMax! + 0.001) return false;
    return true;
  }

  /// Una fecha desconocida no pasa si hay límite de fecha.
  bool aceptaFecha(DateTime? fecha) {
    if (desde == null && hasta == null) return true;
    if (fecha == null) return false;
    if (desde != null &&
        fecha.isBefore(DateTime(desde!.year, desde!.month, desde!.day))) {
      return false;
    }
    if (hasta != null &&
        !fecha.isBefore(DateTime(hasta!.year, hasta!.month, hasta!.day + 1))) {
      return false;
    }
    return true;
  }

  /// Cuántos filtros avanzados hay puestos (para el botón).
  int get cuantos => [
    estado,
    importeMin ?? importeMax,
    desde ?? hasta,
    metodo,
  ].where((v) => v != null).length;

  @override
  bool operator ==(Object other) =>
      other is FiltrosAvanzados &&
      other.estado == estado &&
      other.importeMin == importeMin &&
      other.importeMax == importeMax &&
      other.desde == desde &&
      other.hasta == hasta &&
      other.metodo == metodo;

  @override
  int get hashCode =>
      Object.hash(estado, importeMin, importeMax, desde, hasta, metodo);
}

/// Qué ofrece el panel avanzado de una pantalla. Solo lo que tiene dato
/// real en el modelo: una pantalla sin método de pago no lo muestra.
class ConfigFiltrosAvanzados {
  const ConfigFiltrosAvanzados({
    this.estados,
    this.conImporte = false,
    this.conFechas = false,
    this.metodos,
    this.etiquetaFechas = 'Fecha',
  });

  /// Opciones de estado (sin «Todos», que se añade solo).
  final List<OpcionFiltro<String>>? estados;
  final bool conImporte;
  final bool conFechas;
  final List<OpcionFiltro<String>>? metodos;
  final String etiquetaFechas;

  bool get algo =>
      (estados?.isNotEmpty ?? false) ||
      conImporte ||
      conFechas ||
      (metodos?.isNotEmpty ?? false);
}

/// Rejilla de filtros + «Filtros avanzados» + «Limpiar filtros», con el
/// panel avanzado debajo cuando está abierto.
class BarraFiltros extends StatefulWidget {
  const BarraFiltros({
    required this.filtros,
    required this.hayFiltros,
    required this.onLimpiar,
    this.avanzados = const ConfigFiltrosAvanzados(),
    this.valorAvanzados = FiltrosAvanzados.vacio,
    this.onAvanzados,
    this.textoLimpiar = 'Limpiar filtros',
    this.claveLimpiar,
    super.key,
  });

  final List<BotonFiltro> filtros;

  /// true si hay algún filtro puesto (habilita «Limpiar filtros»).
  final bool hayFiltros;
  final VoidCallback onLimpiar;
  final ConfigFiltrosAvanzados avanzados;
  final FiltrosAvanzados valorAvanzados;
  final ValueChanged<FiltrosAvanzados>? onAvanzados;
  final String textoLimpiar;
  final Key? claveLimpiar;

  @override
  State<BarraFiltros> createState() => _BarraFiltrosState();
}

class _BarraFiltrosState extends State<BarraFiltros> {
  bool _abierto = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hayAvanzados = widget.avanzados.algo && widget.onAvanzados != null;
    final cuantos = widget.valorAvanzados.cuantos;
    // Con el texto muy grande, una columna.
    final unaColumna = MediaQuery.textScalerOf(context).scale(10) > 15;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final ancho = unaColumna
                ? constraints.maxWidth
                : (constraints.maxWidth - ReparaSpace.s2) / 2;
            return Wrap(
              spacing: ReparaSpace.s2,
              runSpacing: ReparaSpace.s2,
              children: [
                for (final f in widget.filtros)
                  SizedBox(width: ancho, child: f),
              ],
            );
          },
        ),
        const SizedBox(height: ReparaSpace.s1),
        // Wrap y no Row: con el texto grande en un móvil de 375 pt
        // «Filtros avanzados» y «Limpiar» no caben en una línea y la Row se
        // desbordaba (CI 2026-12-24); así el segundo baja a otra línea.
        Wrap(
          alignment: hayAvanzados
              ? WrapAlignment.spaceBetween
              : WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (hayAvanzados)
              TextButton.icon(
                key: const ValueKey('filtros-avanzados'),
                onPressed: () => setState(() => _abierto = !_abierto),
                style: TextButton.styleFrom(foregroundColor: c.ink),
                icon: const Icon(Icons.tune, size: 18),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        cuantos == 0
                            ? 'Filtros avanzados'
                            : 'Filtros avanzados ($cuantos)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(
                      _abierto ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                    ),
                  ],
                ),
              ),
            TextButton.icon(
              key: widget.claveLimpiar ?? const ValueKey('filtros-limpiar'),
              onPressed: widget.hayFiltros
                  ? () {
                      setState(() => _abierto = false);
                      widget.onLimpiar();
                    }
                  : null,
              style: TextButton.styleFrom(foregroundColor: c.brand),
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(
                widget.textoLimpiar,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        if (hayAvanzados && _abierto)
          PanelFiltrosAvanzados(
            key: const ValueKey('panel-filtros-avanzados'),
            config: widget.avanzados,
            inicial: widget.valorAvanzados,
            onCerrar: () => setState(() => _abierto = false),
            onAplicar: (f) {
              setState(() => _abierto = false);
              widget.onAvanzados!(f);
            },
          ),
      ],
    );
  }
}

/// «1.234,50» o «1234.5» → 1234.5. Con coma, el punto es de miles.
@visibleForTesting
double? leerImporteFiltro(String texto) {
  var limpio = texto.trim().replaceAll('€', '').replaceAll(' ', '');
  if (limpio.isEmpty) return null;
  if (limpio.contains(',')) {
    limpio = limpio.replaceAll('.', '').replaceAll(',', '.');
  }
  return double.tryParse(limpio);
}

String _textoImporte(double? v) =>
    v == null ? '' : v.toStringAsFixed(2).replaceAll('.', ',');

/// Panel tarjeta «Filtros avanzados». Trabaja con una copia: solo cambia
/// la lista al pulsar «Aplicar filtros».
class PanelFiltrosAvanzados extends StatefulWidget {
  const PanelFiltrosAvanzados({
    required this.config,
    required this.inicial,
    required this.onAplicar,
    required this.onCerrar,
    super.key,
  });

  final ConfigFiltrosAvanzados config;
  final FiltrosAvanzados inicial;
  final ValueChanged<FiltrosAvanzados> onAplicar;
  final VoidCallback onCerrar;

  @override
  State<PanelFiltrosAvanzados> createState() => _PanelFiltrosAvanzadosState();
}

class _PanelFiltrosAvanzadosState extends State<PanelFiltrosAvanzados> {
  static const _todos = '__todos__';
  late String _estado = widget.inicial.estado ?? _todos;
  late final _minCtrl = TextEditingController(
    text: _textoImporte(widget.inicial.importeMin),
  );
  late final _maxCtrl = TextEditingController(
    text: _textoImporte(widget.inicial.importeMax),
  );
  late DateTime? _desde = widget.inicial.desde;
  late DateTime? _hasta = widget.inicial.hasta;
  late String? _metodo = widget.inicial.metodo;

  @override
  void dispose() {
    _minCtrl.dispose();
    _maxCtrl.dispose();
    super.dispose();
  }

  Future<void> _elegirFecha({required bool desde}) async {
    final actual = desde ? _desde : _hasta;
    final elegida = await showDatePicker(
      context: context,
      initialDate: actual ?? DateTime.now(),
      firstDate: DateTime(2015),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (elegida == null) return;
    setState(() {
      if (desde) {
        _desde = elegida;
      } else {
        _hasta = elegida;
      }
    });
  }

  void _aplicar() {
    widget.onAplicar(
      FiltrosAvanzados(
        estado: _estado == _todos ? null : _estado,
        importeMin: widget.config.conImporte ? leerImporteFiltro(_minCtrl.text) : null,
        importeMax: widget.config.conImporte ? leerImporteFiltro(_maxCtrl.text) : null,
        desde: widget.config.conFechas ? _desde : null,
        hasta: widget.config.conFechas ? _hasta : null,
        metodo: _metodo,
      ),
    );
  }

  Widget _campoFecha(String etiqueta, DateTime? valor, {required bool desde}) {
    final c = context.colors;
    return Material(
      color: c.surfaceMuted,
      borderRadius: BorderRadius.circular(ReparaRadius.sm),
      child: InkWell(
        key: ValueKey(desde ? 'filtro-fecha-desde' : 'filtro-fecha-hasta'),
        borderRadius: BorderRadius.circular(ReparaRadius.sm),
        onTap: () => _elegirFecha(desde: desde),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ReparaSpace.s3,
            vertical: ReparaSpace.s3,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  valor == null
                      ? etiqueta
                      : DateFormat('d MMM yyyy', 'es_ES').format(valor),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: valor == null ? c.inkMuted : c.ink,
                  ),
                ),
              ),
              if (valor != null)
                InkWell(
                  onTap: () => setState(() {
                    if (desde) {
                      _desde = null;
                    } else {
                      _hasta = null;
                    }
                  }),
                  child: Icon(Icons.close, size: 18, color: c.inkMuted),
                )
              else
                Icon(Icons.calendar_today_outlined, size: 18, color: c.inkMuted),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final texto = Theme.of(context).textTheme;
    final config = widget.config;
    final estados = config.estados;
    final metodos = config.metodos;
    Widget etiqueta(String t) => Padding(
      padding: const EdgeInsets.only(
        top: ReparaSpace.s3,
        bottom: ReparaSpace.s1,
      ),
      child: Text(t, style: texto.labelLarge?.copyWith(color: c.ink)),
    );
    return Card(
      margin: const EdgeInsets.only(top: ReparaSpace.s2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ReparaRadius.md),
        side: BorderSide(color: c.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(ReparaSpace.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Filtros avanzados',
                    style: texto.titleMedium?.copyWith(color: c.ink),
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: widget.onCerrar,
                  icon: Icon(Icons.close, color: c.inkMuted),
                ),
              ],
            ),
            if (estados != null && estados.isNotEmpty) ...[
              etiqueta('Estado'),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  const ButtonSegment(value: _todos, label: Text('Todos')),
                  for (final e in estados)
                    ButtonSegment(value: e.valor!, label: Text(e.texto)),
                ],
                selected: {_estado},
                onSelectionChanged: (s) => setState(() => _estado = s.first),
              ),
            ],
            if (config.conImporte) ...[
              etiqueta('Importe'),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('filtro-importe-min'),
                      controller: _minCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'Mínimo',
                        suffixText: '€',
                      ),
                    ),
                  ),
                  const SizedBox(width: ReparaSpace.s2),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('filtro-importe-max'),
                      controller: _maxCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'Máximo',
                        suffixText: '€',
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (config.conFechas) ...[
              etiqueta(config.etiquetaFechas),
              Row(
                children: [
                  Expanded(child: _campoFecha('Desde', _desde, desde: true)),
                  const SizedBox(width: ReparaSpace.s2),
                  Expanded(child: _campoFecha('Hasta', _hasta, desde: false)),
                ],
              ),
            ],
            if (metodos != null && metodos.isNotEmpty) ...[
              etiqueta('Método de pago'),
              DropdownButtonFormField<String?>(
                key: const ValueKey('filtro-metodo'),
                initialValue: _metodo,
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Todos'),
                  ),
                  for (final m in metodos)
                    DropdownMenuItem<String?>(
                      value: m.valor,
                      child: Text(m.texto),
                    ),
                ],
                onChanged: (v) => setState(() => _metodo = v),
              ),
            ],
            const SizedBox(height: ReparaSpace.s4),
            FilledButton(
              key: const ValueKey('filtros-aplicar'),
              onPressed: _aplicar,
              style: FilledButton.styleFrom(
                backgroundColor: c.brandStrong,
                foregroundColor: c.brandOn,
                minimumSize: const Size.fromHeight(48),
              ),
              child: const Text('Aplicar filtros'),
            ),
          ],
        ),
      ),
    );
  }
}
