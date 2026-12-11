// apps/repara_pro/lib/screens/trabajo_profesional_sheet.dart
//
// Hoja para crear o editar un trabajo privado del profesional (Fase 1,
// noviembre 2026). Si se abre sin un cliente ya fijado (p.ej. desde la
// pestaña Trabajos en vez de desde la ficha de un cliente), incluye un
// selector que permite elegir uno existente o crear uno nuevo sin salir
// del formulario.
import 'package:flutter/material.dart';
import 'package:repara_core/profesional.dart';
import 'package:repara_core/registro.dart';
import 'package:share_plus/share_plus.dart';

import '../models/cliente_profesional.dart';
import '../models/trabajo_profesional.dart';
import '../services/cliente_profesional_service.dart';
import '../services/trabajo_profesional_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/aviso_en_linea.dart';
import 'package:repara_ui/confirmar_salida_formulario.dart';
import 'package:repara_ui/ios_list.dart';
import 'cliente_profesional_sheet.dart';
import 'registro_pro_detail_screen.dart';

Future<void> mostrarEditorTrabajoProfesional(
  BuildContext context, {
  String? clienteId,
  String? clienteNombre,
  TrabajoProfesional? existente,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // El arrastre hacia abajo para cerrar la hoja llama a Navigator.pop
    // directamente (ver BottomSheet._handleDragEnd), que ignora el
    // canPop:false de ConfirmarSalidaFormulario -- sin esto, se podría
    // perder un trabajo a medio rellenar arrastrando la hoja sin que
    // saltara ningún aviso.
    enableDrag: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(ReparaRadius.lg),
      ),
    ),
    builder: (_) => _EditorTrabajoProfesionalSheet(
      clienteId: clienteId,
      clienteNombre: clienteNombre,
      existente: existente,
    ),
  );
}

class _EditorTrabajoProfesionalSheet extends StatefulWidget {
  const _EditorTrabajoProfesionalSheet({
    this.clienteId,
    this.clienteNombre,
    this.existente,
  });

  final String? clienteId;
  final String? clienteNombre;
  final TrabajoProfesional? existente;

  @override
  State<_EditorTrabajoProfesionalSheet> createState() =>
      _EditorTrabajoProfesionalSheetState();
}

