// apps/repara_pro/lib/screens/cliente_profesional_sheet.dart
//
// Hoja para crear o editar un cliente privado del profesional (Fase 1,
// noviembre 2026). Mismo patrón visual que nuevo_contacto_sheet.dart --
// solo el nombre es obligatorio, el resto son datos de contacto sueltos
// para poder llamar/escribir/ubicar sin obligar a rellenar un formulario
// largo para una ficha rápida.
import 'package:flutter/material.dart';

import '../models/cliente_profesional.dart';
import '../services/cliente_profesional_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/aviso_en_linea.dart';
import 'package:repara_ui/confirmar_salida_formulario.dart';

import 'cliente_profesional_detail_screen.dart';

Future<String?> mostrarEditorClienteProfesional(
  BuildContext context, {
  ClienteProfesional? existente,
}) {
  return showModalBottomSheet<String?>(
    context: context,
    isScrollControlled: true,
    // El arrastre hacia abajo para cerrar la hoja llama a Navigator.pop
    // directamente (ver BottomSheet._handleDragEnd), que ignora el
    // canPop:false de ConfirmarSalidaFormulario -- sin esto, se podría
    // perder un cliente a medio rellenar arrastrando la hoja sin que
    // saltara ningún aviso.
    enableDrag: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(ReparaRadius.lg),
      ),
    ),
    builder: (_) => _EditorClienteProfesionalSheet(existente: existente),
  );
}

class _EditorClienteProfesionalSheet extends StatefulWidget {
  const _EditorClienteProfesionalSheet({this.existente});

  final ClienteProfesional? existente;

  @override
  State<_EditorClienteProfesionalSheet> createState() =>
      _EditorClienteProfesionalSheetState();
}

