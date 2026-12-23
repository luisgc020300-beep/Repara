// apps/repara_pro/lib/screens/trabajos_pro_tab.dart
//
// Pantalla Trabajos de REPARA Pro. Rediseño del 2026-12-04 (feedback del
// CEO: "las cápsulas de arriba son cutres y liosas"; ver
// ideas/repara/2026-12-04-diseno-pro.md, T1-T3, en el estudio):
//
// - Un solo control segmentado (Activos · Cobro pendiente · Finalizados,
//   Activos por defecto) en vez de dos filas de chips iguales que hacían
//   cosas distintas (vista y filtro).
// - Lista/Tablero pasa a ser un icono en la cabecera. En Tablero no hay
//   segmentado: las fases ya son el filtro.
// - "Por cliente" deja de ofrecerse aquí (duplicaba la pestaña Clientes).
//   _ListaPorCliente se conserva sin punto de entrada: borrarlo es decisión
//   del CEO.
// - Los trabajos privados van en la misma lista que los compartidos y
//   respetan el filtro (antes salían siempre, en una sección aparte).
// - Estados vacíos por filtro y spinner mientras carga.
//
// Importe a la derecha de cada fila (2026-12-10): pendiente de cobro, total
// acordado o estimado del privado -- ver _importeCompartido/_importePrivado.
//
// El Tablero por fases sigue solo con trabajos compartidos -- los privados
// no tienen doble confirmación ni las mismas fases (Fase 1, noviembre 2026).
import 'package:flutter/material.dart';

import '../models/trabajo_profesional.dart';
import '../services/trabajo_profesional_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/ayuda_primer_uso.dart';
import 'package:repara_ui/barra_filtros.dart';
import 'package:repara_ui/filtros_lista.dart';
import '../widgets/boton_ajustes_pro.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/scroll_to_top_button.dart';
import 'registro_pro_detail_screen.dart';
import 'trabajo_pro_agregado.dart';
import 'trabajo_profesional_sheet.dart';

enum _VistaTrabajosPro { porTrabajo, tablero, porCliente }

enum _FiltroEstadoPro { activos, cobroPendiente, finalizados }

String _nombreFiltro(_FiltroEstadoPro f) => switch (f) {
  _FiltroEstadoPro.activos => 'Activos',
  _FiltroEstadoPro.cobroPendiente => 'Cobro pendiente',
  _FiltroEstadoPro.finalizados => 'Finalizados',
};

bool _pasaFiltro(TrabajoProAgregado t, _FiltroEstadoPro f) => switch (f) {
  _FiltroEstadoPro.activos =>
    t.columna != ColumnaTableroPro.terminado &&
        t.columna != ColumnaTableroPro.archivado,
  _FiltroEstadoPro.finalizados => t.columna == ColumnaTableroPro.terminado,
  // Por el dinero, no por la fase: todo trabajo con algo pendiente de
  // cobrar, esté en curso o terminado. Puede salir también en Activos.
  _FiltroEstadoPro.cobroPendiente => tieneCobroPendientePro(t),
};

/// Un trabajo privado no lleva pagos dentro de Repara (eso solo existe en
/// los compartidos con Hogar), así que nunca sale en "Cobro pendiente".
bool _pasaFiltroPrivado(TrabajoProfesional t, _FiltroEstadoPro f) =>
    switch (f) {
      _FiltroEstadoPro.activos =>
        t.estado != EstadoTrabajoProfesional.terminado,
      _FiltroEstadoPro.finalizados =>
        t.estado == EstadoTrabajoProfesional.terminado,
      _FiltroEstadoPro.cobroPendiente => false,
    };

/// Un trabajo privado ya vinculado a REPARA Hogar tiene también su fila
/// compartida (el Registro real, con su estado de verdad): se quita el
/// privado para que cada trabajo salga una sola vez (BUG-07 de QA,
/// 2026-12-05). Solo se quita si su Registro está de verdad entre los
/// compartidos -- si `registrosProRefs` no llegara a cargar, el privado
/// vinculado sigue visible en vez de desaparecer del todo. Se compara con
/// todos los compartidos, sin filtrar: así un vinculado ya terminado en
/// Hogar no reaparece en «Activos» con el estado viejo del privado.
List<TrabajoProfesional> _sinDuplicados(
  List<TrabajoProfesional> privados,
  List<TrabajoProAgregado> compartidos,
) {
  final idsCompartidos = {for (final t in compartidos) t.ref.registroId};
  return privados
      .where(
        (t) =>
            !(t.estaVinculado &&
                idsCompartidos.contains(t.vinculo!.registroId)),
      )
      .toList();
}

