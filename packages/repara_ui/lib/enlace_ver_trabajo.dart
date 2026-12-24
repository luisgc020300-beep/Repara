// packages/repara_ui/lib/enlace_ver_trabajo.dart
//
// Enlace «Ver trabajo T-xxxx · <título>» en la parte de arriba de un
// detalle (presupuesto, pago) que lleva a la ficha de su trabajo (CEO,
// 2026-12-24). El destino lo decide quien lo usa ([onTap]).
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';

import 'referencia_trabajo.dart';

/// «Ver trabajo T-7K3F · Caldera».
String textoVerTrabajo(String registroId, String titulo) {
  final ref = referenciaTrabajo(registroId);
  final t = titulo.trim();
  return t.isEmpty ? 'Ver trabajo $ref' : 'Ver trabajo $ref · $t';
}

class EnlaceVerTrabajo extends StatelessWidget {
  const EnlaceVerTrabajo({
    required this.registroId,
    required this.titulo,
    required this.onTap,
    super.key,
  });

  final String registroId;
  final String titulo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radio = BorderRadius.circular(ReparaRadius.md);
    return Material(
      color: c.brandTint,
      borderRadius: radio,
      child: InkWell(
        key: const ValueKey('enlace-ver-trabajo'),
        onTap: onTap,
        borderRadius: radio,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ReparaSpace.s3,
            vertical: 10,
          ),
          child: Row(
            children: [
              Icon(Icons.handyman_outlined, size: 18, color: c.ink),
              const SizedBox(width: ReparaSpace.s2),
              Expanded(
                child: Text(
                  textoVerTrabajo(registroId, titulo),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: c.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(Icons.chevron_right, color: c.ink),
            ],
          ),
        ),
      ),
    );
  }
}
