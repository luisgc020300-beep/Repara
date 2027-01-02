// apps/repara_pro/lib/screens/citas_pro_screen.dart
//
// Citas de REPARA Pro (diseño Pro/Hogar homogéneo, CEO 2026-12-22 -- antes
// «Agenda», una pestaña propia con vistas Día/Semana y un «Ver mes» aparte).
// Ahora se llega desde el menú de Inicio y solo hay vista de mes, con un
// filtro «Por trabajos»:
//
// - Calendario: los días con citas se ven rellenos y con el número de citas
//   (nunca solo un punto ni solo color); el seleccionado lleva un aro y hoy
//   va subrayado. Se puede deslizar para cambiar de mes.
// - Por trabajos: una fila por trabajo activo con su próxima cita; tocarla
//   filtra el calendario a ese trabajo (chip con ✕ para quitarlo).
// - Tocar una cita de un trabajo abre la ficha completa del trabajo; el
//   lápiz abre el editor. Una cita suelta abre directamente el editor.
//
// Crear/editar citas, compartirlas con el cliente y vincularlas a un trabajo
// funcionan igual que antes (mismo editor, ahora público con
// [mostrarEditorCita] para poder abrirlo también desde otras pantallas).
//
// Recordatorios: la agenda en sí no dispara avisos; los manda la función
// programada enviarRecordatorios (functions/index.js) para las citas
// compartidas con el cliente, unas 2 horas antes.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/profesional.dart';
import 'package:repara_core/profesional_service.dart';
import 'package:repara_core/registro.dart' show RolEnTrabajo;
import 'package:repara_core/registro_service.dart';

import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/aviso_en_linea.dart';
import 'package:repara_ui/ayuda_primer_uso.dart';
import 'package:repara_ui/cita_section.dart' show EtiquetaEstadoCita;
import 'package:repara_ui/barra_filtros.dart';
import 'package:repara_ui/filtros_lista.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/referencia_trabajo.dart';

import 'registro_pro_detail_screen.dart';
import 'trabajo_pro_agregado.dart';

DateTime _soloFecha(DateTime d) => DateTime(d.year, d.month, d.day);

bool _mismoDia(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

List<Cita> _citasDelDia(List<Cita> citas, DateTime dia) {
  final lista = citas.where((c) => _mismoDia(c.fecha, dia)).toList()
    ..sort((a, b) {
      if (a.todoElDia != b.todoElDia) return a.todoElDia ? -1 : 1;
      return a.fecha.compareTo(b.fecha);
    });
  return lista;
}

const _nombresDiaCorto = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
const _nombresDiaLargo = [
  'Lunes',
  'Martes',
  'Miércoles',
  'Jueves',
  'Viernes',
  'Sábado',
  'Domingo',
];

String _capitalizar(String s) =>
    s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

String _textoNumCitas(int n) => n == 1 ? '1 cita' : '$n citas';

/// Abre el editor de citas (nueva o existente). Es el mismo que usaba la
/// Agenda; público para poder abrirlo desde otras pantallas (diseño
/// 2026-12-22, sección 1.2). [trabajo] deja el trabajo ya elegido.
Future<void> mostrarEditorCita(
  BuildContext context, {
  Cita? cita,
  DateTime? fechaInicial,
  RegistroProRef? trabajo,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(ReparaRadius.lg),
      ),
    ),
    builder: (_) => _EditorCitaSheet(
      cita: cita,
      fechaInicial: fechaInicial,
      trabajoInicial: trabajo,
    ),
  );
}

/// Abre lo que toca al tocar una cita: la ficha del trabajo si la cita está
/// vinculada a uno, o el editor si es una cita suelta.
Future<void> abrirCitaPro(BuildContext context, Cita cita) {
  if (!cita.enlazaTrabajo) return mostrarEditorCita(context, cita: cita);
  return Navigator.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (_) => RegistroProDetailScreen(
        casaId: cita.casaId!,
        elementoId: cita.elementoId!,
        registroId: cita.registroId!,
      ),
    ),
  );
}

enum _VistaCitas { calendario, porTrabajos }

/// Filtro del calendario por un trabajo concreto (chip «título ✕»).
class _FiltroTrabajo {
  const _FiltroTrabajo({required this.registroId, required this.titulo});

  final String registroId;
  final String titulo;
}

class CitasProScreen extends StatefulWidget {
  const CitasProScreen({this.diaInicial, super.key});

  /// Día seleccionado al abrir (por defecto, hoy).
  final DateTime? diaInicial;

  @override
  State<CitasProScreen> createState() => _CitasProScreenState();
}

class _CitasProScreenState extends State<CitasProScreen> {
  _VistaCitas _vista = _VistaCitas.calendario;
  late DateTime _diaSeleccionado = _soloFecha(
    widget.diaInicial ?? DateTime.now(),
  );
  _FiltroTrabajo? _filtro;
  // Una sola suscripción, no una nueva en cada setState.
  late final Stream<List<Cita>> _citas = CitaService.streamCitas();

