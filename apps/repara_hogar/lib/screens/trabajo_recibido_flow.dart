// lib/screens/trabajo_recibido_flow.dart
//
// Trabajo recibido de un profesional (CEO, 2026-12-30). Antes, quien metía
// el código tenía que elegir elemento y habitación antes de saber qué
// estaba aceptando. Ahora va en este orden:
//
// 1. Se enseña el trabajo: «Fontanería López te ha mandado: Reparación fuga
//    del fregadero», con descripción, importe estimado y cita si los hay.
// 2. «¿Dónde lo guardo?» con la respuesta ya propuesta (ver
//    services/donde_guardar_trabajo.dart): casi siempre basta un toque.
// 3. «Lo decido luego»: la invitación se queda pendiente (no se crea nada
//    en la casa) y aparece en Inicio como «Elige dónde guardar este
//    trabajo»; al abrirla, el aviso «Este trabajo aún no está en ningún
//    elemento» lleva de nuevo al paso 2.
//
// Sin funciones ni reglas nuevas: la invitación pendiente ya guarda todo
// lo que se enseña y responderInvitacionHogar ya admite elemento existente,
// elemento nuevo con habitación o sin habitación.
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart' show fechaCortaEs;
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/nueva_habitacion_dialog.dart';

import '../models/casa.dart';
import '../models/elemento.dart';
import '../models/habitacion.dart';
import '../models/invitacion_hogar.dart';
import '../services/donde_guardar_trabajo.dart';
import '../services/elemento_service.dart';
import '../services/habitacion_service.dart';
import '../services/invitacion_hogar_service.dart';
import 'elemento_para_solicitud.dart';
import 'registro_detail_screen.dart';

const textoGuardarEnMiCasa = 'Guardar en mi casa';
const textoDondeLoGuardo = '¿Dónde lo guardo?';
const textoLoDecidoLuego = 'Lo decido luego';
const textoSinColocar = 'Este trabajo aún no está en ningún elemento';
const textoColocar = 'Colocar';
const textoEligeDondeGuardar = 'Elige dónde guardar este trabajo';
const textoFechaPrevista = 'Fecha prevista';
const textoQuedaEnInicio =
    'Lo tienes en Inicio para guardarlo cuando quieras.';

/// Seam de solo test (nunca en producción): sustituye a la llamada a
/// responderInvitacionHogar al aceptar.
@visibleForTesting
Future<VinculoTrabajoHogar?> Function(
  String invitacionId, {
  String? elementoId,
  String? elementoNombre,
  String? habitacionId,
})?
debugResponderInvitacionHogar;

/// Quién manda el trabajo, para «<quien> te ha mandado:».
String quienMandaTrabajo(String? profesionalNombre) =>
    (profesionalNombre?.trim().isNotEmpty ?? false)
    ? profesionalNombre!.trim()
    : 'Tu profesional';

/// Fecha de la cita: «8 ene 2027 · 10:00» (sin hora si es a las 00:00).
String textoCitaTrabajo(DateTime f) {
  final hora = f.hour == 0 && f.minute == 0
      ? ''
      : ' · ${f.hour.toString().padLeft(2, '0')}:'
            '${f.minute.toString().padLeft(2, '0')}';
  return '${fechaCortaEs(f)}$hora';
}

