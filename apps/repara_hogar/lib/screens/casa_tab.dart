// lib/screens/casa_tab.dart
//
// Representación de la vivienda por habitaciones (sección 10 del spec):
// sin plano 3D en v1, una estructura simple y clicable. Rediseño de
// fidelidad visual (octubre 2026), misma identidad "REPARA Professional"
// que registro_detail_screen.dart/elemento_detail_screen.dart/home_tab.dart:
// cabecera con el nombre real de la casa (antes decía "Tu casa" fijo, un
// residuo que nunca se actualizó) y un subtítulo de habitaciones/elementos
// reales; insignia de habitación que pasa a ámbar cuando algo dentro
// necesita atención (mismo criterio que el aviso y la fila de elemento de
// Inicio); estado vacío cuidado por habitación en vez de un hueco silencioso.
//
// Un único stream de elementos de toda la casa (sin filtrar por
// habitación), agrupado en memoria -- antes cada tarjeta de habitación
// abría su propia suscripción filtrada (N consultas para N habitaciones);
// aquí se reutiliza el mismo patrón de ElementoService.streamElementos()
// que ya usa HomeTab sin el filtro, y de paso permite mostrar el total real
// de elementos en la cabecera sin ninguna consulta nueva.
import 'package:flutter/material.dart';

import '../models/casa.dart';
import '../models/elemento.dart';
import '../models/habitacion.dart';
import '../services/elemento_service.dart';
import '../services/habitacion_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/ayuda_primer_uso.dart';
import '../widgets/boton_ajustes.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/scroll_to_top_button.dart';
import 'elemento_detail_screen.dart';
import 'elementos_archivados_screen.dart';
import 'nuevo_elemento_screen.dart';

class CasaTab extends StatefulWidget {
  const CasaTab({required this.casa, super.key});

  final Casa casa;

  @override
  State<CasaTab> createState() => _CasaTabState();
}

