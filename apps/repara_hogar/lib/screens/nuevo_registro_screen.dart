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
// documento escaneado (nuevo_documento_flow.dart). Desde 2027-01-02 el
// escaneo abre ESTE formulario: la IA autorellena estos mismos campos y los
// datos propios de la factura (NIF, número de referencia...) van en
// «Datos del documento», plegada al final.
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
//
// Un solo formulario para crear, editar y crear escaneando (CEO,
// 2027-01-02): «Editar evento» abre ESTA pantalla con los mismos campos en
// el mismo orden (antes era otra hoja, editar_registro_sheet.dart), y al
// escanear un documento en un elemento se abre relleno con lo que propone
// la IA y con el documento adjunto arriba (documento_adjunto.dart). Al
// editar, lo que no se puede cambiar se muestra deshabilitado con el
// porqué, nunca oculto:
// - Tipo, si hay un profesional conectado (profesionalUid): el perfil
//   público del profesional cuenta sus trabajos por tipo
//   (onRegistroTerminadoActualizaPerfilPublico, functions/index.js).
// - «¿Lo hace un profesional de Repara Pro?»: se cambia invitando o
//   quitando al profesional desde la ficha.
// - «¿Ya se ha realizado?» pasa a ser el estado, que se cambia desde la
//   ficha.
// Al editar nunca se escriben esConProfesional, estado, profesionalUid,
// presupuesto ni presupuestoAceptadoId; en un registro CON profesional
// tampoco coste, profesionales ni plazos (viven en presupuesto/
// profesionalUid, con sus propias pantallas) -- igual que la hoja de antes.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/importe_entrada.dart';
import 'package:repara_core/registro.dart';

import 'package:repara_core/registro_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/confirmar_salida_formulario.dart';
import 'package:repara_ui/documento_adjunto.dart';
import 'package:repara_ui/estado_registro_chip.dart';
import 'package:repara_ui/importe_se_guardara.dart';
import 'package:repara_ui/seccion_formulario.dart';
import '../models/casa.dart';
import '../services/contacto_service.dart';
import '../widgets/selector_profesional_field.dart';
import 'registro_detail_screen.dart';

/// Explicaciones de los campos que no se pueden cambiar al editar.
const textoTipoLoPusoElProfesional = 'Lo ha puesto el profesional';
const textoConProfesionalSeCambiaEnLaFicha =
    'Para cambiarlo, invita o quita al profesional desde la ficha';
const textoEstadoSeCambiaEnLaFicha = 'El estado se cambia desde la ficha';

Future<void> abrirNuevoRegistroScreen(
  BuildContext context, {
  required Casa casa,
  required String elementoId,
  required String elementoNombre,
  Registro? plantilla,
  DocumentoAdjunto? documento,
}) {
  return Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => NuevoRegistroScreen(
        casa: casa,
        casaId: casa.id,
        elementoId: elementoId,
        elementoNombre: elementoNombre,
        plantilla: plantilla,
        documento: documento,
      ),
    ),
  );
}

/// «Editar evento»: el mismo formulario que al crearlo, relleno.
Future<void> abrirEditarRegistroScreen(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required Registro registro,
}) {
  return Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => NuevoRegistroScreen(
        casaId: casaId,
        elementoId: elementoId,
        elementoNombre: registro.elementoNombre,
        existente: registro,
      ),
    ),
  );
}

class NuevoRegistroScreen extends StatefulWidget {
  const NuevoRegistroScreen({
    required this.casaId,
    required this.elementoId,
    required this.elementoNombre,
    this.casa,
    this.plantilla,
    this.existente,
    this.documento,
    super.key,
  }) : assert(
         existente == null || (plantilla == null && documento == null),
         'Al editar no hay plantilla ni documento escaneado',
       );

  final String casaId;

  /// Para entrar en la ficha tras crear un evento con profesional; al
  /// editar no hace falta.
  final Casa? casa;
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

  /// Evento a editar (null = crear uno nuevo).
  final Registro? existente;

  /// Documento escaneado: el formulario llega relleno con lo que propone la
  /// IA y, al guardar, también se guarda el documento.
  final DocumentoAdjunto? documento;

  @override
  State<NuevoRegistroScreen> createState() => _NuevoRegistroScreenState();
}

