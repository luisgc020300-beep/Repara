// apps/repara_pro/lib/screens/presupuestos_pro_screen.dart
//
// Presupuestos de REPARA Pro (diseño Pro/Hogar homogéneo, CEO 2026-12-22,
// sección 2.4). Todos los presupuestos de los trabajos del profesional con
// filtro por estado, y las dos acciones de siempre:
//
// - «+ Nuevo presupuesto»: primero se elige el trabajo (activo) o se crea
//   uno («+ Trabajo nuevo»). Abre el MISMO editor que la ficha del trabajo
//   (mostrarEditorPresupuesto), nunca uno propio.
// - «Cambiar / ampliar» desde un presupuesto aceptado: el MISMO formulario
//   de cambio que la ficha (mostrarFormularioCambio).
//
// Un trabajo creado aquí es privado (solo tiene importe estimado): el
// presupuesto formal, los cambios y los pagos solo existen en trabajos
// vinculados con Repara Hogar, así que se ofrece vincularlo. Presupuesto
// formal sin vincular: segunda tanda (necesita servidor).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/registro.dart' show admiteCambiosDeDinero;
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/barra_filtros.dart';
import 'package:repara_ui/cambio_alcance_section.dart';
import 'package:repara_ui/filtros_lista.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/presupuestos_section.dart';
import 'package:repara_ui/referencia_trabajo.dart';

import '../models/trabajo_profesional.dart';
import '../services/trabajo_profesional_service.dart';
import 'filtros_trabajo_pro.dart';
import 'presupuesto_pro_detail_screen.dart';
import 'registro_pro_detail_screen.dart';
import 'trabajo_pro_agregado.dart';
import 'trabajo_profesional_sheet.dart';

enum _FiltroEstado { todos, esperando, aceptados, rechazados }

String _nombreFiltro(_FiltroEstado f) => switch (f) {
  _FiltroEstado.todos => 'Todos',
  _FiltroEstado.esperando => 'Esperando',
  _FiltroEstado.aceptados => 'Aceptados',
  _FiltroEstado.rechazados => 'Rechazados',
};

bool _pasaFiltro(_FiltroEstado f, EstadoPresupuesto e) => switch (f) {
  _FiltroEstado.todos => true,
  _FiltroEstado.esperando => e == EstadoPresupuesto.enviado,
  _FiltroEstado.aceptados => e == EstadoPresupuesto.aceptado,
  _FiltroEstado.rechazados => e == EstadoPresupuesto.rechazado,
};

String nombreEstadoPresupuestoPro(EstadoPresupuesto e) => switch (e) {
  EstadoPresupuesto.borrador => 'BORRADOR',
  EstadoPresupuesto.enviado => 'ESPERANDO RESPUESTA',
  EstadoPresupuesto.aceptado => 'ACEPTADO',
  EstadoPresupuesto.rechazado => 'RECHAZADO',
  EstadoPresupuesto.cancelado => 'CANCELADO',
};

/// Qué toca al pedir un presupuesto nuevo para un trabajo, con la misma
/// regla que la ficha (PresupuestosSection): se puede crear si no hay
/// ninguno o si el último está rechazado (entonces es una nueva versión).
enum AccionNuevoPresupuesto { crear, nuevaVersion, esperando, cambiar, abrirFicha }

@visibleForTesting
AccionNuevoPresupuesto accionNuevoPresupuesto(TrabajoProAgregado t) {
  if (t.presupuestos.isEmpty) return AccionNuevoPresupuesto.crear;
  // Mismo orden que PresupuestosSection: el primero es el último creado.
  final ultimo = t.presupuestos.first;
  return switch (ultimo.estado) {
    EstadoPresupuesto.rechazado => AccionNuevoPresupuesto.nuevaVersion,
    EstadoPresupuesto.enviado => AccionNuevoPresupuesto.esperando,
    EstadoPresupuesto.aceptado => AccionNuevoPresupuesto.cambiar,
    _ => AccionNuevoPresupuesto.abrirFicha,
  };
}

