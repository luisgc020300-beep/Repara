// packages/repara_ui/lib/nueva_habitacion_dialog.dart
//
// «+ Nueva habitación» sin salir del flujo (CEO, 2026-12-30): al crear un
// elemento (a mano o escaneando su factura) se puede elegir una habitación
// que ya existe o crear una nueva aquí mismo, igual que con el código de
// un profesional se elige un elemento o se crea. Este archivo solo pide y
// valida el nombre; crearla en Firestore lo hace quien lo usa (Hogar, con
// HabitacionService), para que repara_ui no dependa de Hogar.
import 'package:flutter/material.dart';

import 'app_dialog.dart';

/// Crea una habitación con [nombre] en [casaId] y devuelve su id.
typedef CrearHabitacion = Future<String> Function(String casaId, String nombre);

/// Valor del desplegable para «+ Nueva habitación».
const valorNuevaHabitacion = '__nueva_habitacion__';
const textoNuevaHabitacion = '+ Nueva habitación';

/// Largo máximo del nombre de una habitación.
const int maxLargoNombreHabitacion = 40;

/// Error para [nombre] (ya recortado o no), o null si vale: no vacío, como
/// mucho [maxLargoNombreHabitacion] caracteres y sin repetir el de otra
/// habitación de la casa (sin distinguir mayúsculas).
String? validarNombreHabitacion(String nombre, Iterable<String> existentes) {
  final limpio = nombre.trim();
  if (limpio.isEmpty) return 'Escribe un nombre para la habitación.';
  if (limpio.length > maxLargoNombreHabitacion) {
    return 'Como mucho $maxLargoNombreHabitacion caracteres.';
  }
  final buscado = limpio.toLowerCase();
  if (existentes.any((e) => e.trim().toLowerCase() == buscado)) {
    return 'Ya tienes una habitación con ese nombre.';
  }
  return null;
}

/// Pide el nombre de una habitación nueva. Devuelve el nombre ya recortado
/// y validado, o null si se cancela.
Future<String?> pedirNombreNuevaHabitacion(
  BuildContext context, {
  required Iterable<String> nombresExistentes,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) =>
        _DialogoNuevaHabitacion(existentes: nombresExistentes.toList()),
  );
}

class _DialogoNuevaHabitacion extends StatefulWidget {
  const _DialogoNuevaHabitacion({required this.existentes});

  final List<String> existentes;

  @override
  State<_DialogoNuevaHabitacion> createState() =>
      _DialogoNuevaHabitacionState();
}

class _DialogoNuevaHabitacionState extends State<_DialogoNuevaHabitacion> {
  final _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _aceptar() {
    final error = validarNombreHabitacion(_ctrl.text, widget.existentes);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, _ctrl.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: AppDialog.shape(),
      title: const Text('Nueva habitación'),
      content: TextField(
        key: const ValueKey('nueva-habitacion-nombre'),
        controller: _ctrl,
        autofocus: true,
        maxLength: maxLargoNombreHabitacion,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          hintText: 'p. ej. Gimnasio',
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _aceptar(),
      ),
      actions: [
        AccionesDialogo(
          textoCancelar: 'Cancelar',
          textoConfirmar: 'Crear',
          cancelar: TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          confirmar: FilledButton(
            key: const ValueKey('nueva-habitacion-crear'),
            onPressed: _aceptar,
            child: const Text('Crear'),
          ),
        ),
      ],
    );
  }
}
