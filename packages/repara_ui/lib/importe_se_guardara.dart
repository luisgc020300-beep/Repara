// packages/repara_ui/lib/importe_se_guardara.dart
//
// «Se guardará: 1.200,50 €» debajo de cada campo de importe (auditoría QA
// 2027-01-01, B-03): el usuario ve cómo se ha entendido lo que escribe
// ANTES de guardar o enviar. Si está vacío o no se entiende no pinta nada
// (el error lo da el validador del campo al guardar).
import 'package:flutter/material.dart';

import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/importe_entrada.dart';

class ImporteSeGuardara extends StatelessWidget {
  const ImporteSeGuardara({
    required this.controller,
    this.permitirNegativo = false,
    this.padding = const EdgeInsets.only(top: ReparaSpace.s1, left: ReparaSpace.s3),
    super.key,
  });

  final TextEditingController controller;
  final bool permitirNegativo;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, valor, _) {
        final texto = textoSeGuardara(valor.text, permitirNegativo: permitirNegativo);
        if (texto == null) return const SizedBox.shrink();
        return Padding(
          padding: padding,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              texto,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.inkMuted),
            ),
          ),
        );
      },
    );
  }
}