/// Estado de un trabajo en la hoja «¿Para qué trabajo?» y su orden: sin
/// presupuesto primero, luego aceptados (crear cambio), luego esperando
/// respuesta (CEO, 2026-12-24).
String estadoEnHojaNuevoPresupuesto(AccionNuevoPresupuesto a) => switch (a) {
  AccionNuevoPresupuesto.crear => 'Sin presupuesto',
  AccionNuevoPresupuesto.nuevaVersion => 'Rechazado · nueva versión',
  AccionNuevoPresupuesto.cambiar => 'Aceptado · crear cambio',
  AccionNuevoPresupuesto.esperando => 'Esperando respuesta',
  AccionNuevoPresupuesto.abrirFicha => 'Borrador',
};

int _ordenEnHoja(AccionNuevoPresupuesto a) => switch (a) {
  AccionNuevoPresupuesto.crear => 0,
  AccionNuevoPresupuesto.nuevaVersion => 1,
  AccionNuevoPresupuesto.cambiar => 2,
  AccionNuevoPresupuesto.esperando => 3,
  AccionNuevoPresupuesto.abrirFicha => 4,
};

/// Trabajos de la hoja, en su orden (estable dentro de cada estado).
List<TrabajoProAgregado> ordenarParaNuevoPresupuesto(
  List<TrabajoProAgregado> trabajos,
) {
  final indexados = [for (var i = 0; i < trabajos.length; i++) (i, trabajos[i])]
    ..sort((a, b) {
      final c = _ordenEnHoja(
        accionNuevoPresupuesto(a.$2),
      ).compareTo(_ordenEnHoja(accionNuevoPresupuesto(b.$2)));
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final x in indexados) x.$2];
}

/// Trabajos privados que se pueden vincular para enviarles presupuesto:
/// sin vincular todavía y sin terminar.
List<TrabajoProfesional> privadosParaPresupuesto(
  List<TrabajoProfesional> privados,
) => privados
    .where(
      (p) => !p.estaVinculado && p.estado != EstadoTrabajoProfesional.terminado,
    )
    .toList();

/// Admite presupuestos y cambios: mismo criterio que el servidor (QA
/// 2027-01-01, D-07; antes contaba «pendiente de confirmar» y «de pago»).
bool _activo(TrabajoProAgregado t) =>
    t.registro != null && admiteCambiosDeDinero(t.registro!.estado);

void _abrirFicha(BuildContext context, TrabajoProAgregado t) =>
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

Future<void> _cambiarAmpliar(BuildContext context, TrabajoProAgregado t) =>
    mostrarFormularioCambio(
      context,
      casaId: t.ref.casaId,
      elementoId: t.ref.elementoId,
      registroId: t.ref.registroId,
    );

class PresupuestosProScreen extends StatefulWidget {
  const PresupuestosProScreen({super.key});

  @override
  State<PresupuestosProScreen> createState() => _PresupuestosProScreenState();
}

class _PresupuestosProScreenState extends State<PresupuestosProScreen> {
  _FiltroEstado _filtro = _FiltroEstado.todos;
  String? _cliente;
  String? _trabajoId;
  FiltrosAvanzados _avanzados = FiltrosAvanzados.vacio;
  IndiceClientesPro _indice = IndiceClientesPro.vacio;

  // Trabajos privados (clientes sin Repara Hogar) para la hoja de «Nuevo
  // presupuesto».
  StreamSubscription<List<TrabajoProfesional>>? _privadosSub;
  List<TrabajoProfesional> _privados = const [];

  @override
  void initState() {
    super.initState();
    _privadosSub = TrabajoProfesionalService.streamTrabajos().listen(
      (lista) => _privados = lista,
      onError: (Object _) {},
    );
  }

  @override
  void dispose() {
    _privadosSub?.cancel();
    super.dispose();
  }

  bool get _hayFiltros =>
      _filtro != _FiltroEstado.todos ||
      _cliente != null ||
      _trabajoId != null ||
      !_avanzados.vacios;

