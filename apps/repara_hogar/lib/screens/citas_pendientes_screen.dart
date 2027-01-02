// lib/screens/citas_pendientes_screen.dart
//
// Todas las citas pendientes de la casa (prueba del padre del CEO,
// diciembre 2026) -- se abre al tocar «Citas» en Inicio, mismo patrón que
// trabajos_pendientes_screen.dart, garantias_proximas_screen.dart y
// revisiones_pendientes_screen.dart. Cada cita se muestra con la misma
// tarjeta (CitaCard) que la pestaña Cita del trabajo -- confirmar,
// rechazar o proponer otra fecha directamente desde aquí, sin entrar al
// trabajo (CEO, 2026-12-17). Un enlace aparte lleva al trabajo entero.
// Las citas propias del propietario (CEO, 2027-01-02) salen en la misma
// lista, con su propia tarjeta: tocarla la cambia o la borra.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/registro.dart' show RolEnTrabajo;
import 'package:repara_ui/cita_section.dart';

import '../models/casa.dart';
import '../models/elemento.dart';
import '../services/elemento_service.dart';
import 'cita_propia_sheet.dart';
import 'registro_detail_screen.dart';

/// [profesionalUid] null: cita propia del propietario.
typedef CitaPendienteHogar = ({
  Elemento elemento,
  String registroId,
  String registroTitulo,
  String? profesionalUid,
  Cita cita,
});

/// «Martes 16 dic · 10:30», o solo el día si es «todo el día».
String textoFechaCita(Cita c) {
  final dia = DateFormat('EEEE d MMM', 'es_ES').format(c.fecha);
  final diaCapitalizado = dia.isEmpty ? dia : '${dia[0].toUpperCase()}${dia.substring(1)}';
  if (c.todoElDia) return diaCapitalizado;
  final hora = DateFormat('HH:mm', 'es_ES').format(c.fecha);
  final fin = c.horaFin == null ? '' : '–${DateFormat('HH:mm', 'es_ES').format(c.horaFin!)}';
  return '$diaCapitalizado · $hora$fin';
}

class CitasPendientesScreen extends StatefulWidget {
  const CitasPendientesScreen({
    required this.casa,
    required this.items,
    super.key,
  });

  final Casa casa;
  final List<CitaPendienteHogar> items;

  @override
  State<CitasPendientesScreen> createState() => _CitasPendientesScreenState();
}

class _CitasPendientesScreenState extends State<CitasPendientesScreen> {
  // Arranca con lo que ya trajo Inicio (para que la pantalla se vea al
  // instante, sin spinner) y a partir de ahí vive de sí misma (CEO,
  // 2026-12-17: "confirmo pero no se quita la propuesta hasta reabrir la
  // app"). Esta pantalla no es un StreamBuilder como la pestaña Cita del
  // trabajo -- items llega de un Future ya resuelto -- así que sin esta
  // recarga explícita, tras confirmar/rechazar/proponer otra fecha la
  // tarjeta seguía enseñando el estado viejo hasta cerrar y reabrir la app.
  late List<CitaPendienteHogar> _items = widget.items;

  Future<void> _recargar() async {
    final frescos = await ElementoService.citasPendientes(widget.casa.id);
    if (mounted) setState(() => _items = frescos);
  }

  @override
  Widget build(BuildContext context) {
    final casa = widget.casa;
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Citas pendientes',
          style: Theme.of(context).textTheme.displaySmall?.copyWith(color: Colors.white),
        ),
      ),
      body: items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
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
                        Icons.event_outlined,
                        size: 32,
                        color: context.colors.brand,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'No tienes ninguna cita pendiente.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.inkMuted),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: items
                  .map(
                    (item) => Padding(
                      key: ValueKey('cita-pendiente-${item.cita.id}'),
                      padding: const EdgeInsets.only(bottom: ReparaSpace.s1),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InkWell(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => RegistroDetailScreen(
                                  casa: casa,
                                  elementoId: item.elemento.id,
                                  registroId: item.registroId,
                                ),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 4,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.build_outlined,
                                    size: 15,
                                    color: context.colors.inkMuted,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      '${item.registroTitulo} · ${item.elemento.nombre}',
                                      style: Theme.of(context).textTheme.bodySmall,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right,
                                    size: 16,
                                    color: context.colors.inkMuted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (item.profesionalUid == null)
                            TarjetaCitaPropia(
                              cita: item.cita,
                              onTap: () async {
                                await mostrarCitaPropiaSheet(
                                  context,
                                  casaId: casa.id,
                                  elementoId: item.elemento.id,
                                  registroId: item.registroId,
                                  registroTitulo: item.registroTitulo,
                                  cita: item.cita,
                                );
                                await _recargar();
                              },
                            )
                          else
                            CitaCard(
                              profesionalUid: item.profesionalUid!,
                              cita: item.cita,
                              rol: RolEnTrabajo.propietario,
                              onRespondido: _recargar,
                            ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
    );
  }
}

/// Tarjeta de una cita propia en «Citas pendientes»: cuándo, la nota y
/// «Apuntada por ti». Tocarla abre la hoja para cambiarla o borrarla.
class TarjetaCitaPropia extends StatelessWidget {
  const TarjetaCitaPropia({required this.cita, required this.onTap, super.key});

  final Cita cita;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final nota = cita.titulo.trim();
    return Material(
      key: ValueKey('cita-propia-${cita.id}'),
      color: context.colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ReparaRadius.md),
        side: BorderSide(color: context.colors.border),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(ReparaSpace.s4),
          child: Row(
            children: [
              Icon(Icons.event_outlined, color: context.colors.brand),
              const SizedBox(width: ReparaSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(textoFechaCita(cita), style: textTheme.titleMedium),
                    if (nota.isNotEmpty) Text(nota, style: textTheme.bodyLarge),
                    Text('Apuntada por ti', style: textTheme.bodySmall),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: context.colors.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}
