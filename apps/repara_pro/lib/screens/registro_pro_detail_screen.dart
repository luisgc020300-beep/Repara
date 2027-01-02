// apps/repara_pro/lib/screens/registro_pro_detail_screen.dart
//
// Vista de un registro desde el lado del profesional (sección 12 del spec).
// El profesional gestiona estado, presupuestos formales, cambios de alcance
// y documentos -- pero solo de ESTE registro, nunca del resto de la casa ni
// del elemento padre (ver firestore.rules: el acceso está condicionado a
// profesionalUid == su uid, y Registro.elementoNombre va denormalizado para
// no necesitar leer el elemento).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/historial_evento.dart';
import 'package:repara_core/historial_service.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/profesional.dart';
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
import 'package:repara_ui/aviso_pendientes_al_terminar.dart';
import 'package:repara_ui/cambio_alcance_section.dart';
import 'package:repara_ui/documento_ficha.dart';
import 'package:repara_ui/estado_registro_chip.dart';
import 'package:repara_ui/foto_ampliada_screen.dart';
import 'package:repara_ui/ficha_trabajo/actividad_item.dart';
import 'package:repara_ui/ficha_trabajo/acciones_ficha_trabajo.dart';
import 'package:repara_ui/ficha_trabajo/ficha_trabajo_widgets.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/pagos_section.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';
import 'package:repara_ui/presupuestos_section.dart';
import 'package:repara_ui/presupuesto_desde_documento.dart';
import 'package:repara_ui/informe_trabajo_datos.dart';
import 'package:repara_ui/registro_resumen_pdf.dart';
import 'package:repara_ui/terminar_trabajo_sheet.dart';
import 'package:share_plus/share_plus.dart';

