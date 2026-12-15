// apps/repara_pro/lib/widgets/garantia_trabajo_pro.dart
//
// La garantía que el profesional declaró al terminar ESTE trabajo, en el
// resumen del trabajo de Pro (prueba del padre del CEO, diciembre 2026: el
// propietario la veía en Hogar y el profesional no).
//
// Siempre se lee del propio evento (Registro: garantiaMeses, garantiaHasta,
// garantiaAlcance, proximaRevision, que escribe finalizarTrabajoPro) y NUNCA
// del elemento: la garantía del elemento puede cambiar después (otro
// trabajo, el propietario la edita...) y al profesional solo le toca la que
// dio él en este trabajo.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/finalizacion_pro.dart' show textoMeses;
import 'package:repara_core/registro.dart';
import 'package:repara_ui/ios_list.dart';

String _fecha(DateTime d) => DateFormat('d MMMM yyyy', 'es_ES').format(d);

/// Bloque «Garantía» del resumen del trabajo en Pro. Nada si el
/// profesional todavía no ha terminado el trabajo con «Terminar trabajo»
/// (garantiaMeses null: trabajos en curso o finalizados antes de existir).
class GarantiaTrabajoPro extends StatelessWidget {
  const GarantiaTrabajoPro({required this.registro, super.key});

  final Registro registro;

  /// true si hay algo que enseñar: el profesional ya declaró (con garantía
  /// o «Sin garantía» explícito).
  static bool tieneContenido(Registro r) => r.garantiaMeses != null;

  @override
  Widget build(BuildContext context) {
    if (!tieneContenido(registro)) return const SizedBox.shrink();
    final meses = registro.garantiaMeses!;
    final hasta = registro.garantiaHasta;
    final alcance = registro.garantiaAlcance?.trim() ?? '';
    final hayRevision =
        (registro.revisionMeses ?? 0) > 0 && registro.proximaRevision != null;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Garantía', style: textTheme.headlineSmall),
        const SizedBox(height: ReparaSpace.s2),
        IosSection(
          rows: [
            if (meses > 0) ...[
              IosValueRow(
                key: const ValueKey('pro-garantia-meses'),
                label: 'Garantía',
                value: [textoMeses(meses), if (alcance.isNotEmpty) alcance].join(' · '),
              ),
              if (hasta != null)
                IosValueRow(
                  key: const ValueKey('pro-garantia-hasta'),
                  label: 'Hasta',
                  value: _fecha(hasta),
                ),
            ] else
              const IosValueRow(
                key: ValueKey('pro-garantia-sin'),
                label: 'Garantía',
                value: 'Sin garantía',
              ),
            if (hayRevision)
              IosValueRow(
                key: const ValueKey('pro-garantia-revision'),
                label: 'Próxima revisión',
                value: _fecha(registro.proximaRevision!),
              ),
          ],
        ),
        const SizedBox(height: ReparaSpace.s1),
        Text(
          'La que declaraste al terminar este trabajo.',
          style: textTheme.bodySmall?.copyWith(color: context.colors.inkMuted),
        ),
      ],
    );
  }
}
