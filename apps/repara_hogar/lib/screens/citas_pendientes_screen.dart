// lib/screens/citas_pendientes_screen.dart
//
// Todas las citas pendientes de la casa (prueba del padre del CEO,
// diciembre 2026) -- se abre al tocar «Citas» en Inicio, mismo patrón que
// trabajos_pendientes_screen.dart, garantias_proximas_screen.dart y
// revisiones_pendientes_screen.dart. Una fila por cita (fecha + trabajo),
// de la más próxima a la más lejana; tocarla abre el trabajo, donde el
// propietario puede confirmarla o proponer otra fecha en la pestaña Cita.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/ios_list.dart';

import '../models/casa.dart';
import '../models/elemento.dart';
import 'registro_detail_screen.dart';

typedef CitaPendienteHogar = ({
  Elemento elemento,
  String registroId,
  String registroTitulo,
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

class CitasPendientesScreen extends StatelessWidget {
  const CitasPendientesScreen({
    required this.casa,
    required this.items,
    super.key,
  });

  final Casa casa;
  final List<CitaPendienteHogar> items;

  @override
  Widget build(BuildContext context) {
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
                      'No tienes ninguna cita pendiente con un profesional.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.inkMuted),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: [
                IosSection(
                  rows: items
                      .map(
                        (item) => IosRow(
                          key: ValueKey('cita-pendiente-${item.cita.id}'),
                          icon: Icons.event_outlined,
                          iconColor: context.colors.brand,
                          title: textoFechaCita(item.cita),
                          subtitle: [
                            item.registroTitulo,
                            item.elemento.nombre,
                            if (item.cita.estado == EstadoCita.pendienteConfirmacion)
                              'por confirmar',
                          ].join(' · '),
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
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
    );
  }
}
