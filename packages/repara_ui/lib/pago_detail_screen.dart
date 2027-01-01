// packages/repara_ui/lib/pago_detail_screen.dart
//
// Detalle de un pago concreto de un registro, con aspecto de recibo formal
// (número, fecha, filas con regla) -- editable para el propietario (quien
// registra lo que ha pagado), solo lectura para el profesional asignado a
// ese registro (se entera de todo el detalle sin poder tocarlo). Ver
// pagos_section.dart para el listado que abre esta pantalla.
//
// [verificarAcceso] (Fase 2B.4, noviembre 2026): capacidad inyectada para
// el comprobante adjunto, igual que en miniatura_documento.dart -- el gate
// biométrico real de Hogar nunca se importa aquí directamente.
import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/idempotency.dart';
import 'package:repara_core/importe_entrada.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/pago_service.dart';

import 'abrir_protegido.dart';
import 'adjunto_ia.dart' show guardarJustificanteDePago, numeroParaCampo;
import 'app_dialog.dart';
import 'app_error.dart';
import 'package:repara_core/design_tokens.dart';
import 'importe_se_guardara.dart';
import 'miniatura_documento.dart';

/// Etiqueta del importe en el recibo, desde quien paga (Hogar).
const textoCantidadPagada = 'CANTIDAD PAGADA';

/// Etiqueta del importe en el recibo, desde quien cobra (Pro).
const textoCantidadRecibida = 'CANTIDAD RECIBIDA';

class PagoDetailScreen extends StatefulWidget {
  const PagoDetailScreen({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
    required this.registroTitulo,
    required this.presupuesto,
    required this.editable,
    this.pago,
    this.conceptoSugerido,
    this.fechaSugerida,
    this.importeSugerido,
    this.comprobanteSugerido,
    this.comprobanteNombreSugerido,
    this.verificarAcceso,
    this.encabezado,
    this.vistaPagador,
    super.key,
  });

  final String casaId;
  final String elementoId;
  final String registroId;
  final String registroTitulo;

  /// null si el registro todavía no tiene un precio fijado -- en ese caso
  /// no hay límite contra el que comparar y se deja pagar libremente.
  final double? presupuesto;
  final bool editable;

  /// null = se está creando un pago nuevo.
  final Pago? pago;

  /// Autosugerencia de concepto ("Pago 2") al crear uno nuevo -- menos
  /// tecleo repetido, siempre editable antes de guardar (auditoría de
  /// producto, octubre 2026). Se ignora si ya se está editando un pago
  /// existente con su propio concepto.
  final String? conceptoSugerido;

  /// Fecha/importe que propone la IA al escanear un recibo/justificante
  /// para este pago (CEO, noviembre 2026: "Presupuestos y Facturas/Notas
  /// ya dejan escanear, Pagos también debería"). Solo se usan al crear un
  /// pago nuevo (pago == null) -- null en el resto de casos, igual que
  /// conceptoSugerido. El propietario siempre ve y puede corregir el valor
  /// antes de guardar, nunca se guarda sin pasar por aquí.
  final DateTime? fechaSugerida;
  final double? importeSugerido;

  /// URL del recibo/justificante escaneado (ver iniciarEscaneoPago). Solo
  /// se usa al crear un pago nuevo; al editar manda el de widget.pago.
  final String? comprobanteSugerido;

  /// Nombre del archivo escaneado, para su Documento (si no, se saca de la
  /// URL).
  final String? comprobanteNombreSugerido;

  /// Capacidad inyectada para abrir el comprobante adjunto (ver
  /// MiniaturaDocumento) -- sin ella, se abre sin gate.
  final VerificarAccesoDocumento? verificarAcceso;

  /// Algo que va encima del recibo, p.ej. el enlace «Ver trabajo T-xxxx»
  /// de Pro (EnlaceVerTrabajo).
  final Widget? encabezado;

  /// Quién mira el recibo (revisión de usabilidad, 2026-12-30): el que paga
  /// (Hogar) lee «CANTIDAD PAGADA»; el que cobra (Pro), «CANTIDAD
  /// RECIBIDA». null: se deduce de [editable] (solo Hogar edita pagos).
  final bool? vistaPagador;

  @override
  State<PagoDetailScreen> createState() => _PagoDetailScreenState();
}

class _PagoDetailScreenState extends State<PagoDetailScreen> {
  late DateTime _fecha =
      widget.pago?.fecha ?? widget.fechaSugerida ?? DateTime.now();
  late final _importeCtrl = TextEditingController(
    text: widget.pago != null
        ? _formato(widget.pago!.importe)
        : (widget.importeSugerido == null
              ? ''
              : _formato(widget.importeSugerido!)),
  );
  late final _conceptoCtrl = TextEditingController(
    text: widget.pago?.concepto ?? widget.conceptoSugerido ?? '',
  );
  late final _descripcionCtrl = TextEditingController(
    text: widget.pago?.descripcion ?? '',
  );
  late MetodoPago? _metodo = widget.pago?.metodo;
  late final String? _comprobante =
      widget.pago?.comprobante ?? widget.comprobanteSugerido;
  bool _guardando = false;

