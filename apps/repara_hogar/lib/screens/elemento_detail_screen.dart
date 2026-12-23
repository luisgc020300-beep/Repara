// lib/screens/elemento_detail_screen.dart
//
// Ficha de un elemento (sección 11 del spec) -- una de las seis pantallas
// que el spec marca como "estrella" porque representan la propuesta de
// valor: convertir un aparato suelto en una identidad digital con su propio
// historial y documentación. Rediseño de fidelidad visual (octubre 2026),
// misma identidad "REPARA Professional" que registro_detail_screen.dart,
// adaptada a que esta ficha trata de un objeto físico: la foto vive dentro
// de una tarjeta (no detrás de un AppBar transparente) y el mantenimiento
// tiene su propia tarjeta con acciones, igual que la de registro_detail_
// screen.dart (que lee estos mismos campos del Elemento).
import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/registro.dart';
import 'package:share_plus/share_plus.dart';

import '../models/casa.dart';
import '../models/elemento.dart';
import '../models/habitacion.dart';
import '../services/contacto_service.dart';
import '../services/elemento_service.dart';
import '../services/habitacion_service.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/ayuda_primer_uso.dart';
import '../widgets/documento_abrir.dart';
import 'codigo_profesional_flow.dart';
import '../widgets/garantia_documento.dart';
import '../widgets/garantia_profesional.dart';
import 'package:repara_ui/estado_registro_chip.dart' show nombreEstadoRegistro;
import 'package:repara_ui/foto_ampliada_screen.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/pagos_section.dart' show mostrarAccionesPago;
import '../widgets/pdf_trabajo.dart';
import 'elemento_resumen_pdf.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';
import 'nuevo_elemento_screen.dart';
import 'nuevo_registro_screen.dart';
import 'registro_detail_screen.dart';

class ElementoDetailScreen extends StatelessWidget {
  const ElementoDetailScreen({
    required this.casa,
    required this.elementoId,
    super.key,
  });

  final Casa casa;
  final String elementoId;

