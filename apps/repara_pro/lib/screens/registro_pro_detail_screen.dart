// apps/repara_pro/lib/screens/registro_pro_detail_screen.dart
//
// Vista de un registro desde el lado del profesional (sección 12 del spec).
// El profesional gestiona estado, presupuestos formales, cambios de alcance
// y documentos -- pero solo de ESTE registro, nunca del resto de la casa ni
// del elemento padre (ver firestore.rules: el acceso está condicionado a
// profesionalUid == su uid, y Registro.elementoNombre va denormalizado para
// no necesitar leer el elemento).
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/registro.dart';

import 'package:repara_core/documento_gate.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/finalizacion_pro.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/mensajes_error.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/adjunto_ia.dart'
    show
        descripcionDocumentoFinDeTrabajo,
        guardarDocumentoDelEvento,
        nombreDeArchivoLocal;
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/cambio_alcance_section.dart';
import 'package:repara_ui/cita_section.dart';
import 'package:repara_ui/documento_ficha.dart';
import 'package:repara_ui/estado_registro_chip.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/pagos_section.dart';
import 'package:repara_ui/progreso_pago.dart';
import 'package:repara_ui/referencia_trabajo.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';
import 'package:repara_ui/presupuestos_section.dart';
import 'package:repara_ui/presupuesto_desde_documento.dart';
import 'package:repara_ui/informe_trabajo_datos.dart';
import 'package:repara_ui/registro_resumen_pdf.dart';
import 'package:repara_ui/terminar_trabajo_sheet.dart';
import 'package:share_plus/share_plus.dart';

import '../widgets/garantia_trabajo_pro.dart';

class RegistroProDetailScreen extends StatelessWidget {
  const RegistroProDetailScreen({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
    super.key,
  });

  final String casaId;
  final String elementoId;
  final String registroId;

  /// Seam de solo test para «Descargar PDF»: sustituye a
  /// RegistroResumenPdf.descargar (Printing.layoutPdf necesita la
  /// plataforma). Nunca se asigna en código de producción.
  @visibleForTesting
  static DescargarInformeTrabajo? debugDescargarPdfOverride;

  /// Seam de solo test para «Compartir resumen»: recibe el texto en vez de
  /// abrir el selector de compartir del sistema (Share.share necesita la
  /// plataforma). Nunca se asigna en código de producción.
  @visibleForTesting
  static Future<void> Function(String texto)? debugCompartirOverride;

  /// «Terminar trabajo» (CEO, 2026-12-10): primero el aviso no bloqueante
  /// de cobro pendiente (igual que antes), después la hoja donde el
  /// profesional declara garantía, próxima revisión y fotos del final. La
  /// hoja es la confirmación: sustituye al diálogo «Marcar como finalizado».
  /// Sigue siendo el modelo de dos pasos: el propietario confirma después.
  Future<void> _finalizar(BuildContext context, Registro registro) async {
    // Mismo aviso no bloqueante que en el lado del propietario: al
    // profesional también le interesa no perder de vista un cobro
    // pendiente, pero no se le impide cerrar el registro por ello.
    if (registro.presupuesto != null) {
      final pagado = await PagoService.totalPagado(
        casaId,
        elementoId,
        registroId,
      );
      if (pagado < registro.presupuesto! && context.mounted) {
        final seguir = await AppDialog.confirm(
          context,
          title: 'El cliente todavía no ha pagado del todo',
          message:
              'Lleva pagado ${pagado.euros} € de ${registro.presupuesto!.euros} €. '
              '¿Quieres finalizar igualmente?',
          confirmLabel: 'Finalizar igualmente',
        );
        if (!seguir) return;
      }
    }
    if (!context.mounted) return;
    final sugerencia = await _sugerenciaDeLaIA();
    if (!context.mounted) return;
    final finalizado = await mostrarTerminarTrabajoSheet(
      context,
      tituloTrabajo: registro.titulo,
      sugerencia: sugerencia,
      onConfirmar: (datos) async {
        final urls = <String>[];
        final nombres = <String>[];
        for (final foto in datos.fotos) {
          final nombre = 'fin_${nombreDeArchivoLocal(foto)}';
          nombres.add(nombre);
          urls.add(
            await DocumentoService.subirArchivo(
              casaId,
              foto,
              nombre,
              elementoId: elementoId,
              registroId: registroId,
            ),
          );
        }
        await RegistroService.finalizarTrabajoPro(
          casaId,
          elementoId,
          registroId,
          garantiaMeses: datos.garantiaMeses,
          revisionMeses: datos.revisionMeses,
          fechaFin: fechaDiaIso(datos.desde),
          garantiaAlcance: datos.garantiaAlcance,
          fotos: urls,
        );
        // Las fotos del final también como Documento del evento (CEO,
        // 2026-12-10), con las URLs ya subidas a la carpeta del registro.
        // Después de finalizar y sin lanzar nunca: si falla, el trabajo ya
        // está terminado y el fallo queda registrado.
        if (urls.isNotEmpty) {
          await guardarDocumentoDelEvento(
            casaId: casaId,
            elementoId: elementoId,
            registroId: registroId,
            urls: urls,
            nombreArchivo: nombres.first,
            tipo: TipoDocumento.otro,
            descripcionTrabajo: descripcionDocumentoFinDeTrabajo,
            origen: OrigenDocumento.finTrabajo,
          );
        }
      },
    );
    if (finalizado && context.mounted) {
      AppError.showSuccess(
        context,
        'Esperando a que el propietario lo confirme.',
      );
    }
  }