  /// Generado una sola vez por instancia de esta pantalla (no en cada tap
  /// de "Guardar") -- si el guardado falla y el usuario vuelve a intentar
  /// sobre esta misma pantalla, reutiliza el mismo valor para que un
  /// reintento de red no pueda duplicar el pago en servidor (ver
  /// repara_core/idempotency.dart). Solo aplica a pagos nuevos: editar es
  /// idempotente por naturaleza (reaplicar el mismo importe no duplica
  /// nada).
  late final String _clientRequestId = generarIdempotencyKey();

  // Valor inicial del campo de importe (se edita y se vuelve a parsear):
  // coma decimal, sin miles.
  static String _formato(double v) => numeroParaCampo(v);

  String get _numeroRecibo => widget.pago == null
      ? '—'
      : widget.pago!.id.substring(widget.pago!.id.length - 6).toUpperCase();

  @override
  void dispose() {
    _importeCtrl.dispose();
    _conceptoCtrl.dispose();
    _descripcionCtrl.dispose();
    super.dispose();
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

  Future<void> _guardar() async {
    if (_guardando) return;
    final lectura = leerImporte(_importeCtrl.text);
    final importe = lectura.valor;
    if (importe == null || importe <= 0) {
      AppError.show(
        context,
        lectura.error ??
            (importe == null
                ? 'Introduce un importe válido.'
                : 'El importe tiene que ser mayor que 0.'),
      );
      return;
    }
    // «Guardar» desactivado desde ya, también mientras se leen los pagos
    // (QA 2027-01-01, J-07: un doble toque podía cerrar dos pantallas).
    setState(() => _guardando = true);

    // No se puede pagar más de lo presupuestado -- si el profesional sube
    // el presupuesto (o se acepta uno nuevo), ese límite sube solo, porque
    // aquí siempre se compara contra el valor en vivo de trabajo.presupuesto.
    final presupuesto = widget.presupuesto;
    if (presupuesto != null) {
      final double totalActual;
      try {
        totalActual = await PagoService.totalPagado(
          widget.casaId,
          widget.elementoId,
          widget.registroId,
        );
      } catch (e, st) {
        if (mounted) {
          setState(() => _guardando = false);
          AppError.show(
            context,
            'No se pudo guardar el pago.',
            error: e,
            stackTrace: st,
          );
        }
        return;
      }
      final totalSinEste = totalActual - (widget.pago?.importe ?? 0);
      final nuevoTotal = totalSinEste + importe;
      if (nuevoTotal > presupuesto + 0.01) {
        final disponible = (presupuesto - totalSinEste).clamp(0, presupuesto);
        if (mounted) {
          setState(() => _guardando = false);
          AppError.show(
            context,
            'Ese importe supera el presupuesto (${presupuesto.euros} €). '
            'Como mucho puedes registrar ${disponible.euros} € en este pago.',
          );
        }
        return;
      }
    }

    final pago = Pago(
      id: widget.pago?.id ?? '',
      fecha: _fecha,
      importe: importe,
      concepto: _conceptoCtrl.text.trim().isEmpty
          ? null
          : _conceptoCtrl.text.trim(),
      descripcion: _descripcionCtrl.text.trim().isEmpty
          ? null
          : _descripcionCtrl.text.trim(),
      metodo: _metodo,
      comprobante: _comprobante,
    );
    try {
      if (widget.pago == null) {
        final pagoId = await PagoService.crear(
          widget.casaId,
          widget.elementoId,
          widget.registroId,
          pago,
          clientRequestId: _clientRequestId,
        );
        unawaited(AnalyticsService.paymentCreated(importe: importe));
        // El justificante también a Documentos (CEO, 2026-12-10), ahora que
        // el pago existe. Nunca tumba el guardado: si falla, se registra.
        await guardarJustificanteDePago(
          casaId: widget.casaId,
          elementoId: widget.elementoId,
          registroId: widget.registroId,
          pagoId: pagoId ?? _clientRequestId,
          comprobanteUrl: _comprobante,
          concepto: pago.concepto,
          fecha: pago.fecha,
          nombreArchivo: widget.comprobanteNombreSugerido,
        );
      } else {
        await PagoService.actualizar(
          widget.casaId,
          widget.elementoId,
          widget.registroId,
          widget.pago!.id,
          pago,
        );
      }
      if (mounted) Navigator.pop(context);
    } on FirebaseFunctionsException catch (e, st) {
      // 'failed-precondition' aquí casi siempre significa que el servidor
      // detectó, dentro de su propia transacción, que esto ya supera el
      // presupuesto -- típicamente porque alguien más registró otro pago
      // justo entre la comprobación del cliente de arriba y esta llamada.
      if (mounted) {
        AppError.show(
          context,
          e.message ?? 'No se pudo guardar el pago.',
          error: e,
          stackTrace: st,
        );
      }
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo guardar el pago.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _eliminar() async {
    final confirmar = await AppDialog.confirmText(
      context,
      title: '¿Eliminar este pago?',
      confirmLabel: 'Eliminar',
    );
    if (!confirmar) return;
    try {
      await PagoService.eliminar(
        widget.casaId,
        widget.elementoId,
        widget.registroId,
        widget.pago!.id,
      );
      if (mounted) Navigator.pop(context);
    } on FirebaseFunctionsException catch (e, st) {
      // Mensaje concreto del servidor (p.ej. "elemento archivado, saldo
      // pendiente" -- auditoría R8, octubre 2026) en vez del genérico de
      // abajo, igual que ya hace _ArchivarElementoButton en
      // elemento_detail_screen.dart.
      if (mounted) {
        AppError.show(
          context,
          e.message ?? 'No se pudo eliminar el pago.',
          error: e,
          stackTrace: st,
        );
      }
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo eliminar el pago.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        title: Text(widget.pago == null ? 'Nuevo pago' : 'Detalle del pago'),
        actions: [
          if (widget.editable && widget.pago != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Eliminar pago',
              onPressed: _eliminar,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (widget.encabezado != null) ...[
            widget.encabezado!,
            const SizedBox(height: 16),
          ],
          _tarjetaRecibo(context),
        ],
      ),
      bottomNavigationBar: !widget.editable
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: _guardando ? null : _guardar,
                  child: _guardando
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Guardar'),
                ),
              ),
            ),
    );
  }

