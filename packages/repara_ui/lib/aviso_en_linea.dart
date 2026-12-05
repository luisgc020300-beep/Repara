// packages/repara_ui/lib/aviso_en_linea.dart
import 'package:flutter/material.dart';

import 'package:repara_core/design_tokens.dart';

/// Aviso dentro de una hoja inferior o un formulario (prueba del CEO,
/// 2026-12-05). Un SnackBar de `AppError.show` lanzado desde una hoja modal
/// se pinta en el Scaffold de debajo, tapado por la propia hoja: el usuario
/// pulsaba «Guardar» y parecía que no pasaba nada. Para validaciones que no
/// son de un campo concreto (si lo son, mejor `errorText` en ese campo), o
/// para errores al guardar mientras la hoja sigue abierta, se usa esto.
class AvisoEnLinea extends StatelessWidget {
  const AvisoEnLinea({required this.mensaje, this.esError = true, super.key});

  final String mensaje;

  /// false = aviso informativo (no de error), con el color de marca.
  final bool esError;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = esError ? colors.error : colors.brand;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(ReparaSpace.s3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          border: Border.all(color: color.withValues(alpha: 0.4)),
          borderRadius: BorderRadius.circular(ReparaRadius.sm),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              esError ? Icons.error_outline : Icons.info_outline,
              size: 18,
              color: color,
            ),
            const SizedBox(width: ReparaSpace.s2),
            Expanded(
              child: Text(
                mensaje,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: esError ? colors.errorText : colors.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