  void _limpiar() => setState(() {
    _filtro = _FiltroEstado.todos;
    _cliente = null;
    _trabajoId = null;
    _avanzados = FiltrosAvanzados.vacio;
  });

  Future<void> _nuevoPresupuesto(List<TrabajoProAgregado> trabajos) async {
    final activos = ordenarParaNuevoPresupuesto(
      trabajos.where(_activo).toList(),
    );
    final elegido = await showModalBottomSheet<_Eleccion>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(ReparaRadius.lg),
        ),
      ),
      builder: (_) => _ElegirTrabajoSheet(
        trabajos: activos,
        privados: privadosParaPresupuesto(_privados),
      ),
    );
    if (elegido == null || !mounted) return;
    final privado = elegido.privado;
    if (privado != null) {
      await _vincular(privado);
      return;
    }
    final t = elegido.trabajo;
    if (t == null) {
      await _trabajoNuevo();
      return;
    }
    switch (accionNuevoPresupuesto(t)) {
      case AccionNuevoPresupuesto.crear:
        await mostrarEditorPresupuesto(
          context,
          casaId: t.ref.casaId,
          elementoId: t.ref.elementoId,
          registroId: t.ref.registroId,
        );
      case AccionNuevoPresupuesto.nuevaVersion:
        await mostrarEditorPresupuesto(
          context,
          casaId: t.ref.casaId,
          elementoId: t.ref.elementoId,
          registroId: t.ref.registroId,
          presupuestoAnteriorId: t.presupuestos.first.id,
        );
      case AccionNuevoPresupuesto.esperando:
        final ver = await AppDialog.confirm(
          context,
          title: 'Esperando respuesta',
          message:
              'Este trabajo ya tiene un presupuesto enviado. Tu cliente '
              'tiene que aceptarlo o rechazarlo antes de mandar otro.',
          cancelLabel: 'Cerrar',
          confirmLabel: 'Ver presupuesto',
        );
        final enviado = t.presupuestos
            .where((p) => p.estado == EstadoPresupuesto.enviado)
            .firstOrNull;
        if (ver && mounted && enviado != null) {
          await Navigator.push<void>(
            context,
            MaterialPageRoute<void>(
              builder: (_) => PresupuestoProDetailScreen(
                registroId: t.ref.registroId,
                presupuestoId: enviado.id,
              ),
            ),
          );
        }
      case AccionNuevoPresupuesto.cambiar:
        // Ya aceptado: directamente el formulario de cambio (CEO,
        // 2026-12-24); la hoja ya decía «Aceptado · crear cambio».
        await _cambiarAmpliar(context, t);
      case AccionNuevoPresupuesto.abrirFicha:
        _abrirFicha(context, t);
    }
  }

  Future<void> _vincular(TrabajoProfesional trabajo) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(ReparaRadius.lg),
          ),
        ),
        builder: (_) => VincularHogarSheet(trabajo: trabajo),
      );

  Future<void> _trabajoNuevo() async {
    final creado = await mostrarEditorTrabajoProfesional(context);
    if (creado == null || !mounted) return;
    final vincular = await AppDialog.confirm(
      context,
      title: 'Trabajo creado',
      message:
          'Para enviar el presupuesto, tu cliente tiene que ver este '
          'trabajo en Repara Hogar.',
      cancelLabel: 'Ahora no',
      confirmLabel: 'Vincular con Repara Hogar',
    );
    if (!vincular || !mounted) return;
    await _vincular(creado);
  }

  @override
  Widget build(BuildContext context) {
    return NombresClienteProBuilder(
      builder: (context, nombres) => TrabajosProAgregadosBuilder(
      builder: (context, todos, cargando) {
        final trabajos = todos.where((t) => t.registro != null).toList();
        _indice = IndiceClientesPro(trabajos, nombres);
        return Scaffold(
          appBar: AppBar(title: const Text('Presupuestos')),
          floatingActionButton: cargando
              ? null
              : FloatingActionButton.extended(
                  key: const ValueKey('presupuestos-nuevo'),
                  onPressed: () => _nuevoPresupuesto(trabajos),
                  icon: const Icon(Icons.add),
                  label: const Text('Nuevo presupuesto'),
                  backgroundColor: context.colors.brandStrong,
                  foregroundColor: context.colors.brandOn,
                ),
          body: cargando
              ? const Center(child: CircularProgressIndicator())
              : _lista(context, trabajos),
        );
      },
      ),
    );
  }

  Widget _lista(BuildContext context, List<TrabajoProAgregado> trabajos) {
    final filas = <({Presupuesto p, TrabajoProAgregado t})>[
      for (final t in trabajos)
        for (final p in t.presupuestos) (p: p, t: t),
    ]..sort((a, b) {
        final fa = a.p.fechaEnvio ?? a.p.fechaCreacion;
        final fb = b.p.fechaEnvio ?? b.p.fechaCreacion;
        if (fa == null && fb == null) return 0;
        if (fa == null) return -1;
        if (fb == null) return 1;
        return fb.compareTo(fa);
      });
    final visibles = filas
        .where(
          (f) =>
              _pasaFiltro(_filtro, f.p.estado) &&
              _indice.acepta(_cliente, f.t) &&
              (_trabajoId == null || f.t.ref.registroId == _trabajoId) &&
              _avanzados.aceptaImporte(f.t.totalConCambios(f.p)) &&
              _avanzados.aceptaFecha(f.p.fechaEnvio ?? f.p.fechaCreacion),
        )
        .toList();
    final coincidencias = trabajos.where((t) => t.ref.registroId == _trabajoId);
    final trabajoElegido = coincidencias.isEmpty ? null : coincidencias.first;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, ReparaSpace.s3, 16, 96),
      children: [
        BarraFiltros(
          hayFiltros: _hayFiltros,
          onLimpiar: _limpiar,
          avanzados: const ConfigFiltrosAvanzados(
            conImporte: true,
            conFechas: true,
            etiquetaFechas: 'Fecha del presupuesto',
          ),
          valorAvanzados: _avanzados,
          onAvanzados: (f) => setState(() => _avanzados = f),
          filtros: [
            BotonFiltro(
              key: const ValueKey('presupuestos-filtro-estado'),
              icono: Icons.label_outline,
              etiqueta: 'Estado',
              valor: _filtro == _FiltroEstado.todos
                  ? null
                  : _nombreFiltro(_filtro),
              onTap: () async {
                final o = await elegirOpcionFiltro<_FiltroEstado>(
                  context,
                  titulo: 'Estado',
                  actual: _filtro == _FiltroEstado.todos ? null : _filtro,
                  opciones: [
                    const OpcionFiltro<_FiltroEstado>(null, 'Todos'),
                    for (final f in _FiltroEstado.values)
                      if (f != _FiltroEstado.todos)
                        OpcionFiltro(f, _nombreFiltro(f)),
                  ],
                );
                if (o != null) {
                  setState(() => _filtro = o.valor ?? _FiltroEstado.todos);
                }
              },
            ),
            BotonFiltro(
              key: const ValueKey('presupuestos-filtro-cliente'),
              icono: Icons.person_outline,
              etiqueta: 'Cliente',
              valor: _indice.etiqueta(_cliente),
              onTap: () async {
                final o = await elegirClientePro(
                  context,
                  indice: _indice,
                  actual: _cliente,
                );
                if (o == null) return;
                setState(() {
                  _cliente = o.valor;
                  _trabajoId = trabajoTrasElegirClientePro(
                    cliente: _cliente,
                    trabajoId: _trabajoId,
                    trabajos: trabajos,
                    indice: _indice,
                  );
                });
              },
            ),
            BotonFiltro(
              key: const ValueKey('presupuestos-filtro-trabajo'),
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
                    indice: _indice,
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
                    indice: _indice,
                  );
                });
              },
            ),
          ],
        ),
        const SizedBox(height: ReparaSpace.s3),
        if (filas.isEmpty)
          const EmptyHint(
            message: 'Todavía no has creado ningún presupuesto.',
            icon: Icons.request_quote_outlined,
          )
        else if (visibles.isEmpty)
          const EmptyHint(
            message: 'Ningún presupuesto con estos filtros.',
            icon: Icons.filter_alt_off_outlined,
          )
        else
          for (final f in visibles)
            _FilaPresupuesto(presupuesto: f.p, trabajo: f.t),
      ],
    );
  }
}

