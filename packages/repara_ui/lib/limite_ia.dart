// packages/repara_ui/lib/limite_ia.dart
//
// Límite diario de IA (resource-exhausted de classifyDocument y
// sugerirIntervaloMantenimiento). Compartido por Hogar y Pro: por defecto
// solo muestra el mensaje de siempre. Hogar configura [LimiteIA.alAlcanzar]
// al arrancar para ofrecer además «Hazte Fundador» (IA sin límite, CEO
// 2027-01-02). Pro nunca lo configura: en Pro no se vende nada.
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'app_error.dart';

class LimiteIA {
  LimiteIA._();

  /// null (Pro): solo el aviso de siempre.
  static void Function(BuildContext context, String mensaje)? alAlcanzar;

  /// true si el error es el límite diario gratuito de IA. El tope de
  /// seguridad de un Fundador (motivo 'tope_fundador') no cuenta: a él no
  /// se le ofrece Fundador, solo se muestra el mensaje.
  static bool esLimite(Object error) {
    if (error is! FirebaseFunctionsException || error.code != 'resource-exhausted') {
      return false;
    }
    final details = error.details;
    return !(details is Map && details['motivo'] == 'tope_fundador');
  }

  static void mostrar(BuildContext context, String mensaje) {
    final accion = alAlcanzar;
    if (accion != null) {
      accion(context, mensaje);
    } else {
      AppError.show(context, mensaje);
    }
  }
}