/// Columnas activas del tablero, en el orden en que avanza un trabajo.
/// `archivado` se deja fuera a propósito -- no tiene sitio en un tablero de
/// trabajo activo (igual que el resto de listas de la app lo ocultan por
/// defecto).
const _columnasTablero = [
  ColumnaTableroPro.sinPresupuestar,
  ColumnaTableroPro.presupuestoEnviado,
  ColumnaTableroPro.aprobadoPorEmpezar,
  ColumnaTableroPro.enCurso,
  ColumnaTableroPro.pendienteConfirmacion,
  ColumnaTableroPro.pendienteCobro,
  ColumnaTableroPro.terminado,
];

/// Fase del tablero de un trabajo privado (no lleva presupuesto formal ni
/// pagos dentro de Repara): abierto = sin presupuestar, en curso y
/// terminado tal cual.
@visibleForTesting
ColumnaTableroPro columnaTableroPrivado(TrabajoProfesional t) =>
    switch (t.estado) {
      EstadoTrabajoProfesional.abierto => ColumnaTableroPro.sinPresupuestar,
      EstadoTrabajoProfesional.enCurso => ColumnaTableroPro.enCurso,
      EstadoTrabajoProfesional.terminado => ColumnaTableroPro.terminado,
    };

class TrabajosProTab extends StatefulWidget {
  const TrabajosProTab({super.key});

  @override
  State<TrabajosProTab> createState() => _TrabajosProTabState();
}

class _TrabajosProTabState extends State<TrabajosProTab> {
  _VistaTrabajosPro _vista = _VistaTrabajosPro.porTrabajo;
  _FiltroEstadoPro _filtro = _FiltroEstadoPro.activos;
  ColumnaTableroPro _columnaSeleccionada = ColumnaTableroPro.sinPresupuestar;
  // Compartido entre las vistas -- nunca hay dos montadas a la vez (un
  // único Expanded con switch), así que un solo controlador vale para todas.
  final _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  // Ayuda contextual solo la primera vez que se pulsa este botón en este
  // dispositivo (auditoría de calidad, noviembre 2026). Mismo mecanismo ya
  // usado en Hogar (PrimerUsoService + mostrarAyudaPrimerUso).
  Future<void> _nuevoTrabajoPrivado() async {
    await mostrarAyudaPrimerUso(
      context,
      clave: 'nuevo_trabajo_privado',
      icon: Icons.build_outlined,
      titulo: '¿Qué es un trabajo privado?',
      mensaje:
          'Un trabajo que lleva tú, sin depender de ninguna invitación de '
          'REPARA Hogar, para un cliente que todavía no tiene la app. '
          'Más tarde, si quiere, puedes vincularlo con su cuenta de REPARA '
          'Hogar desde la propia ficha del trabajo.',
    );
    if (!mounted) return;
    await mostrarEditorTrabajoProfesional(context);
  }

  void _alternarVista() => setState(
    () => _vista = _vista == _VistaTrabajosPro.tablero
        ? _VistaTrabajosPro.porTrabajo
        : _VistaTrabajosPro.tablero,
  );

