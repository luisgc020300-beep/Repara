// packages/repara_ui/lib/cambio_alcance_section.dart
//
// ScopeGuard (secciones 19-21 del spec): "Cambios del registro" de cara al
// usuario. El profesional solicita, el propietario aprueba o rechaza --
// nunca al revés, y la Cloud Function responderCambioAlcance lo impone
// aunque alguien manipule el cliente.
//
// Rediseño de fidelidad visual (octubre 2026), misma identidad "REPARA
// Professional" que pagos_section.dart/presupuestos_section.dart/nuevo_
// documento_flow.dart: espaciados y radios tokenizados, foto con borde
// consistente, hoja de cámara/galería migrada al mismo patrón IosSection
// que ya usan menu_anadir.dart y nuevo_documento_flow.dart para la misma
// elección (cámara vs. galería), en vez de un Wrap de ListTile sin esquinas
// redondeadas. _CambioCard se mantiene como Card (no IosRow): mezcla
// título+estado, descripción opcional, coste adicional, tira de fotos y
// botones de aprobar/rechazar -- más contenido del que un IosRow (icono +
// título + subtítulo + trailing) puede representar; mismo criterio ya
// aplicado a _PresupuestoCard en presupuestos_section.dart, que es la
// pantalla hermana explícita de esta sección y tampoco usa IosRow.
import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/documento.dart' show OrigenDocumento, TipoDocumento;
import 'package:repara_core/documento_service.dart'
    show PaginaDocumento, SugerenciaIA;
import 'package:repara_core/idempotency.dart';
import 'package:repara_core/importe_entrada.dart';
import 'package:repara_core/registro.dart' show RolEnTrabajo;

import 'adjunto_ia.dart';
import 'app_dialog.dart';
import 'app_error.dart';
import 'aviso_en_linea.dart';
import 'package:repara_core/design_tokens.dart';
import 'ficha_trabajo/revisar_hoja.dart'
    show importeConSigno, textoNoSePuedeDeshacer;
import 'importe_se_guardara.dart';
import 'ios_list.dart';

class CambiosAlcanceSection extends StatelessWidget {
  const CambiosAlcanceSection({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
    required this.rol,
    this.registroCerrado = false,
    this.accionEnCabecera = true,
    super.key,
  });

  final String casaId;
  final String elementoId;
  final String registroId;
  final RolEnTrabajo rol;

  /// false en la ficha común de Pro (CEO, 2026-12-23): se crea solo desde
  /// el botón fijo de abajo -- ni en la cabecera ni en el estado vacío
  /// (CEO, 2026-12-24).
  final bool accionEnCabecera;

  /// true si el registro ya está terminado/archivado (auditoría de
  /// producto, octubre 2026): un registro cerrado no admite nuevas
  /// solicitudes ni respuestas a las pendientes -- la Cloud Function ya lo
  /// bloquea, esto solo evita mostrar un botón que terminaría en un error
  /// evitable.
  final bool registroCerrado;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<CambioAlcance>>(
      stream: CambioAlcanceService.streamCambios(
        casaId,
        elementoId,
        registroId,
      ),
      builder: (context, snapshot) {
        final cambios = snapshot.data ?? [];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Cambios de presupuesto',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (rol == RolEnTrabajo.profesional &&
                    !registroCerrado &&
                    accionEnCabecera)
                  TextButton.icon(
                    onPressed: () => _abrirFormulario(context),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Cambiar / ampliar'),
                  ),
              ],
            ),
            if (cambios.isEmpty)
              const EmptyHint(
                message: 'Sin cambios de presupuesto.',
                icon: Icons.rule_outlined,
              )
            else
              ...cambios.map(
                (c) => CambioAlcanceCard(
                  casaId: casaId,
                  elementoId: elementoId,
                  registroId: registroId,
                  cambio: c,
                  rol: rol,
                  registroCerrado: registroCerrado,
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _abrirFormulario(BuildContext context) => mostrarFormularioCambio(
    context,
    casaId: casaId,
    elementoId: elementoId,
    registroId: registroId,
  );
}

/// Abre el formulario de cambio de presupuesto del profesional. Es la misma
/// hoja desde la ficha del trabajo y desde la pantalla Presupuestos de Pro
/// (diseño 2026-12-22, sección 1.2: cada acción de una sola manera).
Future<void> mostrarFormularioCambio(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required String registroId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(ReparaRadius.lg),
      ),
    ),
    builder: (_) => _FormularioCambioSheet(
      casaId: casaId,
      elementoId: elementoId,
      registroId: registroId,
    ),
  );
}