  /// "+ Añadir evento" ofrece las mismas dos vías que el "+" global de
  /// Inicio (ver menu_anadir.dart), pero ya con este elemento fijado -- el
  /// CEO señaló que, estando ya dentro de un elemento, no había forma de
  /// escanear un documento para crear el evento, solo el formulario manual.
  /// iniciarNuevoDocumento() ya sabía crear el "registro fundacional" de un
  /// elemento concreto a partir de lo que extrae la IA (ver su propio
  /// archivo, _crearRegistroNuevo) -- aquí solo se expone esa vía ya
  /// existente, no se construye nada nuevo por debajo.
  Future<void> _mostrarMenuAnadirEvento(
    BuildContext context,
    Elemento elemento,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ReparaSpace.s4,
            ReparaSpace.s2,
            ReparaSpace.s4,
            ReparaSpace.s4,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: ReparaSpace.s4),
                decoration: BoxDecoration(
                  color: ctx.colors.inkMuted.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              IosSection(
                rows: [
                  IosRow(
                    icon: Icons.document_scanner_outlined,
                    iconColor: ctx.colors.brand,
                    title: 'Escanear factura o documento',
                    subtitle: 'La IA rellena el trabajo por ti',
                    onTap: () {
                      Navigator.pop(ctx);
                      iniciarNuevoDocumento(
                        context,
                        casaId: casa.id,
                        elementoId: elemento.id,
                        cargarElementosDisponibles: _cargarElementosDisponibles,
                        cargarProveedoresSugeridos: _cargarProveedoresSugeridos,
                        cargarContactosDisponibles: _cargarContactosDisponibles,
                      );
                    },
                  ),
                  IosRow(
                    icon: Icons.edit_outlined,
                    iconColor: ctx.colors.brand,
                    title: 'Añadir trabajo a mano',
                    onTap: () async {
                      Navigator.pop(ctx);
                      await mostrarAyudaPrimerUso(
                        context,
                        clave: 'nuevo_evento',
                        icon: Icons.edit_outlined,
                        titulo: '¿Qué es un trabajo?',
                        mensaje:
                            'Un trabajo es cualquier cosa que le pase a este elemento: una avería, '
                            'una reparación, un mantenimiento, una compra... Si lo hace un profesional '
                            'de Repara Pro, podrás invitarlo justo después de guardarlo para llevar '
                            'presupuesto y pagos; si no, se queda anotado en el historial.',
                      );
                      if (!context.mounted) return;
                      abrirNuevoRegistroScreen(
                        context,
                        casa: casa,
                        elementoId: elemento.id,
                        elementoNombre: elemento.nombre,
                      );
                    },
                  ),
                  // El código que manda un profesional, guardado ya en este
                  // elemento (CEO, 2026-12-23).
                  IosRow(
                    key: const ValueKey('anadir-trabajo-con-codigo'),
                    icon: Icons.vpn_key_outlined,
                    iconColor: ctx.colors.brand,
                    title: 'Con código de un profesional',
                    subtitle: 'El trabajo se guarda en ${elemento.nombre}',
                    onTap: () {
                      Navigator.pop(ctx);
                      anadirTrabajoConCodigo(
                        context,
                        casa: casa,
                        elementoId: elemento.id,
                        elementoNombre: elemento.nombre,
                      );
                    },
                  ),
                ],
              ),
              IosSection(
                rows: [
                  IosRow(
                    icon: Icons.close,
                    iconColor: ctx.colors.inkMuted,
                    title: 'Cancelar',
                    showChevron: false,
                    onTap: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editarMantenimiento(
    BuildContext context,
    Elemento elemento,
  ) async {
    final intervaloCtrl = TextEditingController(
      text: elemento.intervaloMantenimientoMeses?.toString() ?? '',
    );
    DateTime? proxima = elemento.proximoMantenimiento;

    final guardar = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setStateDialog) => AlertDialog(
          shape: AppDialog.shape(),
          title: const Text('Revisión periódica'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: intervaloCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Revisar cada cuántos meses',
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final elegida = await showDatePicker(
                    context: ctx,
                    initialDate: proxima ?? DateTime.now(),
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (elegida != null) setStateDialog(() => proxima = elegida);
                },
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(
                  proxima == null
                      ? 'Próxima revisión'
                      : '${proxima!.day}/${proxima!.month}/${proxima!.year}',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );
    if (guardar != true) return;
    try {
      await ElementoService.actualizarMantenimiento(
        casa.id,
        elemento.id,
        intervaloMeses: int.tryParse(intervaloCtrl.text.trim()),
        proximoMantenimiento: proxima,
      );
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo guardar la revisión periódica.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  Future<void> _cambiarFoto(BuildContext context, Elemento elemento) async {
    final picker = ImagePicker();
    final foto = await showModalBottomSheet<XFile?>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ReparaSpace.s4,
            ReparaSpace.s2,
            ReparaSpace.s4,
            ReparaSpace.s4,
          ),
          child: IosSection(
            rows: [
              IosRow(
                icon: Icons.photo_camera_outlined,
                iconColor: ctx.colors.brand,
                title: 'Hacer una foto',
                onTap: () async {
                  final navigator = Navigator.of(ctx);
                  final imagen = await picker.pickImage(
                    source: ImageSource.camera,
                    imageQuality: 85,
                    maxWidth: 1600,
                    maxHeight: 1600,
                  );
                  if (!ctx.mounted) return;
                  navigator.pop(imagen);
                },
              ),
              IosRow(
                icon: Icons.photo_library_outlined,
                iconColor: ctx.colors.brand,
                title: 'Elegir de la galería',
                onTap: () async {
                  final navigator = Navigator.of(ctx);
                  final imagen = await picker.pickImage(
                    source: ImageSource.gallery,
                    imageQuality: 85,
                    maxWidth: 1600,
                    maxHeight: 1600,
                  );
                  if (!ctx.mounted) return;
                  navigator.pop(imagen);
                },
              ),
              if (elemento.fotoUrl != null)
                IosRow(
                  icon: Icons.delete_outline,
                  iconColor: ctx.colors.errorText,
                  titleColor: ctx.colors.errorText,
                  title: 'Eliminar foto',
                  showChevron: false,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _eliminarFoto(context, elemento);
                  },
                ),
            ],
          ),
        ),
      ),
    );
    if (foto == null || !context.mounted) return;
    try {
      final url = await ElementoService.subirFoto(
        casa.id,
        elemento.id,
        File(foto.path),
      );
      await ElementoService.actualizarFoto(casa.id, elemento.id, url);
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo guardar la foto.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  Future<void> _eliminarFoto(BuildContext context, Elemento elemento) async {
    final confirmar = await AppDialog.confirmText(
      context,
      title: '¿Eliminar la foto?',
      confirmLabel: 'Eliminar',
    );
    if (!confirmar || !context.mounted) return;
    try {
      await ElementoService.actualizarFoto(casa.id, elemento.id, null);
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo eliminar la foto.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  Future<void> _marcarRevisionHecha(
    BuildContext context,
    Elemento elemento,
  ) async {
    final intervalo = elemento.intervaloMantenimientoMeses;
    if (intervalo == null) return;
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    try {
      await RegistroService.crear(
        casa.id,
        elemento.id,
        Registro(
          id: '',
          elementoNombre: elemento.nombre,
          tipo: TipoRegistro.mantenimiento,
          esConProfesional: false,
          titulo: 'Revisión periódica · ${elemento.nombre}',
          estado: estadoInicialRegistroSimple(null),
          fecha: DateTime.now(),
        ),
        createdBy: uid,
      );
      await ElementoService.marcarRevisionHecha(
        casa.id,
        elemento.id,
        intervalo,
      );
      if (context.mounted) {
        AppError.showSuccess(
          context,
          'Revisión registrada. Próxima en $intervalo meses.',
        );
      }
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo registrar la revisión.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Elemento?>(
      stream: ElementoService.streamElemento(casa.id, elementoId),
      builder: (context, snapshot) {
        // snapshot.data == null es ambiguo por sí solo: puede significar
        // "todavía no ha llegado el primer snapshot" (connectionState.
        // waiting) o "el documento ya no existe" (connectionState.active con
        // dato null -- p.ej. este elemento se acaba de borrar, desde este
        // mismo dispositivo o desde otro). Auditoría R3, octubre 2026: sin
        // distinguir los dos casos, el segundo se quedaba enseñando el
        // spinner para siempre (nunca "active" + no-null), una pantalla
        // muerta sin botón de volver -- alcanzable de verdad abriendo un
        // documento de la ficha de la casa cuyo elemento ya fue eliminado.
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        // Retrocorrección R4, octubre 2026: el fix de R3 de arriba distinguía
        // "cargando" de "data == null", pero no de "el stream terminó en
        // error" -- streamElemento() relanza (conRegistroDeErrores) cualquier
        // fallo de lectura, incluido permission-denied si, p.ej., dejas de
        // ser miembro de la casa mientras tienes esta ficha abierta. Sin este
        // caso aparte, ese error también caía en la rama de abajo y mostraba
        // "ya no existe" para algo que en realidad es "no tienes acceso" --
        // exactamente la confusión que esta iteración pide evitar.
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('No se pudo cargar este elemento.')),
          );
        }
        final elemento = snapshot.data;
        if (elemento == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Este elemento ya no existe.')),
          );
        }
        return Scaffold(
          backgroundColor: context.colors.background,
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.home_outlined,
                  size: 14,
                  color: Colors.white70,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    casa.nombre,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'Editar ficha',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => NuevoElementoScreen(
                      casa: casa,
                      habitacionIdInicial: elemento.habitacionId,
                      existente: elemento,
                    ),
                  ),
                ),
              ),
              _ArchivarElementoButton(casaId: casa.id, elemento: elemento),
              _EliminarElementoButton(casaId: casa.id, elemento: elemento),
            ],
          ),
          // null cuando está archivado (auditoría R5, octubre 2026): la
          // autoridad real es firestore.rules (bloquea crear registros bajo
          // un elemento archivado), esto solo evita mostrar una acción que
          // terminaría en un error evitable -- "no confíes únicamente en
          // botones deshabilitados", pero tampoco hay que omitirlos.
          floatingActionButton: elemento.archivado
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _mostrarMenuAnadirEvento(context, elemento),
                  icon: const Icon(Icons.add),
                  label: const Text('Añadir trabajo'),
                ),
          body: ListView(
            // Abajo, hueco extra para que "Añadir evento" no tape
            // "Compartir resumen" ni "Generar ficha PDF" al llegar al final,
            // con aire de separación entre el último botón y el flotante
            // (CEO, noviembre 2026). Sin botón (elemento archivado), el
            // margen normal.
            padding: EdgeInsets.fromLTRB(
              20,
              14,
              20,
              elemento.archivado ? 24 : 136,
            ),
            children: [
              // Archivado (auditoría R5, octubre 2026): nunca oculta nada de
              // lo que ya se ve más abajo (foto, mantenimiento, registros,
              // documentos, económico) -- solo avisa de que este elemento ya
              // no aparece en los listados activos.
              if (elemento.archivado)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(ReparaSpace.s3),
                  decoration: BoxDecoration(
                    color: context.colors.inkMuted.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(ReparaRadius.sm),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.archive_outlined,
                        size: 18,
                        color: context.colors.inkMuted,
                      ),
                      const SizedBox(width: ReparaSpace.s2),
                      Expanded(
                        child: Text(
                          'Elemento archivado. Su historial, documentos y datos económicos siguen disponibles.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              _FotoElemento(
                onTap: () => _onTapFoto(context, elemento),
                onEditar: () => _cambiarFoto(context, elemento),
                fotoUrl: elemento.fotoUrl,
              ),
              const SizedBox(height: 14),
              StreamBuilder<List<Habitacion>>(
                stream: HabitacionService.streamHabitaciones(casa.id),
                builder: (context, habSnapshot) {
                  final coincidencias =
                      (habSnapshot.data ?? const <Habitacion>[]).where(
                        (h) => h.id == elemento.habitacionId,
                      );
                  final nombreHabitacion = coincidencias.isEmpty
                      ? null
                      : coincidencias.first.nombre;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.room_outlined,
                            size: 12,
                            color: context.colors.inkMuted,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            (nombreHabitacion ?? 'Sin habitación asignada')
                                .toUpperCase(),
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  fontSize: 11,
                                  color: context.colors.inkMuted,
                                ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        elemento.nombre,
                        style: Theme.of(context).textTheme.displaySmall,
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),
              _TarjetaInformacion(elemento: elemento),
              // Garantía declarada al terminar un trabajo en Pro (CEO,
              // 2026-12-10). Solo si sigue siendo la fecha que declaró.
              if (elemento.garantiaDeclaradaVigente != null)
                Padding(
                  key: const ValueKey('elemento-garantia-declarada'),
                  padding: const EdgeInsets.only(top: 8, left: 4),
                  child: LineaDeclaradaPor(
                    texto: 'Garantía declarada por ${elemento.garantiaDeclaradaVigente!.nombre}',
                  ),
                ),
              // De qué trabajo viene la garantía y las anteriores (CEO,
              // 2026-12-23).
              StreamBuilder<List<Registro>>(
                key: const ValueKey('elemento-historial-garantias'),
                stream: RegistroService.streamRegistros(casa.id, elemento.id),
                builder: (context, regSnap) => StreamBuilder<List<Documento>>(
                  stream: DocumentoService.streamDocumentos(
                    casa.id,
                    elementoId: elemento.id,
                  ),
                  builder: (context, docSnap) {
                    final historial = HistorialGarantiasElemento(
                      elemento: elemento,
                      registros: regSnap.data ?? const <Registro>[],
                      documentos: docSnap.data ?? const <Documento>[],
                    );
                    return Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: historial,
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              _TarjetaMantenimiento(
                casaId: casa.id,
                elemento: elemento,
                onEditar: () => _editarMantenimiento(context, elemento),
                onMarcarHecha: () => _marcarRevisionHecha(context, elemento),
              ),
              const SizedBox(height: 22),
              Text(
                'Historial',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 10),
              StreamBuilder<List<Registro>>(
                stream: RegistroService.streamRegistros(casa.id, elemento.id),
                builder: (context, snapshot) {
                  final registros = snapshot.data ?? [];
                  if (registros.isEmpty) {
                    return const EmptyHint(
                      message: 'Sin trabajos todavía.',
                      icon: Icons.fact_check_outlined,
                    );
                  }
                  return IosSection(
                    rows: registros
                        .map(
                          (r) => IosRow(
                            icon: Icons.fact_check_outlined,
                            iconColor: context.colors.brand,
                            // r.fotoUrl se queda vacío en cuanto el evento
                            // tiene más de una foto (se guardan en
                            // fotoUrls, ver Registro.fotos) -- r.fotos ya
                            // cubre los dos casos y siempre pone primero la
                            // foto más antigua.
                            imageUrl: r.fotos.isNotEmpty ? r.fotos.first : null,
                            title: r.titulo,
                            subtitle: DateFormat(
                              'd MMM yyyy',
                              'es_ES',
                            ).format(r.fecha),
                            trailing: r.coste != null
                                ? Text(
                                    '${r.coste!.euros} €',
                                    style: ReparaText.amount(context),
                                  )
                                : null,
                            showChevron: false,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => RegistroDetailScreen(
                                  casa: casa,
                                  elementoId: elemento.id,
                                  registroId: r.id,
                                ),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  );
                },
              ),
              const SizedBox(height: 22),
              // Solo consulta (CEO, noviembre 2026): los documentos se
              // escanean dentro de cada evento (como factura, presupuesto o
              // pago) y aparecen aquí con el nombre del evento de origen --
              // un botón de escanear en esta sección no tenía sentido.
              Text(
                'Documentos',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              StreamBuilder<List<Documento>>(
                stream: DocumentoService.streamDocumentos(
                  casa.id,
                  elementoId: elemento.id,
                ),
                builder: (context, docSnap) {
                  return StreamBuilder<List<Registro>>(
                    stream: RegistroService.streamRegistros(
                      casa.id,
                      elemento.id,
                    ),
                    builder: (context, regSnap) => _DocumentosElemento(
                      casaId: casa.id,
                      elementoId: elemento.id,
                      documentos: docSnap.data ?? const <Documento>[],
                      registros: regSnap.data ?? const <Registro>[],
                    ),
                  );
                },
              ),
              const SizedBox(height: 22),
              _AccionesElemento(casa: casa, elemento: elemento),
            ],
          ),
        );
      },
    );
  }

  void _onTapFoto(BuildContext context, Elemento elemento) {
    if (elemento.fotoUrl == null) {
      _cambiarFoto(context, elemento);
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => FotoAmpliadaScreen(url: elemento.fotoUrl!),
        ),
      );
    }
  }
}

/// Compartir/descargar PDF del elemento (CEO, octubre 2026): más completo
/// que un solo registro -- sus propios datos (ubicación, marca/modelo,
/// fecha de instalación, coste, profesional, garantía) y su historial
/// COMPLETO de trabajos, cada uno con estado real, pagos y cambios de
/// alcance -- mismo motivo que _ArchivarElementoButton para ser su propio
/// StatefulWidget: solo este trozo necesita el estado de "generando PDF".
/// Pagos/cambios de alcance de cada registro se piden aquí, bajo demanda,
/// nunca en el build() de la pantalla -- el Historial que ya se ve en
/// pantalla no los necesita.
class _AccionesElemento extends StatefulWidget {
  const _AccionesElemento({required this.casa, required this.elemento});

  final Casa casa;
  final Elemento elemento;

  @override
  State<_AccionesElemento> createState() => _AccionesElementoState();
}

class _AccionesElementoState extends State<_AccionesElemento> {
  bool _generandoPdf = false;

  Future<List<TrabajoConDetalle>> _trabajosConDetalle() async {
    final registros = await RegistroService.streamRegistros(
      widget.casa.id,
      widget.elemento.id,
    ).first;
    return Future.wait(
      registros.map((r) async {
        final pagos = await PagoService.streamPagos(
          widget.casa.id,
          widget.elemento.id,
          r.id,
        ).first;
        final cambios = r.esConProfesional
            ? await CambioAlcanceService.streamCambios(
                widget.casa.id,
                widget.elemento.id,
                r.id,
              ).first
            : const <CambioAlcance>[];
        return TrabajoConDetalle(registro: r, pagos: pagos, cambios: cambios);
      }),
    );
  }

  Future<String?> _ubicacion() async {
    final habitacionId = widget.elemento.habitacionId;
    if (habitacionId == null) return null;
    final habitaciones = await HabitacionService.streamHabitaciones(
      widget.casa.id,
    ).first;
    final coincidencias = habitaciones.where((h) => h.id == habitacionId);
    return coincidencias.isEmpty ? null : coincidencias.first.nombre;
  }

  Future<void> _compartir(BuildContext context) async {
    final elemento = widget.elemento;
    final registros = await RegistroService.streamRegistros(
      widget.casa.id,
      elemento.id,
    ).first;
    if (!context.mounted) return;
    final buffer = StringBuffer()
      ..writeln('${elemento.nombre} · ${widget.casa.nombre}')
      ..writeln();
    final detalle = [
      if (elemento.marca != null)
        '${elemento.marca}${elemento.modelo != null ? ' ${elemento.modelo}' : ''}',
      if (elemento.fechaInstalacion != null)
        'instalado ${DateFormat('MM/yyyy').format(elemento.fechaInstalacion!)}',
      if (elemento.coste != null) '${elemento.coste!.euros} €',
      if (elemento.profesionalNombre != null) elemento.profesionalNombre!,
    ];
    if (detalle.isNotEmpty) buffer.writeln(detalle.join(' · '));
    if (elemento.garantiaHasta != null) {
      buffer.writeln(
        'Garantía hasta ${DateFormat('MM/yyyy').format(elemento.garantiaHasta!)}',
      );
    }
    buffer.writeln();
    if (registros.isNotEmpty) {
      buffer.writeln('HISTORIAL (${registros.length})');
      for (final r in registros) {
        final coste = montoDebidoRegistro(r);
        final detalleR = [
          nombreEstadoRegistro(r.estado),
          if (coste != null) '${coste.euros} €',
        ].join(' · ');
        buffer.writeln(
          '- ${r.titulo} ($detalleR) · ${DateFormat('d MMM yyyy', 'es_ES').format(r.fecha)}',
        );
      }
      buffer.writeln();
    }
    buffer.writeln('Generado con Repara.');
    try {
      await Share.share(
        buffer.toString(),
        subject: '${elemento.nombre} - Repara',
        sharePositionOrigin: Offset.zero & MediaQuery.of(context).size,
      );
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo abrir el selector para compartir.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  Future<void> _ofrecerPdf(BuildContext context) async {
    final confirmar = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Generar ficha PDF del elemento',
                style: Theme.of(ctx).textTheme.headlineSmall,
              ),
              const SizedBox(height: 10),
              Text(
                'Incluye los datos de "${widget.elemento.nombre}" (ubicación, '
                'marca/modelo, coste, profesional, garantía) y su historial '
                'completo de trabajos, con importes y pagos. Puede contener '
                'datos de contacto de profesionales. Revísalo antes de '
                'compartirlo con otra persona.',
                style: Theme.of(ctx).textTheme.bodyLarge,
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Generar PDF'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmar != true || !context.mounted) return;
    await _descargarPdf(context);
  }

  Future<void> _descargarPdf(BuildContext context) async {
    setState(() => _generandoPdf = true);
    try {
      final ubicacion = await _ubicacion();
      final trabajos = await _trabajosConDetalle();
      // Documentación vinculada (Bloque F del expediente, noviembre 2026) --
      // mismo stream que ya usa la propia ficha para la sección "Documentos".
      final documentos = await DocumentoService.streamDocumentos(
        widget.casa.id,
        elementoId: widget.elemento.id,
      ).first;
      if (!context.mounted) return;
      await ElementoResumenPdf.descargar(
        context,
        casa: widget.casa,
        elemento: widget.elemento,
        ubicacion: ubicacion,
        trabajos: trabajos,
        documentos: documentos,
      );
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo generar el PDF.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _generandoPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Compartir y exportar',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => _compartir(context),
            icon: const Icon(Icons.ios_share_outlined),
            label: const Text('Compartir resumen'),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _generandoPdf ? null : () => _ofrecerPdf(context),
            icon: _generandoPdf
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Generar ficha PDF'),
          ),
        ),
      ],
    );
  }
}

/// Archivar/restaurar (auditoría R5, octubre 2026) -- mismo motivo que
/// _EliminarElementoButton para ser su propio StatefulWidget. El botón
/// decide SOLO la visibilidad/habilitación a partir de si hay trabajo
/// profesional activo (RegistroService.esTrabajoActivo, el mismo criterio
/// que ya usa el aviso de Inicio); la autoridad real es
/// archivarElemento/restaurarElemento (Cloud Functions), que repiten esa
/// misma comprobación en servidor -- este widget nunca confía solo en
/// deshabilitar el botón.
class _ArchivarElementoButton extends StatefulWidget {
  const _ArchivarElementoButton({required this.casaId, required this.elemento});

  final String casaId;
  final Elemento elemento;

  @override
  State<_ArchivarElementoButton> createState() =>
      _ArchivarElementoButtonState();
}

class _ArchivarElementoButtonState extends State<_ArchivarElementoButton> {
  bool _procesando = false;

  Future<void> _archivar() async {
    final confirmar = await AppDialog.confirmText(
      context,
      title: '¿Archivar este elemento?',
      message:
          'Dejará de aparecer en los listados activos, pero conserva todo su '
          'historial, documentos y datos económicos. Puedes restaurarlo '
          'cuando quieras.',
      confirmLabel: 'Archivar',
      destructive: false,
    );
    if (!confirmar || !mounted) return;
    await _ejecutar(
      () => ElementoService.archivar(widget.casaId, widget.elemento.id),
      exito: 'Elemento archivado.',
      error: 'No se pudo archivar el elemento.',
    );
  }

  Future<void> _restaurar() async {
    await _ejecutar(
      () => ElementoService.restaurar(widget.casaId, widget.elemento.id),
      exito: 'Elemento restaurado.',
      error: 'No se pudo restaurar el elemento.',
    );
  }

  Future<void> _ejecutar(
    Future<void> Function() accion, {
    required String exito,
    required String error,
  }) async {
    setState(() => _procesando = true);
    try {
      await accion();
      if (mounted) AppError.showSuccess(context, exito);
    } on FirebaseFunctionsException catch (e, st) {
      if (mounted) {
        AppError.show(context, e.message ?? error, error: e, stackTrace: st);
      }
    } catch (e, st) {
      if (mounted) AppError.show(context, error, error: e, stackTrace: st);
    } finally {
      if (mounted) setState(() => _procesando = false);
    }
  }

  Widget _icono(IconData normal) => _procesando
      ? SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Colors.white70,
          ),
        )
      : Icon(normal);