/// El flujo completo a partir de una invitación pendiente: enseña el
/// trabajo (salvo [mostrarTrabajo] = false, p. ej. desde el botón
/// «Colocar» de Inicio), pregunta dónde guardarlo y lo acepta. Con
/// [pendiente], la pantalla del trabajo lleva el aviso de que aún no está
/// colocado. Con [elementoFijadoId] (se metió el código desde un elemento),
/// la propuesta es ese elemento.
Future<void> colocarTrabajoRecibido(
  BuildContext context, {
  required Casa casa,
  required InvitacionHogar invitacion,
  bool mostrarTrabajo = true,
  bool pendiente = false,
  String? elementoFijadoId,
}) async {
  if (mostrarTrabajo) {
    final seguir = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            TrabajoRecibidoScreen(invitacion: invitacion, pendiente: pendiente),
      ),
    );
    if (!context.mounted) return;
    if (seguir != true) {
      if (!pendiente) AppError.showSuccess(context, textoQuedaEnInicio);
      return;
    }
  }

  final List<Elemento> elementos;
  final List<Habitacion> habitaciones;
  try {
    elementos = await ElementoService.streamElementos(casa.id).first;
    habitaciones = await HabitacionService.streamHabitaciones(casa.id).first;
  } catch (e, st) {
    if (context.mounted) {
      AppError.show(
        context,
        'No se pudieron cargar tus elementos. $textoQuedaEnInicio',
        error: e,
        stackTrace: st,
      );
    }
    return;
  }
  if (!context.mounted) return;

  final respuesta = await Navigator.push<RespuestaDondeGuardar>(
    context,
    MaterialPageRoute(
      builder: (_) => DondeGuardarScreen(
        titulo: invitacion.titulo,
        descripcion: invitacion.descripcion,
        elementos: elementos,
        habitaciones: habitaciones,
        elementoFijadoId: elementoFijadoId,
      ),
    ),
  );
  if (!context.mounted) return;
  final destino = respuesta?.destino;
  if (destino == null) {
    // «Lo decido luego» o atrás: la invitación sigue pendiente en Inicio.
    AppError.showSuccess(
      context,
      respuesta?.luego == true
          ? 'Guardado para luego. En Inicio verás «$textoEligeDondeGuardar».'
          : textoQuedaEnInicio,
    );
    return;
  }

  // «Guardando…» mientras tanto (QA 2027-01-01, M-03): sin indicador, con
  // red lenta parecía que no pasaba nada y se podía volver a tocar.
  final cerrarGuardando = _mostrarGuardando(context);
  String? habitacionCreada;
  try {
    final nuevo = destino.nuevo;
    var habitacionId = nuevo?.habitacionId;
    final habitacionNueva = nuevo?.habitacionNuevaNombre;
    if (habitacionNueva != null) {
      habitacionId = await HabitacionService.crear(
        casa.id,
        habitacionNueva,
        orden: habitaciones.length,
      );
      habitacionCreada = habitacionId;
    }
    final responder = debugResponderInvitacionHogar;
    final vinculo = responder != null
        ? await responder(
            invitacion.id,
            elementoId: destino.elementoId,
            elementoNombre: nuevo?.nombre,
            habitacionId: habitacionId,
          )
        : await InvitacionHogarService.responder(
            invitacion.id,
            aceptar: true,
            casaId: casa.id,
            elementoId: destino.elementoId,
            elementoNombre: nuevo?.nombre,
            habitacionId: habitacionId,
          );
    cerrarGuardando();
    if (vinculo == null || !context.mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RegistroDetailScreen(
          casa: casa,
          elementoId: vinculo.elementoId,
          registroId: vinculo.registroId,
        ),
      ),
    );
  } catch (e, st) {
    cerrarGuardando();
    // La habitación recién creada no se queda vacía si falla (X1).
    if (habitacionCreada != null) {
      try {
        await HabitacionService.eliminar(casa.id, habitacionCreada);
      } catch (e2, st2) {
        AppError.registrar(e2, st2);
      }
    }
    if (context.mounted) {
      AppError.show(
        context,
        mensajeErrorGuardarTrabajo(e),
        error: e,
        stackTrace: st,
      );
    }
  }
}

/// Mensaje al fallar el guardado: el del servidor si lo trae (p. ej. la
/// invitación ya no existe o la canceló el profesional); si no, el
/// genérico. Antes siempre decía «Lo tienes en Inicio», falso si la
/// invitación ya no valía (QA 2027-01-01, M-03).
@visibleForTesting
String mensajeErrorGuardarTrabajo(Object e) {
  if (e is FirebaseFunctionsException) {
    final motivo = e.message?.trim() ?? '';
    if (motivo.isNotEmpty) return motivo;
  }
  return 'No se pudo guardar el trabajo. $textoQuedaEnInicio';
}