  @override
  Widget build(BuildContext context) {
    final enTablero = _vista == _VistaTrabajosPro.tablero;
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
              'Trabajos',
              style: Theme.of(context).textTheme.displayMedium?.copyWith(
                fontSize: 26,
                color: Colors.white,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: _alternarVista,
            tooltip: enTablero ? 'Ver como lista' : 'Ver como tablero',
            icon: Icon(
              enTablero ? Icons.view_list_outlined : Icons.view_kanban_outlined,
            ),
          ),
          const BotonAjustesPro(),
        ],
      ),
      // Visible en todas las vistas: antes desaparecía en Tablero y
      // confundía (revisión de usabilidad, 2026-12-04).
      floatingActionButton: FloatingActionButton(
        onPressed: _nuevoTrabajoPrivado,
        tooltip: 'Nuevo trabajo',
        child: const Icon(Icons.add),
      ),
      body: Stack(
        children: [
          StreamBuilder<List<TrabajoProfesional>>(
            stream: TrabajoProfesionalService.streamTrabajos(),
            builder: (context, privadosSnapshot) {
              final privadosConVinculados =
                  privadosSnapshot.data ?? const <TrabajoProfesional>[];
              final privadosCargando =
                  !privadosSnapshot.hasData && !privadosSnapshot.hasError;
              return TrabajosProAgregadosBuilder(
                builder: (context, todos, cargando) {
                  final privados = _sinDuplicados(privadosConVinculados, todos);
                  if (todos.isEmpty && privados.isEmpty) {
                    if (cargando || privadosCargando) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    return _EstadoVacio(onCrear: _nuevoTrabajoPrivado);
                  }

                  return Column(
                    children: [
                      if (!enTablero)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            ReparaSpace.s4,
                            ReparaSpace.s3,
                            ReparaSpace.s4,
                            ReparaSpace.s3,
                          ),
                          child: SizedBox(
                            width: double.infinity,
                            child: SegmentedButton<_FiltroEstadoPro>(
                              showSelectedIcon: false,
                              segments: [
                                for (final f in _FiltroEstadoPro.values)
                                  ButtonSegment<_FiltroEstadoPro>(
                                    value: f,
                                    label: Text(
                                      _nombreFiltro(f),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                              ],
                              selected: {_filtro},
                              onSelectionChanged: (seleccion) =>
                                  setState(() => _filtro = seleccion.first),
                            ),
                          ),
                        )
                      else
                        const SizedBox(height: ReparaSpace.s3),
                      Expanded(
                        child: switch (_vista) {
                          _VistaTrabajosPro.porTrabajo => _ListaPorTrabajo(
                            trabajos: todos
                                .where((t) => _pasaFiltro(t, _filtro))
                                .toList(),
                            privados: privados
                                .where((t) => _pasaFiltroPrivado(t, _filtro))
                                .toList(),
                            filtro: _filtro,
                            hayFinalizados:
                                todos.any(
                                  (t) => _pasaFiltro(
                                    t,
                                    _FiltroEstadoPro.finalizados,
                                  ),
                                ) ||
                                privados.any(
                                  (t) => _pasaFiltroPrivado(
                                    t,
                                    _FiltroEstadoPro.finalizados,
                                  ),
                                ),
                            onVerFinalizados: () => setState(
                              () => _filtro = _FiltroEstadoPro.finalizados,
                            ),
                            scrollController: _scrollCtrl,
                          ),
                          // Sin filtro de estado: las fases ya filtran, y
                          // "Terminado" tiene su propia columna.
                          _VistaTrabajosPro.tablero => _Tablero(
                            trabajos: todos,
                            // Los privados también, en la fase que les toca
                            // (CEO, 2026-12-23: la lista y el tablero deben
                            // contar lo mismo).
                            privados: privados,
                            columnaSeleccionada: _columnaSeleccionada,
                            onColumnaSeleccionada: (c) =>
                                setState(() => _columnaSeleccionada = c),
                            scrollController: _scrollCtrl,
                          ),
                          // Sin punto de entrada desde el rediseño del
                          // 2026-12-04 (ver cabecera).
                          _VistaTrabajosPro.porCliente => _ListaPorCliente(
                            trabajos: todos,
                            scrollController: _scrollCtrl,
                          ),
                        },
                      ),
                    ],
                  );
                },
              );
            },
          ),
          ScrollToTopButton(scrollController: _scrollCtrl, left: 16),
        ],
      ),
    );
  }
}

class _EstadoVacio extends StatelessWidget {
  const _EstadoVacio({required this.onCrear});

  final VoidCallback onCrear;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(ReparaSpace.s6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: context.colors.brandTint,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.build_outlined,
                size: 32,
                color: context.colors.brand,
              ),
            ),
            const SizedBox(height: ReparaSpace.s4),
            Text(
              'Aquí verás todos tus trabajos',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: ReparaSpace.s2),
            Text(
              'Cuando un cliente te invite o crees uno tú, aparecerá aquí con su estado y lo que falta por hacer.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: ReparaSpace.s4),
            FilledButton(
              onPressed: onCrear,
              child: const Text('Crear un trabajo'),
            ),
          ],
        ),
      ),
    );
  }
}

void _abrirTrabajo(BuildContext context, TrabajoProAgregado t) {
  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => RegistroProDetailScreen(
        casaId: t.ref.casaId,
        elementoId: t.ref.elementoId,
        registroId: t.ref.registroId,
      ),
    ),
  );
}