class _NuevoRegistroScreenState extends State<NuevoRegistroScreen> {
  late TipoRegistro _tipo;
  // Para que _hayCambiosSinGuardar() sepa comparar contra el valor con el
  // que arrancó el formulario -- que al repetir un mantenimiento ya no es
  // necesariamente TipoRegistro.reparacion.
  late final TipoRegistro _tipoInicial = _tipo;
  late final TextEditingController _tituloCtrl;
  late final TextEditingController _descripcionCtrl;
  late final TextEditingController _costeCtrl;
  late List<ProfesionalRegistro> _profesionales;
  late final TextEditingController _plazoFrecuenciaCtrl;
  late final TextEditingController _plazoImporteCtrl;
  late DateTime _fecha;
  // Para poder comparar más tarde si el usuario llegó a tocar la fecha --
  // comparar contra un nuevo DateTime.now() en ese momento nunca sería
  // igual (difieren los milisegundos), así que se guarda el valor inicial
  // real en vez de repetir la llamada.
  late final DateTime _fechaInicial = _fecha;
  // "Repetir mantenimiento" siempre abre el flujo simple -- aunque el
  // registro original fuera con profesional (presupuesto/invitación
  // real), repetirlo no debe reactivar ese proceso formal por su cuenta;
  // el usuario puede volver a activar el interruptor si quiere.
  late bool _esConProfesional;
  late bool _pagaAPlazos;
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

  // Documento escaneado (CEO, 2027-01-02).
  DatosDocumentoForm? _datosDocumento;
  // «Revísalo»: campos que ha rellenado la IA y el usuario aún no ha tocado.
  final Set<String> _revisar = {};
  // «¿Ya está pagada?» (QA 2027-01-01, B-04): sí por defecto.
  bool _yaPagada = true;
  // Lo ya creado en un intento que falló después: el reintento no lo
  // duplica (QA 2027-01-01, J-05).
  String? _registroCreadoId;
  List<String>? _urlsSubidas;

  bool get _editando => widget.existente != null;

  /// Sin profesional conectado, el tipo se puede cambiar (ver cabecera).
  bool get _tipoEditable => widget.existente?.profesionalUid == null;

  void _revisado(String campo) {
    if (_revisar.contains(campo)) setState(() => _revisar.remove(campo));
  }

  bool get _preguntarSiPagada =>
      !_esConProfesional &&
      _yaRealizado &&
      (_datosDocumento?.preguntarSiPagada(importeDe(_costeCtrl.text)) ??
          false);

  @override
  void initState() {
    super.initState();
    final existente = widget.existente;
    final plantilla = widget.plantilla;
    final documento = widget.documento;
    final sugerencia = documento?.sugerencia;
    if (existente != null) {
      _tipo = existente.tipo;
      _tituloCtrl = TextEditingController(text: existente.titulo);
      _descripcionCtrl = TextEditingController(
        text: existente.descripcion ?? '',
      );
      _costeCtrl = TextEditingController(
        text: existente.coste == null
            ? ''
            : importeParaEditar(existente.coste!),
      );
      // Parte de la lista actual (o, en un registro antiguo, del único
      // profesional de texto libre -- ver Registro.listaProfesionales).
      _profesionales = List.of(existente.listaProfesionales);
      _plazoFrecuenciaCtrl = TextEditingController(
        text: existente.plazoFrecuenciaMeses?.toString() ?? '',
      );
      _plazoImporteCtrl = TextEditingController(
        text: existente.plazoImporte == null
            ? ''
            : importeParaEditar(existente.plazoImporte!),
      );
      _pagaAPlazos = existente.plazoFrecuenciaMeses != null;
      _fecha = existente.fecha;
      _esConProfesional = existente.esConProfesional;
      return;
    }
    _plazoFrecuenciaCtrl = TextEditingController();
    _plazoImporteCtrl = TextEditingController();
    _pagaAPlazos = false;
    _esConProfesional = false;
    if (documento != null) {
      _datosDocumento = DatosDocumentoForm(documento);
      _tipo = documento.tipoRegistroSugerido;
      _tituloCtrl = TextEditingController(
        text: documento.tituloEventoSugerido,
      );
      _descripcionCtrl = TextEditingController(
        text: sugerencia?.descripcionTrabajo ?? '',
      );
      _costeCtrl = TextEditingController(
        text: sugerencia?.importe == null
            ? ''
            : importeParaEditar(sugerencia!.importe!),
      );
      _fecha = sugerencia?.fecha ?? DateTime.now();
      _profesionales = _profesionalesDelDocumento(documento);
      if (documento.revisar) {
        _revisar.addAll([
          'tipo',
          'titulo',
          if (_descripcionCtrl.text.isNotEmpty) 'descripcion',
          if (_costeCtrl.text.isNotEmpty) 'coste',
          if (sugerencia?.fecha != null) 'fecha',
          if (_profesionales.isNotEmpty) 'profesionales',
        ]);
      }
      return;
    }
    _tipo = plantilla?.tipo ?? TipoRegistro.reparacion;
    _tituloCtrl = TextEditingController(text: plantilla?.titulo ?? '');
    _descripcionCtrl = TextEditingController(text: plantilla?.descripcion ?? '');
    _costeCtrl = TextEditingController();
    _fecha = DateTime.now();
    // listaProfesionales ya resuelve el fallback a los campos heredados
    // (profesionalNombre/profesionalContacto) de un registro antiguo --
    // mismo criterio que el resto de la app, ver Registro.listaProfesionales.
    _profesionales = plantilla == null
        ? []
        : List.of(plantilla.listaProfesionales);
  }

