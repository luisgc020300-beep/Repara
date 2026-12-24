// apps/repara_pro/lib/screens/filtros_trabajo_pro.dart
//
// Filtros «Cliente» y «Trabajo» de Pagos, Presupuestos y Documentos de Pro.
//
// Cliente por PERSONAS con sus viviendas (CEO, 2026-12-24). El nombre de
// la persona sale del cliente del trabajo privado que vinculó ese trabajo
// con Repara Hogar (TrabajoProfesional.clienteNombre, con
// vinculo.registroId = el trabajo): Pro no tiene ningún otro dato del
// propietario (ni la invitación ni el registro guardan su nombre).
//
// Cada vivienda aparece UNA sola vez: si alguno de sus trabajos tiene
// cliente conocido, va con esa persona (y todos sus trabajos cuentan como
// de esa persona); las que no tienen ninguno van a «Viviendas sin cliente
// asignado». Elegir una persona filtra todas sus viviendas; elegir una
// vivienda, solo esa.
//
// Filtros encadenados: con un cliente elegido, «Trabajo» solo ofrece sus
// trabajos; si cambia el cliente y el trabajo elegido no es suyo, se
// limpia; si se elige primero un trabajo, el cliente se rellena con el
// suyo (su persona o, si no tiene, su vivienda).
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/filtros_lista.dart';
import 'package:repara_ui/referencia_trabajo.dart';

import '../models/trabajo_profesional.dart';
import '../services/trabajo_profesional_service.dart';
import 'trabajo_pro_agregado.dart';

/// «T-7K3F · Caldera».
String etiquetaTrabajoPro(TrabajoProAgregado t) =>
    '${referenciaTrabajo(t.ref.registroId)} · ${t.ref.registroTitulo}';

/// registroId → nombre del cliente, para los trabajos vinculados desde un
/// trabajo privado.
Map<String, String> nombresClientePorRegistro(
  List<TrabajoProfesional> privados,
) => {
  for (final p in privados)
    if (p.vinculo != null &&
        p.vinculo!.registroId.isNotEmpty &&
        p.clienteNombre.trim().isNotEmpty)
      p.vinculo!.registroId: p.clienteNombre.trim(),
};

String _trabajosTexto(int n) => n == 1 ? '1 trabajo' : '$n trabajos';

class ViviendaClientePro {
  const ViviendaClientePro({
    required this.casaId,
    required this.nombre,
    required this.trabajos,
  });

  final String casaId;
  final String nombre;
  final int trabajos;

  String get clave => 'v:$casaId';
  String get detalle => _trabajosTexto(trabajos);
}

class PersonaClientePro {
  const PersonaClientePro({required this.nombre, required this.viviendas});

  final String nombre;
  final List<ViviendaClientePro> viviendas;

  String get clave => 'p:${nombre.toLowerCase()}';
  int get trabajos => viviendas.fold(0, (a, v) => a + v.trabajos);

  /// «2 viviendas · 3 trabajos».
  String get detalle => viviendas.length == 1
      ? '${viviendas.single.nombre} · ${_trabajosTexto(trabajos)}'
      : '${viviendas.length} viviendas · ${_trabajosTexto(trabajos)}';

  /// «AL» para «Ana López».
  String get iniciales {
    final partes = nombre
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (partes.isEmpty) return '?';
    final letras = partes.length == 1
        ? partes.first.substring(0, 1)
        : '${partes.first.substring(0, 1)}${partes[1].substring(0, 1)}';
    return letras.toUpperCase();
  }
}

/// Personas y viviendas de los trabajos del profesional, sin repetir
/// viviendas (ver la cabecera del archivo).
class IndiceClientesPro {
  IndiceClientesPro._(this._personaDeCasa, this.personas, this.sinCliente);

  factory IndiceClientesPro(
    List<TrabajoProAgregado> trabajos, [
    Map<String, String> nombres = const {},
  ]) {
    final nombresPorCasa = <String, Map<String, int>>{};
    final trabajosPorCasa = <String, int>{};
    final nombreCasa = <String, String>{};
    for (final t in trabajos) {
      final casa = t.ref.casaId;
      trabajosPorCasa[casa] = (trabajosPorCasa[casa] ?? 0) + 1;
      final n = t.ref.casaNombre.trim();
      if (n.isNotEmpty || !nombreCasa.containsKey(casa)) {
        nombreCasa[casa] = n.isEmpty ? 'Vivienda sin nombre' : n;
      }
      final cliente = nombres[t.ref.registroId];
      final cuenta = nombresPorCasa.putIfAbsent(casa, () => {});
      if (cliente != null) cuenta[cliente] = (cuenta[cliente] ?? 0) + 1;
    }
    // La persona de cada casa: el cliente con más trabajos en ella (a
    // igualdad, por orden alfabético).
    final personaDeCasa = <String, String?>{
      for (final e in nombresPorCasa.entries)
        e.key: e.value.isEmpty
            ? null
            : (e.value.entries.toList()..sort((a, b) {
                    final c = b.value.compareTo(a.value);
                    return c != 0
                        ? c
                        : a.key.toLowerCase().compareTo(b.key.toLowerCase());
                  }))
                  .first
                  .key,
    };
    ViviendaClientePro vivienda(String casa) => ViviendaClientePro(
      casaId: casa,
      nombre: nombreCasa[casa]!,
      trabajos: trabajosPorCasa[casa]!,
    );
    int porNombre(ViviendaClientePro a, ViviendaClientePro b) =>
        a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase());