/// Qué importe enseña una fila de trabajo (mejora del 2026-12-10: el
/// profesional veía el estado de cada trabajo pero no cuánto dinero había
/// en juego).
enum _TipoImporteFila { pendiente, total, estimado }

typedef _ImporteFilaDatos = ({_TipoImporteFila tipo, double importe});

/// Trabajo compartido con Hogar, con los datos que ya trae el agregado (sin
/// consultas extra):
/// - «Pendiente X €» si queda saldo por cobrar Y ya toca cobrarlo: el trabajo
///   está en «Pendiente de cobro» o «Terminado», o ya hay algún pago a
///   cuenta. Un trabajo aceptado que aún no ha empezado también tiene
///   "saldo" (nadie ha pagado nada), pero llamarlo pendiente confundiría.
/// - Si no, el total acordado: presupuesto aceptado + cambios aprobados.
/// - Sin presupuesto aceptado: nada.
_ImporteFilaDatos? _importeCompartido(TrabajoProAgregado t) {
  final saldo = t.saldoPendiente ?? 0;
  final tocaCobrar =
      t.columna == ColumnaTableroPro.pendienteCobro ||
      t.columna == ColumnaTableroPro.terminado ||
      t.totalPagado > 0;
  if (saldo > 0 && tocaCobrar) {
    return (tipo: _TipoImporteFila.pendiente, importe: saldo);
  }
  final aceptado = t.presupuestoAceptado;
  if (aceptado == null) return null;
  final total = aceptado.total + t.cambiosAprobados;
  if (total <= 0) return null;
  return (tipo: _TipoImporteFila.total, importe: total);
}

/// Trabajo privado: su importe estimado, si lo tiene. Un privado ya
/// vinculado no enseña nada: su cifra de verdad vive en el Registro de
/// Hogar, y el estimado del privado puede estar desfasado.
_ImporteFilaDatos? _importePrivado(TrabajoProfesional t) {
  final estimado = t.presupuestoEstimado;
  if (t.estaVinculado || estimado == null || estimado <= 0) return null;
  return (tipo: _TipoImporteFila.estimado, importe: estimado);
}

class _ImporteFila extends StatelessWidget {
  const _ImporteFila(this.datos);

  final _ImporteFilaDatos datos;

  /// null si no hay importe: la fila vuelve a su chevron de siempre.
  static Widget? si(_ImporteFilaDatos? datos) =>
      datos == null ? null : _ImporteFila(datos);

  @override
  Widget build(BuildContext context) {
    final cifra = '${datos.importe.euros} €';
    final (texto, etiqueta, color) = switch (datos.tipo) {
      _TipoImporteFila.pendiente => (
        'Pendiente $cifra',
        'Pendiente de cobro: $cifra',
        context.colors.warningText,
      ),
      _TipoImporteFila.total => (cifra, 'Total: $cifra', context.colors.ink),
      _TipoImporteFila.estimado => (
        '≈ $cifra',
        'Importe estimado: $cifra',
        context.colors.inkMuted,
      ),
    };
    // Tope de ancho + amountFit: en móviles estrechos o con el texto del
    // sistema muy grande, la cifra se encoge entera en vez de desbordar la
    // fila o comerse el título (nunca se trunca un importe).
    final anchoMax = MediaQuery.sizeOf(context).width * 0.4;
    return Semantics(
      label: etiqueta,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: anchoMax),
            child: ReparaText.amountFit(
              texto,
              style: ReparaText.amount(context).copyWith(color: color),
              alignment: Alignment.centerRight,
            ),
          ),
          const SizedBox(width: ReparaSpace.s1),
          Icon(Icons.chevron_right, color: context.colors.inkMuted, size: 20),
        ],
      ),
    );
  }
}

class _ListaPorTrabajo extends StatelessWidget {
  const _ListaPorTrabajo({
    required this.trabajos,
    required this.privados,
    required this.filtro,
    required this.hayFinalizados,
    required this.onVerFinalizados,
    required this.scrollController,
  });