class _EditorClienteProfesionalSheetState
    extends State<_EditorClienteProfesionalSheet> {
  late final _nombreCtrl = TextEditingController(
    text: widget.existente?.nombre ?? '',
  );
  late final _telefonoCtrl = TextEditingController(
    text: widget.existente?.telefono ?? '',
  );
  late final _emailCtrl = TextEditingController(
    text: widget.existente?.email ?? '',
  );
  late final _direccionCtrl = TextEditingController(
    text: widget.existente?.direccion ?? '',
  );
  late final _notasCtrl = TextEditingController(
    text: widget.existente?.notas ?? '',
  );
  // Ojo: NO leer esto de los controllers (_nombreCtrl.text...) -- al ser
  // "late final", solo se evaluarían la primera vez que se accede a ellos,
  // que es dentro de _hayCambiosSinGuardar(), ya con lo que el usuario haya
  // tecleado puesto. Mismo valor que usan los controllers arriba, pero
  // leído directamente de widget.existente, que nunca cambia.
  late final String _nombreInicial = widget.existente?.nombre ?? '';
  late final String _telefonoInicial = widget.existente?.telefono ?? '';
  late final String _emailInicial = widget.existente?.email ?? '';
  late final String _direccionInicial = widget.existente?.direccion ?? '';
  late final String _notasInicial = widget.existente?.notas ?? '';
  bool _guardando = false;
  // Error al guardar, dentro de la hoja: un SnackBar saldría detrás de
  // ella y no se vería (prueba del CEO, 2026-12-05).
  String? _errorAccion;
  bool _mostrarErrorNombre = false;
  // Se pone a true justo antes del pop que sigue a un guardado con éxito --
  // sin esto, ConfirmarSalidaFormulario preguntaría "¿Salir sin guardar?"
  // aunque los datos ya estén guardados (mismo criterio que nuevo_registro_
  // screen.dart en Hogar).
  bool _guardadoConExito = false;

  bool get _esEdicion => widget.existente != null;

  bool _hayCambiosSinGuardar() =>
      !_guardadoConExito &&
      (_nombreCtrl.text.trim() != _nombreInicial.trim() ||
          _telefonoCtrl.text.trim() != _telefonoInicial.trim() ||
          _emailCtrl.text.trim() != _emailInicial.trim() ||
          _direccionCtrl.text.trim() != _direccionInicial.trim() ||
          _notasCtrl.text.trim() != _notasInicial.trim());

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _telefonoCtrl.dispose();
    _emailCtrl.dispose();
    _direccionCtrl.dispose();
    _notasCtrl.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final nombre = _nombreCtrl.text.trim();
    if (nombre.isEmpty) {
      // Solo en el campo: un SnackBar sale detrás de la hoja modal y no se
      // ve (prueba del CEO, 2026-12-05).
      setState(() => _mostrarErrorNombre = true);
      return;
    }
    // Duplicados (CEO, 2026-12-23): mismo correo (sin mayúsculas) o mismo
    // teléfono que otro cliente. Solo avisa; nunca une clientes.
    final telefono = _telefonoCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    if (telefono.isNotEmpty || email.isNotEmpty) {
      List<ClienteProfesional> otros = const [];
      try {
        otros = await ClienteProfesionalService.streamClientes().first;
      } catch (e, st) {
        AppError.registrar(e, st);
      }
      final dup = buscarClienteDuplicado(
        otros,
        email: email,
        telefono: telefono,
        excluirId: widget.existente?.id,
      );
      if (dup != null && mounted) {
        final accion = await _avisoDuplicado(dup);
        if (!mounted) return;
        if (accion == _AccionDuplicado.verCliente) {
          final navegador = Navigator.of(context);
          _guardadoConExito = true; // salir sin «¿Salir sin guardar?»
          navegador.pop();
          await navegador.push(
            MaterialPageRoute<void>(
              builder: (_) => ClienteProfesionalDetailScreen(cliente: dup.cliente),
            ),
          );
          return;
        }
        if (accion != _AccionDuplicado.crearIgualmente) return;
      }
    }
    if (!mounted) return;
    setState(() {
      _guardando = true;
      _errorAccion = null;
    });
    final cliente = ClienteProfesional(
      id: widget.existente?.id ?? '',
      nombre: nombre,
      telefono: _telefonoCtrl.text.trim().isEmpty
          ? null
          : _telefonoCtrl.text.trim(),
      email: _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
      direccion: _direccionCtrl.text.trim().isEmpty
          ? null
          : _direccionCtrl.text.trim(),
      notas: _notasCtrl.text.trim().isEmpty ? null : _notasCtrl.text.trim(),
    );
    try {
      String? id;
      if (_esEdicion) {
        await ClienteProfesionalService.actualizar(
          widget.existente!.id,
          cliente,
        );
        id = widget.existente!.id;
      } else {
        id = await ClienteProfesionalService.crear(cliente);
      }
      _guardadoConExito = true;
      if (mounted) Navigator.pop(context, id);
    } catch (e, st) {
      if (mounted) {
        AppError.registrar(e, st);
        setState(() => _errorAccion = 'No se pudo guardar el cliente.');
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<_AccionDuplicado?> _avisoDuplicado(ClienteDuplicado dup) {
    return showDialog<_AccionDuplicado>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: AppDialog.shape(),
        title: Text(
          'Ya tienes a ${dup.cliente.nombre} con ese '
          '${dup.porCorreo ? 'correo' : 'teléfono'}',
        ),
        content: const Text('¿Es la misma persona?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _AccionDuplicado.verCliente),
            child: const Text('Ver cliente'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(ctx, _AccionDuplicado.crearIgualmente),
            child: Text(_esEdicion ? 'Guardar igualmente' : 'Crear igualmente'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
                  _esEdicion ? 'Editar cliente' : 'Nuevo cliente',
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                const SizedBox(height: ReparaSpace.s3),
                TextField(
                  controller: _nombreCtrl,
                  decoration: InputDecoration(
                    labelText: 'Nombre',
                    errorText: _mostrarErrorNombre
                        ? 'Ponle un nombre al cliente.'
                        : null,
                  ),
                  onChanged: (_) {
                    if (_mostrarErrorNombre) {
                      setState(() => _mostrarErrorNombre = false);
                    }
                  },
                ),
                const SizedBox(height: ReparaSpace.s2),
                TextField(
                  controller: _telefonoCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Teléfono (opcional)',
                  ),
                ),
                const SizedBox(height: ReparaSpace.s2),
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email (opcional)',
                  ),
                ),
                const SizedBox(height: ReparaSpace.s2),
                TextField(
                  controller: _direccionCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Dirección (opcional)',
                  ),
                ),
                const SizedBox(height: ReparaSpace.s2),
                TextField(
                  controller: _notasCtrl,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Notas (opcional)',
                  ),
                ),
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
                      : const Text('Guardar'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _AccionDuplicado { verCliente, crearIgualmente }

/// Otro cliente con el mismo correo o teléfono.
class ClienteDuplicado {
  const ClienteDuplicado(this.cliente, {required this.porCorreo});

  final ClienteProfesional cliente;
  final bool porCorreo;
}

/// Solo cifras y, si empieza por el prefijo de España, sin él: «+34 600
/// 11 22 33» y «600112233» son el mismo teléfono.
String normalizarTelefono(String t) {
  var d = t.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('0034')) d = d.substring(4);
  if (d.length == 11 && d.startsWith('34')) d = d.substring(2);
  return d;
}

/// El primer cliente (distinto de [excluirId]) con el mismo correo (sin
/// distinguir mayúsculas) o el mismo teléfono normalizado.
@visibleForTesting
ClienteDuplicado? buscarClienteDuplicado(
  List<ClienteProfesional> clientes, {
  required String email,
  required String telefono,
  String? excluirId,
}) {
  final e = email.trim().toLowerCase();
  final t = normalizarTelefono(telefono);
  for (final c in clientes) {
    if (c.id == excluirId) continue;
    if (e.isNotEmpty && (c.email ?? '').trim().toLowerCase() == e) {
      return ClienteDuplicado(c, porCorreo: true);
    }
    if (t.length >= 6 && normalizarTelefono(c.telefono ?? '') == t) {
      return ClienteDuplicado(c, porCorreo: false);
    }
  }
  return null;
}