import 'citas_pro_screen.dart';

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
    // Presupuesto o cambio sin responder: el cliente ya no podrá
    // contestarlo (QA 2027-01-01, B-02).
    final seguirConPendientes = await confirmarTerminarConPendientes(
      context,
      casaId: casaId,
      elementoId: elementoId,
      registroId: registroId,
      rol: RolEnTrabajo.profesional,
    );
    if (!seguirConPendientes || !context.mounted) return;
    // Mismo aviso no bloqueante que en el lado del propietario: al
    // profesional también le interesa no perder de vista un cobro
    // pendiente, pero no se le impide cerrar el registro por ello.
    if (registro.presupuesto != null) {
      final pagado = await PagoService.totalPagado(
        casaId,
        elementoId,
        registroId,
      );
      if (!estaPagadoDelTodo(pagado, registro.presupuesto!) &&
          context.mounted) {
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
        return _FichaPro(pantalla: this, registro: registro);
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

/// «Compartir» de la ficha: el texto de [textoResumenTrabajoPro] con lo
/// pagado (pagos: lectura permitida al profesional, firestore.rules).
Future<void> _compartirResumenPro(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required String registroId,
  required Registro registro,
}) async {
  try {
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
///
/// Acciones al pie de la ficha (CEO, 2026-12-26): Finalizar (si se puede),
/// Compartir y Descargar PDF con el componente común de repara_ui
/// (AccionesFichaTrabajo), igual que en Hogar.
class _AccionesPro extends StatefulWidget {
  const _AccionesPro({
    required this.casaId,
    required this.elementoId,
    required this.registroId,
    required this.registro,
    required this.onFinalizar,
  });

  final String casaId;
  final String elementoId;
  final String registroId;
  final Registro registro;

  /// null si ahora no se puede finalizar.
  final VoidCallback? onFinalizar;

  @override
  State<_AccionesPro> createState() => _AccionesProState();
}

class _AccionesProState extends State<_AccionesPro> {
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
    return AccionesFichaTrabajo(
      onFinalizar: widget.onFinalizar,
      onCompartir: () => _compartirResumenPro(
        context,
        casaId: widget.casaId,
        elementoId: widget.elementoId,
        registroId: widget.registroId,
        registro: widget.registro,
      ),
      onDescargarPdf: _descargarPdf,
      generandoPdf: _generandoPdf,
      claveFinalizar: const ValueKey('pro-finalizar'),
      claveCompartir: const ValueKey('pro-compartir-resumen'),
      claveDescargarPdf: const ValueKey('pro-descargar-pdf'),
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

// ---------------------------------------------------------------------------
// Ficha común (CEO, 2026-12-22): la misma que Hogar
// ---------------------------------------------------------------------------

/// Ficha del trabajo en Pro con las mismas piezas que Hogar (repara_ui,
/// ficha_trabajo/): cabecera de solo foto (fondo neutro: Pro no lee la
/// casa), bloque de título, Presupuesto / Cobrado / Pendiente, «Qué toca
/// ahora», cajas Información general · Presupuestos · Pagos · Citas ·
/// Documentos (cada una abre su pantalla, CEO 2026-12-30), Finalizar /
/// Compartir / Descargar PDF y el botón fijo «Añadir presupuesto, cita o
/// foto». Mismas secciones y consultas que antes, repartidas por cajas.
class _FichaPro extends StatefulWidget {
  const _FichaPro({required this.pantalla, required this.registro});

  final RegistroProDetailScreen pantalla;
  final Registro registro;

  @override
  State<_FichaPro> createState() => _FichaProState();
}

class _FichaProState extends State<_FichaPro> {
  final _scrollCtrl = ScrollController();

  String get casaId => widget.pantalla.casaId;
  String get elementoId => widget.pantalla.elementoId;
  String get registroId => widget.pantalla.registroId;

  late final Stream<List<Pago>> _pagosStream = PagoService.streamPagos(
    casaId,
    elementoId,
    registroId,
  );
  late final Stream<List<Presupuesto>> _presupuestosStream =
      PresupuestoService.streamPresupuestos(casaId, elementoId, registroId);
  late final Stream<List<CambioAlcance>> _cambiosStream =
      CambioAlcanceService.streamCambios(casaId, elementoId, registroId);
  // elementoId + registroId: las reglas solo dejan al profesional listar
  // documentos si la consulta fija los dos.
  late final Stream<List<Documento>> _documentosStream =
      DocumentoService.streamDocumentos(
        casaId,
        elementoId: elementoId,
        registroId: registroId,
      );
  late Stream<List<Cita>> _citasStream = _streamCitas();

  /// Cita vive bajo profesionales/{uid}/citas -- un único uid. Con varios
  /// profesionales en el mismo trabajo, profesionalUid queda null.
  Stream<List<Cita>> _streamCitas() {
    final uid = widget.registro.profesionalUid;
    if (uid == null) return Stream.value(const <Cita>[]);
    return CitaService.streamCitasCompartidas(
      profesionalUid: uid,
      casaId: casaId,
      registroId: registroId,
    );
  }

  @override
  void didUpdateWidget(covariant _FichaPro oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.registro.profesionalUid != widget.registro.profesionalUid) {
      _citasStream = _streamCitas();
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  /// Ya no admite presupuestos, cambios ni citas nuevas: el servidor los
  /// rechaza también con el trabajo pendiente de confirmar (QA
  /// 2027-01-01, D-07).
  static bool _cerradoDe(Registro r) => !admiteCambiosDeDinero(r.estado);

  bool get _cerrado => _cerradoDe(widget.registro);

  void _finalizar() => widget.pantalla._finalizar(context, widget.registro);

  Future<void> _anadirDocumento({TipoDocumento? tipo}) async {
    final registro = widget.registro;
    final guardado = await iniciarNuevoDocumento(
      context,
      casaId: casaId,
      elementoId: elementoId,
      registroId: registroId,
      tipoInicial: tipo,
      // Mismo aviso suave que en Hogar si una factura supera lo acordado
      // (diseño 2026-12-22, 2.8).
      importeDeReferencia: registro.presupuesto,
      textoNoCambiaImportes: textoNoCambiaLoQueTeDeben,
    );
    if (guardado == null || !mounted) return;
    // Presupuesto desde documento (CEO, diciembre 2026): si lo que se sube
    // es un presupuesto con importe, se ofrece enviarlo como formal.
    await ofrecerEnviarComoPresupuesto(
      context,
      casaId: casaId,
      elementoId: elementoId,
      registroId: registroId,
      documento: guardado.documento,
    );
  }

  /// Hoja «¿Qué quieres añadir?» de Pro. Cada opción abre la hoja o el
  /// flujo que YA existía (no hay formularios nuevos). «Finalizar» no va
  /// aquí: está en el menú ⋮ y al pie de la ficha.
  void _mostrarAnadir(List<Presupuesto> presupuestos) {
    final registro = widget.registro;
    final ultimo = presupuestos.isEmpty ? null : presupuestos.first;
    final hayAceptado = presupuestos.any(
      (p) => p.estado == EstadoPresupuesto.aceptado,
    );
    final puedeCrear =
        ultimo == null || ultimo.estado == EstadoPresupuesto.rechazado;
    mostrarHojaAnadirActualizacion(
      context,
      acciones: [
        if (!_cerrado && hayAceptado)
          AccionAnadir(
            icono: Icons.difference_outlined,
            titulo: 'Cambio de presupuesto',
            subtitulo:
                'Para algo que no estaba previsto. Tu cliente tiene que aceptarlo.',
            onTap: () => mostrarFormularioCambio(
              context,
              casaId: casaId,
              elementoId: elementoId,
              registroId: registroId,
            ),
          )
        else if (!_cerrado && puedeCrear)
          AccionAnadir(
            icono: Icons.request_quote_outlined,
            titulo: ultimo == null ? 'Presupuesto' : 'Nueva versión del presupuesto',
            subtitulo: 'Tu cliente tiene que aceptarlo.',
            onTap: () => mostrarEditorPresupuesto(
              context,
              casaId: casaId,
              elementoId: elementoId,
              registroId: registroId,
              presupuestoAnteriorId: ultimo?.id,
            ),
          ),
        if (!_cerrado && registro.profesionalUid != null)
          AccionAnadir(
            icono: Icons.event_outlined,
            titulo: 'Cita',
            subtitulo: 'Tu cliente puede confirmarla.',
            onTap: () => mostrarEditorCita(
              context,
              trabajo: RegistroProRef(
                casaId: casaId,
                elementoId: elementoId,
                elementoNombre: registro.elementoNombre,
                registroId: registroId,
                registroTitulo: registro.titulo,
                casaNombre: '',
              ),
            ),
          ),
        AccionAnadir(
          icono: Icons.add_a_photo_outlined,
          titulo: 'Fotos',
          subtitulo: 'Antes, durante o al acabar. Las verá tu cliente en Documentos.',
          onTap: () => _anadirDocumento(tipo: TipoDocumento.otro),
        ),
        AccionAnadir(
          icono: Icons.description_outlined,
          titulo: 'Documento',
          subtitulo: 'Informe, factura de material… Lo verá tu cliente. No cambia importes.',
          onTap: _anadirDocumento,
        ),
      ],
    );
  }

  /// «Crear presupuesto» de «Qué toca ahora»: el editor si se puede crear
  /// uno (ninguno o el último rechazado); si hay un borrador u otro caso,
  /// la pantalla Presupuestos, donde se envía.
  void _crearPresupuesto(List<Presupuesto> presupuestos) {
    final ultimo = presupuestos.isEmpty ? null : presupuestos.first;
    final puedeCrear =
        ultimo == null || ultimo.estado == EstadoPresupuesto.rechazado;
    if (!puedeCrear) {
      _abrirSeccion(SeccionFichaTrabajo.presupuestos);
      return;
    }
    unawaited(
      mostrarEditorPresupuesto(
        context,
        casaId: casaId,
        elementoId: elementoId,
        registroId: registroId,
        presupuestoAnteriorId: ultimo?.id,
      ),
    );
  }

  void _accionQueToca(AccionQueToca accion, List<Presupuesto> presupuestos) {
    switch (accion) {
      case AccionQueToca.crearPresupuesto:
        _crearPresupuesto(presupuestos);
      case AccionQueToca.revisarPresupuesto:
        _abrirSeccion(SeccionFichaTrabajo.presupuestos);
      case AccionQueToca.verCita:
        _abrirSeccion(SeccionFichaTrabajo.citas);
      case AccionQueToca.apuntarPago:
        // Pro no apunta pagos (una sola puerta a cobros, 2026-12-22).
        _abrirSeccion(SeccionFichaTrabajo.pagos);
      case AccionQueToca.anadirFactura:
        // Solo se calcula en Hogar sin profesional; por si acaso, la caja.
        _abrirSeccion(SeccionFichaTrabajo.facturas);
    }
  }

  /// Abre la pantalla de una caja (AppBar con su nombre, sin la cabecera).
  /// Por ahora cada una enseña lo que tenía su pestaña; su diseño propio
  /// llega en la parte B.
  void _abrirSeccion(SeccionFichaTrabajo seccion) {
    unawaited(
      abrirSeccionFicha(
        context,
        seccion: seccion,
        registro: widget.registro,
        registroStream: RegistroService.streamRegistro(
          casaId,
          elementoId,
          registroId,
        ),
        builder: (context, registro) =>
            _contenidoSeccion(context, seccion, registro),
      ),
    );
  }

  Widget _contenidoSeccion(
    BuildContext context,
    SeccionFichaTrabajo seccion,
    Registro registro,
  ) {
    switch (seccion) {
      case SeccionFichaTrabajo.informacion:
        return _informacion(context, registro);
      case SeccionFichaTrabajo.presupuestos:
        return _presupuestos(registro);
      case SeccionFichaTrabajo.pagos:
        // Misma cabecera que el resto de cajas; Pro solo ve los pagos.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StreamBuilder<List<Pago>>(
              stream: PagoService.streamPagos(casaId, elementoId, registroId),
              builder: (context, snap) {
                final total = (snap.data ?? const <Pago>[]).fold<double>(
                  0,
                  (a, p) => a + p.importe,
                );
                return CabeceraSeccionFicha(
                  titulo: 'Pagos',
                  resumen: total > 0 ? '${total.euros} €' : null,
                );
              },
            ),
            PagosSection(
              key: const ValueKey('pro-pagos'),
              casaId: casaId,
              elementoId: elementoId,
              registroId: registroId,
              registroTitulo: registro.titulo,
              presupuesto: registro.presupuesto,
              rol: RolEnTrabajo.profesional,
              verificarAcceso: verificarAccesoDocumento,
              mostrarCabecera: false,
            ),
          ],
        );
      case SeccionFichaTrabajo.citas:
        return _citas(registro);
      case SeccionFichaTrabajo.facturas:
        return _facturas(context);
      case SeccionFichaTrabajo.documentos:
        return _documentos(context);
    }
  }

  Widget _menu() => PopupMenuButton<String>(
    key: const ValueKey('pro-menu-ficha'),
    icon: const Icon(Icons.more_vert),
    onSelected: (v) {
      if (v == 'finalizar') _finalizar();
    },
    itemBuilder: (_) => [
      if (!_estadoControlado(widget.registro.estado))
        const PopupMenuItem(value: 'finalizar', child: Text('Finalizar trabajo')),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Presupuesto>>(
      stream: _presupuestosStream,
      builder: (context, presupuestosSnap) => StreamBuilder<List<Pago>>(
        stream: _pagosStream,
        builder: (context, pagosSnap) => StreamBuilder<List<CambioAlcance>>(
          stream: _cambiosStream,
          builder: (context, cambiosSnap) => StreamBuilder<List<Cita>>(
            stream: _citasStream,
            builder: (context, citasSnap) => StreamBuilder<List<Documento>>(
              stream: _documentosStream,
              builder: (context, documentosSnap) => _principal(
                context,
                presupuestos: presupuestosSnap.data ?? const <Presupuesto>[],
                pagos: pagosSnap.data ?? const <Pago>[],
                cambios: cambiosSnap.data ?? const <CambioAlcance>[],
                citas: citasSnap.data ?? const <Cita>[],
                documentos: documentosSnap.data ?? const <Documento>[],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Pantalla principal (diseño de Gemini aprobado por el CEO, 2026-12-30),
  /// la misma que Hogar: cabecera de solo foto, bloque de título, cifras,
  /// «Qué toca ahora», cajas, acciones y el botón fijo de añadir.
  Widget _principal(
    BuildContext context, {
    required List<Presupuesto> presupuestos,
    required List<Pago> pagos,
    required List<CambioAlcance> cambios,
    required List<Cita> citas,
    required List<Documento> documentos,
  }) {
    final registro = widget.registro;
    final tecladoAbierto = MediaQuery.viewInsetsOf(context).bottom > 0;
    final pagado = pagos.fold<double>(0, (a, p) => a + p.importe);
    final queToca = calcularQueTocaAhora(
      rol: RolEnTrabajo.profesional,
      registro: registro,
      presupuestos: presupuestos,
      cambios: cambios,
      citas: citas,
      pagado: pagado,
    );
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: CustomScrollView(
              key: const ValueKey('ficha-pro-scroll'),
              controller: _scrollCtrl,
              physics: const ClampingScrollPhysics(),
              slivers: [
                CabeceraTrabajo(
                  registro: registro,
                  titular: registro.elementoNombre.trim().isEmpty
                      ? nombreTipoRegistro(registro.tipo)
                      : registro.elementoNombre,
                  iconoTitular: iconoTipoRegistro(registro.tipo),
                  menu: _menu(),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      ..._avisos(registro),
                      CifrasFichaTrabajo(
                        rol: RolEnTrabajo.profesional,
                        presupuesto: registro.presupuesto,
                        pagado: pagado,
                        presupuestoPorAceptar: presupuestoPorResponder(
                          presupuestos,
                        )?.total,
                      ),
                      const SizedBox(height: 16),
                      TarjetaQueTocaAhora(
                        queToca: queToca,
                        onAccion: (a) => _accionQueToca(a, presupuestos),
                      ),
                      const SizedBox(height: 16),
                      CajasFichaTrabajo(
                        resumenes: {
                          SeccionFichaTrabajo.informacion:
                              resumenInformacionGeneral(registro: registro),
                          SeccionFichaTrabajo.presupuestos: resumenPresupuestos(
                            rol: RolEnTrabajo.profesional,
                            registro: registro,
                            presupuestos: presupuestos,
                            cambios: cambios,
                          ),
                          SeccionFichaTrabajo.pagos: resumenPagos(
                            rol: RolEnTrabajo.profesional,
                            presupuesto: registro.presupuesto,
                            pagado: pagado,
                          ),
                          SeccionFichaTrabajo.citas: resumenCitas(citas),
                          SeccionFichaTrabajo.facturas: resumenFacturas(
                            facturasFicha(documentos),
                          ),
                          SeccionFichaTrabajo.documentos: resumenDocumentos(
                            documentosRestoFicha(documentos).length,
                          ),
                        },
                        onAbrir: _abrirSeccion,
                      ),
                      const SizedBox(height: 20),
                      // Finalizar, Compartir y Descargar PDF: las mismas
                      // tarjetas que en Hogar (CEO, 2026-12-26). La
                      // confirmación sigue en _finalizar.
                      _AccionesPro(
                        casaId: casaId,
                        elementoId: elementoId,
                        registroId: registroId,
                        registro: registro,
                        onFinalizar: _estadoControlado(registro.estado)
                            ? null
                            : _finalizar,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Solo ves este trabajo. No tienes acceso al resto de la casa ni a su historial completo.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ]),
                  ),
                ),
              ],
            ),
          ),
          if (!tecladoAbierto && registro.estado != EstadoRegistro.archivado)
            BotonAnadirActualizacion(
              texto: textoBotonAnadirFichaPro,
              onPressed: () => _mostrarAnadir(presupuestos),
            ),
        ],
      ),
    );
  }

  List<Widget> _avisos(Registro registro) => [
    if (registro.estado == EstadoRegistro.pendienteConfirmacion) ...[
      const AvisoRegistro(
        key: ValueKey('pro-aviso-pendiente-confirmacion'),
        mensaje: 'Esperando a que el propietario confirme que está terminado.',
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
  ];

  /// Pantalla «Información general» (parte B, CEO 2026-12-30): el trabajo
  /// (con la garantía que declaró el profesional), fotos y actividad.
  Widget _informacion(BuildContext context, Registro registro) {
    final fotos = [...registro.fotos, ...registro.fotosFinalizacion];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // (1) Profesional: en Pro es quien mira, así que no se repite.
        // (2) El trabajo. Sin enlace al elemento: Pro no lee la casa.
        const TituloBloqueFicha('El trabajo'),
        // El estado lo marcan los hechos cuando ya hay presupuesto aceptado
        // (CEO, 2026-12-22): el desplegable solo queda antes de eso, y nunca
        // con un estado al que solo se llega con «Finalizar».
        if (!_estadoControlado(registro.estado) &&
            !estadoLoMarcanLosHechos(registro)) ...[
          DropdownButtonFormField<EstadoRegistro>(
            key: const ValueKey('pro-estado'),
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
          const SizedBox(height: 16),
        ],
        BloqueElTrabajo(
          key: const ValueKey('pro-el-trabajo'),
          registro: registro,
        ),
        // (3) Fotos: las del cliente y las del final del trabajo. Las que
        // añade el profesional van a Documentos, como siempre.
        const TituloBloqueFicha('Fotos'),
        BloqueFotosFicha(
          key: const ValueKey('pro-fotos'),
          fotos: fotos,
          antes: registro.fotosCabecera?.antes,
          despues: registro.fotosCabecera?.despues,
          onAbrir: (i) => Navigator.push<void>(
            context,
            MaterialPageRoute<void>(
              builder: (_) => FotoAmpliadaScreen(url: fotos[i]),
            ),
          ),
          onAnadir: () => _anadirDocumento(tipo: TipoDocumento.otro),
        ),
        // (4) Actividad: el título lo pone «Actividad reciente».
        const SizedBox(height: 24),
        StreamBuilder<List<HistorialEvento>>(
          key: const ValueKey('pro-actividad-reciente'),
          // Pedido aquí y no guardado en el estado: cada vez que se abre la
          // pantalla se escucha de nuevo (el servicio lo comparte).
          stream: HistorialService.streamHistorial(
            casaId,
            elementoId,
            registroId,
          ),
          builder: (context, snap) {
            final items = construirActividad(
              registro,
              snap.data ?? const <HistorialEvento>[],
            );
            return ActividadRecientePro(
              items: items,
              cargando: !snap.hasData && !snap.hasError,
              onVerTodo: () => Navigator.push<void>(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => _ActividadCompletaPro(items: items),
                ),
              ),
              onTapItem: (item) {
                final destino = seccionDeActividad(item.categoria);
                if (destino != null) _abrirSeccion(destino);
              },
            );
          },
        ),
        const SizedBox(height: 16),
        Text(
          'Solo ves este trabajo. No tienes acceso al resto de la casa ni a su historial completo.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  /// Pantalla «Presupuestos»: presupuestos y cambios juntos, lo pendiente
  /// primero, con «+ Nuevo presupuesto» o «+ Cambio de presupuesto».
  Widget _presupuestos(Registro registro) {
    return SeccionPresupuestosFicha(
      key: const ValueKey('pro-presupuestos'),
      rol: RolEnTrabajo.profesional,
      casaId: casaId,
      elementoId: elementoId,
      registro: registro,
      verificarAcceso: verificarAccesoDocumento,
      // Presupuestos subidos como documento y no enviados como formales:
      // aquí y no en Documentos (CEO, 2027-01-02).
      debajo: StreamBuilder<List<Documento>>(
        stream: _streamDocumentosTrabajo(),
        builder: (context, snap) {
          final docs = presupuestosDocumentoFicha(snap.data ?? const []);
          if (docs.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: ReparaSpace.s3),
            child: _listaDocumentos(context, docs),
          );
        },
      ),
      acciones: [
        if (!_cerradoDe(registro))
          StreamBuilder<List<Presupuesto>>(
            stream: PresupuestoService.streamPresupuestos(
              casaId,
              elementoId,
              registroId,
            ),
            builder: (context, snap) {
              final presupuestos = snap.data ?? const <Presupuesto>[];
              final ultimo = presupuestos.isEmpty ? null : presupuestos.first;
              final hayAceptado = presupuestos.any(
                (p) => p.estado == EstadoPresupuesto.aceptado,
              );
              final puedeCrear =
                  ultimo == null || ultimo.estado == EstadoPresupuesto.rechazado;
              if (hayAceptado) {
                return BotonAnadirSeccion(
                  texto: textoAnadirCambio,
                  onPressed: () => mostrarFormularioCambio(
                    context,
                    casaId: casaId,
                    elementoId: elementoId,
                    registroId: registroId,
                  ),
                );
              }
              if (!puedeCrear) return const SizedBox.shrink();
              return BotonAnadirSeccion(
                texto: textoAnadirSeccion(
                  SeccionFichaTrabajo.presupuestos,
                  RolEnTrabajo.profesional,
                )!,
                onPressed: () => mostrarEditorPresupuesto(
                  context,
                  casaId: casaId,
                  elementoId: elementoId,
                  registroId: registroId,
                  presupuestoAnteriorId: ultimo?.id,
                ),
              );
            },
          ),
      ],
    );
  }

  /// Pantalla «Citas», con «+ Nueva cita».
  Widget _citas(Registro registro) {
    return SeccionCitasFicha(
      key: const ValueKey('pro-cita'),
      rol: RolEnTrabajo.profesional,
      casaId: casaId,
      registro: registro,
      // Editar o cancelar una cita futura: la acción real del detalle.
      onEditarCita: (cita) => mostrarEditorCita(context, cita: cita),
      acciones: [
        if (!_cerradoDe(registro) && registro.profesionalUid != null)
          BotonAnadirSeccion(
            texto: textoAnadirSeccion(
              SeccionFichaTrabajo.citas,
              RolEnTrabajo.profesional,
            )!,
            onPressed: () => mostrarEditorCita(
              context,
              trabajo: RegistroProRef(
                casaId: casaId,
                elementoId: elementoId,
                elementoNombre: registro.elementoNombre,
                registroId: registroId,
                registroTitulo: registro.titulo,
                casaNombre: '',
              ),
            ),
          ),
      ],
    );
  }

  /// Borra un documento que subió el propio profesional, con confirmación.
  Future<void> _eliminarDocumento(BuildContext context, Documento d) async {
    final confirmar = await AppDialog.confirmText(
      context,
      title: '¿Eliminar este documento?',
      message:
          'Tu cliente dejará de verlo. No cambia importes ni el trabajo.',
      confirmLabel: 'Eliminar',
    );
    if (!confirmar || !context.mounted) return;
    try {
      await DocumentoService.eliminarDocumentoPropio(casaId, d);
      if (context.mounted) {
        AppError.showSuccess(context, 'Documento eliminado.');
      }
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo eliminar el documento.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  /// Documentos del trabajo (elementoId + registroId: las reglas solo
  /// dejan al profesional listarlos si la consulta fija los dos). Pedido en
  /// cada pantalla para escucharlo de nuevo en cada visita (el servicio lo
  /// comparte).
  Stream<List<Documento>> _streamDocumentosTrabajo() =>
      DocumentoService.streamDocumentos(
        casaId,
        elementoId: elementoId,
        registroId: registroId,
      );

  /// Pantalla «Facturas» (CEO, 2027-01-02): las facturas del trabajo que
  /// se suben como documento, con «+ Añadir factura». Los justificantes de
  /// pago siguen en Pagos.
  Widget _facturas(BuildContext context) {
    return StreamBuilder<List<Documento>>(
      key: const ValueKey('pro-facturas'),
      stream: _streamDocumentosTrabajo(),
      builder: (context, snap) {
        final facturas = facturasFicha(snap.data ?? const []);
        final total = facturas.fold<double>(0, (a, d) => a + (d.importe ?? 0));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CabeceraSeccionFicha(
              titulo: 'Facturas',
              resumen: total > 0 ? '${total.euros} €' : null,
              acciones: [
                BotonAnadirSeccion(
                  texto: textoAnadirSeccion(
                    SeccionFichaTrabajo.facturas,
                    RolEnTrabajo.profesional,
                  )!,
                  onPressed: () =>
                      _anadirDocumento(tipo: TipoDocumento.factura),
                ),
              ],
            ),
            if (facturas.isEmpty)
              const EmptyHint(
                message: 'Sin facturas todavía.',
                icon: Icons.receipt_long_outlined,
              )
            else
              _listaDocumentos(context, facturas),
          ],
        );
      },
    );
  }

  Widget _documentos(BuildContext context) {
    return StreamBuilder<List<Documento>>(
      key: const ValueKey('pro-documentos'),
      stream: _streamDocumentosTrabajo(),
      builder: (context, snapshot) {
        // Sin facturas ni presupuestos: ya tienen su caja.
        final documentos = documentosRestoFicha(snapshot.data ?? const []);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CabeceraSeccionFicha(
              titulo: 'Documentos',
              resumen: documentos.isEmpty ? null : '${documentos.length}',
              acciones: [
                BotonAnadirSeccion(
                  texto: textoAnadirSeccion(
                    SeccionFichaTrabajo.documentos,
                    RolEnTrabajo.profesional,
                  )!,
                  onPressed: _anadirDocumento,
                ),
              ],
            ),
            if (documentos.isEmpty)
              const EmptyHint(
                message: 'Sin documentos todavía.',
                icon: Icons.description_outlined,
              )
            else
              _listaDocumentos(context, documentos),
          ],
        );
      },
    );
  }

  /// Filas de documentos: cada una abre la ficha del documento, solo
  /// lectura (CEO, 2026-12-10: «una lista en la que no puedes entrar»).
  /// Pro no edita documentos; solo borra los suyos.
  Widget _listaDocumentos(BuildContext context, List<Documento> documentos) {
    final miUid = DocumentoService.uidActual;
    return IosSection(
      rows: documentos.map((d) {
        // Registro compartido (CEO, diciembre 2026): distinguir lo que sube
        // el cliente de lo tuyo.
        final subidoPor = textoSubidoPor(d, miUid: miUid);
        // Siempre dice qué es («Factura · 23 dic», «Justificante de pago ·
        // 400,00 €»…; CEO, 2026-12-31); debajo, proveedor si aporta y quién
        // lo subió.
        final titulo = tituloDocumentoFicha(d);
        final subtitulo = subtituloDocumentoFicha(d, autor: subidoPor) ?? '';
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
                // Solo lo que subió él (documento equivocado, CEO
                // 2027-01-01); nunca lo del propietario.
                acciones: documentoSubidoPorMi(d, miUid)
                    ? [
                        AccionDocumento(
                          icono: Icons.delete_outline,
                          titulo: 'Eliminar',
                          destructiva: true,
                          alPulsar: () => _eliminarDocumento(context, d),
                        ),
                      ]
                    : const [],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// «Ver todo» de la actividad: el historial completo del trabajo, con las
/// mismas filas que «Actividad reciente».
class _ActividadCompletaPro extends StatelessWidget {
  const _ActividadCompletaPro({required this.items});

  final List<ActividadItem> items;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Actividad')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ActividadRecientePro(
            items: items,
            maximo: items.length,
            mostrarVerTodo: false,
            onVerTodo: () {},
            onTapItem: (_) {},
          ),
        ],
      ),
    );
  }
}