  void _irAHoy() => setState(() {
    _diaSeleccionado = _soloFecha(DateTime.now());
    _vista = _VistaCitas.calendario;
  });

  /// Cambia de mes: queda seleccionado hoy si cae en ese mes; si no, el 1.
  void _cambiarMes(int delta) {
    final mes = DateTime(
      _diaSeleccionado.year,
      _diaSeleccionado.month + delta,
    );
    final hoy = _soloFecha(DateTime.now());
    setState(() {
      _diaSeleccionado = (hoy.year == mes.year && hoy.month == mes.month)
          ? hoy
          : mes;
    });
  }

  void _filtrarPorTrabajo(Cita cita, String titulo) => setState(() {
    _filtro = _FiltroTrabajo(registroId: cita.registroId!, titulo: titulo);
    _diaSeleccionado = _soloFecha(cita.fecha);
    _vista = _VistaCitas.calendario;
  });

  /// Trabajos con alguna cita (título guardado en la propia cita), para el
  /// filtro del calendario.
  Future<void> _elegirTrabajo(List<Cita> citas) async {
    final titulos = <String, String>{};
    for (final c in citas) {
      if (!c.enlazaTrabajo) continue;
      titulos.putIfAbsent(
        c.registroId!,
        () => (c.registroTitulo ?? '').trim().isEmpty
            ? c.titulo
            : c.registroTitulo!,
      );
    }
    final o = await elegirOpcionFiltro<String>(
      context,
      titulo: 'Trabajo',
      actual: _filtro?.registroId,
      opciones: [
        const OpcionFiltro<String>(null, 'Todos los trabajos'),
        for (final e in titulos.entries)
          OpcionFiltro(
            e.key,
            '${referenciaTrabajo(e.key)} · ${e.value}',
          ),
      ],
    );
    if (o == null || !mounted) return;
    setState(() {
      final id = o.valor;
      _filtro = id == null
          ? null
          : _FiltroTrabajo(registroId: id, titulo: titulos[id] ?? '');
    });
  }