class _FilaPresupuesto extends StatelessWidget {
  const _FilaPresupuesto({required this.presupuesto, required this.trabajo});

  final Presupuesto presupuesto;
  final TrabajoProAgregado trabajo;

  @override
  Widget build(BuildContext context) {
    final p = presupuesto;
    final cambios = trabajo.cambiosAprobadosDe(p);
    final puedeCambiar =
        p.estado == EstadoPresupuesto.aceptado && _activo(trabajo);
    final ref = referenciaTrabajo(trabajo.ref.registroId);
    return Card(
      key: ValueKey('presupuestos-fila-${p.id}'),
      margin: const EdgeInsets.only(bottom: ReparaSpace.s2),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // Abre el detalle del presupuesto; desde ahí, «Ver trabajo» lleva a
        // la ficha (CEO, 2026-12-24).
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute<void>(
            builder: (_) => PresupuestoProDetailScreen(
              registroId: trabajo.ref.registroId,
              presupuestoId: p.id,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(ReparaSpace.s3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      '$ref · ${trabajo.ref.registroTitulo}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: ReparaSpace.s2),
                  Text(
                    '${trabajo.totalConCambios(p).euros} €',
                    style: ReparaText.amount(context),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (trabajo.ref.casaNombre.isNotEmpty) trabajo.ref.casaNombre,
                  'Nº ${p.numero}${p.version > 1 ? ' (v${p.version})' : ''}',
                  nombreEstadoPresupuestoPro(p.estado),
                ].join(' · '),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.colors.ink,
                ),
              ),
              if (cambios != 0) ...[
                const SizedBox(height: 2),
                Text(
                  '${p.total.euros} + ${cambios.euros} en cambios',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (puedeCambiar)
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton(
                    onPressed: () => _cambiarAmpliar(context, trabajo),
                    child: const Text('Cambiar / ampliar'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Resultado de elegir en la hoja: un trabajo con Repara Hogar, uno
/// privado (para vincularlo) o, sin ninguno, «+ Trabajo nuevo».
class _Eleccion {
  const _Eleccion({this.trabajo, this.privado});
  final TrabajoProAgregado? trabajo;
  final TrabajoProfesional? privado;
}

class _ElegirTrabajoSheet extends StatefulWidget {
  const _ElegirTrabajoSheet({required this.trabajos, required this.privados});

  final List<TrabajoProAgregado> trabajos;
  final List<TrabajoProfesional> privados;

  @override
  State<_ElegirTrabajoSheet> createState() => _ElegirTrabajoSheetState();
}

class _ElegirTrabajoSheetState extends State<_ElegirTrabajoSheet> {
  String _busqueda = '';

  bool _coincide(List<String> campos) {
    final q = _busqueda.trim().toLowerCase();
    return q.isEmpty || campos.any((s) => s.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final textos = Theme.of(context).textTheme;
    final visibles = widget.trabajos
        .where(
          (t) => _coincide([
            referenciaTrabajo(t.ref.registroId),
            t.ref.registroTitulo,
            t.ref.casaNombre,
          ]),
        )
        .toList();
    final privados = widget.privados
        .where((p) => _coincide([p.titulo, p.clienteNombre]))
        .toList();
    Widget seccion(String texto) => Padding(
      padding: const EdgeInsets.fromLTRB(4, ReparaSpace.s4, 4, ReparaSpace.s2),
      child: Text(
        texto,
        style: textos.titleSmall?.copyWith(color: c.ink),
      ),
    );

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  ReparaSpace.s5,
                  ReparaSpace.s5,
                  ReparaSpace.s5,
                  ReparaSpace.s2,
                ),
                child: Text('¿Para qué trabajo?', style: textos.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s5),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Buscar por referencia, título o cliente',
                  ),
                  onChanged: (v) => setState(() => _busqueda = v),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(ReparaSpace.s4),
                  children: [
                    IosSection(
                      rows: [
                        IosRow(
                          key: const ValueKey('presupuestos-trabajo-nuevo'),
                          icon: Icons.add,
                          iconColor: c.brand,
                          title: '+ Trabajo nuevo',
                          subtitle: 'Cliente y título',
                          onTap: () =>
                              Navigator.pop(context, const _Eleccion()),
                        ),
                      ],
                    ),
                    if (visibles.isNotEmpty) ...[
                      seccion('Con Repara Hogar'),
                      _Grupo(
                        children: [
                          for (final t in visibles)
                            _FilaTrabajoHoja(
                              key: ValueKey(
                                'presupuestos-elegir-${t.ref.registroId}',
                              ),
                              icono: Icons.build_outlined,
                              titulo:
                                  '${referenciaTrabajo(t.ref.registroId)} · ${t.ref.registroTitulo}',
                              subtitulo: t.ref.casaNombre,
                              estado: estadoEnHojaNuevoPresupuesto(
                                accionNuevoPresupuesto(t),
                              ),
                              onTap: () =>
                                  Navigator.pop(context, _Eleccion(trabajo: t)),
                            ),
                        ],
                      ),
                    ],
                    if (privados.isNotEmpty) ...[
                      seccion('Clientes sin Repara Hogar'),
                      _Grupo(
                        children: [
                          for (final p in privados)
                            _FilaTrabajoHoja(
                              key: ValueKey('presupuestos-privado-${p.id}'),
                              icono: Icons.person_outline,
                              titulo: '${p.titulo} · ${p.clienteNombre}',
                              subtitulo: 'Vincúlalo para enviarle el presupuesto',
                              estado: 'Vincular',
                              onTap: () =>
                                  Navigator.pop(context, _Eleccion(privado: p)),
                            ),
                        ],
                      ),
                    ],
                    if (widget.trabajos.isEmpty && widget.privados.isEmpty)
                      const EmptyHint(
                        message:
                            'No tienes trabajos activos. Crea uno nuevo.',
                        icon: Icons.info_outline,
                      )
                    else if (visibles.isEmpty && privados.isEmpty)
                      const EmptyHint(
                        message: 'Ningún trabajo con esa búsqueda.',
                        icon: Icons.search_off,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Grupo extends StatelessWidget {
  const _Grupo({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ReparaRadius.md),
        side: BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, color: c.border),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Fila de la hoja: título y subtítulo a la izquierda y, a la derecha, una
/// pastilla con el estado (qué pasará al elegirlo).
class _FilaTrabajoHoja extends StatelessWidget {
  const _FilaTrabajoHoja({
    required this.icono,
    required this.titulo,
    required this.subtitulo,
    required this.estado,
    required this.onTap,
    super.key,
  });

  final IconData icono;
  final String titulo;
  final String subtitulo;
  final String estado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final textos = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ReparaSpace.s3,
          vertical: 10,
        ),
        child: Row(
          children: [
            Icon(icono, size: 20, color: c.brand),
            const SizedBox(width: ReparaSpace.s3),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textos.bodyLarge?.copyWith(color: c.ink),
                  ),
                  if (subtitulo.isNotEmpty)
                    Text(
                      subtitulo,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textos.bodySmall?.copyWith(color: c.inkMuted),
                    ),
                ],
              ),
            ),
            const SizedBox(width: ReparaSpace.s2),
            Flexible(
              flex: 2,
              child: Align(
                alignment: Alignment.centerRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: c.brandTint,
                    borderRadius: BorderRadius.circular(ReparaRadius.pill),
                  ),
                  child: Text(
                    estado,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: textos.labelSmall?.copyWith(
                      color: c.ink,
                      fontWeight: FontWeight.w700,
                    ),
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