/// Tarjeta de un cambio de presupuesto (pública desde el 2026-12-30: la
/// pantalla Presupuestos de la ficha la abre como detalle).
class CambioAlcanceCard extends StatefulWidget {
  const CambioAlcanceCard({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
    required this.cambio,
    required this.rol,
    this.registroCerrado = false,
    super.key,
  });

  final String casaId;
  final String elementoId;
  final String registroId;
  final CambioAlcance cambio;
  final RolEnTrabajo rol;
  final bool registroCerrado;

  @override
  State<CambioAlcanceCard> createState() => _CambioCardState();
}

class _CambioCardState extends State<CambioAlcanceCard> {
  // Mismo motivo que _PresupuestoCardState en presupuestos_section.dart: el
  // servidor ya bloquea una segunda respuesta (transacción con comprobación
  // de estado), pero sin este guard un doble toque en una conexión lenta
  // enseñaba un error confuso por una acción que ya se había completado.
  bool _procesando = false;

  // warningText, no warning -- el ámbar base no llega a 4.5:1 de contraste
  // como texto (auditoría de accesibilidad, octubre 2026).
  Color _color(BuildContext context) => switch (widget.cambio.estado) {
    EstadoCambioAlcance.pendiente => context.colors.warningText,
    EstadoCambioAlcance.aprobado => context.colors.successText,
    EstadoCambioAlcance.rechazado => context.colors.errorText,
    EstadoCambioAlcance.cancelado => context.colors.inkMuted,
  };