class _CasaTabState extends State<CasaTab> {
  final _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _nuevaHabitacion(BuildContext context, int orden) async {
    await mostrarAyudaPrimerUso(
      context,
      clave: 'nueva_habitacion',
      icon: Icons.meeting_room_outlined,
      titulo: '¿Para qué sirven las habitaciones?',
      mensaje:
          'Organiza tu casa por habitaciones (salón, cocina, baño, garaje...) '
          'para encontrar después cada elemento más rápido. Dentro de cada una '
          'irás añadiendo lo que tenga: electrodomésticos, muebles, instalaciones...',
    );
    if (!context.mounted) return;
    final nombre = await AppDialog.promptText(
      context,
      title: 'Nueva habitación',
      hint: 'p.ej. Cocina',
      confirmLabel: 'Crear',
    );
    if (nombre == null) return;
    if (nombre.isEmpty) {
      if (context.mounted) {
        AppError.show(context, 'Escribe un nombre para la habitación.');
      }
      return;
    }
    try {
      await HabitacionService.crear(widget.casa.id, nombre, orden: orden);
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo crear la habitación.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final casa = widget.casa;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'VIVIENDA',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 11,
                color: Colors.white70,
              ),
            ),
            Text(
              casa.nombre,
              style: Theme.of(context).textTheme.displayMedium?.copyWith(
                fontSize: 26,
                color: Colors.white,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.inventory_2_outlined),
            tooltip: 'Elementos archivados',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ElementosArchivadosScreen(casa: casa),
              ),
            ),
          ),
          BotonAjustes(casa: casa),
        ],
      ),
      body: Stack(
        children: [
          StreamBuilder<List<Habitacion>>(
            stream: HabitacionService.streamHabitaciones(casa.id),
            builder: (context, habSnapshot) {
              final habitaciones = habSnapshot.data ?? [];
              return StreamBuilder<List<Elemento>>(
                stream: ElementoService.streamElementos(casa.id),
                builder: (context, elemSnapshot) {
                  final elementos = elemSnapshot.data ?? const <Elemento>[];
                  final porHabitacion = <String, List<Elemento>>{};
                  final idsHabitaciones = {for (final h in habitaciones) h.id};
                  // Sin habitación (o con una que ya no existe): antes no
                  // salían en ningún sitio de esta pestaña (CEO,
                  // 2026-12-30). Mientras cargan las habitaciones no se
                  // calcula, para no mostrar todo como «sin habitación».
                  final sinHabitacion = <Elemento>[];
                  for (final e in elementos) {
                    final hid = e.habitacionId;
                    if (hid != null && idsHabitaciones.contains(hid)) {
                      (porHabitacion[hid] ??= []).add(e);
                    } else if (habSnapshot.hasData) {
                      sinHabitacion.add(e);
                    }
                  }
                  final subtituloCasa = habitaciones.isEmpty
                      ? null
                      : '${habitaciones.length} habitaci${habitaciones.length == 1 ? 'ón' : 'ones'} · '
                            '${elementos.length} elemento${elementos.length == 1 ? '' : 's'}';
                  return ListView(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    children: [
                      if (habitaciones.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Column(
                            children: [
                              Container(
                                width: 72,
                                height: 72,
                                decoration: BoxDecoration(
                                  color: context.colors.brandTint,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.meeting_room_outlined,
                                  size: 32,
                                  color: context.colors.brand,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Organiza tu casa por habitaciones: salón, cocina, baño...\n'
                                'Dentro de cada una irás guardando sus elementos (electrodomésticos, '
                                'muebles, instalaciones) para encontrarlos después más rápido.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        )
                      else ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: ReparaSpace.s2,
                          ),
                          child: Text(
                            'Habitaciones',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        ),
                        if (subtituloCasa != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              subtituloCasa,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        const SizedBox(height: 4),
                        ...habitaciones.map(
                          (h) => _HabitacionCard(
                            casa: casa,
                            habitacion: h,
                            elementos: porHabitacion[h.id] ?? const [],
                          ),
                        ),
                      ],
                      if (sinHabitacion.isNotEmpty)
                        _SinHabitacionCard(
                          key: const ValueKey('casa-sin-habitacion'),
                          casa: casa,
                          elementos: sinHabitacion,
                        ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              _nuevaHabitacion(context, habitaciones.length),
                          icon: const Icon(Icons.add),
                          label: const Text('Añadir habitación'),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
          ScrollToTopButton(scrollController: _scrollCtrl),
        ],
      ),
    );
  }
}

class _HabitacionCard extends StatelessWidget {
  const _HabitacionCard({
    required this.casa,
    required this.habitacion,
    required this.elementos,
  });

  final Casa casa;
  final Habitacion habitacion;
  final List<Elemento> elementos;

  @override
  Widget build(BuildContext context) {
    final avisados = elementos
        .where((e) => e.garantiaProximaAVencer || e.revisionPendiente)
        .length;
    final subtitulo = elementos.isEmpty
        ? 'Sin elementos todavía'
        : '${elementos.length} elemento${elementos.length == 1 ? '' : 's'}${avisados > 0 ? ' · $avisados por revisar' : ''}';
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
              color: avisados > 0
                  ? context.colors.warning.withValues(alpha: 0.12)
                  : context.colors.brandTint,
              borderRadius: BorderRadius.circular(ReparaRadius.sm),
            ),
            child: Icon(
              Icons.meeting_room_outlined,
              size: 19,
              color: avisados > 0
                  ? context.colors.warning
                  : context.colors.brand,
            ),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  habitacion.nombre,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              PopupMenuButton<_AccionHabitacion>(
                icon: Icon(Icons.more_vert, color: context.colors.inkMuted),
                onSelected: (accion) {
                  switch (accion) {
                    case _AccionHabitacion.renombrar:
                      _renombrar(context);
                    case _AccionHabitacion.eliminar:
                      _eliminar(context);
                  }
                },
                itemBuilder: (ctx) => [
                  const PopupMenuItem(
                    value: _AccionHabitacion.renombrar,
                    child: ListTile(
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Renombrar'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  PopupMenuItem(
                    value: _AccionHabitacion.eliminar,
                    child: ListTile(
                      leading: Icon(Icons.delete_outline, color: ctx.colors.errorText),
                      title: Text('Eliminar', style: TextStyle(color: ctx.colors.errorText)),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
            ],
          ),
          subtitle: Text(
            subtitulo,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: avisados > 0 ? context.colors.warningText : null,
              fontWeight: avisados > 0 ? FontWeight.w600 : null,
            ),
          ),
          childrenPadding: const EdgeInsets.only(bottom: 8),
          children: [
            if (elementos.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: EmptyHint(
                  message:
                      'Sin elementos todavía. Añade aquí lo que tenga esta '
                      'habitación: electrodomésticos, muebles, instalaciones...',
                  icon: Icons.category_outlined,
                ),
              )
            else
              for (var i = 0; i < elementos.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 56,
                    color: context.colors.inkMuted.withValues(alpha: 0.14),
                  ),
                _ElementoDeHabitacionRow(casa: casa, elemento: elementos[i]),
              ],
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () async {
                    await mostrarAyudaPrimerUso(
                      context,
                      clave: 'nuevo_elemento',
                      icon: Icons.inventory_2_outlined,
                      titulo: '¿Qué es un elemento?',
                      mensaje:
                          'Un elemento es cualquier cosa de tu casa que quieras llevar controlada: '
                          'una caldera, un electrodoméstico, un mueble, una instalación... '
                          'Aquí guardas sus datos (marca, garantía, mantenimiento) y, con el tiempo, '
                          'todo su historial de averías, reparaciones y gastos.',
                    );
                    if (!context.mounted) return;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => NuevoElementoScreen(
                          casa: casa,
                          habitacionIdInicial: habitacion.id,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Añadir elemento'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _renombrar(BuildContext context) async {
    final nuevoNombre = await AppDialog.promptText(
      context,
      title: 'Renombrar habitación',
      initialValue: habitacion.nombre,
      confirmLabel: 'Guardar',
    );
    if (nuevoNombre == null || nuevoNombre.isEmpty || !context.mounted) return;
    try {
      await HabitacionService.renombrar(casa.id, habitacion.id, nuevoNombre);
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo renombrar la habitación.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  Future<void> _eliminar(BuildContext context) async {
    // Una habitación con elementos dentro no se deja eliminar -- los
    // dejaría huérfanos, apuntando a un habitacionId que ya no existe
    // (mismo criterio que ElementoService.eliminar con registros con
    // profesional: bloquear en vez de intentar un borrado en cascada desde
    // el cliente).
    if (elementos.isNotEmpty) {
      AppError.show(
        context,
        'Esta habitación tiene ${elementos.length} elemento${elementos.length == 1 ? '' : 's'} dentro. '
        'Muévelos a otra habitación o elimínalos antes de poder eliminar esta.',
      );
      return;
    }
    // Los archivados también cuentan: se quedarían apuntando a una
    // habitación que ya no existe (QA 2027-01-01, X9).
    var archivados = 0;
    try {
      archivados = (await ElementoService.streamElementosArchivados(casa.id).first)
          .where((e) => e.habitacionId == habitacion.id)
          .length;
    } catch (e, st) {
      AppError.registrar(e, st);
    }
    if (!context.mounted) return;
    if (archivados > 0) {
      AppError.show(
        context,
        'Esta habitación tiene $archivados elemento${archivados == 1 ? '' : 's'} '
        'archivado${archivados == 1 ? '' : 's'}. Muévelo${archivados == 1 ? '' : 's'} a otra '
        'habitación o elimína${archivados == 1 ? 'lo' : 'los'} desde «Elementos archivados».',
      );
      return;
    }
    final confirmado = await AppDialog.confirm(
      context,
      title: 'Eliminar habitación',
      message: '¿Seguro que quieres eliminar "${habitacion.nombre}"? Esta acción no se puede deshacer.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!confirmado || !context.mounted) return;
    try {
      await HabitacionService.eliminar(casa.id, habitacion.id);
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo eliminar la habitación.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }
}

enum _AccionHabitacion { renombrar, eliminar }

/// Elementos sin habitación (CEO, 2026-12-30): p. ej. los creados al
/// escanear una factura sin elegir habitación. Solo se muestra si hay
/// alguno; se les pone habitación desde su ficha.
class _SinHabitacionCard extends StatelessWidget {
  const _SinHabitacionCard({
    required this.casa,
    required this.elementos,
    super.key,
  });

  final Casa casa;
  final List<Elemento> elementos;

  @override
  Widget build(BuildContext context) {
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
              color: context.colors.surfaceMuted,
              borderRadius: BorderRadius.circular(ReparaRadius.sm),
            ),
            child: Icon(
              Icons.inventory_2_outlined,
              size: 19,
              color: context.colors.inkMuted,
            ),
          ),
          title: Text(
            'Sin habitación',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          subtitle: Text(
            '${elementos.length} elemento${elementos.length == 1 ? '' : 's'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          childrenPadding: const EdgeInsets.only(bottom: 8),
          children: [
            for (var i = 0; i < elementos.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  indent: 56,
                  color: context.colors.inkMuted.withValues(alpha: 0.14),
                ),
              _ElementoDeHabitacionRow(casa: casa, elemento: elementos[i]),
            ],
          ],
        ),
      ),
    );
  }
}

/// Fila de un elemento dentro de su habitación -- mismo criterio de aviso
/// (ámbar cuando la garantía está próxima o la revisión pendiente) que la
/// fila equivalente de Inicio, para que "algo necesita atención" se lea
/// igual en toda la app en vez de un badge de garantía aislado como antes.
class _ElementoDeHabitacionRow extends StatelessWidget {
  const _ElementoDeHabitacionRow({required this.casa, required this.elemento});

  final Casa casa;
  final Elemento elemento;

  @override
  Widget build(BuildContext context) {
    final avisado =
        elemento.garantiaProximaAVencer || elemento.revisionPendiente;
    final subtitulo = elemento.garantiaProximaAVencer
        ? 'garantía termina pronto'
        : elemento.revisionPendiente
        ? 'revisión pendiente'
        : (elemento.marca != null
              ? '${elemento.marca} ${elemento.modelo ?? ''}'.trim()
              : null);
    return IosRow(
      icon: Icons.category_outlined,
      iconColor: avisado ? context.colors.warning : context.colors.brand,
      imageUrl: elemento.fotoUrl,
      title: elemento.nombre,
      subtitle: subtitulo,
      subtitleColor: avisado ? context.colors.warningText : null,
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              ElementoDetailScreen(casa: casa, elementoId: elemento.id),
        ),
      ),
    );
  }
}