/// Diálogo «Guardando el trabajo…» que no se puede cerrar tocando fuera.
/// Devuelve la función para cerrarlo (se puede llamar más de una vez).
VoidCallback _mostrarGuardando(BuildContext context) {
  final navigator = Navigator.of(context);
  var abierto = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: ReparaSpace.s4),
            Expanded(child: Text('Guardando el trabajo…')),
          ],
        ),
      ),
    ),
  );
  return () {
    if (!abierto) return;
    abierto = false;
    navigator.pop();
  };
}

/// Paso 1: el trabajo tal y como lo manda el profesional. Devuelve true si
/// el propietario quiere guardarlo («Guardar en mi casa» o «Colocar»).
class TrabajoRecibidoScreen extends StatelessWidget {
  const TrabajoRecibidoScreen({
    required this.invitacion,
    this.pendiente = false,
    super.key,
  });

  final InvitacionHogar invitacion;

  /// Abierto desde Inicio: el trabajo ya se recibió y falta colocarlo.
  final bool pendiente;

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;
    final colores = context.colors;
    final descripcion = invitacion.descripcion?.trim() ?? '';
    final importe = invitacion.presupuestoEstimado;
    final cita = invitacion.fechaProgramada;
    return Scaffold(
      appBar: AppBar(title: const Text('Trabajo recibido')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(ReparaSpace.s5),
          children: [
            if (pendiente) ...[
              Container(
                key: const ValueKey('trabajo-sin-colocar'),
                padding: const EdgeInsets.fromLTRB(
                  ReparaSpace.s4,
                  ReparaSpace.s2,
                  ReparaSpace.s2,
                  ReparaSpace.s2,
                ),
                decoration: BoxDecoration(
                  color: colores.brandTint,
                  borderRadius: BorderRadius.circular(ReparaRadius.md),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: colores.brand),
                    const SizedBox(width: ReparaSpace.s3),
                    Expanded(
                      child: Text(textoSinColocar, style: textos.bodyMedium),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('$textoColocar →'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: ReparaSpace.s5),
            ],
            Text(
              '${quienMandaTrabajo(invitacion.profesionalNombre)} te ha mandado:',
              style: textos.bodyLarge?.copyWith(color: colores.inkMuted),
            ),
            const SizedBox(height: ReparaSpace.s2),
            Text(
              invitacion.titulo.trim().isEmpty
                  ? 'Un trabajo'
                  : invitacion.titulo.trim(),
              key: const ValueKey('trabajo-recibido-titulo'),
              style: textos.displaySmall,
            ),
            if (descripcion.isNotEmpty) ...[
              const SizedBox(height: ReparaSpace.s3),
              Text(descripcion, style: textos.bodyLarge),
            ],
            if (importe != null || cita != null) ...[
              const SizedBox(height: ReparaSpace.s5),
              if (importe != null)
                _Dato(
                  icono: Icons.euro,
                  etiqueta: 'Importe estimado',
                  valor: '${importe.euros} €',
                ),
              if (cita != null)
                _Dato(
                  icono: Icons.event_outlined,
                  // Es la fecha que puso el profesional, no una cita de la
                  // agenda (QA 2027-01-01, M5/M-04): al aceptar no aparece
                  // en Citas, así que no se llama «Cita».
                  etiqueta: textoFechaPrevista,
                  valor: textoCitaTrabajo(cita),
                ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: pendiente
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  ReparaSpace.s5,
                  ReparaSpace.s2,
                  ReparaSpace.s5,
                  ReparaSpace.s3,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text(textoGuardarEnMiCasa),
                    ),
                    const SizedBox(height: ReparaSpace.s2),
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Ahora no'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato({
    required this.icono,
    required this.etiqueta,
    required this.valor,
  });

  final IconData icono;
  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: ReparaSpace.s3),
      child: Row(
        children: [
          Icon(icono, size: 20, color: context.colors.inkMuted),
          const SizedBox(width: ReparaSpace.s3),
          Text(
            etiqueta,
            style: textos.bodyMedium?.copyWith(color: context.colors.inkMuted),
          ),
          const SizedBox(width: ReparaSpace.s3),
          Expanded(
            child: Text(
              valor,
              textAlign: TextAlign.end,
              style: textos.titleMedium,
            ),
          ),
        ],
      ),
    );
  }
}

/// Lo que responde el propietario a «¿Dónde lo guardo?»: un destino, o
/// «Lo decido luego».
class RespuestaDondeGuardar {
  const RespuestaDondeGuardar.en(DestinoTrabajo this.destino) : luego = false;
  const RespuestaDondeGuardar.luego() : destino = null, luego = true;

