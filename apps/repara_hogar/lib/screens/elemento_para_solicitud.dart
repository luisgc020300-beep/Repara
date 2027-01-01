// lib/screens/elemento_para_solicitud.dart
//
// Al aceptar la solicitud de un profesional, «Crear un elemento nuevo»
// creaba un elemento llamado igual que el trabajo («reparación tele»):
// el trabajo se convertía en elemento (prueba del CEO, 2026-12-05). La
// jerarquía es Casa → Habitación → Elemento → Trabajo: aquí el propietario
// da el nombre del ELEMENTO (sugerido a partir del título, editable) y su
// habitación (una existente o una nueva), y el trabajo se guarda dentro,
// como evento de su historial (ver responderInvitacionHogar).
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/ios_list.dart';

import '../models/elemento.dart';
import '../models/habitacion.dart';

const textoSinHabitacion = 'Sin habitación';

/// Dónde acaba un trabajo recibido de un profesional: en un elemento que
/// ya existe ([elementoId]) o en uno nuevo ([nuevo]).
class DestinoTrabajo {
  const DestinoTrabajo.existente(String this.elementoId) : nuevo = null;
  const DestinoTrabajo.nuevo(NuevoElementoSolicitud this.nuevo)
    : elementoId = null;

  final String? elementoId;
  final NuevoElementoSolicitud? nuevo;
}

/// El selector completo: «Crear un elemento nuevo» o cualquiera de los
/// elementos de la casa (con su habitación debajo, para saber cuál es
/// cuál). Devuelve null si el propietario lo cierra sin elegir.
Future<DestinoTrabajo?> elegirElementoParaTrabajo(
  BuildContext context, {
  required String tituloTrabajo,
  required List<Elemento> elementos,
  required List<Habitacion> habitaciones,
}) async {
  final nombreHabitacion = {for (final h in habitaciones) h.id: h.nombre};
  // Un objeto propio = «crear uno nuevo»; cerrar sin elegir = null.
  final eligeCrearNuevo = Object();
  final elegido = await showModalBottomSheet<Object?>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(top: ReparaSpace.s3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s4),
              child: Text(
                '¿A qué elemento pertenece "$tituloTrabajo"?',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: ReparaSpace.s2),
            ListTile(
              key: const ValueKey('elegir-elemento-crear'),
              leading: Icon(Icons.add, color: ctx.colors.brand),
              title: const Text('Crear un elemento nuevo'),
              onTap: () => Navigator.pop(ctx, eligeCrearNuevo),
            ),
            if (elementos.isNotEmpty) ...[
              const Divider(height: 1),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final e in elementos)
                      IosRow(
                        icon: Icons.inventory_2_outlined,
                        iconColor: ctx.colors.brand,
                        title: e.nombre,
                        subtitle:
                            nombreHabitacion[e.habitacionId] ??
                            textoSinHabitacion,
                        onTap: () => Navigator.pop(ctx, e.id),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
  if (elegido == null || !context.mounted) return null;
  if (elegido != eligeCrearNuevo) {
    return DestinoTrabajo.existente(elegido as String);
  }
  final nuevo = await pedirNuevoElementoParaSolicitud(
    context,
    tituloTrabajo: tituloTrabajo,
    habitaciones: habitaciones,
  );
  return nuevo == null ? null : DestinoTrabajo.nuevo(nuevo);
}

/// Lo que el propietario ha elegido para el elemento nuevo. Como mucho uno
/// de [habitacionId] (existente) o [habitacionNuevaNombre] (a crear) va
/// relleno; los dos vacíos = «Sin habitación».
class NuevoElementoSolicitud {
  const NuevoElementoSolicitud({
    required this.nombre,
    this.habitacionId,
    this.habitacionNuevaNombre,
  });

  final String nombre;
  final String? habitacionId;
  final String? habitacionNuevaNombre;
}

final _prefijoTrabajo = RegExp(
  r'^(reparaci[oó]n|reparar|arreglo|arreglar|revisi[oó]n|revisar|'
  r'instalaci[oó]n|instalar|mantenimiento|cambio|cambiar|'
  r'sustituci[oó]n|sustituir|aver[ií]a|limpieza|limpiar)'
  r'(\s+(de\s+la|de\s+las|de\s+los|del|de|la|las|los|el))?\s+',
  caseSensitive: false,
  unicode: true,
);

/// Sugerencia de nombre de elemento a partir del título del trabajo:
/// «reparación tele» → «Tele», «Revisión de la caldera» → «Caldera». Si el
/// título no empieza por una acción conocida, se deja tal cual (con
/// mayúscula inicial). Es solo una propuesta: el propietario la edita.
String sugerirNombreElemento(String tituloTrabajo) {
  final titulo = tituloTrabajo.trim();
  final sinAccion = titulo.replaceFirst(_prefijoTrabajo, '').trim();
  final base = sinAccion.isEmpty ? titulo : sinAccion;
  if (base.isEmpty) return '';
  return base[0].toUpperCase() + base.substring(1);
}

/// Hoja «Crear un elemento nuevo» del flujo de aceptar una solicitud.
/// Devuelve null si el propietario la cierra sin confirmar.
Future<NuevoElementoSolicitud?> pedirNuevoElementoParaSolicitud(
  BuildContext context, {
  required String tituloTrabajo,
  required List<Habitacion> habitaciones,
}) {
  return showModalBottomSheet<NuevoElementoSolicitud>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(ReparaRadius.lg),
      ),
    ),
    builder: (_) => NuevoElementoSolicitudForm(
      tituloTrabajo: tituloTrabajo,
      habitaciones: habitaciones,
    ),
  );
}