    final casasDePersona = <String, List<ViviendaClientePro>>{};
    final nombreVisible = <String, String>{};
    final sinCliente = <ViviendaClientePro>[];
    for (final e in personaDeCasa.entries) {
      final persona = e.value;
      if (persona == null) {
        sinCliente.add(vivienda(e.key));
      } else {
        final clave = persona.toLowerCase();
        nombreVisible.putIfAbsent(clave, () => persona);
        casasDePersona.putIfAbsent(clave, () => []).add(vivienda(e.key));
      }
    }
    final personas = [
      for (final e in casasDePersona.entries)
        PersonaClientePro(
          nombre: nombreVisible[e.key]!,
          viviendas: e.value..sort(porNombre),
        ),
    ]..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
    return IndiceClientesPro._(personaDeCasa, personas, sinCliente..sort(porNombre));
  }

  static final vacio = IndiceClientesPro(const []);

  final Map<String, String?> _personaDeCasa;
  final List<PersonaClientePro> personas;
  final List<ViviendaClientePro> sinCliente;

  String? _personaDe(TrabajoProAgregado t) => _personaDeCasa[t.ref.casaId];

  /// Valor del filtro para el cliente de [t]: su persona o, si su vivienda
  /// no tiene cliente asignado, la vivienda.
  String claveClienteDe(TrabajoProAgregado t) {
    final p = _personaDe(t);
    return p == null ? 'v:${t.ref.casaId}' : 'p:${p.toLowerCase()}';
  }

  /// true si [t] pasa el filtro de cliente [filtro] (null = todos).
  bool acepta(String? filtro, TrabajoProAgregado t) {
    if (filtro == null) return true;
    if (filtro.startsWith('v:')) return filtro == 'v:${t.ref.casaId}';
    final p = _personaDe(t);
    return p != null && filtro == 'p:${p.toLowerCase()}';
  }

  /// Texto del botón para el cliente elegido: la persona o «casa · persona».
  String? etiqueta(String? filtro) {
    if (filtro == null) return null;
    for (final p in personas) {
      if (p.clave == filtro) return p.nombre;
      for (final v in p.viviendas) {
        if (v.clave == filtro) return '${v.nombre} · ${p.nombre}';
      }
    }
    for (final v in sinCliente) {
      if (v.clave == filtro) return v.nombre;
    }
    return null;
  }
}

/// Opciones del filtro Trabajo: solo los trabajos del cliente elegido.
List<OpcionFiltro<String>> opcionesTrabajoPro(
  List<TrabajoProAgregado> trabajos, {
  String? cliente,
  IndiceClientesPro? indice,
}) => [
  const OpcionFiltro<String>(null, 'Todos los trabajos'),
  for (final t in trabajos)
    if (indice == null || indice.acepta(cliente, t))
      OpcionFiltro(
        t.ref.registroId,
        etiquetaTrabajoPro(t),
        detalle: t.ref.casaNombre,
      ),
];

/// Trabajo elegido tras cambiar el cliente a [cliente]: se mantiene si es
/// de ese cliente; si no, se limpia.
String? trabajoTrasElegirClientePro({
  required String? cliente,
  required String? trabajoId,
  required List<TrabajoProAgregado> trabajos,
  required IndiceClientesPro indice,
}) {
  if (trabajoId == null || cliente == null) return trabajoId;
  final t = trabajos.where((t) => t.ref.registroId == trabajoId).firstOrNull;
  if (t == null || !indice.acepta(cliente, t)) return null;
  return trabajoId;
}

