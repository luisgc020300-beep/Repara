// lib/screens/editar_registro_sheet.dart
//
// «Editar evento» ya no es una hoja aparte (CEO, 2027-01-02): abre el mismo
// formulario que al crearlo (nuevo_registro_screen.dart) en modo edición,
// con los mismos campos en el mismo orden. Se conserva esta función para
// que quien la llama (registro_detail_screen.dart) no tenga que cambiar.
import 'package:flutter/material.dart';
import 'package:repara_core/registro.dart';

import 'nuevo_registro_screen.dart';

Future<void> mostrarEditarRegistroSheet(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required Registro registro,
}) => abrirEditarRegistroScreen(
  context,
  casaId: casaId,
  elementoId: elementoId,
  registro: registro,
);