  @override
  Widget build(BuildContext context) {
    if (widget.elemento.archivado) {
      return IconButton(
        icon: _icono(Icons.unarchive_outlined),
        tooltip: 'Restaurar elemento',
        onPressed: _procesando ? null : _restaurar,
      );
    }
    return StreamBuilder<List<Registro>>(
      stream: RegistroService.streamRegistros(
        widget.casaId,
        widget.elemento.id,
      ),
      builder: (context, snapshot) {
        final registros = snapshot.data ?? const <Registro>[];
        final tieneTrabajoActivo = registros.any(
          RegistroService.esTrabajoActivo,
        );
        if (tieneTrabajoActivo) {
          return IconButton(
            icon: _icono(Icons.archive_outlined),
            tooltip:
                'No se puede archivar: tiene trabajo activo o pendiente de pago',
            onPressed: null,
          );
        }
        // Ayuda visual (auditoría R6, octubre 2026), nunca autoridad: la
        // Cloud Function vuelve a comprobar el saldo pendiente de cero en su
        // propia transacción. Mientras esta comprobación todavía no ha
        // resuelto, el botón se muestra habilitado por defecto -- si el
        // usuario llega a tocarlo en ese instante, el servidor lo rechaza
        // igual con un mensaje claro (ver _ejecutar).
        return FutureBuilder<bool>(
          future: RegistroService.tieneSaldoPendiente(
            widget.casaId,
            widget.elemento.id,
            registros,
          ),
          builder: (context, saldoSnapshot) {
            final tieneSaldoPendiente = saldoSnapshot.data ?? false;
            return IconButton(
              icon: _icono(Icons.archive_outlined),
              tooltip: tieneSaldoPendiente
                  ? 'No se puede archivar: tiene un saldo pendiente de pago'
                  : 'Archivar elemento',
              onPressed: (_procesando || tieneSaldoPendiente)
                  ? null
                  : _archivar,
            );
          },
        );
      },
    );
  }
}