/// Cliente tras elegir el trabajo [trabajoId]: si no había cliente (o no
/// era el suyo), se rellena con el del trabajo.
String? clienteTrasElegirTrabajoPro({
  required String? cliente,
  required String? trabajoId,
  required List<TrabajoProAgregado> trabajos,
  required IndiceClientesPro indice,
}) {
  if (trabajoId == null) return cliente;
  final t = trabajos.where((t) => t.ref.registroId == trabajoId).firstOrNull;
  if (t == null) return cliente;
  if (cliente != null && indice.acepta(cliente, t)) return cliente;
  return indice.claveClienteDe(t);
}

/// Escucha los trabajos privados del profesional y da el mapa
/// registroId → nombre del cliente (ver [nombresClientePorRegistro]).
class NombresClienteProBuilder extends StatefulWidget {
  const NombresClienteProBuilder({required this.builder, super.key});

  final Widget Function(BuildContext context, Map<String, String> nombres)
  builder;

  @override
  State<NombresClienteProBuilder> createState() =>
      _NombresClienteProBuilderState();
}

class _NombresClienteProBuilderState extends State<NombresClienteProBuilder> {
  late final Stream<List<TrabajoProfesional>> _privados =
      TrabajoProfesionalService.streamTrabajos();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<TrabajoProfesional>>(
      stream: _privados,
      builder: (context, snapshot) => widget.builder(
        context,
        nombresClientePorRegistro(snapshot.data ?? const []),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Selector «Cliente»
// ---------------------------------------------------------------------

/// Abre el selector de cliente. Devuelve `(valor: ...)` con lo elegido
/// (valor null = «Todos los clientes») o null si se cierra sin elegir.
Future<({String? valor})?> elegirClientePro(
  BuildContext context, {
  required IndiceClientesPro indice,
  required String? actual,
}) {
  return showModalBottomSheet<({String? valor})>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(ReparaRadius.lg),
      ),
    ),
    builder: (sheetContext) => SelectorClientePro(
      indice: indice,
      actual: actual,
      onElegir: (v) => Navigator.pop(sheetContext, (valor: v)),
    ),
  );
}

/// Contenido del selector: buscador, «Todos los clientes», una tarjeta por
/// persona (una fila si tiene una vivienda; si tiene varias, la persona y
/// debajo sus viviendas unidas por una línea guía) y al final las
/// viviendas sin cliente asignado.
class SelectorClientePro extends StatefulWidget {
  const SelectorClientePro({
    required this.indice,
    required this.actual,
    required this.onElegir,
    super.key,
  });

  final IndiceClientesPro indice;
  final String? actual;
  final ValueChanged<String?> onElegir;

  @override
  State<SelectorClientePro> createState() => _SelectorClienteProState();
}

class _SelectorClienteProState extends State<SelectorClientePro> {
  String _busqueda = '';

  bool _coincide(String texto) =>
      texto.toLowerCase().contains(_busqueda.trim().toLowerCase());

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final q = _busqueda.trim();
    final personas = [
      for (final p in widget.indice.personas)
        if (q.isEmpty ||
            _coincide(p.nombre) ||
            p.viviendas.any((v) => _coincide(v.nombre)))
          p,
    ];
    final sinCliente = [
      for (final v in widget.indice.sinCliente)
        if (q.isEmpty || _coincide(v.nombre)) v,
    ];
    final textos = Theme.of(context).textTheme;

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
                child: Text('Cliente', style: textos.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s4),
                child: TextField(
                  key: const ValueKey('cliente-buscar'),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Buscar por cliente o casa',
                  ),
                  onChanged: (v) => setState(() => _busqueda = v),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(
                    ReparaSpace.s4,
                    ReparaSpace.s3,
                    ReparaSpace.s4,
                    ReparaSpace.s4,
                  ),
                  children: [
                    _Grupo(
                      children: [
                        _FilaSelector(
                          key: const ValueKey('cliente-todos'),
                          icono: Icon(Icons.groups_outlined, color: c.brand),
                          titulo: 'Todos los clientes',
                          elegida: widget.actual == null,
                          onTap: () => widget.onElegir(null),
                        ),
                      ],
                    ),
                    for (final p in personas) ...[
                      const SizedBox(height: ReparaSpace.s2),
                      _Grupo(
                        key: ValueKey('cliente-grupo-${p.clave}'),
                        children: [
                          _FilaSelector(
                            key: ValueKey('cliente-${p.clave}'),
                            icono: _Avatar(p.iniciales),
                            titulo: p.nombre,
                            negrita: true,
                            detalle: p.detalle,
                            iconoDetalle: p.viviendas.length == 1
                                ? Icons.home_outlined
                                : null,
                            elegida:
                                widget.actual == p.clave ||
                                (p.viviendas.length == 1 &&
                                    widget.actual == p.viviendas.single.clave),
                            onTap: () => widget.onElegir(p.clave),
                          ),
                          if (p.viviendas.length > 1)
                            for (final v in p.viviendas)
                              _FilaVivienda(
                                vivienda: v,
                                guia: true,
                                elegida: widget.actual == v.clave,
                                onTap: () => widget.onElegir(v.clave),
                              ),
                        ],
                      ),
                    ],
                    if (sinCliente.isNotEmpty) ...[
                      const SizedBox(height: ReparaSpace.s5),
                      Text(
                        'Viviendas sin cliente asignado',
                        key: const ValueKey('cliente-sin-asignar'),
                        style: textos.titleSmall?.copyWith(color: c.ink),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Casas vinculadas desde Repara Hogar sin nombre de cliente',
                        style: textos.bodySmall?.copyWith(color: c.inkMuted),
                      ),
                      const SizedBox(height: ReparaSpace.s2),
                      _Grupo(
                        children: [
                          for (final v in sinCliente)
                            _FilaVivienda(
                              vivienda: v,
                              guia: false,
                              elegida: widget.actual == v.clave,
                              onTap: () => widget.onElegir(v.clave),
                            ),
                        ],
                      ),
                    ],
                    if (q.isNotEmpty && personas.isEmpty && sinCliente.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(ReparaSpace.s4),
                        child: Text(
                          'Ningún cliente ni casa con «$q».',
                          style: textos.bodyMedium?.copyWith(color: c.ink),
                        ),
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

/// Tarjeta que agrupa una persona con sus viviendas (o una lista suelta).
class _Grupo extends StatelessWidget {
  const _Grupo({required this.children, super.key});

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
        children: children,
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.iniciales);

  final String iniciales;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.brandTint, shape: BoxShape.circle),
      child: Text(
        iniciales,
        maxLines: 1,
        style: TextStyle(
          color: c.ink,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
      ),
    );
  }
}

