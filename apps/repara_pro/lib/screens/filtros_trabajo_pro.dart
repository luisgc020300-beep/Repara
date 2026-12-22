// apps/repara_pro/lib/screens/filtros_trabajo_pro.dart
//
// Opciones de los filtros «Cliente» y «Trabajo» de Pagos y Documentos de
// Pro (diseño 2026-12-22, secciones 2.3 y 2.5), sacadas de los trabajos del
// profesional. El cliente es casaNombre -- nunca el nombre ni el contacto
// del propietario (privacidad de Fase 2).
import 'package:repara_ui/filtros_lista.dart';
import 'package:repara_ui/referencia_trabajo.dart';

import 'trabajo_pro_agregado.dart';

/// «T-7K3F · Caldera».
String etiquetaTrabajoPro(TrabajoProAgregado t) =>
    '${referenciaTrabajo(t.ref.registroId)} · ${t.ref.registroTitulo}';

List<OpcionFiltro<String>> opcionesClientePro(
  List<TrabajoProAgregado> trabajos,
) {
  final clientes =
      trabajos
          .map((t) => t.ref.casaNombre.trim())
          .where((c) => c.isNotEmpty)
          .toSet()
          .toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return [
    const OpcionFiltro<String>(null, 'Todos los clientes'),
    for (final c in clientes) OpcionFiltro(c, c),
  ];
}

List<OpcionFiltro<String>> opcionesTrabajoPro(
  List<TrabajoProAgregado> trabajos,
) => [
  const OpcionFiltro<String>(null, 'Todos los trabajos'),
  for (final t in trabajos)
    OpcionFiltro(
      t.ref.registroId,
      etiquetaTrabajoPro(t),
      detalle: t.ref.casaNombre,
    ),
];
