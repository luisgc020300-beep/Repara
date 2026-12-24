// apps/repara_pro/lib/screens/pagos_pro_screen.dart
//
// Pagos de REPARA Pro (diseño Pro/Hogar homogéneo, CEO 2026-12-22, sección
// 2.3): la única puerta a los cobros. Dos vistas:
//
// - Cobrado: cada pago apuntado por los clientes, con filtros de cliente,
//   trabajo (por referencia o título) y periodo (mes o trimestre) y el
//   total del periodo arriba.
// - Pendiente: los trabajos con saldo, con «pendiente / total». Sin filtro
//   de periodo: un saldo no tiene fecha de pago.
//
// Los pagos los apunta el propietario desde Hogar; Pro los ve en solo
// lectura y no puede marcarlos como recibidos (eso necesita servidor y va a
// la segunda tanda). Por eso se dice «Apuntado por el cliente», nunca
// «confirmado». Las gráficas y los totales generales siguen en Económico,
// enlazado desde aquí.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento_gate.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/barra_filtros.dart';
import 'package:repara_ui/enlace_ver_trabajo.dart';
import 'package:repara_ui/filtros_lista.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/pago_detail_screen.dart';
import 'package:repara_ui/referencia_trabajo.dart';

import 'filtros_trabajo_pro.dart';
import 'registro_pro_detail_screen.dart';
import 'repara_pro_shell_screen.dart';
import 'trabajo_pro_agregado.dart';

/// Un pago con su trabajo y su número dentro del trabajo («Pago 2»).
class PagoConTrabajo {
  const PagoConTrabajo({
    required this.pago,
    required this.trabajo,
    required this.numero,
  });

  final Pago pago;
  final TrabajoProAgregado trabajo;
  final int numero;
}

/// Todos los pagos de [trabajos], numerados por orden de fecha dentro de
/// cada trabajo y del más reciente al más antiguo.
@visibleForTesting
List<PagoConTrabajo> pagosDeTrabajos(List<TrabajoProAgregado> trabajos) {
  final lista = <PagoConTrabajo>[];
  for (final t in trabajos) {
    final ordenados = [...t.pagos]..sort((a, b) => a.fecha.compareTo(b.fecha));
    for (var i = 0; i < ordenados.length; i++) {
      lista.add(PagoConTrabajo(pago: ordenados[i], trabajo: t, numero: i + 1));
    }
  }
  lista.sort((a, b) => b.pago.fecha.compareTo(a.pago.fecha));
  return lista;
}

/// Trabajos con saldo pendiente (no archivados), el mayor saldo primero.
List<TrabajoProAgregado> trabajosConSaldoPro(
  List<TrabajoProAgregado> trabajos,
) =>
    trabajos.where(tieneCobroPendientePro).toList()
      ..sort((a, b) => b.saldoPendiente!.compareTo(a.saldoPendiente!));

bool _sinEmpezar(TrabajoProAgregado t) =>
    t.columna == ColumnaTableroPro.sinPresupuestar ||
    t.columna == ColumnaTableroPro.presupuestoEnviado ||
    t.columna == ColumnaTableroPro.aprobadoPorEmpezar;

class PagosProScreen extends StatefulWidget {
  const PagosProScreen({this.pendiente = false, this.trabajoId, super.key});

  /// Abre directamente la vista «Pendiente» (tarjeta «falta por cobrar»).
  final bool pendiente;

  /// Abre con el filtro Trabajo ya puesto (p.ej. «Te deben X €» de
  /// «Necesita tu atención» en Inicio).
  final String? trabajoId;

  @override
  State<PagosProScreen> createState() => _PagosProScreenState();
}

class _PagosProScreenState extends State<PagosProScreen> {
  late bool _pendiente = widget.pendiente;
  String? _cliente;
  late String? _trabajoId = widget.trabajoId;
  PeriodoFiltro _periodo = PeriodoFiltro.todo;
  FiltrosAvanzados _avanzados = FiltrosAvanzados.vacio;
  // registroId → nombre del cliente (filtro por personas); se refresca en
  // cada build desde NombresClienteProBuilder.
  Map<String, String> _nombres = const {};

