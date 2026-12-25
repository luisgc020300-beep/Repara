// apps/repara_pro/lib/screens/control_economico_pro_tab.dart
//
// Control económico (ampliación funcional REPARA Pro, Fase 2 -- CEO,
// noviembre 2026): visión económica agregada de toda la actividad del
// profesional. NO es contabilidad fiscal ni sustituye a un programa de
// facturación -- solo responde "cuánto he acordado cobrar, cuánto he
// cobrado de verdad y cuánto me queda pendiente", separando con cuidado
// los conceptos (presupuestado ≠ acordado ≠ cobrado, un cambio de alcance
// aprobado no es un ingreso, un pago nunca se cuenta dos veces).
//
// Fórmula verificada línea a línea contra functions/index.js antes de
// construir esta pantalla (ver el plan de esta fase): registro.presupuesto
// YA incluye el presupuesto aceptado + los cambios de alcance aprobados
// (el servidor los suma con FieldValue.increment) -- por eso
// TrabajoProAgregado.montoDebido es la única fuente de "importe acordado",
// y cambiosAprobados/importePresupuestado aquí son solo para MOSTRAR el
// desglose, nunca para recalcular cuánto se debe.
//
// Recortada a totales y gráficas (diseño Pro/Hogar homogéneo, CEO
// 2026-12-22): las listas de «Trabajos con saldo pendiente» y de
// «Presupuestos» viven ahora en sus pantallas (Pagos > Pendiente y
// Presupuestos, desde Inicio), para que cada lista esté en un solo sitio y
// no haya dos totales con filtros distintos que no cuadren. Las tarjetas de
// cobrado y pendiente llevan a Pagos.
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/barra_filtros.dart';
import 'package:repara_ui/filtros_lista.dart';
import '../widgets/boton_ajustes_pro.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/scroll_to_top_button.dart';
import 'pagos_pro_screen.dart';
import 'trabajo_pro_agregado.dart';

enum _Periodo { esteMes, mesAnterior, ultimosTresMeses, esteAnio, todo }

String _nombrePeriodo(_Periodo p) => switch (p) {
  _Periodo.esteMes => 'Este mes',
  _Periodo.mesAnterior => 'Mes anterior',
  _Periodo.ultimosTresMeses => 'Últimos 3 meses',
  _Periodo.esteAnio => 'Este año',
  _Periodo.todo => 'Todo',
};

/// Rango [desde, hasta) del período -- null en cualquiera de los dos
/// extremos significa "sin límite" (caso de "Todo").
(DateTime?, DateTime?) _rangoPeriodo(_Periodo p, DateTime ahora) {
  final inicioMes = DateTime(ahora.year, ahora.month);
  return switch (p) {
    _Periodo.esteMes => (inicioMes, DateTime(ahora.year, ahora.month + 1)),
    _Periodo.mesAnterior => (DateTime(ahora.year, ahora.month - 1), inicioMes),
    _Periodo.ultimosTresMeses => (
      DateTime(ahora.year, ahora.month - 2),
      DateTime(ahora.year, ahora.month + 1),
    ),
    _Periodo.esteAnio => (DateTime(ahora.year), DateTime(ahora.year + 1)),
    _Periodo.todo => (null, null),
  };
}

class ControlEconomicoProTab extends StatefulWidget {
  const ControlEconomicoProTab({super.key});

  @override
  State<ControlEconomicoProTab> createState() => _ControlEconomicoProTabState();
}

