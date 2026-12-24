// apps/repara_pro/lib/screens/filtros_trabajo_pro.dart
//
// Filtros «Cliente» y «Trabajo» de Pagos, Presupuestos y Documentos de Pro.
//
// Cliente por PERSONAS con sus viviendas debajo (CEO, 2026-12-24): elegir
// una persona filtra todas sus viviendas; elegir una vivienda, solo esa.
// El nombre de la persona sale del cliente del trabajo privado que vinculó
// ese trabajo con Repara Hogar (TrabajoProfesional.clienteNombre, con
// vinculo.registroId = el trabajo). Pro no tiene ningún otro dato del
// propietario (ni la invitación ni el registro guardan su nombre), así que
// las viviendas sin ese vínculo se agrupan en «Sin nombre de cliente» y se
// muestran por el nombre de la casa.
//
// Filtros encadenados: con un cliente elegido, «Trabajo» solo ofrece sus
// trabajos; si cambia el cliente y el trabajo elegido no es suyo, se
// limpia; si se elige primero un trabajo, el cliente se rellena con el
// suyo.
import 'package:flutter/material.dart';
import 'package:repara_ui/filtros_lista.dart';
import 'package:repara_ui/referencia_trabajo.dart';

import '../models/trabajo_profesional.dart';
import '../services/trabajo_profesional_service.dart';
import 'trabajo_pro_agregado.dart';

/// «T-7K3F · Caldera».
String etiquetaTrabajoPro(TrabajoProAgregado t) =>
    '${referenciaTrabajo(t.ref.registroId)} · ${t.ref.registroTitulo}';

const textoSinNombreCliente = 'Sin nombre de cliente';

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

String? _nombreDe(TrabajoProAgregado t, Map<String, String> nombres) =>
    nombres[t.ref.registroId];

/// Valor del filtro para la persona de [t] («p:Ana López»; «p:» = sin
/// nombre de cliente).
String clavePersonaPro(TrabajoProAgregado t, Map<String, String> nombres) =>
    'p:${(_nombreDe(t, nombres) ?? '').toLowerCase()}';

/// Valor del filtro para la vivienda de [t] dentro de su persona.
String claveViviendaPro(TrabajoProAgregado t, Map<String, String> nombres) =>
    'v:${clavePersonaPro(t, nombres)}|${t.ref.casaId}';

/// true si [t] pasa el filtro de cliente [filtro] (null = todos).
bool clienteAceptaPro(
  String? filtro,
  TrabajoProAgregado t,
  Map<String, String> nombres,
) {
  if (filtro == null) return true;
  if (filtro.startsWith('v:')) return claveViviendaPro(t, nombres) == filtro;
  return clavePersonaPro(t, nombres) == filtro;
}

String _nombreCasa(TrabajoProAgregado t) {
  final c = t.ref.casaNombre.trim();
  return c.isEmpty ? 'Vivienda sin nombre' : c;
}

/// Texto del botón para el cliente elegido: la persona o «casa · persona».
String? etiquetaClientePro(
  String? filtro,
  List<TrabajoProAgregado> trabajos,
  Map<String, String> nombres,
) {
  if (filtro == null) return null;
  for (final t in trabajos) {
    if (!clienteAceptaPro(filtro, t, nombres)) continue;
    final persona = _nombreDe(t, nombres) ?? textoSinNombreCliente;
    if (filtro.startsWith('v:')) {
      return _nombreDe(t, nombres) == null
          ? _nombreCasa(t)
          : '${_nombreCasa(t)} · $persona';
    }
    return persona;
  }
  return null;
}

/// Opciones del filtro Cliente: cada persona y, debajo y sangradas, sus
/// viviendas. Las personas con nombre por orden alfabético y al final
/// «Sin nombre de cliente».
List<OpcionFiltro<String>> opcionesClientePro(
  List<TrabajoProAgregado> trabajos, {
  Map<String, String> nombres = const {},
}) {
  final personas = <String, ({String nombre, Map<String, String> casas})>{};
  for (final t in trabajos) {
    final clave = clavePersonaPro(t, nombres);
    final p = personas.putIfAbsent(
      clave,
      () => (
        nombre: _nombreDe(t, nombres) ?? textoSinNombreCliente,
        casas: <String, String>{},
      ),
    );
    p.casas.putIfAbsent(claveViviendaPro(t, nombres), () => _nombreCasa(t));
  }
  final claves = personas.keys.toList()
    ..sort((a, b) {
      if (a == 'p:') return 1;
      if (b == 'p:') return -1;
      return a.compareTo(b);
    });
  return [
    const OpcionFiltro<String>(null, 'Todos los clientes'),
    for (final clave in claves) ...[
      OpcionFiltro(
        clave,
        personas[clave]!.nombre,
        detalle: personas[clave]!.casas.length == 1
            ? '1 vivienda'
            : '${personas[clave]!.casas.length} viviendas',
      ),
      for (final casa
          in (personas[clave]!.casas.entries.toList()
            ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()))))
        OpcionFiltro(casa.key, casa.value, sangrado: true),
    ],
  ];
}

/// Opciones del filtro Trabajo: solo los trabajos del cliente elegido.
List<OpcionFiltro<String>> opcionesTrabajoPro(
  List<TrabajoProAgregado> trabajos, {
  String? cliente,
  Map<String, String> nombres = const {},
}) => [
  const OpcionFiltro<String>(null, 'Todos los trabajos'),
  for (final t in trabajos)
    if (clienteAceptaPro(cliente, t, nombres))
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
  Map<String, String> nombres = const {},
}) {
  if (trabajoId == null || cliente == null) return trabajoId;
  final t = trabajos.where((t) => t.ref.registroId == trabajoId).firstOrNull;
  if (t == null || !clienteAceptaPro(cliente, t, nombres)) return null;
  return trabajoId;
}

/// Cliente tras elegir el trabajo [trabajoId]: si no había cliente (o no
/// era el suyo), se rellena con la persona del trabajo.
String? clienteTrasElegirTrabajoPro({
  required String? cliente,
  required String? trabajoId,
  required List<TrabajoProAgregado> trabajos,
  Map<String, String> nombres = const {},
}) {
  if (trabajoId == null) return cliente;
  final t = trabajos.where((t) => t.ref.registroId == trabajoId).firstOrNull;
  if (t == null) return cliente;
  if (cliente != null && clienteAceptaPro(cliente, t, nombres)) return cliente;
  return clavePersonaPro(t, nombres);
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
