// apps/repara_pro/lib/screens/presupuesto_pro_detail_screen.dart
//
// Detalle de un presupuesto en Pro (CEO, 2026-12-24): desde Presupuestos,
// tocar una fila abre esta pantalla, no la ficha del trabajo. Arriba,
// «Ver trabajo T-xxxx · <título>» lleva a la ficha; debajo, la MISMA
// tarjeta de presupuesto que la ficha (PresupuestoCard: estado, líneas,
// subtotal, IVA, total, adjuntos, PDF), los cambios aprobados que suman a
// este presupuesto con el total acumulado y «Cambiar / ampliar» si está
// aceptado y el trabajo sigue activo. Se alimenta del mismo controlador
// de trabajos que la lista, así que se actualiza solo.
import 'package:flutter/material.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento_gate.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/registro.dart'
    show RolEnTrabajo, admiteCambiosDeDinero;
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/cambio_alcance_section.dart';
import 'package:repara_ui/enlace_ver_trabajo.dart';
import 'package:repara_ui/presupuestos_section.dart';

import 'registro_pro_detail_screen.dart';
import 'trabajo_pro_agregado.dart';

/// Cambios aprobados que suman a [p] -- mismo criterio que
/// TrabajoProAgregado.cambiosAprobadosDe.
List<CambioAlcance> cambiosAprobadosDelPresupuesto(
  TrabajoProAgregado t,
  Presupuesto p,
) {
  final esElAceptado = t.presupuestoAceptado?.id == p.id;
  return t.cambiosAlcance
      .where(
        (c) =>
            c.estado == EstadoCambioAlcance.aprobado &&
            (c.presupuestoId == p.id ||
                (c.presupuestoId == null && esElAceptado)),
      )
      .toList();
}

class PresupuestoProDetailScreen extends StatelessWidget {
  const PresupuestoProDetailScreen({
    required this.registroId,
    required this.presupuestoId,
    super.key,
  });

  final String registroId;
  final String presupuestoId;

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Presupuesto')),
      body: TrabajosProAgregadosBuilder(
        builder: (context, todos, cargando) {
          final trabajo = todos
              .where((t) => t.ref.registroId == registroId)
              .firstOrNull;
          final presupuesto = trabajo?.presupuestos
              .where((p) => p.id == presupuestoId)
              .firstOrNull;
          if (trabajo == null || presupuesto == null) {
            if (cargando || trabajo?.registro == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return const EmptyHint(
              message: 'Este presupuesto ya no está disponible.',
              icon: Icons.request_quote_outlined,
            );
          }
          final registro = trabajo.registro;
          final cambios = cambiosAprobadosDelPresupuesto(trabajo, presupuesto);
          // Mismo criterio que el servidor (D-07): con el trabajo pendiente
          // de confirmar o de pago ya no se admiten cambios.
          final activo =
              registro != null && admiteCambiosDeDinero(registro.estado);
          final puedeCambiar =
              presupuesto.estado == EstadoPresupuesto.aceptado && activo;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, ReparaSpace.s3, 16, 32),
            children: [
              EnlaceVerTrabajo(
                registroId: trabajo.ref.registroId,
                titulo: trabajo.ref.registroTitulo,
                onTap: () => _abrirFicha(context, trabajo),
              ),
              const SizedBox(height: ReparaSpace.s3),
              PresupuestoCard(
                key: ValueKey('presupuesto-detalle-${presupuesto.id}'),
                casaId: trabajo.ref.casaId,
                elementoId: trabajo.ref.elementoId,
                registroId: trabajo.ref.registroId,
                presupuesto: presupuesto,
                rol: RolEnTrabajo.profesional,
                // Con el trabajo cerrado ya no se envía ni se corrige.
                registroCerrado: registro != null && !activo,
                verificarAcceso: verificarAccesoDocumento,
                registroTitulo: registro?.titulo ?? trabajo.ref.registroTitulo,
                elementoNombre:
                    registro?.elementoNombre ?? trabajo.ref.elementoNombre,
                profesionalNombre:
                    registro != null && registro.listaProfesionales.isNotEmpty
                    ? registro.listaProfesionales.map((p) => p.nombre).join(', ')
                    : null,
              ),
              if (cambios.isNotEmpty) ...[
                const SizedBox(height: ReparaSpace.s4),
                Text(
                  'Cambios aprobados',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: ReparaSpace.s2),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(ReparaSpace.s4),
                    child: Column(
                      children: [
                        _FilaImporte(
                          texto: 'Presupuesto',
                          importe: presupuesto.total,
                        ),
                        for (final c in cambios)
                          _FilaImporte(
                            texto: c.titulo.trim().isEmpty
                                ? 'Cambio de presupuesto'
                                : c.titulo.trim(),
                            importe: c.importeAdicional ?? 0,
                            conSigno: true,
                          ),
                        Divider(height: 20, color: context.colors.border),
                        _FilaImporte(
                          key: const ValueKey('presupuesto-total-acumulado'),
                          texto: 'Total con cambios',
                          importe: trabajo.totalConCambios(presupuesto),
                          destacado: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (puedeCambiar) ...[
                const SizedBox(height: ReparaSpace.s4),
                OutlinedButton.icon(
                  key: const ValueKey('presupuesto-cambiar'),
                  onPressed: () => mostrarFormularioCambio(
                    context,
                    casaId: trabajo.ref.casaId,
                    elementoId: trabajo.ref.elementoId,
                    registroId: trabajo.ref.registroId,
                  ),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Cambiar / ampliar'),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _FilaImporte extends StatelessWidget {
  const _FilaImporte({
    required this.texto,
    required this.importe,
    this.conSigno = false,
    this.destacado = false,
    super.key,
  });

  final String texto;
  final double importe;
  final bool conSigno;
  final bool destacado;

  @override
  Widget build(BuildContext context) {
    final signo = conSigno && importe >= 0 ? '+ ' : '';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: ReparaSpace.s1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              texto,
              style: destacado
                  ? Theme.of(context).textTheme.titleSmall
                  : Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          const SizedBox(width: ReparaSpace.s2),
          Text(
            '$signo${importe.euros} €',
            style: destacado
                ? ReparaText.amount(context)
                : Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
          ),
        ],
      ),
    );
  }
}