class _ControlEconomicoProTabState extends State<ControlEconomicoProTab> {
  _Periodo _periodo = _Periodo.esteMes;
  final _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _abrirPagos(BuildContext context, {bool pendiente = false}) =>
      Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => PagosProScreen(pendiente: pendiente),
        ),
      );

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
              'Económico',
              style: Theme.of(context).textTheme.displayMedium?.copyWith(
                fontSize: 26,
                color: Colors.white,
              ),
            ),
          ],
        ),
        actions: const [BotonAjustesPro()],
      ),
      body: Stack(
        children: [
          TrabajosProAgregadosBuilder(
            builder: (context, trabajos, cargando) {
              if (cargando) {
                return const Center(child: CircularProgressIndicator());
              }
              final activos = trabajos
                  .where(
                    (t) =>
                        t.columna != ColumnaTableroPro.archivado &&
                        t.registro != null,
                  )
                  .toList();
              final ahora = DateTime.now();
              final (desde, hasta) = _rangoPeriodo(_periodo, ahora);

              double cobradoEnPeriodo(TrabajoProAgregado t) => t.pagos
                  .where(
                    (p) =>
                        (desde == null || !p.fecha.isBefore(desde)) &&
                        (hasta == null || p.fecha.isBefore(hasta)),
                  )
                  .fold<double>(0, (acc, p) => acc + p.importe);

              final importeAcordado = activos.fold<double>(
                0,
                (acc, t) => acc + (t.montoDebido ?? 0),
              );
              final importePresupuestado = activos.fold<double>(
                0,
                (acc, t) => acc + t.importePresupuestado,
              );
              final cambiosAprobados = activos.fold<double>(
                0,
                (acc, t) => acc + t.cambiosAprobados,
              );
              final totalCobradoPeriodo = activos.fold<double>(
                0,
                (acc, t) => acc + cobradoEnPeriodo(t),
              );
              final pendienteCobro = activos.fold<double>(
                0,
                (acc, t) => acc + (t.saldoPendiente ?? 0),
              );
              final trabajosConSaldo = activos
                  .where((t) => (t.saldoPendiente ?? 0) > 0)
                  .toList();

              return ListView(
                controller: _scrollCtrl,
                padding: const EdgeInsets.fromLTRB(16, ReparaSpace.s4, 16, 24),
                children: [
                  // Periodo con la barra de filtros común (CEO, 2026-12-23:
                  // nada de pastillas).
                  BarraFiltros(
                    hayFiltros: _periodo != _Periodo.esteMes,
                    onLimpiar: () =>
                        setState(() => _periodo = _Periodo.esteMes),
                    claveLimpiar: const ValueKey('economico-limpiar'),
                    filtros: [
                      BotonFiltro(
                        key: const ValueKey('economico-filtro-periodo'),
                        icono: Icons.calendar_month_outlined,
                        etiqueta: 'Periodo',
                        valor: _nombrePeriodo(_periodo),
                        onTap: () async {
                          final o = await elegirOpcionFiltro<_Periodo>(
                            context,
                            titulo: 'Periodo',
                            actual: _periodo,
                            opciones: [
                              for (final p in _Periodo.values)
                                OpcionFiltro(p, _nombrePeriodo(p)),
                            ],
                          );
                          final elegido = o?.valor;
                          if (elegido != null) {
                            setState(() => _periodo = elegido);
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: ReparaSpace.s4),
                  Row(
                    children: [
                      Expanded(
                        child: _TarjetaKpi(
                          icon: Icons.handshake_outlined,
                          valor: '${importeAcordado.euros} €',
                          etiqueta: 'importe acordado',
                        ),
                      ),
                      const SizedBox(width: ReparaSpace.s3),
                      Expanded(
                        child: _TarjetaKpi(
                          key: const ValueKey('economico-cobrado'),
                          onTap: () => _abrirPagos(context),
                          icon: Icons.payments_outlined,
                          valor: '${totalCobradoPeriodo.euros} €',
                          etiqueta:
                              'cobrado (${_nombrePeriodo(_periodo).toLowerCase()})',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: ReparaSpace.s3),
                  Row(
                    children: [
                      Expanded(
                        child: _TarjetaKpi(
                          key: const ValueKey('economico-pendiente'),
                          onTap: () => _abrirPagos(context, pendiente: true),
                          icon: Icons.hourglass_bottom_outlined,
                          valor: '${pendienteCobro.euros} €',
                          etiqueta: 'pendiente de cobro',
                          destacado: pendienteCobro > 0,
                        ),
                      ),
                      const SizedBox(width: ReparaSpace.s3),
                      Expanded(
                        child: _TarjetaKpi(
                          onTap: () => _abrirPagos(context, pendiente: true),
                          icon: Icons.warning_amber_outlined,
                          valor: '${trabajosConSaldo.length}',
                          etiqueta: 'trabajos con saldo pendiente',
                          destacado: trabajosConSaldo.isNotEmpty,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: ReparaSpace.s5),
                  Text(
                    'Desglose',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  IosSection(
                    rows: [
                      IosValueRow(
                        label: 'Presupuestado',
                        value: '${importePresupuestado.euros} €',
                      ),
                      IosValueRow(
                        label: 'Cambios de presupuesto aprobados',
                        value: '${cambiosAprobados.euros} €',
                      ),
                      IosValueRow(
                        label: 'Importe acordado',
                        value: '${importeAcordado.euros} €',
                        destacado: true,
                      ),
                      IosValueRow(
                        label: 'Total cobrado',
                        value:
                            '${activos.fold<double>(0, (acc, t) => acc + t.totalPagado).euros} €',
                      ),
                      IosValueRow(
                        label: 'Pendiente de cobro',
                        value: '${pendienteCobro.euros} €',
                      ),
                    ],
                  ),
                  const SizedBox(height: ReparaSpace.s5),
                  Text(
                    'Evolución de cobros (últimos 6 meses)',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  _GraficoEvolucionCobros(activos: activos, ahora: ahora),
                  const SizedBox(height: ReparaSpace.s5),
                  Text(
                    'Distribución de trabajos por estado',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  _DistribucionPorEstado(activos: activos),
                ],
              );
            },
          ),
          ScrollToTopButton(scrollController: _scrollCtrl),
        ],
      ),
    );
  }
}

class _TarjetaKpi extends StatelessWidget {
  const _TarjetaKpi({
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
          padding: const EdgeInsets.all(ReparaSpace.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(height: ReparaSpace.s2),
              ReparaText.amountFit(
                valor,
                style: Theme.of(
                  context,
                ).textTheme.displayMedium?.copyWith(fontSize: 22, color: color),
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

/// Barra mensual de cobros (suma real de Pago.importe por mes, nunca un
/// valor estimado) -- gráfico sencillo a propósito, sin ejes que puedan
/// inducir a conclusiones incorrectas con pocos datos.
class _GraficoEvolucionCobros extends StatelessWidget {
  const _GraficoEvolucionCobros({required this.activos, required this.ahora});

  final List<TrabajoProAgregado> activos;
  final DateTime ahora;

  @override
  Widget build(BuildContext context) {
    final meses = List.generate(
      6,
      (i) => DateTime(ahora.year, ahora.month - 5 + i),
    );
    final totalesPorMes = meses.map((mes) {
      return activos.fold<double>(
        0,
        (acc, t) =>
            acc +
            t.pagos
                .where(
                  (p) => p.fecha.year == mes.year && p.fecha.month == mes.month,
                )
                .fold<double>(0, (a, p) => a + p.importe),
      );
    }).toList();
    final maxY = totalesPorMes.fold<double>(0, (a, b) => b > a ? b : a);

    if (maxY == 0) {
      return const EmptyHint(
        message: 'Sin cobros registrados todavía.',
        icon: Icons.bar_chart_outlined,
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          ReparaSpace.s2,
          ReparaSpace.s4,
          ReparaSpace.s4,
          ReparaSpace.s2,
        ),
        child: SizedBox(
          height: 160,
          child: BarChart(
            BarChartData(
              maxY: maxY * 1.2,
              // Globo al tocar una barra (CEO, 2026-12-16: no se leía): fondo
              // del color del texto principal y cifra del color de las
              // tarjetas -- contraste alto en claro (marino/blanco) y en
              // oscuro (claro/oscuro). Importe con el formato de toda la app.
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => context.colors.ink,
                  tooltipRoundedRadius: 8,
                  tooltipPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipItem: (group, groupIndex, rod, rodIndex) =>
                      BarTooltipItem(
                        '${rod.toY.euros} €',
                        TextStyle(
                          color: context.colors.surface,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                ),
              ),
              gridData: const FlGridData(show: false),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                leftTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (value, meta) {
                      final i = value.toInt();
                      if (i < 0 || i >= meses.length) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          _nombreMesCorto(meses[i]),
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(fontSize: 11),
                        ),
                      );
                    },
                  ),
                ),
              ),
              barGroups: [
                for (var i = 0; i < meses.length; i++)
                  BarChartGroupData(
                    x: i,
                    barRods: [
                      BarChartRodData(
                        toY: totalesPorMes[i],
                        color: context.colors.brand,
                        width: 18,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _nombreMesCorto(DateTime d) => const [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
][d.month - 1];

/// Reparto por columna del tablero, como barras horizontales proporcionales
/// -- más legible que un circular con muchas franjas pequeñas cuando hay
/// pocos trabajos.
class _DistribucionPorEstado extends StatelessWidget {
  const _DistribucionPorEstado({required this.activos});

  final List<TrabajoProAgregado> activos;

  @override
  Widget build(BuildContext context) {
    if (activos.isEmpty) {
      return const EmptyHint(
        message: 'Sin trabajos activos todavía.',
        icon: Icons.donut_large_outlined,
      );
    }
    final porColumna = <ColumnaTableroPro, int>{};
    for (final t in activos) {
      porColumna[t.columna] = (porColumna[t.columna] ?? 0) + 1;
    }
    final maximo = porColumna.values.fold<int>(0, (a, b) => b > a ? b : a);
    final entradas = porColumna.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(ReparaSpace.s4),
        child: Column(
          children: [
            for (final e in entradas)
              Padding(
                padding: const EdgeInsets.only(bottom: ReparaSpace.s2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 140,
                      child: Text(
                        nombreColumnaTableroPro(e.key),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: maximo == 0 ? 0 : e.value / maximo,
                          minHeight: 10,
                          backgroundColor: context.colors.surfaceMuted,
                          color: context.colors.brand,
                        ),
                      ),
                    ),
                    const SizedBox(width: ReparaSpace.s2),
                    Text(
                      '${e.value}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
