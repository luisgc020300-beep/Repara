// lib/screens/nuevo_registro_screen.dart
//
// Pantalla para añadir un registro a un elemento que ya existe -- p.ej.
// "cambio de depuradora" sobre la Piscina, o anotar una revisión hecha a
// mano. Un registro nunca vive sin elemento (octubre 2026, fusión Elemento/
// Trabajo/Evento) -- elementoId es siempre obligatorio.
//
// Pantalla completa, no hoja modal (CEO, noviembre 2026: "las pantallas de
// registrar evento a mano o por escaneo deberían ser prácticamente iguales")
// -- mismas tarjetas de sección (SeccionFormulario) que la revisión de un
// documento escaneado (nuevo_documento_flow.dart). La única diferencia real
// entre "a mano" y "por escaneo" es que el escaneo autorellena estos mismos
// campos a partir de la IA y además captura los datos propios de la factura
// (NIF, importe, número de referencia...), que aquí no aplican porque no hay
// ningún archivo detrás.
//
// "¿Lo hace un profesional?" (CEO, octubre 2026): antes esta hoja solo
// creaba registros simples -- la única vía para arrancar el flujo con
// profesional (presupuesto/invitación real) era crear un elemento nuevo
// desde cero (ver nuevo_elemento_screen.dart). Un elemento que ya existe
// nunca podía recibir un evento nuevo con profesional, aunque ya tuviera
// otros con profesional de antes (p.ej. una reforma más sobre el mismo
// elemento). Mismo interruptor y mismo criterio que allí: oculta Coste/
// Profesional/Plazos (ese dato se fija después, desde el propio evento, al
// invitar al profesional) y nace en estado "nuevo" en vez de "terminado"/
// "pendientePago".
//
// Profesionales (CEO, noviembre 2026): un evento simple puede tener más de
// un profesional, elegidos de la libreta de contactos o escritos a mano (ver
// selector_profesionales.dart).
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/importe_entrada.dart';
import 'package:repara_core/registro.dart';

import 'package:repara_core/registro_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/confirmar_salida_formulario.dart';
import 'package:repara_ui/importe_se_guardara.dart';
import 'package:repara_ui/seccion_formulario.dart';
import '../models/casa.dart';
import '../widgets/selector_profesional_field.dart';
import 'registro_detail_screen.dart';

Future<void> abrirNuevoRegistroScreen(
  BuildContext context, {
  required Casa casa,
  required String elementoId,
  required String elementoNombre,
  Registro? plantilla,
}) {
  return Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => _NuevoRegistroScreen(
        casa: casa,
        elementoId: elementoId,
        elementoNombre: elementoNombre,
        plantilla: plantilla,
      ),
    ),
  );
}

class _NuevoRegistroScreen extends StatefulWidget {
  const _NuevoRegistroScreen({
    required this.casa,
    required this.elementoId,
    required this.elementoNombre,
    this.plantilla,
  });

  final Casa casa;
  final String elementoId;
  final String elementoNombre;
  // "Repetir mantenimiento" (CEO, noviembre 2026, ver registro_detail_
  // screen.dart): registro del que se reutilizan solo los datos
  // descriptivos (tipo/título/descripción/profesionales habituales) para
  // precargar el formulario. Fecha, coste, presupuesto, plazos, fotos,
  // documentos y estado NUNCA se leen de aquí -- el nuevo registro nace
  // con sus propios valores por defecto, igual que si se hubiera abierto
  // esta pantalla a mano, para que no arrastre nada que haga parecer que
  // el nuevo trabajo ya está hecho o pagado.
  final Registro? plantilla;

  @override
  State<_NuevoRegistroScreen> createState() => _NuevoRegistroScreenState();
}