class NuevoElementoSolicitudForm extends StatefulWidget {
  const NuevoElementoSolicitudForm({
    required this.tituloTrabajo,
    required this.habitaciones,
    super.key,
  });

  final String tituloTrabajo;
  final List<Habitacion> habitaciones;

  @override
  State<NuevoElementoSolicitudForm> createState() =>
      _NuevoElementoSolicitudFormState();
}

class _NuevoElementoSolicitudFormState
    extends State<NuevoElementoSolicitudForm> {
  static const _nueva = '__nueva_habitacion__';
  static const _sin = '__sin_habitacion__';

  late final _nombreCtrl = TextEditingController(
    text: sugerirNombreElemento(widget.tituloTrabajo),
  );
  final _habitacionNuevaCtrl = TextEditingController();
  late String _habitacion = widget.habitaciones.isNotEmpty
      ? widget.habitaciones.first.id
      : _nueva;
  // Avisos en el propio campo, nunca SnackBar (sale detrás de la hoja).
  bool _errorNombre = false;
  bool _errorHabitacion = false;

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _habitacionNuevaCtrl.dispose();
    super.dispose();
  }

  void _confirmar() {
    final nombre = _nombreCtrl.text.trim();
    final esNueva = _habitacion == _nueva;
    final esSin = _habitacion == _sin;
    final habitacionNueva = _habitacionNuevaCtrl.text.trim();
    final faltaNombre = nombre.isEmpty;
    final faltaHabitacion = esNueva && habitacionNueva.isEmpty;
    if (faltaNombre || faltaHabitacion) {
      setState(() {
        _errorNombre = faltaNombre;
        _errorHabitacion = faltaHabitacion;
      });
      return;
    }
    Navigator.pop(
      context,
      NuevoElementoSolicitud(
        nombre: nombre,
        habitacionId: esNueva || esSin ? null : _habitacion,
        habitacionNuevaNombre: esNueva ? habitacionNueva : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: ReparaSpace.s5,
          right: ReparaSpace.s5,
          top: ReparaSpace.s5,
          bottom: ReparaSpace.s5 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Nuevo elemento',
                style: Theme.of(context).textTheme.displaySmall,
              ),
              const SizedBox(height: ReparaSpace.s1),
              Text(
                '"${widget.tituloTrabajo}" se guardará dentro de este elemento, en su historial.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: ReparaSpace.s4),
              TextField(
                controller: _nombreCtrl,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Nombre del elemento',
                  hintText: 'p. ej. Tele, Caldera, Lavadora',
                  errorText: _errorNombre
                      ? 'Escribe el nombre del elemento.'
                      : null,
                ),
                onChanged: (_) {
                  if (_errorNombre) setState(() => _errorNombre = false);
                },
              ),
              const SizedBox(height: ReparaSpace.s3),
              DropdownButtonFormField<String>(
                initialValue: _habitacion,
                decoration: const InputDecoration(labelText: 'Habitación'),
                items: [
                  for (final h in widget.habitaciones)
                    DropdownMenuItem(value: h.id, child: Text(h.nombre)),
                  const DropdownMenuItem(
                    value: _sin,
                    child: Text(textoSinHabitacion),
                  ),
                  const DropdownMenuItem(
                    value: _nueva,
                    child: Text('Nueva habitación…'),
                  ),
                ],
                onChanged: (v) => setState(() {
                  _habitacion = v ?? _habitacion;
                  _errorHabitacion = false;
                }),
              ),
              if (_habitacion == _nueva) ...[
                const SizedBox(height: ReparaSpace.s3),
                TextField(
                  controller: _habitacionNuevaCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: 'Nombre de la habitación',
                    hintText: 'p. ej. Salón',
                    errorText: _errorHabitacion
                        ? 'Escribe el nombre de la habitación.'
                        : null,
                  ),
                  onChanged: (_) {
                    if (_errorHabitacion) {
                      setState(() => _errorHabitacion = false);
                    }
                  },
                ),
              ],
              const SizedBox(height: ReparaSpace.s4),
              FilledButton(
                onPressed: _confirmar,
                child: const Text('Crear y aceptar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