/// Botón de eliminar de la AppBar (auditoría R9-H2, octubre 2026: comentario
/// corregido -- describía un StatefulWidget que esta clase ya no es desde
/// R6; es un StatelessWidget porque ya no tiene ningún estado propio que
/// mostrar, solo explica por qué la acción está deshabilitada).
///
/// Eliminación definitiva DESHABILITADA (auditoría R6, octubre 2026):
/// ElementoService.eliminar() solo borra el documento del elemento, nunca
/// sus subcolecciones (registros, cambiosAlcance, presupuestos, pagos,
/// historial) ni los archivos de Storage asociados -- confirmado en R3/R4 y
/// nunca corregido, porque una eliminación segura necesita antes una
/// política de retención de datos económicos que todavía no existe (ver el
/// informe de R5/R6). Mientras esa política no esté aprobada, este botón ya
/// NO llama a ElementoService.eliminar() en ningún caso -- ningún camino de
/// este archivo lo hace; es el único punto de la app que lo invocaba (ver
/// informe de esta iteración). Solo explica por qué, para que la ausencia
/// de borrado no se confunda con un fallo de red.
class _EliminarElementoButton extends StatefulWidget {
  const _EliminarElementoButton({required this.casaId, required this.elemento});

  final String casaId;
  final Elemento elemento;

