// packages/repara_ui/lib/legal/casilla_aceptacion_legal.dart
//
// Casilla de aceptación de los textos legales (registro con email o Google
// y pantalla bloqueante de AceptacionLegalGate). Siempre empieza SIN marcar:
// el valor lo controla quien la usa. «Términos de uso» y «Política de
// privacidad» abren el texto nativo (DocumentoLegalScreen).
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';

import 'documento_legal_screen.dart';

/// Texto que se muestra si se intenta seguir sin marcar la casilla.
const String kErrorAceptacionLegal =
    'Para continuar tienes que aceptar los Términos de uso y la Política de privacidad.';

class CasillaAceptacionLegal extends StatefulWidget {
  const CasillaAceptacionLegal({
    required this.valor,
    required this.onChanged,
    this.sobreFoto = false,
    this.habilitada = true,
    super.key,
  });

  final bool valor;
  final ValueChanged<bool> onChanged;

  /// Pintada sobre la foto de fondo del login de Hogar: texto blanco.
  final bool sobreFoto;
  final bool habilitada;

  @override
  State<CasillaAceptacionLegal> createState() => _CasillaAceptacionLegalState();
}

class _CasillaAceptacionLegalState extends State<CasillaAceptacionLegal> {
  late final TapGestureRecognizer _tapTerminos;
  late final TapGestureRecognizer _tapPrivacidad;

  @override
  void initState() {
    super.initState();
    _tapTerminos = TapGestureRecognizer()
      ..onTap = () => DocumentoLegalScreen.abrir(context, DocumentoLegal.terminos);
    _tapPrivacidad = TapGestureRecognizer()
      ..onTap = () => DocumentoLegalScreen.abrir(context, DocumentoLegal.privacidad);
  }

  @override
  void dispose() {
    _tapTerminos.dispose();
    _tapPrivacidad.dispose();
    super.dispose();
  }

  void _alternar() {
    if (widget.habilitada) widget.onChanged(!widget.valor);
  }

  @override
  Widget build(BuildContext context) {
    final colorTexto = widget.sobreFoto ? Colors.white : context.colors.ink;
    final colorEnlace = widget.sobreFoto ? Colors.white : context.colors.brand;
    final base = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: colorTexto,
      height: 1.35,
    );
    final enlace = TextStyle(
      color: colorEnlace,
      fontWeight: FontWeight.w700,
      decoration: TextDecoration.underline,
      decorationColor: colorEnlace,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          key: const Key('casillaAceptacionLegal'),
          value: widget.valor,
          onChanged: widget.habilitada
              ? (bool? v) => widget.onChanged(v ?? false)
              : null,
          semanticLabel:
              'Acepto los Términos de uso y he leído la Política de privacidad',
          side: widget.sobreFoto
              ? const BorderSide(color: Colors.white, width: 2)
              : null,
        ),
        Expanded(
          child: GestureDetector(
            // Tocar el texto (fuera de los enlaces) también marca la casilla.
            onTap: _alternar,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.only(top: ReparaSpace.s3),
              child: Text.rich(
                TextSpan(
                  style: base,
                  children: [
                    const TextSpan(text: 'He leído y acepto los '),
                    TextSpan(
                      text: 'Términos de uso',
                      style: enlace,
                      recognizer: _tapTerminos,
                    ),
                    const TextSpan(text: ' y he leído la '),
                    TextSpan(
                      text: 'Política de privacidad',
                      style: enlace,
                      recognizer: _tapPrivacidad,
                    ),
                    const TextSpan(text: '.'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
