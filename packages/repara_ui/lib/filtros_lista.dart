// packages/repara_ui/lib/filtros_lista.dart
//
// Filtros de las listas de Pagos y Documentos (diseño Pro/Hogar homogéneo,
// CEO 2026-12-22, sección 4 «FiltrosLista»): un chip por filtro que abre
// una hoja con las opciones, y un periodo que admite «Todo», «Este mes», un
// mes concreto o un trimestre (1.º-4.º, con año -- la profesora del CEO lo
// pidió por el trimestral de autónomos). Todo se filtra en el cliente, sin
// consultas ni índices nuevos.
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';

enum TipoPeriodo { todo, esteMes, mes, trimestre }

const _nombresMes = [
  'Enero',
  'Febrero',
  'Marzo',
  'Abril',
  'Mayo',
  'Junio',
  'Julio',
  'Agosto',
  'Septiembre',
  'Octubre',
  'Noviembre',
  'Diciembre',
];

/// Periodo de un filtro. «Este mes» se resuelve con la fecha de hoy en cada
/// comprobación (así sigue siendo «este mes» si la pantalla queda abierta).
@immutable
class PeriodoFiltro {
  const PeriodoFiltro._(this.tipo, {this.anio, this.numero});

  static const todo = PeriodoFiltro._(TipoPeriodo.todo);
  static const esteMes = PeriodoFiltro._(TipoPeriodo.esteMes);

  /// [mes] de 1 a 12.
  const PeriodoFiltro.mes(int anio, int mes)
    : this._(TipoPeriodo.mes, anio: anio, numero: mes);

  /// [trimestre] de 1 a 4.
  const PeriodoFiltro.trimestre(int anio, int trimestre)
    : this._(TipoPeriodo.trimestre, anio: anio, numero: trimestre);

  final TipoPeriodo tipo;
  final int? anio;

  /// Mes (1-12) o trimestre (1-4), según [tipo].
  final int? numero;

  bool get esTodo => tipo == TipoPeriodo.todo;

  /// Rango [desde, hasta) del periodo; (null, null) si es «Todo».
  (DateTime?, DateTime?) rango({DateTime? ahora}) {
    final hoy = ahora ?? DateTime.now();
    return switch (tipo) {
      TipoPeriodo.todo => (null, null),
      TipoPeriodo.esteMes => (
        DateTime(hoy.year, hoy.month),
        DateTime(hoy.year, hoy.month + 1),
      ),
      TipoPeriodo.mes => (
        DateTime(anio!, numero!),
        DateTime(anio!, numero! + 1),
      ),
      TipoPeriodo.trimestre => (
        DateTime(anio!, (numero! - 1) * 3 + 1),
        DateTime(anio!, numero! * 3 + 1),
      ),
    };
  }

  bool contiene(DateTime fecha, {DateTime? ahora}) {
    final (desde, hasta) = rango(ahora: ahora);
    return (desde == null || !fecha.isBefore(desde)) &&
        (hasta == null || fecha.isBefore(hasta));
  }

  /// «Todo», «Este mes», «Diciembre 2026» o «4.º trimestre 2026».
  String get etiqueta => switch (tipo) {
    TipoPeriodo.todo => 'Todo',
    TipoPeriodo.esteMes => 'Este mes',
    TipoPeriodo.mes => '${_nombresMes[numero! - 1]} $anio',
    TipoPeriodo.trimestre => '$numero.º trimestre $anio',
  };

  @override
  bool operator ==(Object other) =>
      other is PeriodoFiltro &&
      other.tipo == tipo &&
      other.anio == anio &&
      other.numero == numero;

  @override
  int get hashCode => Object.hash(tipo, anio, numero);
}

/// Opciones de periodo que se ofrecen: Todo, Este mes, los trimestres de
/// este año y del anterior y los últimos 12 meses.
List<PeriodoFiltro> opcionesPeriodo({DateTime? ahora}) {
  final hoy = ahora ?? DateTime.now();
  final trimestreActual = (hoy.month - 1) ~/ 3 + 1;
  return [
    PeriodoFiltro.todo,
    PeriodoFiltro.esteMes,
    for (var t = trimestreActual; t >= 1; t--)
      PeriodoFiltro.trimestre(hoy.year, t),
    for (var t = 4; t >= 1; t--) PeriodoFiltro.trimestre(hoy.year - 1, t),
    for (var i = 1; i <= 12; i++)
      () {
        final d = DateTime(hoy.year, hoy.month - i);
        return PeriodoFiltro.mes(d.year, d.month);
      }(),
  ];
}