  /// Ya filtrados por [filtro].
  final List<TrabajoProAgregado> trabajos;
  final List<TrabajoProfesional> privados;
  final _FiltroEstadoPro filtro;
  final bool hayFinalizados;
  final VoidCallback onVerFinalizados;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    if (trabajos.isEmpty && privados.isEmpty) {
      final mensaje = switch (filtro) {
        _FiltroEstadoPro.activos => 'No tienes trabajos en marcha.',
        _FiltroEstadoPro.cobroPendiente => 'No tienes cobros pendientes.',
        _FiltroEstadoPro.finalizados => 'Aún no has terminado ningún trabajo.',
      };
      return ListView(
        controller: scrollController,
        padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s4),
        children: [
          EmptyHint(message: mensaje, icon: Icons.inbox_outlined),
          if (filtro == _FiltroEstadoPro.activos && hayFinalizados)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onVerFinalizados,
                child: const Text('Ver finalizados'),
              ),
            ),
        ],
      );
    }
    // Una sola lista: compartidos con Hogar y privados juntos. Que un
    // trabajo sea privado es un atributo de la fila, no un grupo aparte.
    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(
        ReparaSpace.s4,
        0,
        ReparaSpace.s4,
        ReparaSpace.s4,
      ),
      children: [
        IosSection(
          rows: [
            for (final t in trabajos)
              IosRow(
                icon: Icons.build_outlined,
                iconColor: context.colors.brand,
                imageUrl: t.ref.fotoUrl,
                title: t.ref.registroTitulo,
                subtitle:
                    '${t.ref.casaNombre} · ${nombreColumnaTableroPro(t.columna)}',
                trailing: _ImporteFila.si(_importeCompartido(t)),
                onTap: () => _abrirTrabajo(context, t),
              ),
            for (final t in privados)
              IosRow(
                icon: t.estaVinculado ? Icons.link : Icons.lock_outline,
                iconColor: t.estaVinculado
                    ? context.colors.success
                    : context.colors.brand,
                title: t.titulo,
                subtitle: t.estaVinculado
                    ? '${t.clienteNombre} · Vinculado a REPARA Hogar'
                    : '${t.clienteNombre} · Privado · ${nombreEstadoTrabajoProfesional(t.estado)}',
                trailing: _ImporteFila.si(_importePrivado(t)),
                onTap: () =>
                    mostrarEditorTrabajoProfesional(context, existente: t),
              ),
          ],
        ),
      ],
    );
  }
}

/// Tablero por fases -- en vez de columnas horizontales con scroll infinito
/// (incómodo en móvil), un selector de fase + la lista de esa fase sola,
/// tal como decidió el plan de esta ampliación.
class _Tablero extends StatelessWidget {
  const _Tablero({
    required this.trabajos,
    required this.privados,
    required this.columnaSeleccionada,
    required this.onColumnaSeleccionada,
    required this.scrollController,
  });

  final List<TrabajoProAgregado> trabajos;
  final List<TrabajoProfesional> privados;
  final ColumnaTableroPro columnaSeleccionada;
  final ValueChanged<ColumnaTableroPro> onColumnaSeleccionada;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    final porColumna = <ColumnaTableroPro, List<TrabajoProAgregado>>{
      for (final c in _columnasTablero) c: [],
    };
    for (final t in trabajos) {
      if (t.columna == ColumnaTableroPro.archivado) continue;
      porColumna[t.columna]?.add(t);
    }
    final privadosPorColumna = <ColumnaTableroPro, List<TrabajoProfesional>>{
      for (final c in _columnasTablero) c: [],
    };
    for (final t in privados) {
      privadosPorColumna[columnaTableroPrivado(t)]!.add(t);
    }
    int cuenta(ColumnaTableroPro c) =>
        (porColumna[c]?.length ?? 0) + (privadosPorColumna[c]?.length ?? 0);
    String etiqueta(ColumnaTableroPro c) =>
        '${nombreColumnaTableroPro(c)} (${cuenta(c)})';