  /// Meses de garantía/revisión que la IA leyó del último presupuesto o
  /// cambio aceptado. Si falla la lectura, la hoja se abre sin sugerencia.
  Future<SugerenciaFinalizacion?> _sugerenciaDeLaIA() async {
    try {
      final presupuestos = await PresupuestoService.streamPresupuestos(
        casaId,
        elementoId,
        registroId,
      ).first;
      final cambios = await CambioAlcanceService.streamCambios(
        casaId,
        elementoId,
        registroId,
      ).first;
      return sugerenciaFinalizacion(
        presupuestos: presupuestos,
        cambios: cambios,
      );
    } catch (e, st) {
      AppError.registrar(e, st);
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Registro?>(
      stream: RegistroService.streamRegistro(casaId, elementoId, registroId),
      builder: (context, snapshot) {
        // Mismo fix que elemento_detail_screen.dart/registro_detail_screen.
        // dart (auditoría R3/R4, octubre 2026) -- ver el comentario completo
        // en registro_detail_screen.dart. Aquí importa igual o más: el
        // profesional pierde el acceso de lectura (permission-denied) en
        // cuanto esMiembroCasa/profesionalUid deja de cumplirse (p.ej. si el
        // propietario revoca la asignación). Desde 2026-12-09 ese caso SÍ se
        // muestra como "Este trabajo ya no existe.": para el profesional el
        // trabajo ha desaparecido, y Firestore no distingue borrado de
        // acceso perdido (ver más abajo).
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        // Trabajos fantasma (prueba del CEO, 2026-12-09): un registro
        // borrado llega como permission-denied (la regla evalúa
        // resource.data sobre un documento que ya no existe), no como
        // snapshot vacío -- se trata igual que "no existe". Solo un error
        // de otro tipo (red...) mantiene el aviso genérico.
        if (snapshot.hasError &&
            !esErrorDeDocumentoNoDisponible(snapshot.error)) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('No se pudo cargar este trabajo.')),
          );
        }
        final registro = snapshot.hasError ? null : snapshot.data;
        if (registro == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Este trabajo ya no existe.')),
          );
        }
        return Scaffold(
          // Una sola línea, mismo patrón que registro_detail_screen.dart
          // (icono + Flexible), pero con "elementoNombre · tipo" en vez de
          // casa.nombre -- el profesional no tiene acceso de lectura a la
          // casa (ver nota de cabecera del archivo), así que elementoNombre
          // (ya denormalizado en el propio registro) es el único contexto
          // identificativo disponible sin tocar permisos ni consultas.
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  iconoTipoRegistro(registro.tipo),
                  size: 14,
                  color: Colors.white70,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    registro.elementoNombre.isEmpty
                        ? nombreTipoRegistro(registro.tipo)
                        : '${registro.elementoNombre} · ${nombreTipoRegistro(registro.tipo)}',
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          floatingActionButton: _estadoControlado(registro.estado)
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _finalizar(context, registro),
                  icon: const Icon(Icons.check),
                  label: const Text('Finalizar'),
                ),
          body: ListView(
            // Abajo, hueco para el botón flotante «Finalizar»: si no, tapa
            // los últimos botones y la nota (CEO, 2026-12-11).
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              // Título completo aquí, no en el AppBar -- mismo criterio que
              // registro_detail_screen.dart (el AppBar ya muestra el
              // contexto breve de elemento+tipo, el título grande vive en
              // el cuerpo para no duplicarlo en dos sitios a la vez).
              Text(
                registro.titulo,
                style: Theme.of(context).textTheme.displaySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  EstadoRegistroChip(estado: registro.estado),
                  const SizedBox(width: 8),
                  // Referencia corta del trabajo (diseño 2026-12-22): la
                  // misma que en Pagos, Presupuestos y Documentos.
                  Text(
                    '· ${referenciaTrabajo(registroId)} · ${DateFormat('d MMM yyyy', 'es_ES').format(registro.fecha)}',
                    key: const ValueKey('pro-referencia-trabajo'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Keys explícitas desde aquí -- mismo motivo que en
              // registro_detail_screen.dart (auditoría de estabilidad,
              // noviembre 2026): estos bloques son condicionales y pueden
              // cambiar de presentes a ausentes mientras el profesional
              // tiene la pantalla abierta (el registro.estado o
              // descripcion llegan por el StreamBuilder<Registro?> de
              // arriba); sin clave, eso desplaza PresupuestosSection/
              // CambiosAlcanceSection/PagosSection/ProgresoPago de más
              // abajo y Flutter puede reconciliarlos mal, perdiendo sus
              // datos igual que en el lado de Hogar.
              if (registro.estado == EstadoRegistro.pendienteConfirmacion) ...[
                const AvisoRegistro(
                  key: ValueKey('pro-aviso-pendiente-confirmacion'),
                  mensaje:
                      'Esperando a que el propietario confirme que está terminado.',
                ),
                const SizedBox(height: 16),
              ],
              if (registro.estado == EstadoRegistro.pendientePago) ...[
                const AvisoRegistro(
                  key: ValueKey('pro-aviso-pendiente-pago'),
                  mensaje:
                      'Trabajo confirmado. Falta que se registre el pago para cerrarlo del todo.',
                ),
                const SizedBox(height: 16),
              ],
              if (registro.descripcion != null) ...[
                Text(
                  registro.descripcion!,
                  key: const ValueKey('pro-descripcion'),
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 16),
              ],
              // "Terminado"/"Archivado"/"PendienteConfirmacion" nunca son una
              // opción aquí -- solo se alcanzan a través de "Finalizar"
              // (auditoría de seguridad, octubre 2026). El servidor ya lo
              // bloquea aunque se fuerce desde fuera de la app, pero antes el
              // desplegable seguía mostrando las opciones como tocables en un
              // registro ya cerrado (auditoría de producto, octubre 2026).
              // Ahora, si ya está en un estado controlado, el campo se
              // deshabilita del todo. Autocontenido por el propio
              // InputDecorationTheme, sin Card envolvente (mismo criterio que
              // el lado de Hogar).
              if (_estadoControlado(registro.estado))
                TextFormField(
                  key: ValueKey(registro.estado),
                  initialValue: nombreEstadoRegistro(registro.estado),
                  enabled: false,
                  decoration: InputDecoration(
                    labelText: 'Estado',
                    helperText: switch (registro.estado) {
                      EstadoRegistro.pendienteConfirmacion =>
                        'Esperando confirmación del propietario',
                      EstadoRegistro.pendientePago =>
                        'Trabajo confirmado. Falta que se registre el pago',
                      _ => 'Ya está finalizado',
                    },
                  ),
                )
              else
                DropdownButtonFormField<EstadoRegistro>(
                  initialValue: registro.estado,
                  decoration: const InputDecoration(labelText: 'Estado'),
                  items: _estadosEditables
                      .map(
                        (e) => DropdownMenuItem(
                          value: e,
                          child: Text(nombreEstadoRegistro(e)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      RegistroService.actualizarEstado(
                        casaId,
                        elementoId,
                        registroId,
                        v,
                      );
                    }
                  },
                ),
              if (registro.presupuesto != null) ...[
                const SizedBox(height: 16),
                Card(
                  key: const ValueKey('pro-presupuesto-acordado'),
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Presupuesto acordado',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: context.colors.inkMuted),
                        ),
                        const SizedBox(height: 2),
                        ReparaText.amountFit(
                          '${registro.presupuesto!.euros} €',
                          style: ReparaText.amount(context, large: true),
                        ),
                        const SizedBox(height: 14),
                        ProgresoPago(
                          casaId: casaId,
                          elementoId: elementoId,
                          registroId: registroId,
                          presupuesto: registro.presupuesto!,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              // Garantía que declaró el profesional al terminar (prueba del
              // padre del CEO, diciembre 2026): leída del propio evento,
              // nunca del elemento (esa puede cambiar después).
              if (GarantiaTrabajoPro.tieneContenido(registro)) ...[
                const SizedBox(height: 20),
                GarantiaTrabajoPro(
                  key: const ValueKey('pro-garantia'),
                  registro: registro,
                ),
              ],
              const SizedBox(height: 20),
              PresupuestosSection(
                key: const ValueKey('pro-presupuestos'),
                casaId: casaId,
                elementoId: elementoId,
                registroId: registroId,
                rol: RolEnTrabajo.profesional,
                verificarAcceso: verificarAccesoDocumento,
                registroTitulo: registro.titulo,
                elementoNombre: registro.elementoNombre,
                // El profesional no tiene acceso de lectura a la casa (ver
                // cabecera del archivo) -- casaNombre queda sin dato aquí,
                // el PDF simplemente omite esa línea.
                profesionalNombre: registro.listaProfesionales.isNotEmpty
                    ? registro.listaProfesionales
                          .map((p) => p.nombre)
                          .join(', ')
                    : null,
              ),
              const SizedBox(height: 20),
              // Cita vive bajo profesionales/{uid}/citas -- un único uid,
              // nunca una lista. Con varios profesionales en el mismo
              // trabajo (listaProfesionales), profesionalUid queda null --
              // mismo criterio que la Próxima visita del lado Hogar.
              if (registro.profesionalUid == null)
                EmptyHint(
                  key: const ValueKey('pro-cita'),
                  message: 'La agenda de citas no está disponible cuando el trabajo lo hacen varios profesionales a la vez.',
                  icon: Icons.event_outlined,
                )
              else
                CitaSeccion(
                  key: const ValueKey('pro-cita'),
                  profesionalUid: registro.profesionalUid!,
                  casaId: casaId,
                  registroId: registroId,
                  rol: RolEnTrabajo.profesional,
                  registroCerrado:
                      registro.estado == EstadoRegistro.terminado ||
                      registro.estado == EstadoRegistro.archivado ||
                      registro.estado == EstadoRegistro.pendientePago,
                ),
              const SizedBox(height: 20),
              CambiosAlcanceSection(
                key: const ValueKey('pro-cambios'),
                casaId: casaId,
                elementoId: elementoId,
                registroId: registroId,
                rol: RolEnTrabajo.profesional,
                registroCerrado:
                    registro.estado == EstadoRegistro.terminado ||
                    registro.estado == EstadoRegistro.archivado ||
                    registro.estado == EstadoRegistro.pendientePago,
              ),
              const SizedBox(height: 20),
              PagosSection(
                key: const ValueKey('pro-pagos'),
                casaId: casaId,
                elementoId: elementoId,
                registroId: registroId,
                registroTitulo: registro.titulo,
                presupuesto: registro.presupuesto,
                rol: RolEnTrabajo.profesional,
                verificarAcceso: verificarAccesoDocumento,
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Documentos',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  TextButton.icon(
                    // Presupuesto desde documento (CEO, diciembre 2026): si
                    // lo que se sube es un presupuesto con importe, se
                    // ofrece enviarlo al cliente como presupuesto formal
                    // sin reescribirlo línea a línea.
                    onPressed: () async {
                      final guardado = await iniciarNuevoDocumento(
                        context,
                        casaId: casaId,
                        elementoId: elementoId,
                        registroId: registroId,
                        // Mismo aviso suave que en Hogar si una factura
                        // supera lo acordado (diseño 2026-12-22, 2.8).
                        importeDeReferencia: registro.presupuesto,
                        textoNoCambiaImportes: textoNoCambiaLoQueTeDeben,
                      );
                      if (guardado == null || !context.mounted) return;
                      await ofrecerEnviarComoPresupuesto(
                        context,
                        casaId: casaId,
                        elementoId: elementoId,
                        registroId: registroId,
                        documento: guardado.documento,
                      );
                    },
                    icon: const Icon(Icons.document_scanner_outlined, size: 18),
                    label: const Text('Añadir'),
                  ),
                ],
              ),
              StreamBuilder<List<Documento>>(
                key: const ValueKey('pro-documentos'),
                // elementoId + registroId: las reglas solo dejan al
                // profesional listar si la consulta fija los dos.
                stream: DocumentoService.streamDocumentos(
                  casaId,
                  elementoId: elementoId,
                  registroId: registroId,
                ),
                builder: (context, snapshot) {
                  final documentos = snapshot.data ?? [];
                  if (documentos.isEmpty) {
                    return const EmptyHint(
                      message: 'Sin documentos todavía.',
                      icon: Icons.description_outlined,
                    );
                  }
                  // Cada fila abre la ficha del documento, solo lectura
                  // (CEO, 2026-12-10: «una lista en la que no puedes
                  // entrar»). Pro nunca edita ni borra documentos.
                  final miUid = DocumentoService.uidActual;
                  return IosSection(
                    rows: documentos.map((d) {
                      // Registro compartido (CEO, diciembre 2026):
                      // distinguir lo que sube el cliente de lo tuyo.
                      final subidoPor = textoSubidoPor(d, miUid: miUid);
                      final titulo = tituloVisibleDocumento(d);
                      // Si el título ya sale de la descripción («Cambio ·
                      // …»), no se repite debajo. El presupuesto solo lleva
                      // su tipo como título: su detalle va aquí debajo.
                      final descripcion = titulo == tituloDeOrigenDocumento(d)
                          ? (d.origen == OrigenDocumento.presupuesto
                                ? detalleDeOrigenDocumento(d)
                                : '')
                          : d.descripcionTrabajo?.trim() ?? '';
                      final subtitulo = [
                        if (descripcion.isNotEmpty) descripcion,
                        if (subidoPor == textoSubidoPorCliente) textoSubidoPorCliente,
                      ].join(' · ');
                      return IosRow(
                        key: ValueKey('pro-documento-${d.id}'),
                        icon: Icons.insert_drive_file_outlined,
                        iconColor: context.colors.brand,
                        title: titulo,
                        subtitle: subtitulo.isEmpty ? null : subtitulo,
                        trailing: d.importe != null
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${d.importe!.euros} €',
                                    style: ReparaText.amount(context),
                                  ),
                                  Icon(
                                    Icons.chevron_right,
                                    color: context.colors.inkMuted,
                                    size: 20,
                                  ),
                                ],
                              )
                            : null,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => DocumentoFichaScreen(
                              documento: d,
                              casaId: casaId,
                              subidoPor: subidoPor,
                              verificarAcceso: verificarAccesoDocumento,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
              const SizedBox(height: 20),
              // Compartir resumen + Descargar PDF, al final, debajo de
              // Documentos (CEO, 2026-12-11), mismo patrón visual que las
              // acciones del Resumen de Hogar (Finalizar aquí ya es el
              // botón flotante).
              _CompartirResumenBoton(
                key: const ValueKey('pro-compartir-resumen'),
                casaId: casaId,
                elementoId: elementoId,
                registroId: registroId,
                registro: registro,
              ),
              const SizedBox(height: 10),
              _DescargarPdfBoton(
                key: const ValueKey('pro-descargar-pdf'),
                casaId: casaId,
                elementoId: elementoId,
                registroId: registroId,
                registro: registro,
              ),
              const SizedBox(height: 16),
              Text(
                'Solo ves este trabajo. No tienes acceso al resto de la casa ni a su historial completo.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Texto de «Compartir resumen» en Pro (CEO, 2026-12-11): el mismo que
/// Hogar (_compartirResumen en registro_detail_screen.dart), pero sin el
/// nombre de la casa -- el profesional no tiene lectura de la casa --, con
/// el del elemento (denormalizado en el registro) si lo hay. [pagado] es
/// null si el trabajo no tiene pagos, igual que en Hogar.
String textoResumenTrabajoPro(Registro registro, double? pagado) {
  final contexto = registro.elementoNombre.trim().isEmpty
      ? ''
      : ' · ${registro.elementoNombre.trim()}';
  final partes = <String>['Expediente de "${registro.titulo}"$contexto'];
  if (registro.presupuesto != null) {
    partes.add('Presupuesto: ${registro.presupuesto!.euros} €');
  } else if (registro.coste != null) {
    partes.add('Coste: ${registro.coste!.euros} €');
  }
  if (pagado != null) partes.add('Pagado: ${pagado.euros} €');
  partes.add('Estado: ${nombreEstadoRegistro(registro.estado)}');
  partes.add('Gestionado con Repara.');
  return partes.join('\n');
}

class _CompartirResumenBoton extends StatelessWidget {
  const _CompartirResumenBoton({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
    required this.registro,
    super.key,
  });

  final String casaId;
  final String elementoId;
  final String registroId;
  final Registro registro;

  Future<void> _compartir(BuildContext context) async {
    try {
      // Pagos: lectura permitida al profesional (firestore.rules).
      final pagos = await PagoService.streamPagos(
        casaId,
        elementoId,
        registroId,
      ).first;
      final pagado = pagos.isEmpty
          ? null
          : pagos.fold<double>(0, (acc, p) => acc + p.importe);
      final texto = textoResumenTrabajoPro(registro, pagado);
      final sustituto = RegistroProDetailScreen.debugCompartirOverride;
      if (sustituto != null) {
        await sustituto(texto);
        return;
      }
      if (!context.mounted) return;
      await Share.share(
        texto,
        sharePositionOrigin: Offset.zero & MediaQuery.of(context).size,
      );
    } catch (e) {
      // Decorativo, igual que en Hogar -- un fallo del selector de
      // compartir no debe parecer un error de guardado.
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: () => _compartir(context),
        icon: const Icon(Icons.ios_share_outlined, size: 18),
        label: const Text('Compartir resumen'),
      ),
    );
  }
}

typedef DescargarInformeTrabajo =
    Future<void> Function(
      BuildContext context, {
      required Registro registro,
      required DatosInformeTrabajo datos,
    });

/// «Descargar PDF» (CEO, 2026-12-11): el mismo Informe de intervención que
/// Hogar (RegistroResumenPdf, compartido en repara_ui), disponible en
/// cualquier estado del trabajo. Solo con lo que las reglas ya permiten al
/// profesional: el registro (llega por el stream de la pantalla) y sus
/// pagos, presupuestos, cambios y documentos (firestore.rules: legibles si
/// profesionalUid es el suyo; ver DatosInformeTrabajo).
/// La casa no se lee -- esa parte de la línea de contexto se omite. No es
/// una factura: Pro no emite facturas.
class _DescargarPdfBoton extends StatefulWidget {
  const _DescargarPdfBoton({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
    required this.registro,
    super.key,
  });

  final String casaId;
  final String elementoId;
  final String registroId;
  final Registro registro;

  @override
  State<_DescargarPdfBoton> createState() => _DescargarPdfBotonState();
}

class _DescargarPdfBotonState extends State<_DescargarPdfBoton> {
  bool _generandoPdf = false;

  static Future<void> _descargarInforme(
    BuildContext context, {
    required Registro registro,
    required DatosInformeTrabajo datos,
  }) {
    return RegistroResumenPdf.descargar(
      context,
      registro: registro,
      casaNombre: null,
      pagos: datos.pagos,
      totalPagado: datos.totalPagado,
      presupuestos: datos.presupuestos,
      cambios: datos.cambios,
      documentos: datos.documentos,
      notaCierre: RegistroResumenPdf.notaCierreTrabajo,
    );
  }

  Future<void> _descargarPdf() async {
    setState(() => _generandoPdf = true);
    try {
      final datos = await DatosInformeTrabajo.cargar(
        casaId: widget.casaId,
        elementoId: widget.elementoId,
        registroId: widget.registroId,
      );
      if (!mounted) return;
      final descargar =
          RegistroProDetailScreen.debugDescargarPdfOverride ??
          _descargarInforme;
      await descargar(context, registro: widget.registro, datos: datos);
    } catch (e, st) {
      if (mounted) {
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
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: _generandoPdf ? null : _descargarPdf,
        icon: _generandoPdf
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.picture_as_pdf_outlined, size: 18),
        label: const Text('Descargar PDF'),
      ),
    );
  }
}

bool _estadoControlado(EstadoRegistro e) =>
    e == EstadoRegistro.terminado ||
    e == EstadoRegistro.archivado ||
    e == EstadoRegistro.pendienteConfirmacion ||
    e == EstadoRegistro.pendientePago;

const _estadosEditables = [
  EstadoRegistro.nuevo,
  EstadoRegistro.presupuestado,
  EstadoRegistro.enCurso,
];