  final DestinoTrabajo? destino;
  final bool luego;
}

/// Paso 2: «¿Dónde lo guardo?» con la respuesta ya propuesta.
class DondeGuardarScreen extends StatefulWidget {
  const DondeGuardarScreen({
    required this.titulo,
    required this.elementos,
    required this.habitaciones,
    this.descripcion,
    this.elementoFijadoId,
    super.key,
  });

  final String titulo;
  final String? descripcion;
  final List<Elemento> elementos;
  final List<Habitacion> habitaciones;
  final String? elementoFijadoId;

  @override
  State<DondeGuardarScreen> createState() => _DondeGuardarScreenState();
}

class _DondeGuardarScreenState extends State<DondeGuardarScreen> {
  static const _sin = '__sin_habitacion__';
  static const _nueva = '__nueva_habitacion__';
  static const _nuevaElegida = '__nueva_habitacion_elegida__';

  late final PropuestaDondeGuardar _propuesta = _calcularPropuesta();
  late final _nombreCtrl = TextEditingController(
    text: switch (_propuesta) {
      PropuestaElementoNuevo(:final nombre) => nombre,
      _ => '',
    },
  );

  /// Valor del selector de habitación (id, [_sin] o [_nuevaElegida]); null
  /// = sin elegir todavía.
  late String? _habitacion = switch (_propuesta) {
    PropuestaElementoNuevo(habitacion: final h?) => h.id,
    _ => null,
  };
  String? _habitacionNuevaNombre;
  // Al cancelar «+ Nueva habitación», el selector vuelve a lo que tenía.
  int _reinicioSelector = 0;
  bool _errorNombre = false;
  bool _errorHabitacion = false;

  PropuestaDondeGuardar _calcularPropuesta() {
    final fijado = widget.elementos
        .where((e) => e.id == widget.elementoFijadoId)
        .firstOrNull;
    if (fijado != null) {
      return PropuestaElementoExistente(
        fijado,
        widget.habitaciones
            .where((h) => h.id == fijado.habitacionId)
            .firstOrNull,
      );
    }
    return proponerDondeGuardar(
      titulo: widget.titulo,
      descripcion: widget.descripcion,
      elementos: widget.elementos,
      habitaciones: widget.habitaciones,
    );
  }

  @override
  void dispose() {
    _nombreCtrl.dispose();
    super.dispose();
  }

  Future<void> _cambiarHabitacion(String? valor) async {
    if (valor != _nueva) {
      setState(() {
        _habitacion = valor;
        _errorHabitacion = false;
      });
      return;
    }
    final nombre = await pedirNombreNuevaHabitacion(
      context,
      nombresExistentes: widget.habitaciones.map((h) => h.nombre),
    );
    if (!mounted) return;
    setState(() {
      if (nombre != null) {
        _habitacionNuevaNombre = nombre;
        _habitacion = _nuevaElegida;
        _errorHabitacion = false;
      }
      _reinicioSelector++;
    });
  }

  void _confirmar() {
    final propuesta = _propuesta;
    if (propuesta is PropuestaElementoExistente) {
      Navigator.pop(
        context,
        RespuestaDondeGuardar.en(
          DestinoTrabajo.existente(propuesta.elemento.id),
        ),
      );
      return;
    }
    final nombre = _nombreCtrl.text.trim();
    if (nombre.isEmpty || _habitacion == null) {
      setState(() {
        _errorNombre = nombre.isEmpty;
        _errorHabitacion = _habitacion == null;
      });
      return;
    }
    final habitacion = _habitacion;
    Navigator.pop(
      context,
      RespuestaDondeGuardar.en(
        DestinoTrabajo.nuevo(
          NuevoElementoSolicitud(
            nombre: nombre,
            habitacionId: habitacion == _sin || habitacion == _nuevaElegida
                ? null
                : habitacion,
            habitacionNuevaNombre: habitacion == _nuevaElegida
                ? _habitacionNuevaNombre
                : null,
          ),
        ),
      ),
    );
  }