class _NuevoRegistroScreenState extends State<_NuevoRegistroScreen> {
  late TipoRegistro _tipo;
  // Para que _hayCambiosSinGuardar() sepa comparar contra el valor con el
  // que arrancó el formulario -- que al repetir un mantenimiento ya no es
  // necesariamente TipoRegistro.reparacion.
  late final TipoRegistro _tipoInicial = _tipo;
  late final TextEditingController _tituloCtrl;
  late final TextEditingController _descripcionCtrl;
  final _costeCtrl = TextEditingController();
  late List<ProfesionalRegistro> _profesionales;
  final _plazoFrecuenciaCtrl = TextEditingController();
  final _plazoImporteCtrl = TextEditingController();
  DateTime _fecha = DateTime.now();
  // Para poder comparar más tarde si el usuario llegó a tocar la fecha --
  // comparar contra un nuevo DateTime.now() en ese momento nunca sería
  // igual (difieren los milisegundos), así que se guarda el valor inicial
  // real en vez de repetir la llamada.
  late final DateTime _fechaInicial = _fecha;
  // "Repetir mantenimiento" siempre abre el flujo simple -- aunque el
  // registro original fuera con profesional (presupuesto/invitación
  // real), repetirlo no debe reactivar ese proceso formal por su cuenta;
  // el usuario puede volver a activar el interruptor si quiere.
  bool _esConProfesional = false;
  bool _pagaAPlazos = false;
  // CEO, noviembre 2026: "a veces el trabajo no está hecho al registrarlo,
  // deberías poder poner en qué estado se encuentra de inicio" -- por
  // defecto true (comportamiento de siempre: se anota algo que ya pasó),
  // solo para un registro simple -- uno con profesional ya nace "nuevo"
  // (pendiente de presupuesto/invitación) por su propio flujo.
  bool _yaRealizado = true;
  bool _guardando = false;
  // Se pone a true justo antes del pop/pushReplacement que sigue a un
  // guardado con éxito -- sin esto, ConfirmarSalidaFormulario interceptaría
  // también ESE pop (al bloquear canPop incondicionalmente) y preguntaría
  // "¿Salir sin guardar?" aunque los datos ya estén guardados de verdad.
  bool _guardadoConExito = false;

  /// Eco visual en el propio campo del mismo error que ya muestra el
  /// snackbar de [AppError.show] -- mismo criterio que nuevo_contacto_
  /// sheet.dart: no sustituye ese aviso, hace más fácil ver qué campo
  /// exacto falta sin tener que recordar el mensaje que acaba de desaparecer.
  bool _mostrarErrorTitulo = false;
  // «1.200» se guardaba como 1,20 € y «1.200,50» se perdía (QA 2027-01-01,
  // B-03): lo que no se entiende da error en el campo.
  String? _errorCoste;
  String? _errorPlazoImporte;

  @override
  void initState() {
    super.initState();
    final plantilla = widget.plantilla;
    _tipo = plantilla?.tipo ?? TipoRegistro.reparacion;
    _tituloCtrl = TextEditingController(text: plantilla?.titulo ?? '');
    _descripcionCtrl = TextEditingController(text: plantilla?.descripcion ?? '');
    // listaProfesionales ya resuelve el fallback a los campos heredados
    // (profesionalNombre/profesionalContacto) de un registro antiguo --
    // mismo criterio que el resto de la app, ver Registro.listaProfesionales.
    _profesionales = plantilla == null
        ? []
        : List.of(plantilla.listaProfesionales);
  }