/// Chip de un filtro: muestra el valor elegido (o el nombre del filtro) y
/// abre sus opciones al tocarlo. Resaltado cuando filtra algo.
class ChipFiltro extends StatelessWidget {
  const ChipFiltro({
    required this.etiqueta,
    required this.activo,
    required this.onTap,
    super.key,
  });

  final String etiqueta;
  final bool activo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      showCheckmark: false,
      selected: activo,
      onSelected: (_) => onTap(),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(etiqueta, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 2),
          const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
    );
  }
}

/// Opción de una hoja de filtro. [valor] null es «Todos».
class OpcionFiltro<T> {
  const OpcionFiltro(this.valor, this.texto, {this.detalle});

  final T? valor;
  final String texto;
  final String? detalle;
}

/// Hoja con las opciones de un filtro. Devuelve la opción elegida (cuyo
/// valor puede ser null = «Todos») o null si se cierra sin elegir. Con
/// muchas opciones añade un buscador.
Future<OpcionFiltro<T>?> elegirOpcionFiltro<T>(
  BuildContext context, {
  required String titulo,
  required List<OpcionFiltro<T>> opciones,
  required T? actual,
  String? textoBuscar,
}) {
  return showModalBottomSheet<OpcionFiltro<T>>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(ReparaRadius.lg),
      ),
    ),
    builder: (_) => _HojaOpciones<T>(
      titulo: titulo,
      opciones: opciones,
      actual: actual,
      textoBuscar: textoBuscar,
    ),
  );
}

/// Hoja del periodo (Todo, Este mes, trimestres y meses).
Future<PeriodoFiltro?> elegirPeriodo(
  BuildContext context, {
  required PeriodoFiltro actual,
  DateTime? ahora,
}) async {
  final elegido = await elegirOpcionFiltro<PeriodoFiltro>(
    context,
    titulo: 'Periodo',
    actual: actual,
    opciones: [
      for (final p in opcionesPeriodo(ahora: ahora)) OpcionFiltro(p, p.etiqueta),
    ],
  );
  return elegido?.valor;
}

class _HojaOpciones<T> extends StatefulWidget {
  const _HojaOpciones({
    required this.titulo,
    required this.opciones,
    required this.actual,
    this.textoBuscar,
  });

  final String titulo;
  final List<OpcionFiltro<T>> opciones;
  final T? actual;
  final String? textoBuscar;

  @override
  State<_HojaOpciones<T>> createState() => _HojaOpcionesState<T>();
}

class _HojaOpcionesState<T> extends State<_HojaOpciones<T>> {
  String _busqueda = '';

  @override
  Widget build(BuildContext context) {
    final q = _busqueda.trim().toLowerCase();
    final visibles = q.isEmpty
        ? widget.opciones
        : widget.opciones
              .where(
                (o) =>
                    o.valor == null ||
                    o.texto.toLowerCase().contains(q) ||
                    (o.detalle ?? '').toLowerCase().contains(q),
              )
              .toList();
    final conBuscador = widget.textoBuscar != null || widget.opciones.length > 8;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.8,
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
                child: Text(
                  widget.titulo,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (conBuscador)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: ReparaSpace.s5,
                  ),
                  child: TextField(
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: widget.textoBuscar ?? 'Buscar',
                    ),
                    onChanged: (v) => setState(() => _busqueda = v),
                  ),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final o in visibles)
                      ListTile(
                        title: Text(o.texto),
                        subtitle: o.detalle == null ? null : Text(o.detalle!),
                        trailing: o.valor == widget.actual
                            ? Icon(Icons.check, color: context.colors.brand)
                            : null,
                        selected: o.valor == widget.actual,
                        onTap: () => Navigator.pop(context, o),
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