  Future<void> _elegirOtro() async {
    final destino = await elegirElementoParaTrabajo(
      context,
      tituloTrabajo: widget.titulo,
      elementos: widget.elementos,
      habitaciones: widget.habitaciones,
    );
    if (destino == null || !mounted) return;
    Navigator.pop(context, RespuestaDondeGuardar.en(destino));
  }

  @override
  Widget build(BuildContext context) {
    final textos = Theme.of(context).textTheme;
    final colores = context.colors;
    final propuesta = _propuesta;
    return Scaffold(
      appBar: AppBar(title: const Text(textoDondeLoGuardo)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(ReparaSpace.s5),
          children: [
            Text(
              '«${widget.titulo}» se guardará en el historial de este elemento.',
              style: textos.bodyMedium?.copyWith(color: colores.inkMuted),
            ),
            const SizedBox(height: ReparaSpace.s4),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(ReparaSpace.s4),
                child: switch (propuesta) {
                  PropuestaElementoExistente(:final elemento, :final habitacion) =>
                    Row(
                      children: [
                        Icon(Icons.inventory_2_outlined, color: colores.brand),
                        const SizedBox(width: ReparaSpace.s3),
                        Expanded(
                          child: Text(
                            '${elemento.nombre} · '
                            '${habitacion?.nombre ?? textoSinHabitacion}',
                            key: const ValueKey('donde-guardar-propuesta'),
                            style: textos.titleMedium,
                          ),
                        ),
                      ],
                    ),
                  PropuestaElementoNuevo() => _formularioNuevo(textos),
                },
              ),
            ),
            const SizedBox(height: ReparaSpace.s5),
            FilledButton(
              key: const ValueKey('donde-guardar-confirmar'),
              onPressed: _confirmar,
              child: const Text('Confirmar'),
            ),
            const SizedBox(height: ReparaSpace.s2),
            OutlinedButton(
              key: const ValueKey('donde-guardar-elegir-otro'),
              onPressed: _elegirOtro,
              child: const Text('Elegir otro'),
            ),
            const SizedBox(height: ReparaSpace.s2),
            TextButton(
              key: const ValueKey('donde-guardar-luego'),
              onPressed: () =>
                  Navigator.pop(context, const RespuestaDondeGuardar.luego()),
              child: const Text(textoLoDecidoLuego),
            ),
          ],
        ),
      ),
    );
  }

  Widget _formularioNuevo(TextTheme textos) {
    final nombre = _nombreCtrl.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Crear «${nombre.isEmpty ? 'elemento nuevo' : nombre}»',
          key: const ValueKey('donde-guardar-propuesta'),
          style: textos.titleMedium,
        ),
        const SizedBox(height: ReparaSpace.s3),
        TextField(
          key: const ValueKey('donde-guardar-nombre'),
          controller: _nombreCtrl,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Nombre del elemento',
            hintText: 'p. ej. Fregadero, Caldera, Lavadora',
            errorText: _errorNombre ? 'Escribe el nombre del elemento.' : null,
          ),
          onChanged: (_) => setState(() => _errorNombre = false),
        ),
        const SizedBox(height: ReparaSpace.s3),
        DropdownButtonFormField<String>(
          key: ValueKey('donde-guardar-habitacion-$_reinicioSelector'),
          initialValue: _habitacion,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: 'Habitación',
            errorText: _errorHabitacion
                ? 'Elige una habitación (o «$textoSinHabitacion»).'
                : null,
          ),
          items: [
            for (final h in widget.habitaciones)
              DropdownMenuItem(value: h.id, child: Text(h.nombre)),
            if (_habitacionNuevaNombre != null)
              DropdownMenuItem(
                value: _nuevaElegida,
                child: Text(_habitacionNuevaNombre!),
              ),
            const DropdownMenuItem(
              value: _sin,
              child: Text(textoSinHabitacion),
            ),
            const DropdownMenuItem(
              value: _nueva,
              child: Text(textoNuevaHabitacion),
            ),
          ],
          onChanged: _cambiarHabitacion,
        ),
      ],
    );
  }
}