  @override
  State<_EliminarElementoButton> createState() =>
      _EliminarElementoButtonState();
}

class _EliminarElementoButtonState extends State<_EliminarElementoButton> {
  bool _procesando = false;

  Future<void> _eliminar() async {
    final confirmar = await AppDialog.confirm(
      context,
      title: '¿Eliminar este elemento?',
      message:
          'Se eliminará para siempre, junto con su foto, su historial y los '
          'documentos asociados. Esto no se puede deshacer.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!confirmar || !mounted) return;
    setState(() => _procesando = true);
    try {
      await ElementoService.eliminar(widget.casaId, widget.elemento.id);
      if (mounted) Navigator.pop(context);
    } on FirebaseFunctionsException catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          e.message ?? 'No se pudo eliminar el elemento.',
          error: e,
          stackTrace: st,
        );
      }
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo eliminar el elemento.',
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
    // Ayuda visual, nunca autoridad -- la Cloud Function repite esta misma
    // comprobación en servidor (ver eliminarElemento): un elemento con
    // algún registro con profesional nunca se puede eliminar, aunque ya
    // esté terminado (protege el historial de trabajos/pagos). Mientras la
    // comprobación no ha resuelto, el botón se muestra habilitado por
    // defecto -- si se llega a tocar en ese instante, el servidor lo
    // rechaza igual con un mensaje claro.
    return StreamBuilder<List<Registro>>(
      stream: RegistroService.streamRegistros(
        widget.casaId,
        widget.elemento.id,
      ),
      builder: (context, snapshot) {
        final tieneRegistroConProfesional =
            (snapshot.data ?? const <Registro>[]).any(
              (r) => r.esConProfesional,
            );
        final icono = _procesando
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white70,
                ),
              )
            : const Icon(Icons.delete_outline, color: Colors.white70);
        return IconButton(
          icon: icono,
          tooltip: tieneRegistroConProfesional
              ? 'No se puede eliminar: tiene algún trabajo con profesional'
              : 'Eliminar elemento',
          onPressed: (_procesando || tieneRegistroConProfesional)
              ? null
              : _eliminar,
        );
      },
    );
  }
}