  // Borde superior perforado, como un tique arrancado de un talonario
  // (octubre 2026, pasada de craft) -- el detalle de marca más literal que
  // tiene la app: Repara es un documento real, no un dato suelto.
  Widget _tarjetaRecibo(BuildContext context) {
    return PhysicalShape(
      clipper: const _ReciboScallopClipper(),
      color: context.colors.surface,
      elevation: 10,
      shadowColor: context.colors.ink,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 30, 22, 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cabecera: título "RECIBO" + icono a la izquierda, número y fecha
            // a la derecha -- mismo esquema que un recibo de papel real.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.receipt_long_outlined,
                  color: context.colors.brand,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'RECIBO',
                        style: TextStyle(
                          fontFamily: ReparaText.fontFamily,
                          color: context.colors.brand,
                          fontWeight: FontWeight.w800,
                          fontSize: 20,
                          letterSpacing: 0.4,
                        ),
                      ),
                      Text(
                        widget.registroTitulo,
                        style: TextStyle(
                          color: context.colors.inkMuted,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'Nº $_numeroRecibo',
                      style: TextStyle(
                        color: context.colors.inkMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    widget.editable
                        ? InkWell(
                            onTap: _elegirFecha,
                            child: Row(
                              children: [
                                Text(
                                  DateFormat(
                                    'd MMM yyyy',
                                    'es_ES',
                                  ).format(_fecha),
                                  style: TextStyle(
                                    color: context.colors.ink,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.edit_calendar_outlined,
                                  size: 14,
                                  color: context.colors.inkMuted,
                                ),
                              ],
                            ),
                          )
                        : Text(
                            DateFormat('d MMM yyyy', 'es_ES').format(_fecha),
                            style: TextStyle(
                              color: context.colors.ink,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 18),
            const _LineaPunteada(),
            const SizedBox(height: 18),

            // Cantidad -- la fila más importante del recibo, dicha desde
            // quien mira: el que paga o el que cobra.
            _filaEtiqueta(
              context,
              (widget.vistaPagador ?? widget.editable)
                  ? textoCantidadPagada
                  : textoCantidadRecibida,
            ),
            const SizedBox(height: 6),
            widget.editable
                ? TextField(
                    controller: _importeCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: TextStyle(
                      fontFamily: ReparaText.fontFamily,
                      color: context.colors.brand,
                      fontSize: 40,
                      fontWeight: FontWeight.w700,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      hintText: '0',
                      suffixText: ' €',
                      suffixStyle: TextStyle(
                        fontFamily: ReparaText.fontFamily,
                        color: context.colors.brand,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                : Text(
                    '${widget.pago!.importe.euros} €',
                    style: TextStyle(
                      fontFamily: ReparaText.fontFamily,
                      color: context.colors.brand,
                      fontSize: 40,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
            if (widget.editable)
              ImporteSeGuardara(
                controller: _importeCtrl,
                padding: EdgeInsets.zero,
              ),
            const SizedBox(height: 14),
            const _LineaPunteada(),
            const SizedBox(height: 14),

            _filaEtiqueta(context, 'PARA EL PAGO DE'),
            const SizedBox(height: 6),
            widget.editable
                ? TextField(
                    controller: _conceptoCtrl,
                    decoration: const InputDecoration(
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      hintText: 'p.ej. Primer pago · 50%',
                    ),
                    // Theme.of(context).textTheme.titleMedium, no un
                    // TextStyle suelto -- ya trae la familia tipográfica y
                    // el color de tinta correctos (auditoría visual, octubre
                    // 2026: era el único campo del recibo sin un color
                    // explícito, a diferencia de fecha/descripción/subtítulo).
                    style: Theme.of(
                      context,
                    ).textTheme.titleMedium?.copyWith(fontSize: 16),
                  )
                : Text(
                    widget.pago!.concepto?.isNotEmpty == true
                        ? widget.pago!.concepto!
                        : 'Sin concepto',
                    style: Theme.of(
                      context,
                    ).textTheme.titleMedium?.copyWith(fontSize: 16),
                  ),
            const SizedBox(height: 14),
            const _LineaPunteada(),
            const SizedBox(height: 14),

            _filaEtiqueta(context, 'MÉTODO DE PAGO'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: MetodoPago.values.map((m) {
                final seleccionado = _metodo == m;
                return ChoiceChip(
                  label: Text(nombreMetodoPago(m)),
                  selected: seleccionado,
                  onSelected: widget.editable
                      ? (_) => setState(() => _metodo = seleccionado ? null : m)
                      : null,
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            const _LineaPunteada(),
            const SizedBox(height: 14),

            _filaEtiqueta(context, 'DESCRIPCIÓN (OPCIONAL)'),
            const SizedBox(height: 6),
            widget.editable
                ? TextField(
                    controller: _descripcionCtrl,
                    minLines: 1,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      hintText: 'Notas sobre este pago',
                    ),
                  )
                : Text(
                    widget.pago!.descripcion?.isNotEmpty == true
                        ? widget.pago!.descripcion!
                        : 'Sin descripción',
                    style: TextStyle(color: context.colors.inkMuted),
                  ),
            if (_comprobante != null && _comprobante.isNotEmpty) ...[
              const SizedBox(height: 14),
              const _LineaPunteada(),
              const SizedBox(height: 14),
              _filaEtiqueta(context, 'COMPROBANTE'),
              const SizedBox(height: 8),
              MiniaturaDocumento(
                url: _comprobante,
                nombreArchivo: 'comprobante',
                verificarAcceso: widget.verificarAcceso,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _filaEtiqueta(BuildContext context, String texto) {
    return Text(
      texto,
      style: Theme.of(
        context,
      ).textTheme.labelSmall?.copyWith(color: context.colors.inkMuted),
    );
  }
}

/// Separador punteado -- el recibo de papel real usa líneas de puntos para
/// marcar dónde se dobla o se corta, nunca una regla sólida continua.
class _LineaPunteada extends StatelessWidget {
  const _LineaPunteada();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 1,
      width: double.infinity,
      child: CustomPaint(
        painter: _DashedPainter(color: context.colors.surfaceSunken),
      ),
    );
  }
}

class _DashedPainter extends CustomPainter {
  const _DashedPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    const dashWidth = 5.0;
    const dashGap = 4.0;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 0), Offset(x + dashWidth, 0), paint);
      x += dashWidth + dashGap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Recorta el borde superior de la tarjeta en pequeñas muescas semicirculares
/// -- el "diente de sello" de un tique real arrancado de un talonario.
/// PhysicalShape (no solo ClipPath) para que la sombra siga también la
/// silueta recortada en vez de ser un rectángulo.
class _ReciboScallopClipper extends CustomClipper<Path> {
  const _ReciboScallopClipper();

  static const double notchRadius = 7;
  static const double notchSpacing = 22;
  static const double cornerRadius = 20;

  @override
  Path getClip(Size size) {
    final notchCount = (size.width / notchSpacing).floor().clamp(3, 200);
    final spacing = size.width / notchCount;
    final path = Path()..moveTo(0, 0);
    for (var i = 0; i < notchCount; i++) {
      final cx = spacing * i + spacing / 2;
      path
        ..lineTo(cx - notchRadius, 0)
        ..quadraticBezierTo(cx, notchRadius * 1.6, cx + notchRadius, 0);
    }
    path
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - cornerRadius)
      ..arcToPoint(
        Offset(size.width - cornerRadius, size.height),
        radius: Radius.circular(cornerRadius),
      )
      ..lineTo(cornerRadius, size.height)
      ..arcToPoint(
        Offset(0, size.height - cornerRadius),
        radius: Radius.circular(cornerRadius),
      )
      ..close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