  Future<void> _responder(BuildContext context, bool aprobar) async {
    // Con confirmación, igual que la hoja «Revisar» (QA 2027-01-01, MB-06).
    final importe = widget.cambio.importeAdicional;
    final cuanto = importe == null ? '' : ' de ${importeConSigno(importe)}';
    final confirmado = await AppDialog.confirm(
      context,
      title: aprobar
          ? '¿Aceptar el cambio de presupuesto$cuanto?'
          : '¿Rechazar el cambio de presupuesto$cuanto?',
      message: textoNoSePuedeDeshacer,
      cancelLabel: 'Volver',
      confirmLabel: aprobar ? 'Sí, aceptar' : 'Sí, rechazar',
      destructive: !aprobar,
    );
    if (!confirmado || !context.mounted) return;
    setState(() => _procesando = true);
    try {
      await CambioAlcanceService.responder(
        casaId: widget.casaId,
        elementoId: widget.elementoId,
        registroId: widget.registroId,
        cambioAlcanceId: widget.cambio.id,
        aprobar: aprobar,
      );
      unawaited(
        aprobar
            ? AnalyticsService.scopeChangeAccepted()
            : AnalyticsService.scopeChangeRejected(),
      );
    } on FirebaseFunctionsException catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          e.message ?? 'No se pudo responder a la solicitud.',
          error: e,
          stackTrace: st,
        );
      }
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo responder a la solicitud.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  /// El servidor (`cancelarCambioAlcance`) es quien de verdad decide quién
  /// puede cancelar y en qué estado -- exige `creadoPorUid === uid` (solo
  /// quien lo solicitó) y `estado === 'pendiente'` (nada ya respondido). La
  /// UI no repite esa comprobación de autoría porque el modelo no expone un
  /// "uid actual" aquí (mismo criterio que presupuestos_section.dart para
  /// "Nueva versión": se confía en el rol -- solo el profesional ve este
  /// botón, y el servidor rechaza con `permission-denied` si de verdad no es
  /// quien lo creó).
  Future<void> _cancelar(BuildContext context) async {
    final confirmar = await AppDialog.confirmText(
      context,
      title: '¿Cancelar esta solicitud?',
      message: 'El propietario ya no podrá aprobarla ni rechazarla.',
      confirmLabel: 'Cancelar solicitud',
    );
    if (!confirmar || !context.mounted) return;
    setState(() => _procesando = true);
    try {
      await CambioAlcanceService.cancelar(
        casaId: widget.casaId,
        elementoId: widget.elementoId,
        registroId: widget.registroId,
        cambioAlcanceId: widget.cambio.id,
      );
      if (context.mounted) {
        AppError.showSuccess(context, 'Solicitud cancelada.');
      }
    } on FirebaseFunctionsException catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          e.message ?? 'No se pudo cancelar la solicitud.',
          error: e,
          stackTrace: st,
        );
      }
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo cancelar la solicitud.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cambio = widget.cambio;
    return Card(
      margin: const EdgeInsets.only(bottom: ReparaSpace.s2),
      child: Padding(
        padding: const EdgeInsets.all(ReparaSpace.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    cambio.titulo,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Container(
                  // Mismas dimensiones (10/4) que la píldora gemela de
                  // presupuestos_section.dart y estado_registro_chip.dart --
                  // no se tokenizan a propósito para que las tres píldoras
                  // de estado de la app sigan midiendo exactamente lo mismo.
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _color(context).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(ReparaRadius.pill),
                  ),
                  child: Text(
                    _nombreEstado(cambio.estado).toUpperCase(),
                    style: TextStyle(
                      color: _color(context),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ],
            ),
            if (cambio.descripcion != null) ...[
              const SizedBox(height: ReparaSpace.s1),
              Text(
                cambio.descripcion!,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ],
            if (cambio.importeAdicional != null) ...[
              const SizedBox(height: ReparaSpace.s2),
              Row(
                children: [
                  Text(
                    'Coste adicional ',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Text(
                    '+${cambio.importeAdicional!.euros} €',
                    style: ReparaText.amount(context),
                  ),
                ],
              ),
            ],
            if (cambio.fotos.isNotEmpty) ...[
              const SizedBox(height: ReparaSpace.s3),
              SizedBox(
                height: 70,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: cambio.fotos.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: ReparaSpace.s2),
                  itemBuilder: (context, i) => GestureDetector(
                    onTap: () => _verFotoCompleta(context, cambio.fotos[i]),
                    child: Container(
                      width: 70,
                      height: 70,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(ReparaRadius.xs),
                        border: Border.all(color: context.colors.border),
                      ),
                      child: CachedNetworkImage(
                        imageUrl: cambio.fotos[i],
                        fit: BoxFit.cover,
                        // Decodificar a ~3x el tamaño real -- ver nota en
                        // ios_list.dart.
                        memCacheWidth: 210,
                        // Sin spinner animado -- ver nota en
                        // galeria_fotos_screen.dart.
                        placeholder: (context, url) =>
                            Container(color: context.colors.surfaceMuted),
                        errorWidget: (context, url, error) => Container(
                          color: context.colors.surfaceMuted,
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: context.colors.inkFaint,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (cambio.estado == EstadoCambioAlcance.pendiente &&
                widget.rol == RolEnTrabajo.propietario &&
                !widget.registroCerrado) ...[
              const SizedBox(height: ReparaSpace.s3),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _procesando
                          ? null
                          : () => _responder(context, false),
                      child: const Text('Rechazar'),
                    ),
                  ),
                  const SizedBox(width: ReparaSpace.s2),
                  Expanded(
                    child: FilledButton(
                      onPressed: _procesando
                          ? null
                          : () => _responder(context, true),
                      child: _procesando
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Aprobar'),
                    ),
                  ),
                ],
              ),
            ],
            if (cambio.estado == EstadoCambioAlcance.pendiente &&
                widget.rol == RolEnTrabajo.profesional &&
                !widget.registroCerrado) ...[
              const SizedBox(height: ReparaSpace.s3),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _procesando ? null : () => _cancelar(context),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.colors.errorText,
                    side: BorderSide(color: context.colors.errorText),
                  ),
                  child: _procesando
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: context.colors.errorText,
                          ),
                        )
                      : const Text('Cancelar solicitud'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _verFotoCompleta(BuildContext context, String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: InteractiveViewer(
          child: CachedNetworkImage(
            imageUrl: url,
            // Sin spinner animado -- ver nota en galeria_fotos_screen.dart.
            placeholder: (context, url) => const SizedBox.shrink(),
            errorWidget: (context, url, error) => const Padding(
              padding: EdgeInsets.all(40),
              child: Icon(Icons.broken_image_outlined, size: 40),
            ),
          ),
        ),
      ),
    );
  }
}

class _LineaFoto {
  const _LineaFoto(this.archivo);
  final File archivo;
}

class _FormularioCambioSheet extends StatefulWidget {
  const _FormularioCambioSheet({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
  });

  final String casaId;
  final String elementoId;
  final String registroId;

  @override
  State<_FormularioCambioSheet> createState() => _FormularioCambioSheetState();
}

class _FormularioCambioSheetState extends State<_FormularioCambioSheet> {
  final _tituloCtrl = TextEditingController();
  final _descripcionCtrl = TextEditingController();
  final _motivoCtrl = TextEditingController();
  final _importeCtrl = TextEditingController();
  final List<_LineaFoto> _fotos = [];
  // Documento del cambio (CEO, diciembre 2026: "añadir cambio añadiendo
  // documento") -- p. ej. el PDF del presupuesto ampliado. No va en
  // `fotos` (que se pintan como imágenes): se guarda como Documento del
  // evento, así el propietario lo ve en su pestaña Documentos.
  PaginaDocumento? _documento;
  // Lo que leyó la IA del PDF (proveedor, fecha...) para su Documento.
  SugerenciaIA? _sugerenciaDocumento;
  // Lo mismo para las fotos (CEO, 2026-12-10: las fotos también van a
  // Documentos): la última lectura de unas fotos, sin importe.
  SugerenciaIA? _sugerenciaFotos;
  // Meses de garantía/revisión que leyó la IA del adjunto (CEO,
  // 2026-12-10): se guardan con el cambio para pre-seleccionarlos en
  // «Terminar trabajo». Nunca se aplican solos.
  int? _garantiaMesesIA;
  int? _revisionMesesIA;
  bool _guardando = false;
  EstadoLecturaIA? _estadoLectura;
  String? _mensajeLectura;
  // Cada lectura tiene su número: si se quita el adjunto mientras la IA
  // lee, la respuesta antigua se ignora.
  int _lecturaActual = 0;
  // Último valor que puso la IA en cada campo (ver _aplicarSugerencia).
  final Map<TextEditingController, String> _valoresIA = {};

  bool get _leyendo => _estadoLectura == EstadoLecturaIA.leyendo;
  // Error al guardar, dentro de la hoja: un SnackBar saldría detrás de
  // ella y no se vería (prueba del CEO, 2026-12-05).
  String? _errorAccion;
  // Aviso en el propio campo: un SnackBar sale detrás de la hoja modal y no
  // se ve (prueba del CEO, 2026-12-05).
  bool _mostrarErrorTitulo = false;

  /// Error del coste adicional: antes «1.200,50» se enviaba SIN importe y
  /// sin avisar (QA 2027-01-01, B-03).
  String? _errorImporte;

  /// Generado una sola vez por instancia de esta hoja (no en cada tap de
  /// "Enviar") -- si el envío falla y el usuario reintenta sobre esta misma
  /// hoja, reutiliza el mismo valor para que un reintento de red no pueda
  /// duplicar la solicitud en servidor (ver repara_core/idempotency.dart).
  late final String _clientRequestId = generarIdempotencyKey();

  @override
  void dispose() {
    _tituloCtrl.dispose();
    _descripcionCtrl.dispose();
    _motivoCtrl.dispose();
    _importeCtrl.dispose();
    super.dispose();
  }

  /// «Añadir foto o documento» (CEO, diciembre 2026): cámara, galería o PDF
  /// con la misma hoja que el presupuesto. Las fotos se guardan como fotos
  /// del cambio y, desde 2026-12-10, también como Documento del evento; el
  /// PDF, como Documento del evento. La IA lee lo que se acaba de añadir y
  /// propone título, descripción y coste, siempre editables (nada se envía
  /// solo).
  Future<void> _anadirAdjunto() async {
    final paginas = await elegirFotoODocumento(context);
    if (!mounted || paginas == null || paginas.isEmpty) return;
    final pdf = paginas.where(esPaginaPdf).firstOrNull;
    final fotos = paginas.where((p) => !esPaginaPdf(p)).toList();
    final lectura = ++_lecturaActual;
    setState(() {
      if (pdf != null) {
        _documento = pdf;
        _sugerenciaDocumento = null;
      }
      _fotos.addAll(fotos.map((p) => _LineaFoto(p.archivo)));
      _estadoLectura = EstadoLecturaIA.leyendo;
      _mensajeLectura = null;
      _errorAccion = null;
    });
    // classifyDocument admite como mucho 10 páginas por documento.
    final resultado = await leerAdjuntoConIA(
      pdf != null ? [pdf] : fotos.take(10).toList(),
    );
    if (!mounted || lectura != _lecturaActual) return;
    final sugerencia = resultado.sugerencia;
    if (sugerencia == null) {
      setState(() {
        _estadoLectura = EstadoLecturaIA.error;
        _mensajeLectura = resultado.error;
      });
      return;
    }
    if (pdf != null) {
      _sugerenciaDocumento = sugerencia;
    } else {
      _sugerenciaFotos = sugerencia;
    }
    _aplicarSugerencia(sugerencia);
  }

  /// Vuelca lo que leyó la IA en los campos. Solo pisa un campo vacío o uno
  /// que rellenó la propia IA antes y el profesional no ha tocado: nunca se
  /// pierde lo que tecleó.
  void _aplicarSugerencia(SugerenciaIA s) {
    final datos = datosCambioDesdeSugerencia(s);
    _garantiaMesesIA = s.garantiaMeses ?? _garantiaMesesIA;
    _revisionMesesIA = s.revisionMeses ?? _revisionMesesIA;
    final rellenados = <String>[];
    bool rellenar(TextEditingController ctrl, String? valor, String nombre) {
      if (valor == null) return false;
      final actual = ctrl.text.trim();
      if (actual.isNotEmpty && actual != _valoresIA[ctrl]) return false;
      ctrl.text = valor;
      _valoresIA[ctrl] = valor;
      rellenados.add(nombre);
      return true;
    }

    setState(() {
      if (rellenar(_tituloCtrl, datos.titulo, 'el título')) {
        _mostrarErrorTitulo = false;
      }
      rellenar(_descripcionCtrl, datos.descripcion, 'la descripción');
      rellenar(
        _importeCtrl,
        datos.coste == null ? null : numeroParaCampo(datos.coste!),
        'el coste adicional',
      );
      _estadoLectura = EstadoLecturaIA.leido;
      _mensajeLectura = rellenados.isEmpty
          ? 'La IA no ha encontrado datos del cambio en el adjunto. '
                'Rellénalo a mano.'
          : 'La IA ha rellenado ${_enumerar(rellenados)}. '
                'Revísalo antes de enviar.';
    });
  }

  static String _enumerar(List<String> partes) => partes.length == 1
      ? partes.first
      : '${partes.sublist(0, partes.length - 1).join(', ')} y ${partes.last}';

  /// Quitar un adjunto mientras la IA lee descarta esa lectura.
  void _alQuitarAdjunto() {
    if (_estadoLectura == EstadoLecturaIA.leyendo) _lecturaActual++;
    if (_estadoLectura == EstadoLecturaIA.leyendo ||
        (_fotos.isEmpty && _documento == null)) {
      _estadoLectura = null;
      _mensajeLectura = null;
    }
    if (_fotos.isEmpty) _sugerenciaFotos = null;
    if (_fotos.isEmpty && _documento == null) {
      _garantiaMesesIA = null;
      _revisionMesesIA = null;
    }
  }

  Future<void> _enviar() async {
    final titulo = _tituloCtrl.text.trim();
    if (titulo.isEmpty) {
      setState(() => _mostrarErrorTitulo = true);
      return;
    }
    final lecturaImporte = leerImporte(
      _importeCtrl.text,
      permitirNegativo: true,
    );
    if (lecturaImporte.error != null) {
      setState(() => _errorImporte = lecturaImporte.error);
      return;
    }
    setState(() {
      _guardando = true;
      _errorAccion = null;
    });
    try {
      final urls = <String>[];
      for (final f in _fotos) {
        urls.add(
          await CambioAlcanceService.subirFoto(
            widget.casaId,
            widget.elementoId,
            widget.registroId,
            f.archivo,
            nombreDeArchivoLocal(f.archivo),
          ),
        );
      }
      // Se sube ANTES de crear el cambio (si falla, no queda un cambio sin
      // su documento), pero el registro del Documento se crea DESPUÉS
      // (si el cambio falla, no queda un documento huérfano en la lista).
      var urlsDocumento = const <String>[];
      if (_documento != null) {
        urlsDocumento = await subirPaginasDelRegistro(
          casaId: widget.casaId,
          elementoId: widget.elementoId,
          registroId: widget.registroId,
          paginas: [_documento!],
        );
      }
      final importeAdicional = lecturaImporte.valor;
      final cambioId = await CambioAlcanceService.crear(
        casaId: widget.casaId,
        elementoId: widget.elementoId,
        registroId: widget.registroId,
        titulo: titulo,
        descripcion: _descripcionCtrl.text.trim().isEmpty
            ? null
            : _descripcionCtrl.text.trim(),
        motivo: _motivoCtrl.text.trim().isEmpty
            ? null
            : _motivoCtrl.text.trim(),
        importeAdicional: importeAdicional,
        fotos: urls,
        clientRequestId: _clientRequestId,
        garantiaMesesSugerida: _garantiaMesesIA,
        revisionMesesSugerida: _revisionMesesIA,
      );
      // El cambio ya está enviado: desde aquí, guardar en Documentos nunca
      // lo da por fallido (guardarDocumentoDelEvento no lanza y registra
      // el fallo). Sin importe a propósito: el dinero del cambio lo lleva
      // el propio cambio de alcance (aprobado en servidor).
      if (_documento != null) {
        await guardarDocumentoDelEvento(
          casaId: widget.casaId,
          elementoId: widget.elementoId,
          registroId: widget.registroId,
          urls: urlsDocumento,
          nombreArchivo: _documento!.nombre,
          tipo: TipoDocumento.otro,
          descripcionTrabajo: descripcionDocumentoCambio(titulo),
          origen: OrigenDocumento.cambio,
          origenId: cambioId,
          sugerencia: _sugerenciaDocumento,
        );
      }
      // Las fotos del cambio también van a Documentos (CEO, 2026-12-10),
      // con las mismas URLs: no se sube nada dos veces. Las reglas de
      // Storage dejan leer esa carpeta a los miembros y al profesional del
      // registro, igual que la de Documentos.
      if (_fotos.isNotEmpty) {
        await guardarDocumentoDelEvento(
          casaId: widget.casaId,
          elementoId: widget.elementoId,
          registroId: widget.registroId,
          urls: urls,
          nombreArchivo: nombreDeArchivoLocal(_fotos.first.archivo),
          tipo: TipoDocumento.otro,
          descripcionTrabajo: descripcionDocumentoCambio(titulo),
          origen: OrigenDocumento.cambio,
          origenId: cambioId,
          sugerencia: _sugerenciaFotos,
        );
      }
      unawaited(AnalyticsService.scopeChangeCreated());
      if (mounted) {
        AppError.showSuccess(context, 'Solicitud enviada al propietario.');
        Navigator.pop(context);
      }
    } on FirebaseFunctionsException catch (e, st) {
      if (mounted) {
        AppError.registrar(e, st);
        setState(() => _errorAccion = e.message ?? 'No se pudo enviar la solicitud.');
      }
    } catch (e, st) {
      if (mounted) {
        AppError.registrar(e, st);
        setState(() => _errorAccion = 'No se pudo enviar la solicitud.');
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
              'Cambiar / ampliar el presupuesto',
              style: Theme.of(context).textTheme.displaySmall,
            ),
            const SizedBox(height: ReparaSpace.s4),
            TextField(
              controller: _tituloCtrl,
              decoration: InputDecoration(
                labelText: 'Título (p.ej. Sustituir válvula adicional)',
                errorText: _mostrarErrorTitulo
                    ? 'Escribe un título para la solicitud.'
                    : null,
              ),
              onChanged: (_) {
                if (_mostrarErrorTitulo) {
                  setState(() => _mostrarErrorTitulo = false);
                }
              },
            ),
            const SizedBox(height: ReparaSpace.s3),
            TextField(
              controller: _motivoCtrl,
              minLines: 1,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Motivo'),
            ),
            const SizedBox(height: ReparaSpace.s3),
            TextField(
              controller: _descripcionCtrl,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Descripción'),
            ),
            const SizedBox(height: ReparaSpace.s3),
            TextField(
              controller: _importeCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              onChanged: (_) {
                if (_errorImporte != null) {
                  setState(() => _errorImporte = null);
                }
              },
              decoration: InputDecoration(
                labelText: 'Coste adicional (€)',
                errorText: _errorImporte,
                errorMaxLines: 2,
              ),
            ),
            ImporteSeGuardara(
              controller: _importeCtrl,
              permitirNegativo: true,
            ),
            const SizedBox(height: ReparaSpace.s3),
            if (_fotos.isNotEmpty)
              SizedBox(
                height: 80,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _fotos.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: ReparaSpace.s2),
                  itemBuilder: (context, i) => Stack(
                    children: [
                      Container(
                        width: 80,
                        height: 80,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(ReparaRadius.sm),
                          border: Border.all(color: context.colors.border),
                        ),
                        child: Image.file(
                          _fotos[i].archivo,
                          fit: BoxFit.cover,
                          cacheWidth: 240,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.broken_image_outlined),
                        ),
                      ),
                      Positioned(
                        top: 2,
                        right: 2,
                        child: InkWell(
                          // Colors.black54/white deliberado -- insignia sobre
                          // una foto arbitraria, no una superficie del tema;
                          // necesita contraste garantizado independientemente
                          // de lo que haya en la foto y del modo claro/oscuro
                          // (mismo criterio que nuevo_documento_flow.dart).
                          onTap: _guardando
                              ? null
                              : () => setState(() {
                                  _fotos.removeAt(i);
                                  _alQuitarAdjunto();
                                }),
                          child: const CircleAvatar(
                            radius: 10,
                            backgroundColor: Colors.black54,
                            child: Icon(
                              Icons.close,
                              size: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (_fotos.isNotEmpty) ...[
              const SizedBox(height: ReparaSpace.s1),
              Text(
                textoFotosTambienEnDocumentos,
                key: const ValueKey('cambio-fotos-a-documentos'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            if (_documento != null) ...[
              if (_fotos.isNotEmpty) const SizedBox(height: ReparaSpace.s2),
              IosSection(
                rows: [
                  IosRow(
                    icon: Icons.picture_as_pdf_outlined,
                    iconColor: context.colors.brand,
                    title: _documento!.nombre,
                    subtitle: 'Se guardará en Documentos del trabajo',
                    showChevron: false,
                    trailing: IconButton(
                      tooltip: 'Quitar documento',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: _guardando
                          ? null
                          : () => setState(() {
                              _documento = null;
                              _sugerenciaDocumento = null;
                              _alQuitarAdjunto();
                            }),
                    ),
                  ),
                ],
              ),
            ],
            if (_estadoLectura != null) ...[
              const SizedBox(height: ReparaSpace.s2),
              EstadoLecturaIAView(
                key: const ValueKey('cambio-estado-lectura'),
                estado: _estadoLectura!,
                mensaje: _mensajeLectura,
              ),
            ],
            const SizedBox(height: ReparaSpace.s2),
            // Cámara, galería o PDF (CEO, diciembre 2026): sustituye a
            // «Añadir fotos» + «Adjuntar documento (PDF)». Las fotos siguen
            // siendo fotos del cambio y además van a Documentos del evento
            // (CEO, 2026-12-10); el PDF, a Documentos del evento.
            OutlinedButton.icon(
              key: const ValueKey('cambio-anadir-adjunto'),
              onPressed: _guardando || _leyendo ? null : _anadirAdjunto,
              icon: const Icon(Icons.add_a_photo_outlined, size: 18),
              label: const Text(textoBotonAdjuntoIA),
            ),
            const SizedBox(height: ReparaSpace.s4),
            if (_errorAccion != null) ...[
              AvisoEnLinea(mensaje: _errorAccion!),
              const SizedBox(height: ReparaSpace.s3),
            ],
            FilledButton(
              // Mientras la IA lee, no se envía: los campos aún pueden
              // cambiar y el profesional tiene que verlos antes.
              onPressed: _guardando || _leyendo ? null : _enviar,
              child: _guardando
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: context.colors.brandOn,
                      ),
                    )
                  : const Text('Enviar al propietario'),
            ),
          ],
        ),
      ),
    );
  }
}

String _nombreEstado(EstadoCambioAlcance e) => switch (e) {
  EstadoCambioAlcance.pendiente => 'Pendiente',
  EstadoCambioAlcance.aprobado => 'Aprobado',
  EstadoCambioAlcance.rechazado => 'Rechazado',
  EstadoCambioAlcance.cancelado => 'Cancelado',
};