/// Foto del elemento dentro de una tarjeta -- a diferencia del banner a
/// pantalla completa de antes, vive en el flujo normal del contenido con el
/// mismo radio/borde que el resto de tarjetas de la app, para que el AppBar
/// y sus controles de navegación nunca queden detrás de la imagen ni se
/// pierdan al hacer scroll. Sin foto, un estado vacío que invita a tocar en
/// vez de fingir una imagen (auditoría de craft, octubre 2026). Con foto,
/// tocarla la amplía a pantalla completa -- cambiarla es el lápiz pequeño de
/// la esquina.
class _FotoElemento extends StatelessWidget {
  const _FotoElemento({
    required this.fotoUrl,
    required this.onTap,
    required this.onEditar,
  });

  final String? fotoUrl;
  final VoidCallback onTap;

  /// Toca del lápiz, separado de [onTap] -- antes compartían el mismo
  /// GestureDetector del Stack entero, así que con foto, tocar el lápiz
  /// hacía lo mismo que tocar cualquier otro punto de la imagen (ampliarla),
  /// nunca abría el selector de cámara/galería (CEO, octubre 2026: "el
  /// botón de abajo a la derecha... no funciona").
  final VoidCallback onEditar;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 190,
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: context.colors.surfaceMuted,
          borderRadius: BorderRadius.circular(ReparaRadius.lg),
          border: Border.all(color: context.colors.border),
        ),
        child: Stack(
          children: [
            if (fotoUrl != null)
              Positioned.fill(
                child: CachedNetworkImage(
                  imageUrl: fotoUrl!,
                  fit: BoxFit.cover,
                  // Decodificar a un ancho razonable en vez de a
                  // resolución completa (hasta 1600px, ver image_picker) --
                  // sigue de sobra para una portada de 190px de alto.
                  memCacheWidth: 800,
                  // Sin spinner animado -- ver nota en
                  // galeria_fotos_screen.dart.
                  placeholder: (context, url) => const SizedBox.shrink(),
                  errorWidget: (context, url, error) => Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.broken_image_outlined,
                          size: 30,
                          color: context.colors.inkFaint,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'No se pudo cargar la foto. Toca el lápiz para cambiarla.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.add_a_photo_outlined,
                      size: 30,
                      color: context.colors.inkFaint,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Toca para añadir una foto',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            if (fotoUrl != null)
              Positioned(
                right: 10,
                bottom: 10,
                child: GestureDetector(
                  onTap: onEditar,
                  child: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Información consolidada en una sola tarjeta -- marca/modelo, instalación,
/// coste, profesional y garantía. El mantenimiento tiene su propia tarjeta
/// (ver _TarjetaMantenimiento) porque, a diferencia de estos, lleva acciones
/// propias. Si no hay ningún dato, IosSection no pinta nada (nunca una
/// sección vacía sin utilidad real).
class _TarjetaInformacion extends StatelessWidget {
  const _TarjetaInformacion({required this.elemento});

  final Elemento elemento;

  @override
  Widget build(BuildContext context) {
    return IosSection(
      rows: [
        if (elemento.marca != null)
          IosValueRow(
            label: 'Marca / modelo',
            value: '${elemento.marca} ${elemento.modelo ?? ''}'.trim(),
          ),
        if (elemento.fechaInstalacion != null)
          IosValueRow(
            label: 'Instalado',
            value: DateFormat(
              'd MMMM yyyy',
              'es_ES',
            ).format(elemento.fechaInstalacion!),
          ),
        if (elemento.coste != null)
          IosValueRow(
            label: 'Coste',
            value: '${elemento.coste!.euros} €',
          ),
        if (elemento.profesionalNombre != null)
          IosValueRow(label: 'Profesional', value: elemento.profesionalNombre!),
        if (elemento.garantiaHasta != null)
          IosValueRow(
            label: 'Garantía hasta',
            value: DateFormat(
              'd MMMM yyyy',
              'es_ES',
            ).format(elemento.garantiaHasta!),
            destacado: elemento.garantiaProximaAVencer,
          ),
      ],
    );
  }
}

/// Mismo lenguaje visual que la tarjeta de mantenimiento de
/// registro_detail_screen.dart (que lee estos mismos campos del Elemento
/// padre): icono+texto arriba a todo lo ancho, acciones debajo -- nunca
/// todo en una sola fila, para que el texto no se apriete contra el botón.
class _TarjetaMantenimiento extends StatelessWidget {
  const _TarjetaMantenimiento({
    required this.casaId,
    required this.elemento,
    required this.onEditar,
    required this.onMarcarHecha,
  });

  final String casaId;
  final Elemento elemento;
  final VoidCallback onEditar;
  final VoidCallback onMarcarHecha;

  @override
  Widget build(BuildContext context) {
    final fecha = elemento.proximoMantenimiento;
    final destacado = elemento.revisionPendiente;
    final puedeMarcarHecha = elemento.intervaloMantenimientoMeses != null;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border.all(color: context.colors.border),
        borderRadius: BorderRadius.circular(ReparaRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.schedule_outlined, color: context.colors.brand),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Próxima revisión',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: context.colors.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      fecha != null
                          ? DateFormat('d MMMM yyyy', 'es_ES').format(fecha)
                          : 'Sin configurar',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: destacado ? context.colors.warningText : null,
                        fontWeight: destacado ? FontWeight.w700 : null,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (elemento.revisionRecomendadaVigente != null) ...[
            const SizedBox(height: 8),
            LineaDeclaradaPor(
              key: const ValueKey('elemento-revision-recomendada'),
              texto: 'Recomendada por ${elemento.revisionRecomendadaVigente!.nombre}',
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onEditar,
                  icon: const Icon(Icons.calendar_month_outlined, size: 16),
                  label: Text(fecha != null ? 'Editar' : 'Configurar'),
                ),
              ),
              if (puedeMarcarHecha) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onMarcarHecha,
                    icon: const Icon(Icons.check_circle_outline, size: 16),
                    label: const Text('Marcar hecha'),
                  ),
                ),
              ],
            ],
          ),
          // Aviso de revisión (recordarMantenimientoPendiente) abre esta
          // pantalla: desde aquí se llama o se escribe por WhatsApp al
          // profesional que la recomendó, sin chat dentro de Repara, con el
          // teléfono que el propietario tiene en sus contactos (si lo tiene).
          if (elemento.revisionRecomendadaVigente != null)
            BotonContactarProfesional(
              casaId: casaId,
              declaracion: elemento.revisionRecomendadaVigente!,
            ),
        ],
      ),
    );
  }
}

