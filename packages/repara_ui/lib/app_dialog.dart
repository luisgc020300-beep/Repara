// packages/repara_ui/lib/app_dialog.dart
//
// Diálogos de confirmación y de texto repetidos por toda la app (eliminar,
// cerrar sesión, renombrar, canjear un código...) -- antes cada pantalla
// montaba su propio AlertDialog a mano, con el chrome por defecto de
// Material y el color "destructivo" aplicado a mano en unos sitios sí y en
// otros no. Centraliza solo el estilo y el armazón: el texto, el orden de
// las acciones y cuándo se ejecuta cada una los sigue decidiendo quien
// llama, igual que antes (rediseño "REPARA Professional", octubre 2026).
import 'package:flutter/material.dart';

import 'package:repara_core/design_tokens.dart';

class AppDialog {
  AppDialog._();

  static ShapeBorder _shape() => shape();

  /// Forma compartida para diálogos con contenido propio (formularios con
  /// selector de fecha, pasos con estado...) que no encajan en
  /// confirm/confirmText/promptText pero sí deben tener el mismo borde
  /// redondeado que el resto.
  static ShapeBorder shape() => RoundedRectangleBorder(borderRadius: BorderRadius.circular(ReparaRadius.md));

  /// Confirmación binaria (Cancelar / acción) con la acción principal en un
  /// botón relleno. [destructive] lo pinta en el rojo de marca -- eliminar
  /// cuenta, cerrar sesión en todos los dispositivos...
  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    String? message,
    String cancelLabel = 'Cancelar',
    required String confirmLabel,
    bool destructive = false,
  }) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: _shape(),
        title: Text(title),
        content: message != null ? Text(message) : null,
        actions: [
          AccionesDialogo(
            cancelar: TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(cancelLabel),
            ),
            confirmar: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: destructive ? ctx.colors.errorText : null,
                padding: const EdgeInsets.symmetric(
                  horizontal: ReparaSpace.s5,
                  vertical: ReparaSpace.s3,
                ),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(confirmLabel, textAlign: TextAlign.center),
            ),
            textoCancelar: cancelLabel,
            textoConfirmar: confirmLabel,
          ),
        ],
      ),
    );
    return confirmado ?? false;
  }

  /// Misma confirmación binaria, pero con la acción principal en texto, no
  /// en botón relleno -- para los "¿eliminar esto?" sin cuerpo donde un
  /// botón relleno pesaría más que la propia pregunta. [destructive]
  /// (por defecto true aquí) pinta esa acción en rojo.
  static Future<bool> confirmText(
    BuildContext context, {
    required String title,
    String? message,
    String cancelLabel = 'Cancelar',
    required String confirmLabel,
    bool destructive = true,
  }) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: _shape(),
        title: Text(title),
        content: message != null ? Text(message) : null,
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancelLabel)),
          TextButton(
            style: destructive ? TextButton.styleFrom(foregroundColor: ctx.colors.errorText) : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return confirmado ?? false;
  }

  /// Pide un texto corto (nombre, código, descripción...). Devuelve el
  /// valor ya recortado (`trim`) o null si se cancela -- igual que hacía
  /// cada pantalla a mano.
  static Future<String?> promptText(
    BuildContext context, {
    required String title,
    String? hint,
    String initialValue = '',
    String confirmLabel = 'Guardar',
    TextCapitalization textCapitalization = TextCapitalization.none,
    int? minLines,
    int? maxLines,
  }) async {
    final ctrl = TextEditingController(text: initialValue);
    final valor = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: _shape(),
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: textCapitalization,
          minLines: minLines,
          maxLines: maxLines ?? minLines ?? 1,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(confirmLabel)),
        ],
      ),
    );
    ctrl.dispose();
    return valor;
  }
}

/// Acciones de un diálogo (CEO, 2026-12-23: «Vincular con Repara Hogar»
/// iba justo de espacio, sin margen a los lados). En una fila si caben las
/// dos con su padding; si no, la principal a ancho completo y debajo la de
/// cancelar, también a ancho completo.
class AccionesDialogo extends StatelessWidget {
  const AccionesDialogo({
    required this.cancelar,
    required this.confirmar,
    required this.textoCancelar,
    required this.textoConfirmar,
    super.key,
  });

  final Widget cancelar;
  final Widget confirmar;
  final String textoCancelar;
  final String textoConfirmar;

  double _ancho(BuildContext context, String texto) {
    final estilo =
        Theme.of(context).textTheme.labelLarge ?? const TextStyle(fontSize: 14);
    final painter = TextPainter(
      text: TextSpan(text: texto, style: estilo),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    return painter.width;
  }

  /// Ancho que deja AlertDialog a sus acciones: pantalla menos el margen
  /// del diálogo (40 por lado) y el padding de las acciones (24 por lado).
  /// Sin LayoutBuilder: AlertDialog mide su contenido con IntrinsicWidth y
  /// LayoutBuilder no admite medidas intrínsecas.
  static double anchoDisponible(BuildContext context) {
    final pantalla = MediaQuery.sizeOf(context).width;
    final dialogo = (pantalla - 80).clamp(0, 560).toDouble();
    return (dialogo - 48).clamp(0, double.infinity).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final disponible = anchoDisponible(context);
    // Texto + padding de cada botón + hueco entre ellos.
    final necesario =
        _ancho(context, textoCancelar) +
        24 +
        _ancho(context, textoConfirmar) +
        2 * ReparaSpace.s5 +
        ReparaSpace.s2;
    if (necesario <= disponible) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [cancelar, const SizedBox(width: ReparaSpace.s2), confirmar],
      );
    }
    return SizedBox(
      width: disponible,
      child: Column(
        key: const ValueKey('dialogo-acciones-apiladas'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [confirmar, const SizedBox(height: ReparaSpace.s1), cancelar],
      ),
    );
  }
}
