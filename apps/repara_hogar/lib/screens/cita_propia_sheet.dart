// lib/screens/cita_propia_sheet.dart
//
// Citas propias del propietario (CEO, 2027-01-02): en un trabajo sin
// profesional de Repara, el profesional le da la cita por teléfono o por
// WhatsApp y el propietario la apunta él mismo para tenerla a mano: sale
// en la caja Citas del trabajo, en «Citas» de Inicio y le llega el
// recordatorio como el de las demás citas (enviarRecordatorios). Solo día,
// hora y una nota opcional. Las del profesional nunca se editan aquí.
import 'package:flutter/material.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/aviso_en_linea.dart';
import 'package:repara_ui/ficha_trabajo/ficha_trabajo_widgets.dart'
    show fechaCitaCorta;

const textoNotaCitaPropia = 'Nota (opcional)';
const textoAyudaNotaCitaPropia = 'El fontanero viene a revisar';

/// «Jue 8 ene» (sin hora), para el campo Día.
String textoDiaCitaPropia(DateTime f) =>
    fechaCitaCorta(Cita(id: '', titulo: '', fecha: f, todoElDia: true));

String textoHoraCitaPropia(TimeOfDay h) =>
    '${h.hour.toString().padLeft(2, '0')}:${h.minute.toString().padLeft(2, '0')}';

/// Abre la hoja para apuntar ([cita] null) o cambiar una cita propia.
Future<void> mostrarCitaPropiaSheet(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required String registroId,
  required String registroTitulo,
  Cita? cita,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(ReparaRadius.lg),
      ),
    ),
    builder: (_) => CitaPropiaForm(
      casaId: casaId,
      elementoId: elementoId,
      registroId: registroId,
      registroTitulo: registroTitulo,
      cita: cita,
    ),
  );
}

class CitaPropiaForm extends StatefulWidget {
  const CitaPropiaForm({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
    required this.registroTitulo,
    this.cita,
    this.ahora,
    super.key,
  });

  final String casaId;
  final String elementoId;
  final String registroId;
  final String registroTitulo;
  final Cita? cita;

  /// Solo tests.
  final DateTime? ahora;

  @override
  State<CitaPropiaForm> createState() => _CitaPropiaFormState();
}

class _CitaPropiaFormState extends State<CitaPropiaForm> {
  late final _notaCtrl = TextEditingController(text: widget.cita?.titulo ?? '');
  late DateTime _dia = _diaInicial();
  late TimeOfDay _hora = widget.cita == null
      ? const TimeOfDay(hour: 10, minute: 0)
      : TimeOfDay.fromDateTime(widget.cita!.fecha);
  bool _guardando = false;

  // Error dentro de la hoja: un SnackBar saldría detrás (prueba del CEO,
  // 2026-12-05).
  String? _error;

  bool get _editando => widget.cita != null;

  DateTime _diaInicial() {
    final f = widget.cita?.fecha ?? (widget.ahora ?? DateTime.now());
    return DateTime(f.year, f.month, f.day);
  }

  @override
  void dispose() {
    _notaCtrl.dispose();
    super.dispose();
  }

  Future<void> _elegirDia() async {
    final hoy = widget.ahora ?? DateTime.now();
    final elegida = await showDatePicker(
      context: context,
      initialDate: _dia,
      firstDate: DateTime(hoy.year - 1),
      lastDate: DateTime(hoy.year + 3),
    );
    if (elegida != null && mounted) setState(() => _dia = elegida);
  }

  Future<void> _elegirHora() async {
    final elegida = await showTimePicker(context: context, initialTime: _hora);
    if (elegida != null && mounted) setState(() => _hora = elegida);
  }

  Future<void> _guardar() async {
    setState(() {
      _guardando = true;
      _error = null;
    });
    final fecha = DateTime(
      _dia.year,
      _dia.month,
      _dia.day,
      _hora.hour,
      _hora.minute,
    );
    try {
      if (_editando) {
        await CitaService.actualizarPropia(
          casaId: widget.casaId,
          citaId: widget.cita!.id,
          fecha: fecha,
          nota: _notaCtrl.text,
        );
      } else {
        await CitaService.crearPropia(
          casaId: widget.casaId,
          elementoId: widget.elementoId,
          registroId: widget.registroId,
          registroTitulo: widget.registroTitulo,
          fecha: fecha,
          nota: _notaCtrl.text,
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (e, st) {
      if (mounted) {
        AppError.registrar(e, st);
        setState(() => _error = 'No se pudo guardar la cita.');
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _eliminar() async {
    final confirmar = await AppDialog.confirm(
      context,
      title: '¿Eliminar esta cita?',
      message: 'Dejará de salir en tus citas y no te llegará el recordatorio.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!confirmar || !mounted) return;
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await CitaService.eliminarPropia(
        casaId: widget.casaId,
        citaId: widget.cita!.id,
      );
      if (mounted) Navigator.pop(context);
    } catch (e, st) {
      if (mounted) {
        AppError.registrar(e, st);
        setState(() => _error = 'No se pudo eliminar la cita.');
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    Widget campo({
      required Key key,
      required String etiqueta,
      required String valor,
      required IconData icono,
      required VoidCallback onTap,
    }) => InkWell(
      key: key,
      onTap: _guardando ? null : onTap,
      borderRadius: BorderRadius.circular(ReparaRadius.sm),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: etiqueta,
          prefixIcon: Icon(icono, size: 20),
        ),
        child: Text(valor, style: textTheme.bodyLarge),
      ),
    );
    return Padding(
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
              _editando ? 'Cambiar cita' : 'Nueva cita',
              style: textTheme.displaySmall,
            ),
            const SizedBox(height: ReparaSpace.s1),
            Text(
              'Apúntala para tenerla a mano. Te avisaremos antes.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: ReparaSpace.s4),
            campo(
              key: const ValueKey('cita-propia-dia'),
              etiqueta: 'Día',
              valor: textoDiaCitaPropia(_dia),
              icono: Icons.calendar_today_outlined,
              onTap: _elegirDia,
            ),
            const SizedBox(height: ReparaSpace.s3),
            campo(
              key: const ValueKey('cita-propia-hora'),
              etiqueta: 'Hora',
              valor: textoHoraCitaPropia(_hora),
              icono: Icons.schedule_outlined,
              onTap: _elegirHora,
            ),
            const SizedBox(height: ReparaSpace.s3),
            TextField(
              key: const ValueKey('cita-propia-nota'),
              controller: _notaCtrl,
              maxLength: 200,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: textoNotaCitaPropia,
                hintText: textoAyudaNotaCitaPropia,
              ),
            ),
            const SizedBox(height: ReparaSpace.s3),
            if (_error != null) ...[
              AvisoEnLinea(mensaje: _error!),
              const SizedBox(height: ReparaSpace.s3),
            ],
            FilledButton(
              key: const ValueKey('cita-propia-guardar'),
              onPressed: _guardando ? null : _guardar,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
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
            if (_editando) ...[
              const SizedBox(height: ReparaSpace.s2),
              TextButton.icon(
                key: const ValueKey('cita-propia-eliminar'),
                onPressed: _guardando ? null : _eliminar,
                style: TextButton.styleFrom(
                  foregroundColor: context.colors.errorText,
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Eliminar cita'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