class _EditorTrabajoProfesionalSheetState
    extends State<_EditorTrabajoProfesionalSheet> {
  late final _tituloCtrl = TextEditingController(
    text: widget.existente?.titulo ?? '',
  );
  late final _descripcionCtrl = TextEditingController(
    text: widget.existente?.descripcion ?? '',
  );
  late final _presupuestoCtrl = TextEditingController(
    text: widget.existente?.presupuestoEstimado?.toStringAsFixed(2) ?? '',
  );
  late final _direccionCtrl = TextEditingController(
    text: widget.existente?.direccionIntervencion ?? '',
  );
  late TipoRegistro _tipo = widget.existente?.tipo ?? TipoRegistro.reparacion;
  late DateTime? _fechaProgramada = widget.existente?.fechaProgramada;
  late String? _clienteId = widget.existente?.clienteId ?? widget.clienteId;
  late String? _clienteNombre =
      widget.existente?.clienteNombre ?? widget.clienteNombre;
  // Ojo: NO leer esto de _tituloCtrl/_tipo/_fechaProgramada/_clienteId -- al
  // ser "late final"/"late", solo se evaluarían la primera vez que se
  // accede a ellos, que es dentro de _hayCambiosSinGuardar(), ya con lo que
  // el usuario haya tecleado o elegido puesto. Mismo valor que usan esos
  // campos arriba, pero leído directamente de widget.existente/widget.
  // clienteId, que nunca cambian.
  late final String _tituloInicial = widget.existente?.titulo ?? '';
  late final String _descripcionInicial = widget.existente?.descripcion ?? '';
  late final String _presupuestoInicial =
      widget.existente?.presupuestoEstimado?.toStringAsFixed(2) ?? '';
  late final String _direccionInicial =
      widget.existente?.direccionIntervencion ?? '';
  late final TipoRegistro _tipoInicial =
      widget.existente?.tipo ?? TipoRegistro.reparacion;
  late final DateTime? _fechaProgramadaInicial =
      widget.existente?.fechaProgramada;
  late final String? _clienteIdInicial =
      widget.existente?.clienteId ?? widget.clienteId;
  bool _guardando = false;
  // Error al guardar, dentro de la hoja: un SnackBar saldría detrás de
  // ella y no se vería (prueba del CEO, 2026-12-05).
  String? _errorAccion;
  bool _mostrarErrorTitulo = false;
  // Avisos de validación en la propia hoja, nunca con AppError.show: el
  // SnackBar sale detrás de la hoja modal y no se ve (prueba del CEO,
  // 2026-12-05).
  bool _mostrarErrorCliente = false;
  // Se pone a true justo antes del pop que sigue a un guardado con éxito --
  // sin esto, ConfirmarSalidaFormulario preguntaría "¿Salir sin guardar?"
  // aunque los datos ya estén guardados (mismo criterio que nuevo_registro_
  // screen.dart en Hogar).
  bool _guardadoConExito = false;

  bool get _esEdicion => widget.existente != null;

  bool _hayCambiosSinGuardar() =>
      !_guardadoConExito &&
      (_tituloCtrl.text.trim() != _tituloInicial.trim() ||
          _descripcionCtrl.text.trim() != _descripcionInicial.trim() ||
          _presupuestoCtrl.text.trim() != _presupuestoInicial.trim() ||
          _direccionCtrl.text.trim() != _direccionInicial.trim() ||
          _tipo != _tipoInicial ||
          _fechaProgramada != _fechaProgramadaInicial ||
          _clienteId != _clienteIdInicial);

  @override
  void dispose() {
    _tituloCtrl.dispose();
    _descripcionCtrl.dispose();
    _presupuestoCtrl.dispose();
    _direccionCtrl.dispose();
    super.dispose();
  }

  Future<void> _elegirCliente() async {
    final clientes = await ClienteProfesionalService.streamClientes().first;
    if (!mounted) return;
    final elegido = await showModalBottomSheet<ClienteProfesional?>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: ReparaSpace.s3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.add, color: ctx.colors.brand),
                title: const Text('Crear nuevo cliente'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final id = await mostrarEditorClienteProfesional(context);
                  if (id != null && mounted) {
                    // No tenemos el nombre recién tecleado aquí sin volver a
                    // leer -- se vuelve a abrir el selector tras crear, para
                    // que el profesional lo elija de la lista ya actualizada
                    // en vez de arriesgarnos a desincronizar clienteNombre.
                    await _elegirCliente();
                  }
                },
              ),
              const Divider(height: 1),
              if (clientes.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(ReparaSpace.s5),
                  child: Text('Todavía no tienes ningún cliente privado.'),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final c in clientes)
                        IosRow(
                          icon: Icons.person_outline,
                          iconColor: ctx.colors.brand,
                          title: c.nombre,
                          subtitle: c.telefono,
                          onTap: () => Navigator.pop(ctx, c),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (elegido != null) {
      setState(() {
        _clienteId = elegido.id;
        _clienteNombre = elegido.nombre;
        _mostrarErrorCliente = false;
      });
    }
  }

  Future<void> _mostrarVincularHogar(TrabajoProfesional trabajo) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(ReparaRadius.lg),
        ),
      ),
      builder: (_) => VincularHogarSheet(trabajo: trabajo),
    );
  }

  Future<void> _elegirFecha() async {
    final elegida = await showDatePicker(
      context: context,
      initialDate: _fechaProgramada ?? DateTime.now(),
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
    );
    if (elegida != null) setState(() => _fechaProgramada = elegida);
  }

  Future<void> _guardar() async {
    final titulo = _tituloCtrl.text.trim();
    final clienteId = _clienteId;
    final clienteNombre = _clienteNombre;
    final faltaCliente = clienteId == null || clienteNombre == null;
    if (titulo.isEmpty || faltaCliente) {
      setState(() {
        _mostrarErrorTitulo = titulo.isEmpty;
        _mostrarErrorCliente = faltaCliente;
      });
      return;
    }
    setState(() {
      _guardando = true;
      _errorAccion = null;
    });
    final presupuesto = double.tryParse(
      _presupuestoCtrl.text.trim().replaceAll(',', '.'),
    );
    final trabajo = TrabajoProfesional(
      id: widget.existente?.id ?? '',
      clienteId: clienteId,
      clienteNombre: clienteNombre,
      titulo: titulo,
      descripcion: _descripcionCtrl.text.trim().isEmpty
          ? null
          : _descripcionCtrl.text.trim(),
      tipo: _tipo,
      estado: widget.existente?.estado ?? EstadoTrabajoProfesional.abierto,
      presupuestoEstimado: presupuesto,
      direccionIntervencion: _direccionCtrl.text.trim().isEmpty
          ? null
          : _direccionCtrl.text.trim(),
      fechaProgramada: _fechaProgramada,
    );
    try {
      if (_esEdicion) {
        await TrabajoProfesionalService.actualizar(
          widget.existente!.id,
          trabajo,
        );
      } else {
        await TrabajoProfesionalService.crear(trabajo);
      }
      _guardadoConExito = true;
      if (mounted) Navigator.pop(context);
    } catch (e, st) {
      if (mounted) {
        AppError.registrar(e, st);
        setState(() => _errorAccion = 'No se pudo guardar el trabajo.');
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Vinculado a REPARA Hogar (Fase 2): el Registro real es la fuente de
    // verdad a partir de aquí -- estado/presupuesto/pagos se gestionan
    // desde ahí, no desde este editor privado. Solo lectura + acceso
    // directo al trabajo real (o, si ya no existe, quitar el vínculo).
    final existente = widget.existente;
    if (existente != null && existente.estaVinculado) {
      return VinculoHogarVista(trabajo: existente);
    }
    final clienteFijo = widget.clienteId != null || _esEdicion;
    return ConfirmarSalidaFormulario(
      hayCambiosSinGuardar: _hayCambiosSinGuardar,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => FocusScope.of(context).unfocus(),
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
                  _esEdicion ? 'Editar trabajo' : 'Nuevo trabajo',
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                const SizedBox(height: ReparaSpace.s3),
                if (!clienteFijo)
                  Padding(
                    padding: const EdgeInsets.only(bottom: ReparaSpace.s3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _elegirCliente,
                          style: _mostrarErrorCliente
                              ? OutlinedButton.styleFrom(
                                  side: BorderSide(color: context.colors.error),
                                )
                              : null,
                          icon: const Icon(Icons.person_outline, size: 16),
                          label: Text(_clienteNombre ?? 'Elige un cliente'),
                        ),
                        if (_mostrarErrorCliente) ...[
                          const SizedBox(height: ReparaSpace.s1),
                          Text(
                            'Elige un cliente para este trabajo.',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: context.colors.errorText),
                          ),
                        ],
                      ],
                    ),
                  )
                else if (_clienteNombre != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: ReparaSpace.s3),
                    child: Text(
                      'Cliente: ${_clienteNombre!}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  )
                else if (_mostrarErrorCliente)
                  // Cliente fijo pero sin nombre (no debería pasar): el aviso
                  // tiene que verse igualmente.
                  const Padding(
                    padding: EdgeInsets.only(bottom: ReparaSpace.s3),
                    child: AvisoEnLinea(
                      mensaje: 'Elige un cliente para este trabajo.',
                    ),
                  ),
                TextField(
                  controller: _tituloCtrl,
                  decoration: InputDecoration(
                    labelText: 'Título',
                    errorText: _mostrarErrorTitulo
                        ? 'Ponle un título al trabajo.'
                        : null,
                  ),
                  onChanged: (_) {
                    if (_mostrarErrorTitulo) {
                      setState(() => _mostrarErrorTitulo = false);
                    }
                  },
                ),
                const SizedBox(height: ReparaSpace.s2),
                DropdownButtonFormField<TipoRegistro>(
                  initialValue: _tipo,
                  decoration: const InputDecoration(labelText: 'Tipo'),
                  items: TipoRegistro.values
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(nombreTipoRegistro(t)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _tipo = v ?? _tipo),
                ),
                const SizedBox(height: ReparaSpace.s2),
                TextField(
                  controller: _descripcionCtrl,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Descripción (opcional)',
                  ),
                ),
                const SizedBox(height: ReparaSpace.s2),
                TextField(
                  controller: _presupuestoCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Presupuesto estimado (opcional)',
                    suffixText: '€',
                  ),
                ),
                const SizedBox(height: ReparaSpace.s2),
                TextField(
                  controller: _direccionCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Dirección de la intervención (opcional)',
                  ),
                ),
                const SizedBox(height: ReparaSpace.s2),
                OutlinedButton.icon(
                  onPressed: _elegirFecha,
                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text(
                    _fechaProgramada == null
                        ? 'Fecha prevista (opcional)'
                        : '${_fechaProgramada!.day}/${_fechaProgramada!.month}/${_fechaProgramada!.year}',
                  ),
                ),
                if (_esEdicion) ...[
                  const SizedBox(height: ReparaSpace.s3),
                  OutlinedButton.icon(
                    onPressed: () => _mostrarVincularHogar(widget.existente!),
                    icon: const Icon(Icons.link, size: 16),
                    label: const Text('Vincular con REPARA Hogar'),
                  ),
                ],
                const SizedBox(height: ReparaSpace.s4),
                if (_errorAccion != null) ...[
                  AvisoEnLinea(mensaje: _errorAccion!),
                  const SizedBox(height: ReparaSpace.s3),
                ],
                FilledButton(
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
                      : Text(_esEdicion ? 'Guardar cambios' : 'Crear trabajo'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hoja de un trabajo privado ya vinculado a REPARA Hogar.
///
/// Vínculo huérfano (prueba del CEO, 2026-12-11): si el propietario borró
/// el trabajo o su casa en Hogar, «Abrir el trabajo vinculado» llevaba a
/// «Este trabajo ya no existe». Ahora se comprueba el Registro
/// (TrabajoProfesionalService.vinculoHuerfano) y, si ya no existe, se
/// explica y se ofrece «Quitar vínculo»: el privado vuelve a ser un trabajo
/// normal con todos sus datos. Mientras se comprueba, o si la comprobación
/// falla por red, se ve como vinculado (como antes).
@visibleForTesting
class VinculoHogarVista extends StatefulWidget {
  const VinculoHogarVista({required this.trabajo, super.key});

  final TrabajoProfesional trabajo;

  @override
  State<VinculoHogarVista> createState() => _VinculoHogarVistaState();
}

class _VinculoHogarVistaState extends State<VinculoHogarVista> {
  late final Future<bool> _huerfano = TrabajoProfesionalService.vinculoHuerfano(
    widget.trabajo,
  );
  bool _quitando = false;
  // Dentro de la hoja: un SnackBar saldría detrás y no se vería.
  String? _errorAccion;

  Future<void> _quitarVinculo() async {
    final confirmado = await AppDialog.confirm(
      context,
      title: '¿Quitar el vínculo?',
      message:
          'El trabajo volverá a ser privado, solo para ti. Sus datos se '
          'mantienen.',
      confirmLabel: 'Quitar vínculo',
    );
    if (!confirmado || !mounted) return;
    setState(() {
      _quitando = true;
      _errorAccion = null;
    });
    try {
      await TrabajoProfesionalService.quitarVinculo(widget.trabajo.id);
      if (mounted) Navigator.pop(context);
    } catch (e, st) {
      AppError.registrar(e, st);
      if (mounted) {
        setState(() => _errorAccion = 'No se pudo quitar el vínculo.');
      }
    } finally {
      if (mounted) setState(() => _quitando = false);
    }
  }

  void _abrirVinculado(RegistroProRef vinculo) {
    Navigator.pop(context);
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => RegistroProDetailScreen(
          casaId: vinculo.casaId,
          elementoId: vinculo.elementoId,
          registroId: vinculo.registroId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vinculo = widget.trabajo.vinculo!;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(ReparaSpace.s5),
        child: FutureBuilder<bool>(
          future: _huerfano,
          builder: (context, snapshot) {
            final huerfano = snapshot.data ?? false;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.trabajo.titulo,
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                const SizedBox(height: ReparaSpace.s2),
                if (huerfano) ...[
                  const AvisoEnLinea(
                    mensaje:
                        'Este trabajo ya no existe en REPARA Hogar: el '
                        'cliente lo ha eliminado o ha borrado su casa. Tus '
                        'datos de este trabajo siguen aquí.',
                    esError: false,
                  ),
                  const SizedBox(height: ReparaSpace.s3),
                  if (_errorAccion != null) ...[
                    AvisoEnLinea(mensaje: _errorAccion!),
                    const SizedBox(height: ReparaSpace.s3),
                  ],
                  FilledButton.icon(
                    onPressed: _quitando ? null : _quitarVinculo,
                    icon: _quitando
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: context.colors.brandOn,
                            ),
                          )
                        : const Icon(Icons.link_off, size: 18),
                    label: const Text('Quitar vínculo'),
                  ),
                ] else ...[
                  IosSection(
                    rows: [
                      IosRow(
                        icon: Icons.link,
                        iconColor: context.colors.success,
                        title: 'Vinculado a REPARA Hogar',
                        subtitle: 'en ${vinculo.casaNombre}',
                        showChevron: false,
                      ),
                    ],
                  ),
                  const SizedBox(height: ReparaSpace.s3),
                  FilledButton.icon(
                    onPressed: () => _abrirVinculado(vinculo),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: const Text('Abrir el trabajo vinculado'),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Texto que comparte el profesional con un cliente que todavía no tiene
/// cuenta (revisión de Pro, 2026-12-04, P1): dice exactamente dónde meter
/// el código. Antes decía "cuando te pida un código de invitación", y lo
/// primero que pedía un código en Hogar era el onboarding de casa, que no
/// lo aceptaba. Ahora el onboarding tiene «Tengo un código» (ver
/// apps/repara_hogar/lib/screens/onboarding_casa_screen.dart) y, para quien
/// ya usa Hogar, la ruta de Ajustes.
///
/// Pendiente: enlace de descarga (APK hoy; enlace de la prueba cerrada de
/// Google Play desde el 2026-12-15) -- se añade cuando exista uno estable.
String mensajeInvitacionAHogar({
  required String titulo,
  required String codigo,
}) =>
    'Voy a llevar "$titulo" en Repara, así tienes todo el historial, '
    'presupuestos y fotos organizados en un solo sitio.\n\n'
    '1. Descárgate la app Repara Hogar (es gratis) y crea tu cuenta.\n'
    '2. Al entrar por primera vez, pulsa "Tengo un código" y escribe: $codigo\n\n'
    'Si ya usas Repara Hogar: Ajustes > toca tu vivienda > '
    '"¿Un profesional te ha invitado a un trabajo?" y escribe el mismo código.';

/// Vincular un trabajo privado con una cuenta real de REPARA Hogar (Fase 2,
/// noviembre 2026).
///
/// Prueba del CEO (2026-12-05): antes pedía el correo del cliente antes de
/// dar el código, algo raro y con fricción para un cliente que aún no tiene
/// la app. Ahora la hoja genera el código nada más abrirse (o reutiliza el
/// pendiente, ver invitarClienteAHogar) con el botón de compartir a la
/// vista; el correo queda como opción para quien ya usa Repara, que recibe
/// la invitación directamente en su app.
@visibleForTesting
class VincularHogarSheet extends StatefulWidget {
  const VincularHogarSheet({required this.trabajo, super.key});

  final TrabajoProfesional trabajo;

  @override
  State<VincularHogarSheet> createState() => _VincularHogarSheetState();
}

class _VincularHogarSheetState extends State<VincularHogarSheet> {
  final _emailCtrl = TextEditingController();
  bool _generando = true;
  String? _codigo;
  String? _errorCodigo;
  bool _enviandoCorreo = false;
  String? _errorCorreo;
  String? _avisoCorreo;
  String? _correoInvitado;

  @override
  void initState() {
    super.initState();
    _generarCodigo();
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  void _reintentar() {
    setState(() {
      _generando = true;
      _errorCodigo = null;
    });
    _generarCodigo();
  }

  Future<void> _generarCodigo() async {
    try {
      final resultado = await TrabajoProfesionalService.invitarAHogar(
        trabajoProfesionalId: widget.trabajo.id,
      );
      if (!mounted) return;
      setState(() => _codigo = resultado.codigo);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _errorCodigo =
            'No se pudo generar el código. Revisa tu conexión e inténtalo de nuevo.',
      );
    } finally {
      if (mounted) setState(() => _generando = false);
    }
  }

  Future<void> _compartirCodigo(String codigo) async {
    final mensaje = mensajeInvitacionAHogar(
      titulo: widget.trabajo.titulo,
      codigo: codigo,
    );
    if (!mounted) return;
    try {
      await Share.share(
        mensaje,
        sharePositionOrigin: Offset.zero & MediaQuery.of(context).size,
      );
    } catch (e) {
      // El código ya se generó y se muestra en pantalla -- que falle el
      // selector de compartir no debe parecer que la invitación falló.
    }
  }

  Future<void> _enviarPorCorreo() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) {
      setState(() => _errorCorreo = 'Escribe el correo de tu cliente.');
      return;
    }
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _errorCorreo = 'Ese correo no parece válido.');
      return;
    }
    setState(() {
      _enviandoCorreo = true;
      _errorCorreo = null;
      _avisoCorreo = null;
    });
    try {
      final resultado = await TrabajoProfesionalService.invitarAHogar(
        trabajoProfesionalId: widget.trabajo.id,
        emailCliente: email,
      );
      if (!mounted) return;
      setState(() {
        if (resultado.esDirecta) {
          // La invitación directa sustituye al código (una sola invitación
          // viva por trabajo, ver invitarClienteAHogar).
          _correoInvitado = email;
          _codigo = null;
        } else {
          _codigo = resultado.codigo ?? _codigo;
          _avisoCorreo =
              'Ese correo todavía no tiene cuenta en Repara. Compártele el código para que se registre.';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _errorCorreo =
            'No se pudo enviar la invitación. Inténtalo de nuevo.',
      );
    } finally {
      if (mounted) setState(() => _enviandoCorreo = false);
    }
  }

  Widget _spinner(Color color) => SizedBox(
    width: 20,
    height: 20,
    child: CircularProgressIndicator(strokeWidth: 2, color: color),
  );

  List<Widget> _bloqueCodigo(BuildContext context) {
    if (_generando) {
      return [
        const SizedBox(height: ReparaSpace.s4),
        const Center(child: CircularProgressIndicator()),
        const SizedBox(height: ReparaSpace.s2),
        Text(
          'Generando el código…',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: ReparaSpace.s4),
      ];
    }
    if (_errorCodigo != null || _codigo == null) {
      return [
        AvisoEnLinea(
          mensaje:
              _errorCodigo ??
              'No se pudo generar el código. Inténtalo de nuevo.',
        ),
        const SizedBox(height: ReparaSpace.s2),
        OutlinedButton.icon(
          onPressed: _reintentar,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Reintentar'),
        ),
      ];
    }
    final codigo = _codigo!;
    return [
      Text(
        'Código para tu cliente',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: context.colors.inkMuted,
        ),
      ),
      const SizedBox(height: ReparaSpace.s1),
      SelectableText(
        codigo,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.displaySmall?.copyWith(
          letterSpacing: 4,
          color: context.colors.brand,
        ),
      ),
      const SizedBox(height: ReparaSpace.s3),
      FilledButton.icon(
        onPressed: () => _compartirCodigo(codigo),
        icon: const Icon(Icons.share_outlined, size: 18),
        label: const Text('Compartir por WhatsApp u otra app'),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final correoInvitado = _correoInvitado;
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
                'Vincular con REPARA Hogar',
                style: Theme.of(context).textTheme.displaySmall,
              ),
              const SizedBox(height: ReparaSpace.s1),
              Text(
                'Tu cliente verá este trabajo, su estado, presupuesto y cualquier cambio directamente en su cuenta de Repara.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: ReparaSpace.s4),
              if (correoInvitado != null) ...[
                Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      color: context.colors.success,
                    ),
                    const SizedBox(width: ReparaSpace.s2),
                    Expanded(
                      child: Text(
                        'Invitación enviada a $correoInvitado. Le llegará en su app de Repara.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ] else ...[
                ..._bloqueCodigo(context),
                const SizedBox(height: ReparaSpace.s4),
                const Divider(height: 1),
                const SizedBox(height: ReparaSpace.s3),
                Text(
                  'Si tu cliente ya usa Repara, pon su correo y le llega directamente.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: ReparaSpace.s2),
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Correo de tu cliente (opcional)',
                    errorText: _errorCorreo,
                    errorMaxLines: 2,
                  ),
                  onChanged: (_) {
                    if (_errorCorreo != null || _avisoCorreo != null) {
                      setState(() {
                        _errorCorreo = null;
                        _avisoCorreo = null;
                      });
                    }
                  },
                ),
                if (_avisoCorreo != null) ...[
                  const SizedBox(height: ReparaSpace.s2),
                  AvisoEnLinea(mensaje: _avisoCorreo!, esError: false),
                ],
                const SizedBox(height: ReparaSpace.s2),
                OutlinedButton(
                  onPressed: _enviandoCorreo ? null : _enviarPorCorreo,
                  child: _enviandoCorreo
                      ? _spinner(context.colors.brand)
                      : const Text('Enviar a su cuenta'),
                ),
              ],
              const SizedBox(height: ReparaSpace.s3),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Listo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