  /// Quién lo hizo: el contacto que coincide con el emisor del documento
  /// (con su teléfono, en cuanto se carga) o el nombre tal cual lo lee la IA.
  List<ProfesionalRegistro> _profesionalesDelDocumento(
    DocumentoAdjunto documento,
  ) {
    final contacto = documento.contactoSugerido;
    if (contacto != null) {
      unawaited(_completarTelefonoContacto(contacto.id));
      return [
        ProfesionalRegistro(nombre: contacto.nombre, contactoId: contacto.id),
      ];
    }
    final emisor = documento.sugerencia?.proveedor?.trim();
    if (emisor == null || emisor.isEmpty) return [];
    return [ProfesionalRegistro(nombre: emisor)];
  }

  Future<void> _completarTelefonoContacto(String contactoId) async {
    try {
      final contactos = await ContactoService.streamContactos(
        widget.casaId,
      ).first;
      if (!mounted) return;
      for (final c in contactos) {
        if (c.id != contactoId) continue;
        setState(() {
          _profesionales = [
            for (final p in _profesionales)
              p.contactoId == contactoId
                  ? ProfesionalRegistro(
                      nombre: p.nombre,
                      telefono: c.telefono,
                      contactoId: contactoId,
                    )
                  : p,
          ];
        });
        return;
      }
    } catch (_) {
      // Sin teléfono: el contacto queda elegido igualmente.
    }
  }

