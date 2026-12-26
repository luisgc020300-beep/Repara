// packages/repara_ui/lib/ficha_trabajo/acciones_ficha_trabajo.dart
//
// Acciones al pie de la ficha del trabajo, iguales en Repara Hogar y en
// Repara Pro (CEO, 2026-12-26): una fila de tarjetas iguales -- Finalizar,
// Compartir y Descargar PDF -- con el icono arriba en azul marino y el
// texto debajo. Finalizar solo sale si quien mira puede finalizar ahora
// ([onFinalizar] null = no sale); la confirmación la pide quien la usa.
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';

class AccionesFichaTrabajo extends StatelessWidget {
  const AccionesFichaTrabajo({
    required this.onCompartir,
    required this.onDescargarPdf,
    this.onFinalizar,
    this.generandoPdf = false,
    this.claveFinalizar = const ValueKey('ficha-accion-finalizar'),
    this.claveCompartir = const ValueKey('ficha-accion-compartir'),
    this.claveDescargarPdf = const ValueKey('ficha-accion-descargar-pdf'),
    super.key,
  });

  /// null: Finalizar no se muestra.
  final VoidCallback? onFinalizar;
  final VoidCallback onCompartir;
  final VoidCallback onDescargarPdf;

  /// Mientras se genera el PDF, su tarjeta muestra un indicador y no se
  /// puede volver a pulsar.
  final bool generandoPdf;

  final Key claveFinalizar;
  final Key claveCompartir;
  final Key claveDescargarPdf;

  @override
  Widget build(BuildContext context) {
    final tarjetas = <Widget>[
      if (onFinalizar != null)
        _TarjetaAccion(
          key: claveFinalizar,
          icono: Icons.check_circle,
          texto: 'Finalizar',
          onTap: onFinalizar,
        ),
      _TarjetaAccion(
        key: claveCompartir,
        icono: Icons.share_outlined,
        texto: 'Compartir',
        onTap: onCompartir,
      ),
      _TarjetaAccion(
        key: claveDescargarPdf,
        icono: Icons.download_outlined,
        texto: 'Descargar PDF',
        onTap: generandoPdf ? null : onDescargarPdf,
        cargando: generandoPdf,
      ),
    ];
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < tarjetas.length; i++) ...[
            if (i > 0) const SizedBox(width: ReparaSpace.s2),
            Expanded(child: tarjetas[i]),
          ],
        ],
      ),
    );
  }
}

class _TarjetaAccion extends StatelessWidget {
  const _TarjetaAccion({
    required this.icono,
    required this.texto,
    required this.onTap,
    this.cargando = false,
    super.key,
  });

  final IconData icono;
  final String texto;
  final VoidCallback? onTap;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    // Icono azul marino en claro; en oscuro, el texto claro del tema (el
    // navy se perdería sobre la superficie oscura). Texto: ink en los dos
    // modos (contraste AA de sobra sobre surface).
    final colorIcono = oscuro ? c.ink : c.brandStrong;
    final radio = BorderRadius.circular(ReparaRadius.md);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: texto,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radio,
          side: BorderSide(color: c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: ReparaSpace.s2,
                vertical: ReparaSpace.s3,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: cargando
                        ? Padding(
                            padding: const EdgeInsets.all(3),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorIcono,
                            ),
                          )
                        : Icon(icono, size: 24, color: colorIcono),
                  ),
                  const SizedBox(height: ReparaSpace.s2),
                  // Una línea que encoge si no cabe (375 pt, texto grande).
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      texto,
                      maxLines: 1,
                      softWrap: false,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: c.ink,
                        fontWeight: FontWeight.w700,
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