class _Check extends StatelessWidget {
  const _Check();

  @override
  Widget build(BuildContext context) =>
      Icon(Icons.check, color: context.colors.brand, size: 22);
}

class _FilaSelector extends StatelessWidget {
  const _FilaSelector({
    required this.icono,
    required this.titulo,
    required this.elegida,
    required this.onTap,
    this.detalle,
    this.iconoDetalle,
    this.negrita = false,
    super.key,
  });

  final Widget icono;
  final String titulo;
  final String? detalle;
  final IconData? iconoDetalle;
  final bool negrita;
  final bool elegida;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final textos = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Container(
        color: elegida ? c.brandTint : null,
        padding: const EdgeInsets.symmetric(
          horizontal: ReparaSpace.s3,
          vertical: 10,
        ),
        child: Row(
          children: [
            SizedBox(width: 36, child: Center(child: icono)),
            const SizedBox(width: ReparaSpace.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: (negrita ? textos.titleSmall : textos.bodyLarge)
                        ?.copyWith(
                          color: c.ink,
                          fontWeight: negrita ? FontWeight.w700 : null,
                        ),
                  ),
                  if (detalle != null)
                    Row(
                      children: [
                        if (iconoDetalle != null) ...[
                          Icon(iconoDetalle, size: 14, color: c.inkMuted),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                          child: Text(
                            detalle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textos.bodySmall?.copyWith(
                              color: c.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            if (elegida) const _Check(),
          ],
        ),
      ),
    );
  }
}

/// Vivienda dentro de una persona (sangrada, con línea guía) o suelta.
class _FilaVivienda extends StatelessWidget {
  const _FilaVivienda({
    required this.vivienda,
    required this.guia,
    required this.elegida,
    required this.onTap,
  });

  final ViviendaClientePro vivienda;
  final bool guia;
  final bool elegida;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final textos = Theme.of(context).textTheme;
    return InkWell(
      key: ValueKey('cliente-${vivienda.clave}'),
      onTap: onTap,
      child: Container(
        color: elegida ? c.brandTint : null,
        padding: EdgeInsets.only(left: guia ? ReparaSpace.s3 : 0),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (guia)
                // Línea guía que une la vivienda con su persona, centrada
                // bajo el avatar.
                SizedBox(
                  width: 36,
                  child: Center(
                    child: Container(width: 2, color: c.border),
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    ReparaSpace.s3,
                    10,
                    ReparaSpace.s3,
                    10,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.home_outlined, size: 20, color: c.inkMuted),
                      const SizedBox(width: ReparaSpace.s2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              vivienda.nombre,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textos.bodyLarge?.copyWith(color: c.ink),
                            ),
                            Text(
                              vivienda.detalle,
                              maxLines: 1,
                              style: textos.bodySmall?.copyWith(
                                color: c.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (elegida) const _Check(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