  @override
  void dispose() {
    _tituloCtrl.dispose();
    _descripcionCtrl.dispose();
    _costeCtrl.dispose();
    _plazoFrecuenciaCtrl.dispose();
    _plazoImporteCtrl.dispose();
    _datosDocumento?.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final titulo = _tituloCtrl.text.trim();
    if (titulo.isEmpty) {
      setState(() => _mostrarErrorTitulo = true);
      AppError.show(
        context,
        widget.existente?.profesionalUid != null
            ? 'Escribe un título para el trabajo.'
            : 'Escribe un título para el evento.',
      );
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
    final datos = _datosDocumento;
    if (datos != null && !datos.validarImportes()) {
      setState(() {});
      return;
    }
    if (_editando) return _guardarCambios(titulo);
    if (datos != null && _registroCreadoId == null) {
      final seguir = await confirmarSiDocumentoDuplicado(
        context,
        casaId: widget.casaId,
        proveedor: _esConProfesional
            ? null
            : nombresProfesionales(_profesionales),
        importe: _esConProfesional ? null : importeDe(_costeCtrl.text),
        fecha: _fecha,
        elementoId: widget.elementoId,
      );
      if (!seguir || !mounted) return;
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
      // Con documento, el archivo se sube antes de crear el evento, en la
      // misma carpeta que usaba la revisión del documento.
      final documento = widget.documento;
      List<String> urls = const [];
      if (documento != null) {
        urls = _urlsSubidas ??= await subirPaginasDocumento(
          widget.casaId,
          documento.paginas,
          elementoId: widget.elementoId,
        );
      }
      final String nuevoId;
      final yaCreado = _registroCreadoId;
      if (yaCreado != null) {
        nuevoId = yaCreado;
      } else {
        nuevoId = await RegistroService.crear(
          widget.casaId,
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
            // Como hacía la revisión del documento: el vencimiento del
            // documento es la garantía del evento.
            garantiaHasta: datos?.fechaVencimiento,
          ),
          createdBy: uid,
        );
        _registroCreadoId = nuevoId;
        // Solo tras confirmar que la creación salió bien -- nunca si falla o
        // si el usuario cancela antes de llegar aquí. _guardando ya impide que
        // un doble toque dispare esta rama dos veces (ver onPressed más abajo).
        unawaited(AnalyticsService.workCreated(tipo: _tipo.name));
      }
      if (documento != null && datos != null) {
        final guardado = await archivarDocumentoAdjunto(
          casaId: widget.casaId,
          elementoId: widget.elementoId,
          registroId: nuevoId,
          documento: datos.construir(
            urls: urls,
            paginas: documento.paginas,
            fecha: _fecha,
            proveedor: nombresProfesionales(profesionales),
            importe: _esConProfesional ? null : coste,
            descripcion: _descripcionCtrl.text.trim().isEmpty
                ? null
                : _descripcionCtrl.text.trim(),
            elementoId: widget.elementoId,
            registroId: nuevoId,
            habitacionId: null,
            creadoPorIA: documento.creadoPorIA,
          ),
          registrarPago: _preguntarSiPagada && _yaPagada,
        );
        if (mounted) {
          AppError.showSuccess(
            context,
            mensajeDocumentoArchivado(pagoFallido: guardado.pagoFallido),
          );
        }
      }
      if (!mounted) return;
      _guardadoConExito = true;
      final casa = widget.casa;
      if (_esConProfesional && casa != null) {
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
              casa: casa,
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

  /// Guardar al editar: lo mismo que escribía la hoja de edición de antes.
  Future<void> _guardarCambios(String titulo) async {
    final existente = widget.existente!;
    setState(() => _guardando = true);
    final descripcion = _descripcionCtrl.text.trim();
    // Se escribe explícitamente null (no se omite la clave) cuando el
    // campo queda vacío -- RegistroService.actualizar() pasa el mapa tal
    // cual a Firestore.update(), que solo toca las claves presentes: una
    // clave ausente deja el valor anterior intacto, así que borrar el
    // texto de un campo y guardar debe mandar null explícito, no omitirlo.
    final cambios = <String, dynamic>{
      'titulo': titulo,
      'descripcion': descripcion.isEmpty ? null : descripcion,
      // Mismo formato que Registro.toMap.
      'fecha': Timestamp.fromDate(_fecha),
      if (_tipoEditable) 'tipo': _tipo.name,
    };
    if (!existente.esConProfesional) {
      cambios['coste'] = importeDe(_costeCtrl.text);
      // Lista vacía (no null) cuando se quitan todos -- Registro.fromDoc la
      // lee igual de bien y así el campo antiguo no "resucita" ningún nombre.
      cambios['profesionales'] = _profesionales.map((p) => p.toMap()).toList();
      cambios['profesionalNombre'] = nombresProfesionales(_profesionales);
      cambios['profesionalContacto'] = telefonoPrincipalProfesionales(
        _profesionales,
      );
      final frecuencia = _pagaAPlazos
          ? int.tryParse(_plazoFrecuenciaCtrl.text)
          : null;
      final importePlazo = _pagaAPlazos
          ? importeDe(_plazoImporteCtrl.text)
          : null;
      // Los dos van juntos -- si falta cualquiera, se borran los dos (ver
      // comentario de plazoFrecuenciaMeses en models/registro.dart).
      final plazoCompleto = frecuencia != null && importePlazo != null;
      cambios['plazoFrecuenciaMeses'] = plazoCompleto ? frecuencia : null;
      cambios['plazoImporte'] = plazoCompleto ? importePlazo : null;
    }
    try {
      await RegistroService.actualizar(
        widget.casaId,
        widget.elementoId,
        existente.id,
        cambios,
      );
      _guardadoConExito = true;
      if (mounted) Navigator.pop(context);
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudieron guardar los cambios.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _elegirFecha() async {
    final hoy = DateTime.now();
    final elegida = await showDatePicker(
      context: context,
      // Una fecha guardada (o leída del documento) posterior a hoy no puede
      // ser la inicial con lastDate = hoy.
      initialDate: _fecha.isAfter(hoy) ? hoy : _fecha,
      firstDate: DateTime(2000),
      lastDate: hoy,
    );
    if (elegida != null) {
      setState(() {
        _fecha = elegida;
        _revisar.remove('fecha');
      });
    }
  }

  // Solo al crear, igual que el formulario de elemento: al editar no se
  // pregunta (la hoja de edición de antes tampoco lo hacía).
  bool _hayCambiosSinGuardar() =>
      !_guardadoConExito &&
      !_editando &&
      (widget.documento != null ||
          _tituloCtrl.text.trim().isNotEmpty ||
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

  /// Texto pequeño en gris bajo un campo (explicaciones).
  Widget _nota(BuildContext context, String texto, {Key? key}) => Text(
    texto,
    key: key,
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: context.colors.inkMuted,
    ),
  );

  String get _tituloPantalla {
    if (_editando) {
      return widget.existente!.profesionalUid == null
          ? 'Editar evento'
          : 'Editar trabajo';
    }
    return widget.plantilla == null ? 'Añadir evento' : 'Repetir mantenimiento';
  }

  (String, String) get _encabezado {
    if (_editando) {
      return (
        _tituloPantalla,
        'Corrige o completa los datos y guarda los cambios.',
      );
    }
    final documento = widget.documento;
    if (documento != null) {
      return documento.sugerencia != null
          ? (
              'Hemos preparado los datos de tu documento',
              'Revisa los datos y corrige lo que haga falta antes de guardar.',
            )
          : (
              'No hemos podido leer el documento automáticamente',
              'Rellena los datos a mano.',
            );
    }
    return widget.plantilla == null
        ? ('Añade un evento a mano', 'Rellena los datos del evento o incidencia.')
        : (
            'Repetir mantenimiento',
            'Revisa estos datos y completa la fecha y el importe '
                'de este nuevo mantenimiento.',
          );
  }

  @override
  Widget build(BuildContext context) {
    final existente = widget.existente;
    final documento = widget.documento;
    final datos = _datosDocumento;
    final (titular, subtitulo) = _encabezado;
    final conProfesionalConectado = existente?.profesionalUid != null;
    return ConfirmarSalidaFormulario(
      hayCambiosSinGuardar: _hayCambiosSinGuardar,
      child: Scaffold(
        appBar: AppBar(title: Text(_tituloPantalla)),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(ReparaSpace.s4),
            children: [
              Text(titular, style: Theme.of(context).textTheme.displaySmall),
              const SizedBox(height: ReparaSpace.s1),
              Text(subtitulo, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: ReparaSpace.s4),
              if (documento != null) ...[
                CabeceraDocumentoAdjunto(documento: documento),
                const SizedBox(height: ReparaSpace.s4),
              ],
              SeccionFormulario(
                titulo: 'Tipo de evento',
                children: [
                  ConRevisalo(
                    mostrar: _revisar.contains('tipo'),
                    child: Wrap(
                      key: const ValueKey('registro-tipos'),
                      spacing: ReparaSpace.s2,
                      runSpacing: ReparaSpace.s2,
                      children: TipoRegistro.values.map((t) {
                        return ChoiceChip(
                          label: Text(nombreTipoRegistro(t)),
                          selected: _tipo == t,
                          // Deshabilitado (no oculto) si no se puede cambiar.
                          onSelected: _tipoEditable
                              ? (_) => setState(() {
                                  _tipo = t;
                                  _revisar.remove('tipo');
                                })
                              : null,
                        );
                      }).toList(),
                    ),
                  ),
                  if (!_tipoEditable) ...[
                    const SizedBox(height: ReparaSpace.s1),
                    _nota(
                      context,
                      textoTipoLoPusoElProfesional,
                      key: const ValueKey('registro-tipo-bloqueado'),
                    ),
                  ],
                  SwitchListTile(
                    key: const ValueKey('registro-con-profesional'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('¿Lo hace un profesional de Repara Pro?'),
                    subtitle: Text(
                      _editando
                          ? textoConProfesionalSeCambiaEnLaFicha
                          : 'Solo si vas a invitar a alguien con cuenta en Repara Pro: '
                                'podrá enviarte un presupuesto formal, cobrar y confirmar '
                                'cuando termine. Lo invitas justo después de guardar '
                                'este evento, no en esta pantalla.',
                    ),
                    value: _esConProfesional,
                    onChanged: _editando
                        ? null
                        : (v) => setState(() => _esConProfesional = v),
                  ),
                ],
              ),
              const SizedBox(height: ReparaSpace.s4),
              SeccionFormulario(
                titulo: conProfesionalConectado
                    ? 'Información del trabajo'
                    : 'Información del evento',
                children: [
                  TextField(
                    key: const ValueKey('registro-titulo'),
                    controller: _tituloCtrl,
                    decoration: InputDecoration(
                      labelText: 'Título (p.ej. Reparación de fuga)',
                      errorText: _mostrarErrorTitulo ? 'Obligatorio' : null,
                      suffixIcon: sufijoRevisalo(_revisar.contains('titulo')),
                    ),
                    onTap: () => _revisado('titulo'),
                    onChanged: (_) {
                      _revisado('titulo');
                      if (_mostrarErrorTitulo) {
                        setState(() => _mostrarErrorTitulo = false);
                      }
                    },
                  ),
                  const SizedBox(height: ReparaSpace.s3),
                  TextField(
                    key: const ValueKey('registro-descripcion'),
                    controller: _descripcionCtrl,
                    minLines: 1,
                    maxLines: 4,
                    onTap: () => _revisado('descripcion'),
                    onChanged: (_) => _revisado('descripcion'),
                    decoration: InputDecoration(
                      labelText: 'Descripción (opcional)',
                      suffixIcon: sufijoRevisalo(
                        _revisar.contains('descripcion'),
                      ),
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
                  Row(
                    children: [
                      OutlinedButton.icon(
                        key: const ValueKey('registro-fecha'),
                        onPressed: _elegirFecha,
                        icon: const Icon(Icons.calendar_today_outlined, size: 16),
                        label: Text(
                          '${_fecha.day}/${_fecha.month}/${_fecha.year}',
                        ),
                      ),
                      if (_revisar.contains('fecha')) ...[
                        const SizedBox(width: ReparaSpace.s2),
                        const InsigniaRevisalo(),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  _nota(
                    context,
                    'Cuándo ocurrió o se hizo el evento. No es la fecha de garantía.',
                  ),
                  if (existente != null) ...[
                    // Al editar, en lugar de «¿Ya se ha realizado?», el
                    // estado, que se cambia desde la ficha.
                    const SizedBox(height: ReparaSpace.s2),
                    ListTile(
                      key: const ValueKey('registro-estado'),
                      contentPadding: EdgeInsets.zero,
                      enabled: false,
                      title: Text(
                        'Estado: '
                        '${nombreEstadoRegistro(estadoRegistroMostrado(existente))}',
                      ),
                      subtitle: const Text(textoEstadoSeCambiaEnLaFicha),
                    ),
                  ] else if (!_esConProfesional) ...[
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
                  ],
                  if (!_esConProfesional) ...[
                    const SizedBox(height: ReparaSpace.s3),
                    ConRevisalo(
                      mostrar: _revisar.contains('profesionales'),
                      child: SelectorProfesionalesField(
                        casaId: widget.casaId,
                        seleccionados: _profesionales,
                        onChanged: (v) => setState(() {
                          _profesionales = v;
                          _revisar.remove('profesionales');
                        }),
                      ),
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
                      key: const ValueKey('registro-coste'),
                      controller: _costeCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onTap: () => _revisado('coste'),
                      onChanged: (_) {
                        _revisado('coste');
                        // Para mostrar u ocultar «¿Ya está pagada?».
                        setState(() => _errorCoste = null);
                      },
                      decoration: InputDecoration(
                        labelText: 'Coste (€)',
                        errorText: _errorCoste,
                        errorMaxLines: 2,
                        suffixIcon: sufijoRevisalo(_revisar.contains('coste')),
                      ),
                    ),
                    ImporteSeGuardara(controller: _costeCtrl),
                    if (_preguntarSiPagada)
                      SwitchListTile(
                        key: const ValueKey('registro-ya-pagada'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('¿Ya está pagada?'),
                        subtitle: Text(
                          _yaPagada
                              ? 'Se apuntará el pago y no quedará nada pendiente.'
                              : 'Quedará pendiente de pago.',
                        ),
                        value: _yaPagada,
                        onChanged: (v) => setState(() => _yaPagada = v),
                      ),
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
              if (datos != null) ...[
                const SizedBox(height: ReparaSpace.s4),
                SeccionDatosDocumento(
                  datos: datos,
                  onChanged: () => setState(() {}),
                ),
              ],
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
                      : Text(_editando ? 'Guardar cambios' : 'Guardar'),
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