/// Fila de un documento en la ficha de ELEMENTO (CEO, noviembre 2026: "aquí
/// aparecen todos los documentos añadidos en todos los eventos de la
/// piscina en este caso, quiero que pongan de qué evento vienen") -- a
/// diferencia de la misma fila dentro de un evento concreto (donde el
/// evento ya es obvio por contexto), aquí varios documentos de proveedores
/// iguales o parecidos se confundían entre sí sin saber a qué evento
/// pertenecía cada uno. [registroTitulo] es el título real del evento de
/// origen (de Historial, ya cargado en esta misma pantalla, sin ninguna
/// consulta nueva) -- null para un documento sin evento (p.ej. guardado
/// directamente sobre el elemento) o si ese evento ya no existe.
class _DocumentoTile extends StatelessWidget {
  const _DocumentoTile({
    required this.casaId,
    required this.documento,
    this.registroTitulo,
  });

  final String casaId;
  final Documento documento;
  final String? registroTitulo;

  IconData get _icono => switch (documento.tipo) {
    TipoDocumento.factura => Icons.receipt_long_outlined,
    TipoDocumento.presupuesto => Icons.request_quote_outlined,
    TipoDocumento.garantia => Icons.shield_outlined,
    TipoDocumento.manual => Icons.menu_book_outlined,
    TipoDocumento.contrato => Icons.description_outlined,
    TipoDocumento.justificante => Icons.payments_outlined,
    TipoDocumento.otro => Icons.insert_drive_file_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final titulo = registroTitulo;
    final subtitulo = [
      if (documento.proveedor != null) documento.proveedor!,
      if (documento.fecha != null)
        DateFormat('d MMM yyyy', 'es_ES').format(documento.fecha!),
    ].join(' · ');
    return IosRow(
      icon: _icono,
      iconColor: context.colors.brand,
      title: titulo != null
          ? '${nombreTipoDocumento(documento.tipo)} · $titulo'
          : tituloVisibleDocumento(documento),
      subtitle: subtitulo.isEmpty ? null : subtitulo,
      trailing: documento.importe != null
          ? Text(
              '${documento.importe!.euros} €',
              style: ReparaText.amount(context),
            )
          : null,
      onTap: () => mostrarAccionesDocumento(
        context,
        casaId: casaId,
        documento: documento,
      ),
    );
  }
}