  @override
  void dispose() {
    _tituloCtrl.dispose();
    _descripcionCtrl.dispose();
    _costeCtrl.dispose();
    _plazoFrecuenciaCtrl.dispose();
    _plazoImporteCtrl.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final titulo = _tituloCtrl.text.trim();
    if (titulo.isEmpty) {
      setState(() => _mostrarErrorTitulo = true);
      AppError.show(context, 'Escribe un título para el evento.');
      return;
    }
    if (!_esConProfesional) {
      final errorCoste = validarImporte(_costeCtrl.text);
      final errorPlazo = _pagaAPlazos
          ? validarImporte(_plazoImporteCtrl.text)
          : null;
      if (errorCoste != null || errorPlazo != null) {
        setState(() {
          _errorCoste = errorCoste;
          _errorPlazoImporte = errorPlazo;
        });
        return;
      }
    }
    setState(() => _guardando = true);
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final coste = importeDe(_costeCtrl.text);
    final frecuencia = _pagaAPlazos
        ? int.tryParse(_plazoFrecuenciaCtrl.text)
        : null;
    final importePlazo = _pagaAPlazos
        ? importeDe(_plazoImporteCtrl.text)
        : null;
    // Un registro con profesional (esConProfesional) fija su profesional más
    // tarde, al invitarlo -- aquí la lista solo se guarda en un registro
    // simple, que es el único que muestra este campo.
    final profesionales = _esConProfesional
        ? const <ProfesionalRegistro>[]
        : _profesionales;
    try {
      final nuevoId = await RegistroService.crear(
        widget.casa.id,
        widget.elementoId,
        Registro(
          id: '',
          elementoNombre: widget.elementoNombre,
          tipo: _tipo,
          esConProfesional: _esConProfesional,
          titulo: titulo,
          estado: _esConProfesional
              ? EstadoRegistro.nuevo
              : estadoInicialRegistroSimple(coste, yaRealizado: _yaRealizado),
          descripcion: _descripcionCtrl.text.trim().isEmpty
              ? null
              : _descripcionCtrl.text.trim(),
          coste: coste,
          profesionales: profesionales,
          // Campos heredados: nombres unidos y teléfono del primero, para que
          // listados y notificaciones sigan mostrando algo coherente.
          profesionalNombre: nombresProfesionales(profesionales),
          profesionalContacto: telefonoPrincipalProfesionales(profesionales),
          // Los dos van juntos -- si falta cualquiera, no se guarda ninguno
          // (ver comentario de plazoFrecuenciaMeses en models/registro.dart).
          plazoFrecuenciaMeses: frecuencia != null && importePlazo != null
              ? frecuencia
              : null,
          plazoImporte: frecuencia != null && importePlazo != null
              ? importePlazo
              : null,
          fecha: _fecha,
        ),
        createdBy: uid,
      );
      // Solo tras confirmar que la creación salió bien -- nunca si falla o
      // si el usuario cancela antes de llegar aquí. _guardando ya impide que
      // un doble toque dispare esta rama dos veces (ver onPressed más abajo).
      unawaited(AnalyticsService.workCreated(tipo: _tipo.name));
      if (!mounted) return;
      _guardadoConExito = true;
      if (_esConProfesional) {
        // Con profesional, el siguiente paso casi siempre es invitar a uno
        // (CEO, noviembre 2026: "es el doble de trabajo pulsar esa opción y
        // elegirlo en otra pestaña diferente") -- no se puede invitar antes
        // de que el registro exista de verdad (invitarProfesional exige un
        // registroId real), pero sí se puede evitar que el usuario tenga que
        // volver a buscar el evento recién creado: se entra directo en su
        // ficha, reemplazando esta pantalla, en vez de volver a la lista.
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => RegistroDetailScreen(
              casa: widget.casa,
              elementoId: widget.elementoId,
              registroId: nuevoId,
            ),
          ),
        );
      } else {
        Navigator.pop(context);
      }
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo guardar el evento.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _elegirFecha() async {
    final elegida = await showDatePicker(
      context: context,
      initialDate: _fecha,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (elegida != null) setState(() => _fecha = elegida);
  }

  bool _hayCambiosSinGuardar() =>
      !_guardadoConExito &&
      (_tituloCtrl.text.trim().isNotEmpty ||
          _descripcionCtrl.text.trim().isNotEmpty ||
          _costeCtrl.text.trim().isNotEmpty ||
          _profesionales.isNotEmpty ||
          _plazoFrecuenciaCtrl.text.trim().isNotEmpty ||
          _plazoImporteCtrl.text.trim().isNotEmpty ||
          _esConProfesional ||
          _pagaAPlazos ||
          !_yaRealizado ||
          _tipo != _tipoInicial ||
          _fecha != _fechaInicial);

  @override
  Widget build(BuildContext context) {
    return ConfirmarSalidaFormulario(
      hayCambiosSinGuardar: _hayCambiosSinGuardar,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.plantilla == null ? 'Añadir evento' : 'Repetir mantenimiento',
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(ReparaSpace.s4),
            children: [
              Text(
                widget.plantilla == null
                    ? 'Añade un evento a mano'
                    : 'Repetir mantenimiento',
                style: Theme.of(context).textTheme.displaySmall,
              ),
              const SizedBox(height: ReparaSpace.s1),
              Text(
                widget.plantilla == null
                    ? 'Rellena los datos del evento o incidencia.'
                    : 'Revisa estos datos y completa la fecha y el importe '
                          'de este nuevo mantenimiento.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: ReparaSpace.s4),
              SeccionFormulario(
                titulo: 'Tipo de evento',
                children: [
                  Wrap(
                    spacing: ReparaSpace.s2,
                    runSpacing: ReparaSpace.s2,
                    children: TipoRegistro.values.map((t) {
                      return ChoiceChip(
                        label: Text(nombreTipoRegistro(t)),
                        selected: _tipo == t,
                        onSelected: (_) => setState(() => _tipo = t),
                      );
                    }).toList(),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('¿Lo hace un profesional de Repara Pro?'),
                    subtitle: const Text(
                      'Solo si vas a invitar a alguien con cuenta en Repara Pro: '
                      'podrá enviarte un presupuesto formal, cobrar y confirmar '
                      'cuando termine. Lo invitas justo después de guardar '
                      'este evento, no en esta pantalla.',
                    ),
                    value: _esConProfesional,
                    onChanged: (v) => setState(() => _esConProfesional = v),
                  ),
                ],
              ),
              const SizedBox(height: ReparaSpace.s4),
              SeccionFormulario(
                titulo: 'Información del evento',
                children: [
                  TextField(
                    controller: _tituloCtrl,
                    decoration: InputDecoration(
                      labelText: 'Título (p.ej. Reparación de fuga)',
                      errorText: _mostrarErrorTitulo ? 'Obligatorio' : null,
                    ),
                    onChanged: (_) {
                      if (_mostrarErrorTitulo) {
                        setState(() => _mostrarErrorTitulo = false);
                      }
                    },
                  ),
                  const SizedBox(height: ReparaSpace.s3),
                  TextField(
                    controller: _descripcionCtrl,
                    minLines: 1,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Descripción (opcional)',
                    ),
                  ),
                  const SizedBox(height: ReparaSpace.s3),
                  Text(
                    'Fecha',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: context.colors.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  OutlinedButton.icon(
                    onPressed: _elegirFecha,
                    icon: const Icon(Icons.calendar_today_outlined, size: 16),
                    label: Text('${_fecha.day}/${_fecha.month}/${_fecha.year}'),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Cuándo ocurrió o se hizo el evento. No es la fecha de garantía.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.colors.inkMuted,
                    ),
                  ),
                  if (!_esConProfesional) ...[
                    const SizedBox(height: ReparaSpace.s2),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('¿Ya se ha realizado el evento?'),
                      subtitle: const Text(
                        'Desactívalo si todavía está pendiente de hacer',
                      ),
                      value: _yaRealizado,
                      onChanged: (v) => setState(() => _yaRealizado = v),
                    ),
                    const SizedBox(height: ReparaSpace.s3),
                    SelectorProfesionalesField(
                      casaId: widget.casa.id,
                      seleccionados: _profesionales,
                      onChanged: (v) => setState(() => _profesionales = v),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: ReparaSpace.s4),
              if (!_esConProfesional)
                SeccionFormulario(
                  titulo: 'Información económica',
                  children: [
                    TextField(
                      controller: _costeCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) {
                        if (_errorCoste != null) {
                          setState(() => _errorCoste = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Coste (€)',
                        errorText: _errorCoste,
                        errorMaxLines: 2,
                      ),
                    ),
                    ImporteSeGuardara(controller: _costeCtrl),
                    const SizedBox(height: ReparaSpace.s3),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('¿Se paga a plazos?'),
                      subtitle: const Text(
                        'Para calcular cuándo toca el próximo pago',
                      ),
                      value: _pagaAPlazos,
                      onChanged: (v) => setState(() => _pagaAPlazos = v),
                    ),
                    if (_pagaAPlazos)
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _plazoFrecuenciaCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Cada cuántos meses',
                              ),
                            ),
                          ),
                          const SizedBox(width: ReparaSpace.s3),
                          Expanded(
                            child: TextField(
                              controller: _plazoImporteCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              onChanged: (_) {
                                if (_errorPlazoImporte != null) {
                                  setState(() => _errorPlazoImporte = null);
                                }
                              },
                              decoration: InputDecoration(
                                labelText: 'Importe por plazo (€)',
                                errorText: _errorPlazoImporte,
                                errorMaxLines: 3,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                )
              else
                SeccionFormulario(
                  titulo: 'Información económica',
                  children: [
                    Text(
                      'El coste y el profesional de este trabajo se fijan '
                      'después, desde el propio trabajo: invita al profesional '
                      'y, cuando acepte, podrá enviarte un presupuesto.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              const SizedBox(height: ReparaSpace.s6),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _guardando ? null : _guardar,
                  child: _guardando
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: context.colors.brandOn,
                          ),
                        )
                      : const Text('Guardar'),
                ),
              ),
              const SizedBox(height: ReparaSpace.s2),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: _guardando ? null : () => Navigator.pop(context),
                  child: const Text('Cancelar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