    return Column(
      children: [
        // Fase con el mismo botón de filtro que el resto de Pro (CEO,
        // 2026-12-23: nada de pastillas).
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s4),
          child: BotonFiltro(
            key: const ValueKey('tablero-filtro-fase'),
            icono: Icons.view_kanban_outlined,
            etiqueta: 'Fase',
            valor: etiqueta(columnaSeleccionada),
            onTap: () async {
              final o = await elegirOpcionFiltro<ColumnaTableroPro>(
                context,
                titulo: 'Fase',
                actual: columnaSeleccionada,
                opciones: [
                  for (final c in _columnasTablero)
                    OpcionFiltro(c, etiqueta(c)),
                ],
              );
              final elegida = o?.valor;
              if (elegida != null) onColumnaSeleccionada(elegida);
            },
          ),
        ),
        const SizedBox(height: ReparaSpace.s3),
        Expanded(
          child: Builder(
            builder: (context) {
              final lista = porColumna[columnaSeleccionada] ?? [];
              final listaPrivados =
                  privadosPorColumna[columnaSeleccionada] ?? const [];
              if (lista.isEmpty && listaPrivados.isEmpty) {
                return const EmptyHint(
                  message: 'Nada en esta fase ahora mismo.',
                  icon: Icons.inbox_outlined,
                );
              }
              return ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(
                  ReparaSpace.s4,
                  0,
                  ReparaSpace.s4,
                  ReparaSpace.s4,
                ),
                children: [
                  IosSection(
                    rows: lista
                        .map(
                          (t) => IosRow(
                            icon: Icons.build_outlined,
                            iconColor: context.colors.brand,
                            imageUrl: t.ref.fotoUrl,
                            title: t.ref.registroTitulo,
                            subtitle: t.ref.casaNombre,
                            trailing: _ImporteFila.si(
                              _importeCompartido(t),
                            ),
                            onTap: () => _abrirTrabajo(context, t),
                          ),
                        )
                        .followedBy([
                          for (final t in listaPrivados)
                            IosRow(
                              icon: Icons.lock_outline,
                              iconColor: context.colors.brand,
                              title: t.titulo,
                              subtitle: '${t.clienteNombre} · Privado',
                              trailing: _ImporteFila.si(_importePrivado(t)),
                              onTap: () => mostrarEditorTrabajoProfesional(
                                context,
                                existente: t,
                              ),
                            ),
                        ])
                        .toList(),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ListaPorCliente extends StatelessWidget {
  const _ListaPorCliente({
    required this.trabajos,
    required this.scrollController,
  });

  final List<TrabajoProAgregado> trabajos;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) {
    // "Por cliente" solo agrupa trabajos compartidos con REPARA Hogar (los
    // privados no tienen casaId) -- sin este chequeo, un profesional con
    // solo clientes privados (o con el filtro de arriba sin resultados)
    // veía esta vista completamente en blanco bajo los chips, sin ningún
    // icono ni texto (auditoría de calidad, noviembre 2026). Mismo
    // EmptyHint que ya usa _ListaPorTrabajo para el mismo caso en "Lista".
    if (trabajos.isEmpty) {
      return const EmptyHint(
        message: 'Ningún trabajo con este filtro.',
        icon: Icons.filter_alt_off_outlined,
      );
    }
    final porCasa = <String, List<TrabajoProAgregado>>{};
    for (final t in trabajos) {
      porCasa.putIfAbsent(t.ref.casaId, () => []).add(t);
    }
    final casas = porCasa.entries.toList();
    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(
        ReparaSpace.s4,
        0,
        ReparaSpace.s4,
        ReparaSpace.s4,
      ),
      itemCount: casas.length,
      itemBuilder: (context, i) {
        final entry = casas[i];
        final trabajosDeEstaCasa = entry.value;
        return Card(
          margin: const EdgeInsets.only(bottom: ReparaSpace.s2),
          clipBehavior: Clip.antiAlias,
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              leading: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: context.colors.brandTint,
                  borderRadius: BorderRadius.circular(ReparaRadius.sm),
                ),
                child: Icon(
                  Icons.house_outlined,
                  size: 19,
                  color: context.colors.brand,
                ),
              ),
              title: Text(
                trabajosDeEstaCasa.first.ref.casaNombre,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              subtitle: Text(
                '${trabajosDeEstaCasa.length} trabajo${trabajosDeEstaCasa.length == 1 ? '' : 's'}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              childrenPadding: const EdgeInsets.only(bottom: ReparaSpace.s2),
              children: [
                for (var i = 0; i < trabajosDeEstaCasa.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 56,
                      color: context.colors.inkMuted.withValues(alpha: 0.14),
                    ),
                  IosRow(
                    icon: Icons.build_outlined,
                    iconColor: context.colors.brand,
                    imageUrl: trabajosDeEstaCasa[i].ref.fotoUrl,
                    title: trabajosDeEstaCasa[i].ref.registroTitulo,
                    subtitle: nombreColumnaTableroPro(
                      trabajosDeEstaCasa[i].columna,
                    ),
                    onTap: () => _abrirTrabajo(context, trabajosDeEstaCasa[i]),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