  bool get _hayFiltros =>
      _cliente != null ||
      _trabajoId != null ||
      !_periodo.esTodo ||
      !_avanzados.vacios;

  void _quitarFiltros() => setState(() {
    _cliente = null;
    _trabajoId = null;
    _periodo = PeriodoFiltro.todo;
    _avanzados = FiltrosAvanzados.vacio;
  });

  bool _pasaFiltroTrabajo(TrabajoProAgregado t) =>
      clienteAceptaPro(_cliente, t, _nombres) &&
      (_trabajoId == null || t.ref.registroId == _trabajoId);

  void _irAEconomico() {
    Navigator.of(context).popUntil((r) => r.isFirst);
    ReparaProShellScreen.irAPestana(ReparaProShellScreen.pestanaEconomico);
  }

  void _abrirTrabajo(TrabajoProAgregado t) => Navigator.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (_) => RegistroProDetailScreen(
        casaId: t.ref.casaId,
        elementoId: t.ref.elementoId,
        registroId: t.ref.registroId,
      ),
    ),
  );

  void _abrirPago(PagoConTrabajo p) => Navigator.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (_) => PagoDetailScreen(
        casaId: p.trabajo.ref.casaId,
        elementoId: p.trabajo.ref.elementoId,
        registroId: p.trabajo.ref.registroId,
        registroTitulo: p.trabajo.ref.registroTitulo,
        presupuesto: p.trabajo.registro?.presupuesto,
        editable: false,
        pago: p.pago,
        verificarAcceso: verificarAccesoDocumento,
        encabezado: EnlaceVerTrabajo(
          registroId: p.trabajo.ref.registroId,
          titulo: p.trabajo.ref.registroTitulo,
          onTap: () => _abrirTrabajo(p.trabajo),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pagos')),
      body: NombresClienteProBuilder(
        builder: (context, nombres) => TrabajosProAgregadosBuilder(
        builder: (context, todos, cargando) {
          _nombres = nombres;
          if (cargando) {
            return const Center(child: CircularProgressIndicator());
          }
          final trabajos = todos.where((t) => t.registro != null).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, ReparaSpace.s3, 16, 32),
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Cobrado')),
                  ButtonSegment(value: true, label: Text('Pendiente')),
                ],
                selected: {_pendiente},
                // Cobrado y Pendiente filtran cosas distintas (pagos o saldos):
                // los avanzados no se arrastran de una vista a otra.
                onSelectionChanged: (s) => setState(() {
                  _pendiente = s.first;
                  _avanzados = FiltrosAvanzados.vacio;
                }),
              ),
              const SizedBox(height: ReparaSpace.s3),
              _filtros(context, trabajos),
              const SizedBox(height: ReparaSpace.s3),
              ...(_pendiente
                  ? _vistaPendiente(context, trabajos)
                  : _vistaCobrado(context, trabajos)),
              const SizedBox(height: ReparaSpace.s4),
              Center(
                child: TextButton.icon(
                  key: const ValueKey('pagos-ir-economico'),
                  onPressed: _irAEconomico,
                  icon: const Icon(Icons.pie_chart_outline, size: 18),
                  label: const Text('Ver gráficas y totales en Económico'),
                ),
              ),
            ],
          );
        },
      ),
      ),
    );
  }

  Widget _filtros(BuildContext context, List<TrabajoProAgregado> trabajos) {
    final coincidencias = trabajos.where((t) => t.ref.registroId == _trabajoId);
    final trabajoElegido = coincidencias.isEmpty ? null : coincidencias.first;
    return BarraFiltros(
      hayFiltros: _hayFiltros,
      onLimpiar: _quitarFiltros,
      claveLimpiar: const ValueKey('pagos-limpiar'),
      // Avanzados solo con datos que ya existen: importe, fecha y método
      // de cada pago. En Pendiente, el importe es el saldo del trabajo.
      avanzados: _pendiente
          ? const ConfigFiltrosAvanzados(conImporte: true)
          : ConfigFiltrosAvanzados(
              conImporte: true,
              conFechas: true,
              etiquetaFechas: 'Fecha del pago',
              metodos: [
                for (final m in MetodoPago.values)
                  OpcionFiltro(m.name, nombreMetodoPago(m)),
              ],
            ),
      valorAvanzados: _avanzados,
      onAvanzados: (f) => setState(() => _avanzados = f),
      filtros: [
        BotonFiltro(
          key: const ValueKey('pagos-filtro-cliente'),
          icono: Icons.person_outline,
          etiqueta: 'Cliente',
          valor: etiquetaClientePro(_cliente, trabajos, _nombres),
          onTap: () async {
            final o = await elegirOpcionFiltro<String>(
              context,
              titulo: 'Cliente',
              opciones: opcionesClientePro(trabajos, nombres: _nombres),
              actual: _cliente,
            );
            if (o == null) return;
            setState(() {
              _cliente = o.valor;
              _trabajoId = trabajoTrasElegirClientePro(
                cliente: _cliente,
                trabajoId: _trabajoId,
                trabajos: trabajos,
                nombres: _nombres,
              );
            });
          },
        ),
        BotonFiltro(
          key: const ValueKey('pagos-filtro-trabajo'),
          icono: Icons.handyman_outlined,
          etiqueta: 'Trabajo',
          valor: trabajoElegido == null
              ? null
              : etiquetaTrabajoPro(trabajoElegido),
          onTap: () async {
            final o = await elegirOpcionFiltro<String>(
              context,
              titulo: 'Trabajo',
              opciones: opcionesTrabajoPro(
                trabajos,
                cliente: _cliente,
                nombres: _nombres,
              ),
              actual: _trabajoId,
              textoBuscar: 'Buscar por referencia o título',
            );
            if (o == null) return;
            setState(() {
              _trabajoId = o.valor;
              _cliente = clienteTrasElegirTrabajoPro(
                cliente: _cliente,
                trabajoId: _trabajoId,
                trabajos: trabajos,
                nombres: _nombres,
              );
            });
          },
        ),
        if (!_pendiente)
          BotonFiltro(
            key: const ValueKey('pagos-filtro-periodo'),
            icono: Icons.calendar_month_outlined,
            etiqueta: 'Periodo',
            valor: _periodo.esTodo ? null : _periodo.etiqueta,
            onTap: () async {
              final p = await elegirPeriodo(context, actual: _periodo);
              if (p != null) setState(() => _periodo = p);
            },
          ),
      ],
    );
  }

  List<Widget> _vistaCobrado(
    BuildContext context,
    List<TrabajoProAgregado> trabajos,
  ) {
    final todos = pagosDeTrabajos(trabajos);
    final visibles = todos
        .where(
          (p) =>
              _pasaFiltroTrabajo(p.trabajo) &&
              _periodo.contiene(p.pago.fecha) &&
              _avanzados.aceptaImporte(p.pago.importe) &&
              _avanzados.aceptaFecha(p.pago.fecha) &&
              (_avanzados.metodo == null ||
                  p.pago.metodo?.name == _avanzados.metodo),
        )
        .toList();
    final total = visibles.fold<double>(0, (a, p) => a + p.pago.importe);
    return [
      _TarjetaTotal(
        key: const ValueKey('pagos-total'),
        importe: total,
        etiqueta: 'cobrado · ${_periodo.etiqueta.toLowerCase()}',
        nota: 'Según lo apuntado por tus clientes',
      ),
      const SizedBox(height: ReparaSpace.s3),
      if (todos.isEmpty)
        const EmptyHint(
          message:
              'Aún no hay pagos apuntados. Los apunta tu cliente desde Repara Hogar.',
          icon: Icons.payments_outlined,
        )
      else if (visibles.isEmpty)
        _SinResultados(
          mensaje: 'Ningún pago con estos filtros.',
          onQuitar: _quitarFiltros,
        )
      else
        IosSection(
          rows: [
            for (final p in visibles)
              IosRow(
                key: ValueKey('pagos-pago-${p.pago.id}'),
                icon: Icons.payments_outlined,
                iconColor: context.colors.brand,
                title:
                    'Pago ${p.numero} · ${DateFormat('d MMM yyyy', 'es_ES').format(p.pago.fecha)}',
                subtitle: [
                  '${etiquetaTrabajoPro(p.trabajo)} · ${p.trabajo.ref.casaNombre}',
                  [
                    'Apuntado por el cliente',
                    if (p.pago.metodo != null) nombreMetodoPago(p.pago.metodo!),
                  ].join(' · '),
                ].join('\n'),
                trailing: Text(
                  '${p.pago.importe.euros} €',
                  style: ReparaText.amount(context),
                ),
                onTap: () => _abrirPago(p),
              ),
          ],
        ),
    ];
  }

  List<Widget> _vistaPendiente(
    BuildContext context,
    List<TrabajoProAgregado> trabajos,
  ) {
    final conSaldo = trabajosConSaldoPro(trabajos);
    final visibles = conSaldo
        .where(
          (t) =>
              _pasaFiltroTrabajo(t) &&
              _avanzados.aceptaImporte(t.saldoPendiente),
        )
        .toList();
    final total = visibles.fold<double>(0, (a, t) => a + t.saldoPendiente!);
    return [
      _TarjetaTotal(
        key: const ValueKey('pagos-total'),
        importe: total,
        etiqueta: 'pendiente de cobro',
        nota: 'Lo acordado menos lo que han apuntado tus clientes',
        destacado: total > 0,
      ),
      const SizedBox(height: ReparaSpace.s3),
      if (conSaldo.isEmpty)
        const EmptyHint(
          message: 'Nada pendiente de cobro.',
          icon: Icons.check_circle_outline,
        )
      else if (visibles.isEmpty)
        _SinResultados(
          mensaje: 'Ningún trabajo con estos filtros.',
          onQuitar: _quitarFiltros,
        )
      else
        IosSection(
          rows: [
            for (final t in visibles)
              IosRow(
                key: ValueKey('pagos-pendiente-${t.ref.registroId}'),
                icon: Icons.hourglass_bottom_outlined,
                iconColor: context.colors.warningText,
                title: t.ref.registroTitulo,
                subtitle: [
                  referenciaTrabajo(t.ref.registroId),
                  if (t.ref.casaNombre.isNotEmpty) t.ref.casaNombre,
                  if (_sinEmpezar(t)) 'Sin empezar',
                ].join(' · '),
                trailing: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${t.saldoPendiente!.euros} €',
                      style: ReparaText.amount(context),
                    ),
                    Text(
                      'de ${t.montoDebido!.euros} €',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                onTap: () => _abrirTrabajo(t),
              ),
          ],
        ),
    ];
  }
}

class _TarjetaTotal extends StatelessWidget {
  const _TarjetaTotal({
    required this.importe,
    required this.etiqueta,
    required this.nota,
    this.destacado = false,
    super.key,
  });

  final double importe;
  final String etiqueta;
  final String nota;
  final bool destacado;

  @override
  Widget build(BuildContext context) {
    final color = destacado ? context.colors.warningText : context.colors.brand;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(ReparaSpace.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ReparaText.amountFit(
              '${importe.euros} €',
              style: Theme.of(
                context,
              ).textTheme.displayMedium?.copyWith(fontSize: 26, color: color),
            ),
            const SizedBox(height: 2),
            Text(etiqueta, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 2),
            Text(
              nota,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: context.colors.ink),
            ),
          ],
        ),
      ),
    );
  }
}

class _SinResultados extends StatelessWidget {
  const _SinResultados({required this.mensaje, required this.onQuitar});

  final String mensaje;
  final VoidCallback onQuitar;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: EmptyHint(message: mensaje, icon: Icons.filter_alt_off_outlined),
        ),
        TextButton(onPressed: onQuitar, child: const Text('Limpiar filtros')),
      ],
    );
  }
}