  // Ayuda contextual solo la primera vez que se pulsa "+" en este
  // dispositivo (mismo mecanismo que Hogar, PrimerUsoService).
  Future<void> _nuevaCita() async {
    await mostrarAyudaPrimerUso(
      context,
      clave: 'nueva_cita_pro',
      icon: Icons.event_outlined,
      titulo: '¿Para qué sirven las Citas?',
      mensaje:
          'Tu planificación personal: visitas, citas, cualquier fecha '
          'importante. Puedes vincularla a un trabajo y, si marcas '
          '"Compartir con el cliente", la verá también en su REPARA '
          'Hogar y le llegará un aviso poco antes de la hora.',
    );
    if (!mounted) return;
    await mostrarEditorCita(context, fechaInicial: _diaSeleccionado);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Citas'),
        actions: [
          TextButton(
            onPressed: _irAHoy,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Hoy'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _nuevaCita,
        tooltip: 'Nueva cita',
        backgroundColor: context.colors.brandStrong,
        foregroundColor: context.colors.brandOn,
        child: const Icon(Icons.add),
      ),
      body: StreamBuilder<List<Cita>>(
        stream: _citas,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(ReparaSpace.s5),
                child: Text('No se han podido cargar las citas.'),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final citas = snapshot.data!;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  ReparaSpace.s4,
                  ReparaSpace.s3,
                  ReparaSpace.s4,
                  ReparaSpace.s2,
                ),
                child: _PillToggle(
                  opciones: const ['Calendario', 'Por trabajos'],
                  seleccionado: _vista == _VistaCitas.calendario ? 0 : 1,
                  onSeleccionado: (i) => setState(
                    () => _vista = i == 0
                        ? _VistaCitas.calendario
                        : _VistaCitas.porTrabajos,
                  ),
                ),
              ),
              Expanded(
                child: switch (_vista) {
                  _VistaCitas.calendario => _VistaCalendario(
                    citas: _filtro == null
                        ? citas
                        : citas
                              .where((c) => c.registroId == _filtro!.registroId)
                              .toList(),
                    diaSeleccionado: _diaSeleccionado,
                    filtro: _filtro,
                    onQuitarFiltro: () => setState(() => _filtro = null),
                    onElegirTrabajo: () => _elegirTrabajo(citas),
                    onSeleccionarDia: (d) =>
                        setState(() => _diaSeleccionado = d),
                    onCambiarMes: _cambiarMes,
                    onNuevaCita: _nuevaCita,
                  ),
                  _VistaCitas.porTrabajos => _VistaPorTrabajos(
                    citas: citas,
                    onElegir: _filtrarPorTrabajo,
                  ),
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Interruptor con fondo tenue y un check en la opción activa -- mismo
/// patrón visual que el selector Hogar/Pro de Ajustes.
class _PillToggle extends StatelessWidget {
  const _PillToggle({
    required this.opciones,
    required this.seleccionado,
    required this.onSeleccionado,
  });

  final List<String> opciones;
  final int seleccionado;
  final ValueChanged<int> onSeleccionado;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.colors.surfaceMuted,
        borderRadius: BorderRadius.circular(ReparaRadius.sm),
      ),
      child: Row(
        children: [
          for (var i = 0; i < opciones.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: _Segmento(
                label: opciones[i],
                seleccionado: seleccionado == i,
                onTap: () => onSeleccionado(i),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Segmento extends StatelessWidget {
  const _Segmento({
    required this.label,
    required this.seleccionado,
    required this.onTap,
  });

  final String label;
  final bool seleccionado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Seleccionado: relleno brandStrong con texto brandOn, como el resto de
    // segmentados (en oscuro, brandStrong sobre surface no se leía; prueba
    // del CEO 2026-12-23). Sin seleccionar: ink, que cumple AA en los dos.
    final color = seleccionado ? context.colors.brandOn : context.colors.ink;
    return Semantics(
      selected: seleccionado,
      button: true,
      child: Material(
        color: seleccionado ? context.colors.brandStrong : Colors.transparent,
        borderRadius: BorderRadius.circular(ReparaRadius.xs),
        elevation: seleccionado ? 1 : 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(ReparaRadius.xs),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (seleccionado) ...[
                    Icon(Icons.check, size: 15, color: color),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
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

/// Mes completo + lista de citas del día seleccionado.
class _VistaCalendario extends StatelessWidget {
  const _VistaCalendario({
    required this.citas,
    required this.diaSeleccionado,
    required this.filtro,
    required this.onQuitarFiltro,
    required this.onElegirTrabajo,
    required this.onSeleccionarDia,
    required this.onCambiarMes,
    required this.onNuevaCita,
  });

  final List<Cita> citas;
  final DateTime diaSeleccionado;
  final _FiltroTrabajo? filtro;
  final VoidCallback onQuitarFiltro;
  final VoidCallback onElegirTrabajo;
  final ValueChanged<DateTime> onSeleccionarDia;
  final ValueChanged<int> onCambiarMes;
  final VoidCallback onNuevaCita;

  @override
  Widget build(BuildContext context) {
    final primerDiaMes = DateTime(diaSeleccionado.year, diaSeleccionado.month);
    final inicioGrid = primerDiaMes.subtract(
      Duration(days: primerDiaMes.weekday - 1),
    );
    // Filas justas para el mes (4 a 6), sin una fila entera del mes
    // siguiente que solo ocupa sitio.
    final diasMostrados =
        primerDiaMes.weekday -
        1 +
        DateUtils.getDaysInMonth(primerDiaMes.year, primerDiaMes.month);
    final filas = (diasMostrados / 7).ceil();
    final hoy = _soloFecha(DateTime.now());
    final citasDelDia = _citasDelDia(citas, diaSeleccionado);
    final nombreDia =
        '${_nombresDiaLargo[diaSeleccionado.weekday - 1]} ${diaSeleccionado.day}';

    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        // Filtro por trabajo con el mismo botón que el resto de Pro
        // (rediseño del CEO, 2026-12-22), no una pastilla.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ReparaSpace.s4,
            0,
            ReparaSpace.s4,
            ReparaSpace.s1,
          ),
          child: BarraFiltros(
            hayFiltros: filtro != null,
            onLimpiar: onQuitarFiltro,
            claveLimpiar: const ValueKey('citas-limpiar'),
            filtros: [
              BotonFiltro(
                key: const ValueKey('citas-filtro-trabajo'),
                icono: Icons.handyman_outlined,
                etiqueta: 'Trabajo',
                valor: filtro?.titulo,
                onTap: onElegirTrabajo,
              ),
            ],
          ),
        ),
        // Deslizar a izquierda/derecha cambia de mes.
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v < -200) onCambiarMes(1);
            if (v > 200) onCambiarMes(-1);
          },
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s2),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Mes anterior',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => onCambiarMes(-1),
                    ),
                    Expanded(
                      child: Text(
                        _capitalizar(
                          DateFormat('MMMM yyyy', 'es_ES').format(primerDiaMes),
                        ),
                        key: const ValueKey('citas-mes'),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Mes siguiente',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => onCambiarMes(1),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s2),
                child: Row(
                  children: [
                    for (final n in _nombresDiaCorto)
                      Expanded(
                        child: ExcludeSemantics(
                          child: Center(
                            child: Text(
                              n,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: ReparaSpace.s1),
              for (var fila = 0; fila < filas; fila++)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: ReparaSpace.s2,
                  ),
                  child: Row(
                    children: [
                      for (var col = 0; col < 7; col++)
                        Expanded(
                          child: Builder(
                            builder: (context) {
                              final d = inicioGrid.add(
                                Duration(days: fila * 7 + col),
                              );
                              return _CeldaMes(
                                dia: d,
                                delMes: d.month == primerDiaMes.month,
                                numCitas: _citasDelDia(citas, d).length,
                                seleccionado: _mismoDia(d, diaSeleccionado),
                                esHoy: _mismoDia(d, hoy),
                                onTap: () => onSeleccionarDia(d),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: ReparaSpace.s3),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            ReparaSpace.s4,
            ReparaSpace.s3,
            ReparaSpace.s4,
            ReparaSpace.s2,
          ),
          child: Text(
            citasDelDia.isEmpty
                ? nombreDia
                : '$nombreDia · ${_textoNumCitas(citasDelDia.length)}',
            key: const ValueKey('citas-dia-titulo'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        if (citasDelDia.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s4),
            child: Row(
              children: [
                const Expanded(
                  child: EmptyHint(
                    message: 'Nada programado para este día.',
                    icon: Icons.event_available_outlined,
                  ),
                ),
                TextButton(
                  onPressed: onNuevaCita,
                  child: const Text('Nueva cita'),
                ),
              ],
            ),
          )
        else
          for (final c in citasDelDia)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ReparaSpace.s4,
                0,
                ReparaSpace.s4,
                ReparaSpace.s2,
              ),
              child: _TarjetaCita(cita: c),
            ),
      ],
    );
  }
}

/// Celda de un día del mes. Un día con citas va RELLENO y con el número de
/// citas debajo (antes solo un punto de 4 px, que no se veía); el
/// seleccionado lleva un aro de 2 dp y hoy va subrayado. Nunca solo color.
class _CeldaMes extends StatelessWidget {
  const _CeldaMes({
    required this.dia,
    required this.delMes,
    required this.numCitas,
    required this.seleccionado,
    required this.esHoy,
    required this.onTap,
  });

  final DateTime dia;
  final bool delMes;
  final int numCitas;
  final bool seleccionado;
  final bool esHoy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final ocupado = numCitas > 0;
    // Relleno brandStrong con número brandOn en claro y en oscuro (blanco
    // sobre marino ≈ 10:1). En oscuro el relleno se distingue poco del
    // fondo, así que lleva además un borde brand (prueba del CEO,
    // 2026-12-23: el número no se leía).
    final relleno = ocupado ? c.brandStrong : Colors.transparent;
    final colorTexto = ocupado ? c.brandOn : c.ink;
    final fecha = DateFormat("EEEE d 'de' MMMM", 'es_ES').format(dia);
    final etiqueta = [
      _capitalizar(fecha),
      numCitas == 0 ? 'sin citas' : _textoNumCitas(numCitas),
      if (esHoy) 'hoy',
    ].join(', ');

    return Semantics(
      label: etiqueta,
      button: true,
      selected: seleccionado,
      onTap: onTap,
      excludeSemantics: true,
      child: Opacity(
        opacity: delMes ? 1 : 0.4,
        child: InkWell(
          key: ValueKey(
            'citas-dia-${dia.year}-${dia.month}-${dia.day}',
          ),
          onTap: onTap,
          borderRadius: BorderRadius.circular(ReparaRadius.sm),
          child: Container(
            height: 52,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ReparaRadius.sm),
              border: Border.all(
                color: seleccionado ? c.brand : Colors.transparent,
                width: 2,
              ),
            ),
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: relleno,
                borderRadius: BorderRadius.circular(ReparaRadius.xs),
                border: ocupado && oscuro
                    ? Border.all(color: c.brand, width: 1.5)
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '${dia.day}',
                    style: TextStyle(
                      color: colorTexto,
                      fontWeight: esHoy || seleccionado || ocupado
                          ? FontWeight.w700
                          : FontWeight.w400,
                      decoration: esHoy ? TextDecoration.underline : null,
                      decorationColor: colorTexto,
                      decorationThickness: 2,
                    ),
                  ),
                  if (ocupado)
                    Text(
                      '$numCitas',
                      key: ValueKey(
                        'citas-num-${dia.year}-${dia.month}-${dia.day}',
                      ),
                      style: TextStyle(
                        color: colorTexto,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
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

/// Citas de los trabajos activos que se pueden enlazar con un trabajo
/// todavía activo (ni terminado ni archivado), sin completar y de hoy en
/// adelante, de la más próxima a la más lejana.
@visibleForTesting
List<Cita> citasDeTrabajosActivos(
  List<Cita> citas,
  Set<String> registrosActivos, {
  DateTime? ahora,
}) {
  final hoy = _soloFecha(ahora ?? DateTime.now());
  return citas
      .where(
        (c) =>
            c.enlazaTrabajo &&
            registrosActivos.contains(c.registroId) &&
            !c.completada &&
            !c.fecha.isBefore(hoy),
      )
      .toList()
    ..sort((a, b) => a.fecha.compareTo(b.fecha));
}

/// La próxima cita de cada trabajo activo (una por trabajo), de la más
/// próxima a la más lejana -- filas de «Por trabajos».
@visibleForTesting
List<Cita> proximaCitaPorTrabajo(
  List<Cita> citas,
  Set<String> registrosActivos, {
  DateTime? ahora,
}) {
  final vistos = <String>{};
  return [
    for (final c in citasDeTrabajosActivos(
      citas,
      registrosActivos,
      ahora: ahora,
    ))
      if (vistos.add(c.registroId!)) c,
  ];
}

/// «Martes 16 dic · 10:30» (o solo el día si es todo el día).
String _textoFechaCita(Cita c) {
  final diaCap = _capitalizar(DateFormat('EEEE d MMM', 'es_ES').format(c.fecha));
  if (c.todoElDia) return diaCap;
  final fin = c.horaFin == null
      ? ''
      : '–${DateFormat('HH:mm', 'es_ES').format(c.horaFin!)}';
  return '$diaCap · ${DateFormat('HH:mm', 'es_ES').format(c.fecha)}$fin';
}

/// «Por trabajos»: una fila por trabajo activo con su próxima cita. Tocar
/// una fila filtra el calendario a ese trabajo.
class _VistaPorTrabajos extends StatelessWidget {
  const _VistaPorTrabajos({required this.citas, required this.onElegir});

  final List<Cita> citas;
  final void Function(Cita cita, String tituloTrabajo) onElegir;

  IosRow _fila(BuildContext context, Cita c, String titulo) => IosRow(
    key: ValueKey('citas-trabajo-${c.registroId}'),
    icon: Icons.build_outlined,
    iconColor: context.colors.brand,
    title: titulo,
    subtitle: [
      'Próxima: ${_textoFechaCita(c)}',
      if ((c.casaNombre ?? '').isNotEmpty) c.casaNombre!,
    ].join(' · '),
    subtitleColor: _mismoDia(c.fecha, DateTime.now())
        ? context.colors.warningText
        : context.colors.brand,
    onTap: () => onElegir(c, titulo),
  );

  @override
  Widget build(BuildContext context) {
    return TrabajosProAgregadosBuilder(
      builder: (context, trabajos, cargando) {
        final activos = trabajosActivosPro(trabajos);
        final porRegistro = {for (final t in activos) t.ref.registroId: t};
        final lista = proximaCitaPorTrabajo(citas, porRegistro.keys.toSet());
        if (lista.isEmpty) {
          if (cargando) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: const EdgeInsets.all(ReparaSpace.s4),
            children: const [
              EmptyHint(
                message: 'Ninguna cita pendiente en tus trabajos.',
                icon: Icons.event_available_outlined,
              ),
            ],
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(
            ReparaSpace.s4,
            ReparaSpace.s1,
            ReparaSpace.s4,
            96,
          ),
          children: [
            IosSection(
              rows: [
                for (final c in lista)
                  _fila(
                    context,
                    c,
                    porRegistro[c.registroId]?.ref.registroTitulo ??
                        c.registroTitulo ??
                        c.titulo,
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Tarjeta de una cita -- rango horario, título, cliente (casaNombre --
/// nunca el nombre del propietario, ver decisión de privacidad de Fase 2),
/// trabajo enlazado y estado. Tocarla abre la ficha del trabajo (o el
/// editor si es una cita suelta); el lápiz abre siempre el editor y el
/// círculo la marca como completada sin entrar en ningún sitio.
class _TarjetaCita extends StatelessWidget {
  const _TarjetaCita({required this.cita});

  final Cita cita;

  Future<void> _alternarCompletada(BuildContext context) async {
    try {
      await CitaService.marcarCompletada(cita.id, !cita.completada);
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo actualizar la cita.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtitulo = cita.descripcion?.isNotEmpty == true
        ? cita.descripcion!
        : cita.registroTitulo;
    return Card(
      key: ValueKey('citas-cita-${cita.id}'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => abrirCitaPro(context, cita),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ReparaSpace.s3,
            ReparaSpace.s3,
            ReparaSpace.s1,
            ReparaSpace.s3,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 52,
                child: cita.todoElDia
                    ? Text(
                        'Todo el día',
                        style: Theme.of(context).textTheme.bodySmall,
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            DateFormat('HH:mm').format(cita.fecha),
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          if (cita.horaFin != null)
                            Text(
                              DateFormat('HH:mm').format(cita.horaFin!),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
              ),
              const SizedBox(width: ReparaSpace.s2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cita.titulo,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: cita.completada
                            ? context.colors.inkMuted
                            : context.colors.ink,
                        decoration: cita.completada
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    if (cita.casaNombre != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        cita.casaNombre!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                    if (subtitulo != null && subtitulo.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            cita.enlazaTrabajo
                                ? Icons.build_outlined
                                : Icons.notes_outlined,
                            size: 13,
                            color: context.colors.inkMuted,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              subtitulo,
                              style: Theme.of(context).textTheme.bodySmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                    // Estado de la cita compartida con el propietario
                    // (CEO, 2026-12-16): verlo aquí sin entrar en el trabajo.
                    if (cita.compartida && cita.enlazaTrabajo) ...[
                      const SizedBox(height: 4),
                      EtiquetaEstadoCita(
                        estado: cita.estado,
                        compacta: true,
                        rol: RolEnTrabajo.profesional,
                      ),
                    ],
                  ],
                ),
              ),
              if (cita.enlazaTrabajo)
                IconButton(
                  tooltip: 'Editar cita ${cita.titulo}',
                  icon: Icon(
                    Icons.edit_outlined,
                    color: context.colors.inkMuted,
                  ),
                  onPressed: () => mostrarEditorCita(context, cita: cita),
                ),
              IconButton(
                tooltip: cita.completada
                    ? 'Marcar como pendiente'
                    : 'Marcar como completada',
                icon: Icon(
                  cita.completada
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  color: cita.completada
                      ? context.colors.success
                      : context.colors.inkMuted,
                ),
                onPressed: () => _alternarCompletada(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditorCitaSheet extends StatefulWidget {
  const _EditorCitaSheet({this.cita, this.fechaInicial, this.trabajoInicial});

  final Cita? cita;
  final DateTime? fechaInicial;

  /// Trabajo ya elegido al crear una cita nueva desde un trabajo.
  final RegistroProRef? trabajoInicial;

  @override
  State<_EditorCitaSheet> createState() => _EditorCitaSheetState();
}

class _EditorCitaSheetState extends State<_EditorCitaSheet> {
  late final TextEditingController _tituloCtrl;
  late final TextEditingController _descripcionCtrl;
  late DateTime _fecha;
  late bool _todoElDia;
  late TimeOfDay _hora;
  TimeOfDay? _horaFin;
  RegistroProRef? _trabajoVinculado;
  late bool _compartida;
  bool _guardando = false;
  // Error al guardar, dentro de la hoja: un SnackBar saldría detrás de
  // ella y no se vería (prueba del CEO, 2026-12-05).
  String? _errorAccion;
  // Aviso en el propio campo: un SnackBar sale detrás de la hoja modal y no
  // se ve (prueba del CEO, 2026-12-05).
  bool _mostrarErrorTitulo = false;

  bool get _esEdicion => widget.cita != null;

  @override
  void initState() {
    super.initState();
    final cita = widget.cita;
    _tituloCtrl = TextEditingController(text: cita?.titulo ?? '');
    _descripcionCtrl = TextEditingController(text: cita?.descripcion ?? '');
    _fecha = _soloFecha(cita?.fecha ?? widget.fechaInicial ?? DateTime.now());
    _todoElDia = cita?.todoElDia ?? false;
    _hora = cita != null ? TimeOfDay.fromDateTime(cita.fecha) : TimeOfDay.now();
    _horaFin = cita?.horaFin != null
        ? TimeOfDay.fromDateTime(cita!.horaFin!)
        : null;
    // Una cita NUEVA de un trabajo nace compartida con el cliente (QA
    // 2027-01-01, B-01): el botón dice «Tu cliente puede confirmarla» y,
    // privada, ni Hogar ni la ficha del trabajo la mostraban.
    _compartida = cita?.compartida ?? (widget.trabajoInicial != null);
    if (cita?.enlazaTrabajo == true) {
      _trabajoVinculado = RegistroProRef(
        casaId: cita!.casaId!,
        elementoId: cita.elementoId!,
        elementoNombre: '',
        registroId: cita.registroId!,
        registroTitulo: cita.registroTitulo ?? '',
        casaNombre: cita.casaNombre ?? '',
      );
    } else if (cita == null) {
      _trabajoVinculado = widget.trabajoInicial;
    }
  }

  @override
  void dispose() {
    _tituloCtrl.dispose();
    _descripcionCtrl.dispose();
    super.dispose();
  }

  Future<void> _elegirFecha() async {
    final elegida = await showDatePicker(
      context: context,
      initialDate: _fecha,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
    );
    if (elegida != null) setState(() => _fecha = _soloFecha(elegida));
  }

  Future<void> _elegirHora() async {
    final elegida = await showTimePicker(context: context, initialTime: _hora);
    if (elegida != null) setState(() => _hora = elegida);
  }

  Future<void> _elegirHoraFin() async {
    final elegida = await showTimePicker(
      context: context,
      initialTime: _horaFin ?? _hora,
    );
    if (elegida != null) setState(() => _horaFin = elegida);
  }

  // Solo trabajos activos (CEO, 2026-12-17): enlazar una cita nueva a un
  // trabajo ya cerrado la dejaba pendiente para siempre, porque Hogar
  // bloquea responder sobre un registro cerrado -- un profesional que
  // necesite una visita de seguimiento tras cerrar un trabajo debe pedirla
  // sobre un trabajo nuevo, no reabrir el viejo enlazándola ahí. Un
  // RegistroProRef no guarda el estado (es una copia ligera para no
  // depender de permiso sobre la casa entera), así que se comprueba cada
  // uno con una lectura puntual del registro real; si uno falla (acceso
  // revocado, red...), se excluye en vez de tumbar el selector entero.
  Future<List<RegistroProRef>> _trabajosActivosParaElegir(
    List<RegistroProRef> trabajos,
  ) async {
    final activos = <RegistroProRef>[];
    for (final t in trabajos) {
      try {
        final registro = await RegistroService.streamRegistro(
          t.casaId,
          t.elementoId,
          t.registroId,
        ).first;
        if (registro != null && RegistroService.esTrabajoActivo(registro)) {
          activos.add(t);
        }
      } catch (_) {
        continue;
      }
    }
    return activos;
  }

  Future<void> _elegirTrabajo() async {
    final todos = await ProfesionalService.streamRegistrosProRefs().first;
    final trabajos = await _trabajosActivosParaElegir(todos);
    if (!mounted) return;
    final elegido = await showModalBottomSheet<RegistroProRef?>(
      context: context,
      builder: (ctx) => SafeArea(
        child: trabajos.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(ReparaSpace.s5),
                child: Text(
                  todos.isEmpty
                      ? 'Todavía no tienes ningún trabajo aceptado.'
                      : 'No tienes ningún trabajo activo ahora mismo. Para una '
                            'visita de seguimiento sobre un trabajo ya '
                            'cerrado, pide uno nuevo.',
                ),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final t in trabajos)
                    IosRow(
                      icon: Icons.build_outlined,
                      iconColor: ctx.colors.brand,
                      title: t.registroTitulo,
                      subtitle: t.casaNombre,
                      onTap: () => Navigator.pop(ctx, t),
                    ),
                ],
              ),
      ),
    );
    if (elegido != null) {
      setState(() {
        // Al enlazar un trabajo en una cita nueva, compartida por defecto
        // (B-01); en una edición se respeta lo que ya tenía.
        if (!_esEdicion && _trabajoVinculado == null) _compartida = true;
        _trabajoVinculado = elegido;
      });
    }
  }

  Future<void> _guardar() async {
    final titulo = _tituloCtrl.text.trim();
    if (titulo.isEmpty) {
      setState(() => _mostrarErrorTitulo = true);
      return;
    }
    setState(() {
      _guardando = true;
      _errorAccion = null;
    });
    final fechaCompleta = _todoElDia
        ? _fecha
        : DateTime(
            _fecha.year,
            _fecha.month,
            _fecha.day,
            _hora.hour,
            _hora.minute,
          );
    final horaFinCompleta = (!_todoElDia && _horaFin != null)
        ? DateTime(
            _fecha.year,
            _fecha.month,
            _fecha.day,
            _horaFin!.hour,
            _horaFin!.minute,
          )
        : null;
    final vinculo = _trabajoVinculado;
    // compartida solo tiene sentido si enlaza un trabajo -- si se quita el
    // vínculo, se desactiva sola en vez de dejar un permiso de lectura
    // "huérfano" que apuntaría a nada.
    final compartidaFinal = vinculo != null && _compartida;
    // Cambiar solo el título o la descripción no devuelve una cita ya
    // confirmada a «por confirmar» (QA 2027-01-01, J-02): solo si cambia
    // cuándo es, con qué trabajo o si se comparte.
    final anterior = widget.cita;
    final mismoMomento =
        anterior != null &&
        anterior.compartida == compartidaFinal &&
        anterior.fecha == fechaCompleta &&
        anterior.horaFin == horaFinCompleta &&
        anterior.todoElDia == _todoElDia &&
        anterior.registroId == vinculo?.registroId;
    final cita = Cita(
      id: widget.cita?.id ?? '',
      titulo: titulo,
      descripcion: _descripcionCtrl.text.trim().isEmpty
          ? null
          : _descripcionCtrl.text.trim(),
      fecha: fechaCompleta,
      todoElDia: _todoElDia,
      horaFin: horaFinCompleta,
      casaId: vinculo?.casaId,
      elementoId: vinculo?.elementoId,
      registroId: vinculo?.registroId,
      registroTitulo: vinculo?.registroTitulo,
      casaNombre: vinculo?.casaNombre,
      completada: widget.cita?.completada ?? false,
      compartida: compartidaFinal,
      // CEO, noviembre 2026: toda cita compartida y vinculada a un trabajo
      // arranca pendiente de que el propietario la confirme, rechace o
      // proponga otra fecha -- tanto al crearla como en cualquier edición
      // posterior (el propietario vuelve a tener que responder a la fecha
      // nueva, no se da por aceptada en silencio).
      estado: !compartidaFinal
          ? EstadoCita.confirmada
          : (mismoMomento
                ? (widget.cita?.estado ?? EstadoCita.pendienteConfirmacion)
                : EstadoCita.pendienteConfirmacion),
      fechaPropuestaPropietario: mismoMomento
          ? widget.cita?.fechaPropuestaPropietario
          : null,
      horaFinPropuestaPropietario: mismoMomento
          ? widget.cita?.horaFinPropuestaPropietario
          : null,
    );
    try {
      if (_esEdicion) {
        await CitaService.actualizar(widget.cita!.id, cita);
      } else {
        await CitaService.crear(cita);
      }
      if (mounted) Navigator.pop(context);
    } catch (e, st) {
      if (mounted) {
        AppError.registrar(e, st);
        setState(() => _errorAccion = 'No se pudo guardar la cita.');
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _eliminar() async {
    final confirmar = await AppDialog.confirm(
      context,
      title: '¿Eliminar esta cita?',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!confirmar) return;
    try {
      await CitaService.eliminar(widget.cita!.id);
      if (mounted) Navigator.pop(context);
    } catch (e, st) {
      if (mounted) {
        AppError.registrar(e, st);
        setState(() => _errorAccion = 'No se pudo eliminar la cita.');
      }
    }
  }

  Future<void> _alternarCompletada() async {
    final nuevoValor = !(widget.cita!.completada);
    try {
      await CitaService.marcarCompletada(widget.cita!.id, nuevoValor);
      if (mounted) Navigator.pop(context);
    } catch (e, st) {
      if (mounted) {
        AppError.registrar(e, st);
        setState(() => _errorAccion = 'No se pudo actualizar la cita.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => FocusScope.of(context).unfocus(),
      child: Padding(
        padding: EdgeInsets.only(
          left: ReparaSpace.s5,
          right: ReparaSpace.s5,
          top: ReparaSpace.s5,
          bottom: ReparaSpace.s5 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _esEdicion ? 'Editar cita' : 'Nueva cita',
                style: Theme.of(context).textTheme.displaySmall,
              ),
              const SizedBox(height: ReparaSpace.s3),
              TextField(
                controller: _tituloCtrl,
                decoration: InputDecoration(
                  labelText: 'Título',
                  errorText: _mostrarErrorTitulo
                      ? 'Ponle un título a la cita.'
                      : null,
                ),
                onChanged: (_) {
                  if (_mostrarErrorTitulo) {
                    setState(() => _mostrarErrorTitulo = false);
                  }
                },
              ),
              const SizedBox(height: ReparaSpace.s2),
              TextField(
                controller: _descripcionCtrl,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Descripción (opcional)',
                ),
              ),
              const SizedBox(height: ReparaSpace.s3),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _elegirFecha,
                      icon: const Icon(Icons.calendar_today_outlined, size: 16),
                      label: Text(
                        DateFormat('d MMM yyyy', 'es_ES').format(_fecha),
                      ),
                    ),
                  ),
                  if (!_todoElDia) ...[
                    const SizedBox(width: ReparaSpace.s2),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _elegirHora,
                        icon: const Icon(Icons.schedule_outlined, size: 16),
                        label: Text(_hora.format(context)),
                      ),
                    ),
                  ],
                ],
              ),
              if (!_todoElDia) ...[
                const SizedBox(height: ReparaSpace.s2),
                OutlinedButton.icon(
                  onPressed: _elegirHoraFin,
                  icon: const Icon(Icons.schedule_outlined, size: 16),
                  label: Text(
                    _horaFin == null
                        ? 'Hora de fin (opcional)'
                        : 'Hasta las ${_horaFin!.format(context)}',
                  ),
                ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Todo el día'),
                value: _todoElDia,
                onChanged: (v) => setState(() => _todoElDia = v),
              ),
              const SizedBox(height: ReparaSpace.s1),
              OutlinedButton.icon(
                onPressed: _elegirTrabajo,
                icon: const Icon(Icons.build_outlined, size: 16),
                label: Text(
                  _trabajoVinculado == null
                      ? 'Vincular a un trabajo (opcional)'
                      : _trabajoVinculado!.registroTitulo,
                ),
              ),
              if (_trabajoVinculado != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Compartir con el cliente'),
                  subtitle: const Text(
                    'Verá la fecha y hora en REPARA Hogar y recibirá un recordatorio.',
                  ),
                  value: _compartida,
                  onChanged: (v) => setState(() => _compartida = v),
                ),
              const SizedBox(height: ReparaSpace.s4),
              if (_errorAccion != null) ...[
                AvisoEnLinea(mensaje: _errorAccion!),
                const SizedBox(height: ReparaSpace.s3),
              ],
              FilledButton(
                onPressed: _guardando ? null : _guardar,
                child: _guardando
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: context.colors.brandOn,
                        ),
                      )
                    : Text(_esEdicion ? 'Guardar cambios' : 'Crear cita'),
              ),
              if (_esEdicion) ...[
                const SizedBox(height: ReparaSpace.s2),
                OutlinedButton(
                  onPressed: _alternarCompletada,
                  child: Text(
                    widget.cita!.completada
                        ? 'Marcar como pendiente'
                        : 'Marcar como completada',
                  ),
                ),
                const SizedBox(height: ReparaSpace.s2),
                TextButton(
                  onPressed: _eliminar,
                  style: TextButton.styleFrom(
                    foregroundColor: context.colors.errorText,
                  ),
                  child: const Text('Eliminar cita'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