/// Documentos del elemento + comprobantes de pagos de todos sus eventos, en
/// una sola lista ordenada por fecha. El pago no es un Documento (su
/// comprobante vive en el propio pago), así que se escuchan los pagos de
/// cada evento y se mezclan aquí al pintar, sin duplicar datos.
class _DocumentosElemento extends StatefulWidget {
  const _DocumentosElemento({
    required this.casaId,
    required this.elementoId,
    required this.documentos,
    required this.registros,
  });

  final String casaId;
  final String elementoId;
  final List<Documento> documentos;
  final List<Registro> registros;

  @override
  State<_DocumentosElemento> createState() => _DocumentosElementoState();
}

class _DocumentosElementoState extends State<_DocumentosElemento> {
  final Map<String, List<Pago>> _pagos = {};
  final Map<String, StreamSubscription<List<Pago>>> _subs = {};

  @override
  void initState() {
    super.initState();
    _sincronizar();
  }

  @override
  void didUpdateWidget(covariant _DocumentosElemento oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sincronizar();
  }

  void _sincronizar() {
    final ids = widget.registros.map((r) => r.id).toSet();
    for (final id in _subs.keys.where((id) => !ids.contains(id)).toList()) {
      _subs.remove(id)?.cancel();
      _pagos.remove(id);
    }
    for (final r in widget.registros) {
      if (_subs.containsKey(r.id)) continue;
      _subs[r.id] =
          PagoService.streamPagos(
            widget.casaId,
            widget.elementoId,
            r.id,
          ).listen(
            (pagos) {
              if (mounted) setState(() => _pagos[r.id] = pagos);
            },
            onError: (e) => debugPrint(
              '_DocumentosElemento: fallo leyendo pagos de ${r.id}: $e',
            ),
          );
    }
  }

  @override
  void dispose() {
    for (final s in _subs.values) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tituloPorRegistro = {
      for (final r in widget.registros) r.id: r.titulo,
    };
    final entradas = <(DateTime, Widget)>[
      for (final d in widget.documentos)
        (
          d.fecha ?? d.createdAt ?? DateTime(2000),
          _DocumentoTile(
            casaId: widget.casaId,
            documento: d,
            registroTitulo: d.registroId != null
                ? tituloPorRegistro[d.registroId]
                : null,
          ),
        ),
      for (final r in widget.registros)
        for (final p in _pagos[r.id] ?? const <Pago>[])
          if ((p.comprobante ?? '').isNotEmpty)
            (
              p.fecha,
              _PagoDocumentoTile(
                casaId: widget.casaId,
                elementoId: widget.elementoId,
                registro: r,
                pago: p,
              ),
            ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));

    if (entradas.isEmpty) {
      return const EmptyHint(
        message: 'Sin documentos todavía.',
        icon: Icons.description_outlined,
      );
    }
    return IosSection(rows: entradas.map((e) => e.$2).toList());
  }
}

/// Comprobante de un pago, mostrado como un documento más del elemento.
class _PagoDocumentoTile extends StatelessWidget {
  const _PagoDocumentoTile({
    required this.casaId,
    required this.elementoId,
    required this.registro,
    required this.pago,
  });

  final String casaId;
  final String elementoId;
  final Registro registro;
  final Pago pago;

  @override
  Widget build(BuildContext context) {
    final fecha = DateFormat('d MMM yyyy', 'es_ES').format(pago.fecha);
    final concepto = pago.concepto;
    return IosRow(
      icon: Icons.payments_outlined,
      iconColor: context.colors.brand,
      title: 'Pago · ${registro.titulo}',
      subtitle: (concepto != null && concepto.isNotEmpty)
          ? '$concepto · $fecha'
          : fecha,
      trailing: Text(
        '${pago.importe.euros} €',
        style: ReparaText.amount(context),
      ),
      showChevron: false,
      onTap: () => mostrarAccionesPago(
        context,
        casaId: casaId,
        elementoId: elementoId,
        registroId: registro.id,
        registroTitulo: registro.titulo,
        presupuesto: registro.presupuesto,
        editable: true,
        pago: pago,
      ),
    );
  }
}

Future<List<ElementoResumen>> _cargarElementosDisponibles(
  String casaId,
) async {
  final elementos = await ElementoService.streamElementos(casaId).first;
  return elementos.map((e) => (id: e.id, nombre: e.nombre)).toList();
}

// Fase 1 de reutilización de datos (CEO, noviembre 2026): proveedores ya
// usados en documentos anteriores de esta casa, para sugerirlos al escanear
// o rellenar uno nuevo -- ver AutocompletadoTexto/sugerencias_recientes.dart.
Future<List<String>> _cargarProveedoresSugeridos(String casaId) async {
  final documentos = await DocumentoService.streamTodos(casaId).first;
  return documentos.map((d) => d.proveedor).whereType<String>().toList();
}

// Integración de Contactos en el escaneo documental (CEO, noviembre 2026):
// solo nombre/especialidad -- ver ContactoResumen en nuevo_documento_flow.dart,
// nunca teléfono/notas, que ni la IA ni la sugerencia necesitan.
Future<List<ContactoResumen>> _cargarContactosDisponibles(
  String casaId,
) async {
  final contactos = await ContactoService.streamContactos(casaId).first;
  return contactos
      .map((c) => (id: c.id, nombre: c.nombre, especialidad: c.especialidad))
      .toList();
}
