// lib/screens/nuevo_elemento_screen.dart
//
// Crea o edita un elemento en sí -- nombre, ubicación, marca/modelo, coste y
// profesional (informativos, sobre el objeto, no sobre un evento concreto),
// fechas y revisión periódica. Un elemento nace solo, sin ningún evento
// (CEO, octubre 2026: antes se forzaba un "registro fundacional" en el
// mismo formulario -- se quitó porque no tiene sentido obligar a registrar
// un evento solo por dar de alta el objeto; los eventos se añaden cuando
// de verdad ocurren, desde "+ Añadir evento" en la propia ficha del
// elemento, ver nuevo_registro_sheet.dart, que ya cubre tanto el caso
// simple como el de profesional).
//
// Un solo formulario para crear a mano, editar y crear escaneando (CEO,
// 2027-01-02): al escanear una factura, ticket o garantía, se abre ESTE
// formulario relleno con lo que propone la IA y con el documento adjunto
// arriba (ver documento_adjunto.dart en repara_ui). Al guardar se crea el
// elemento, su evento de compra y el documento, en el mismo orden y con los
// mismos servicios que antes usaba la revisión del documento.
import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/importe_entrada.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';

import '../models/casa.dart';
import '../models/contacto.dart';
import '../models/elemento.dart';
import '../models/habitacion.dart';
import '../services/contacto_service.dart';
import '../services/elemento_service.dart';
import '../services/habitacion_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/sugerencias_recientes.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/autocompletado_texto.dart';
import 'package:repara_ui/aviso_en_linea.dart';
import 'package:repara_ui/confirmar_salida_formulario.dart';
import 'package:repara_ui/documento_adjunto.dart';
import 'package:repara_ui/importe_se_guardara.dart';
import 'package:repara_ui/nueva_habitacion_dialog.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';
import 'package:repara_ui/seccion_formulario.dart';
import 'nuevo_registro_screen.dart';

class NuevoElementoScreen extends StatefulWidget {
  const NuevoElementoScreen({
    required this.casa,
    this.habitacionIdInicial,
    this.existente,
    this.documento,
    super.key,
  }) : assert(
         existente == null || documento == null,
         'Un documento escaneado solo acompaña a un elemento nuevo',
       );

  final Casa casa;

  /// Preselecciona la ubicación cuando se abre desde dentro de una
  /// habitación concreta (Casa tab) -- sigue siendo editable en el propio
  /// formulario, nunca un valor fijo.
  final String? habitacionIdInicial;

  /// Si no es null, la pantalla edita este elemento en vez de crear uno
  /// nuevo -- solo los campos del elemento en sí, no su registro fundacional
  /// (eso se edita desde el propio registro).
  final Elemento? existente;

  /// Documento escaneado: el formulario llega relleno con lo que propone la
  /// IA y, al guardar, también se guardan el documento y su evento.
  final DocumentoAdjunto? documento;

  @override
  State<NuevoElementoScreen> createState() => _NuevoElementoScreenState();
}

class _NuevoElementoScreenState extends State<NuevoElementoScreen> {
  late final DocumentoAdjunto? _documento = widget.documento;
  late final SugerenciaIA? _sugerencia = _documento?.sugerencia;
  late final _nombreCtrl = TextEditingController(
    text: widget.existente?.nombre ?? _documento?.nombreElementoSugerido ?? '',
  );
  late final _marcaCtrl = TextEditingController(
    text: widget.existente?.marca ?? _sugerencia?.elementoNuevo?.marca ?? '',
  );
  late final _modeloCtrl = TextEditingController(
    text: widget.existente?.modelo ?? _sugerencia?.elementoNuevo?.modelo ?? '',
  );
  late final _costeCtrl = TextEditingController(
    text: widget.existente?.coste != null
        ? importeParaEditar(widget.existente!.coste!)
        : _sugerencia?.importe != null
        ? importeParaEditar(_sugerencia!.importe!)
        : '',
  );
  late final _profesionalCtrl = TextEditingController(
    text: widget.existente?.profesionalNombre ?? _documento?.emisor ?? '',
  );
  final _profesionalFocusNode = FocusNode();
  late final _intervaloCtrl = TextEditingController(
    text:
        (widget.existente?.intervaloMantenimientoMeses ??
                _sugerencia?.revisionMeses)
            ?.toString() ??
        '',
  );
  late DateTime? _fechaInstalacion =
      widget.existente?.fechaInstalacion ?? _sugerencia?.fecha;
  late DateTime? _garantiaHasta =
      widget.existente?.garantiaHasta ?? _documento?.garantiaHastaDeducida;

  // «Revísalo» (CEO, 2027-01-02): campos que ha rellenado la IA y el usuario
  // aún no ha tocado.
  late final Set<String> _revisar = {
    if (_documento?.revisar ?? false) ...[
      if (_nombreCtrl.text.isNotEmpty) 'nombre',
      if (_marcaCtrl.text.isNotEmpty) 'marca',
      if (_modeloCtrl.text.isNotEmpty) 'modelo',
      if (_costeCtrl.text.isNotEmpty) 'coste',
      if (_profesionalCtrl.text.isNotEmpty) 'profesional',
      if (_intervaloCtrl.text.isNotEmpty) 'intervalo',
      if (_fechaInstalacion != null) 'fechaInstalacion',
      if (_garantiaHasta != null) 'garantiaHasta',
    ],
  };

  void _revisado(String campo) {
    if (_revisar.contains(campo)) setState(() => _revisar.remove(campo));
  }

  // «Datos del documento» y el evento de compra que nace con el elemento.
  late final DatosDocumentoForm? _datosDocumento = widget.documento == null
      ? null
      : DatosDocumentoForm(widget.documento!);
  // Compra: el elemento nace comprado (antes, en la revisión del documento,
  // Reparación para una factura y Nota para lo demás).
  TipoRegistro _tipoEvento = TipoRegistro.compra;
  // «¿Ya está pagada?» (QA 2027-01-01, B-04): sí por defecto.
  bool _yaPagada = true;
  // Lo ya creado en un intento que falló después: el reintento no lo
  // duplica (QA 2027-01-01, J-05).
  String? _elementoCreadoId;
  String? _registroCreadoId;
  List<String>? _urlsSubidas;

  bool get _preguntarSiPagada =>
      _datosDocumento?.preguntarSiPagada(importeDe(_costeCtrl.text)) ?? false;
  late String? _habitacionId =
      widget.existente?.habitacionId ?? widget.habitacionIdInicial;
  // «+ Nueva habitación» sin salir de la pantalla (CEO, 2026-12-30): la
  // creada se muestra elegida aunque el stream aún no la haya traído, y al
  // cancelar o fallar el desplegable vuelve a la elección anterior.
  Habitacion? _habitacionCreada;
  int _reinicioUbicacion = 0;

  Future<void> _nuevaHabitacion(List<Habitacion> existentes) async {
    final nombre = await pedirNombreNuevaHabitacion(
      context,
      nombresExistentes: existentes.map((h) => h.nombre),
    );
    if (!mounted) return;
    if (nombre == null) {
      setState(() => _reinicioUbicacion++);
      return;
    }
    try {
      // Mismo orden que «Añadir habitación» de la pestaña Casa: al final.
      final id = await HabitacionService.crear(
        widget.casa.id,
        nombre,
        orden: existentes.length,
      );
      if (!mounted) return;
      setState(() {
        _habitacionCreada = Habitacion(
          id: id,
          nombre: nombre,
          orden: existentes.length,
        );
        _habitacionId = id;
        _reinicioUbicacion++;
      });
    } catch (e, st) {
      if (!mounted) return;
      setState(() => _reinicioUbicacion++);
      AppError.show(
        context,
        'No se pudo crear la habitación. Inténtalo de nuevo.',
        error: e,
        stackTrace: st,
      );
    }
  }
  bool _guardando = false;
  // «1.200» se guardaba como 1,20 € (QA 2027-01-01, B-03).
  String? _errorCoste;
  bool _sugiriendo = false;
  // Se pone a true justo antes del pop que sigue a un guardado con éxito --
  // sin esto, ConfirmarSalidaFormulario interceptaría también ESE pop (al
  // bloquear canPop incondicionalmente) y preguntaría "¿Salir sin guardar?"
  // aunque los datos ya estén guardados de verdad.
  bool _guardadoConExito = false;

  /// Eco visual en el propio campo del mismo error que ya muestra el
  /// snackbar de [AppError.show] -- no sustituye ese aviso (se conserva tal
  /// cual), solo hace más fácil ver qué campo exacto falta sin tener que
  /// recordar el mensaje que acaba de desaparecer.
  bool _mostrarErrorNombre = false;

  // Para que al tocar "Profesional" salgan por defecto los contactos ya
  // guardados de esta casa, en vez de obligar a teclear el nombre entero
  // cada vez (CEO, octubre 2026).
  List<Contacto> _contactos = const [];
  StreamSubscription<List<Contacto>>? _contactosSub;

  // Para sugerir Marca/Modelo a partir de los elementos que ya existen en
  // esta casa (CEO, noviembre 2026, Fase 1 de reutilización de datos) --
  // mismo criterio que _contactos arriba, aplicado a texto libre en vez de
  // a Contacto. streamElementos ya devuelve la lista ordenada por
  // createdAt descendente, así que no hace falta ningún campo ni consulta
  // nueva para aproximar "más reciente primero" (ver sugerencias_recientes.dart).
  List<Elemento> _elementos = const [];
  StreamSubscription<List<Elemento>>? _elementosSub;
  final _marcaFocusNode = FocusNode();
  final _modeloFocusNode = FocusNode();

  List<String> get _marcasSugeridas =>
      valoresRecientesSinDuplicados(_elementos.map((e) => e.marca));
  List<String> get _modelosSugeridas =>
      valoresRecientesSinDuplicados(_elementos.map((e) => e.modelo));

  @override
  void initState() {
    super.initState();
    _contactosSub = ContactoService.streamContactos(widget.casa.id).listen((c) {
      if (mounted) setState(() => _contactos = c);
    });
    _elementosSub = ElementoService.streamElementos(widget.casa.id).listen((e) {
      if (mounted) setState(() => _elementos = e);
    });
    // Tocar un campo marcado con «Revísalo» quita la insignia.
    _marcaFocusNode.addListener(() {
      if (_marcaFocusNode.hasFocus) _revisado('marca');
    });
    _modeloFocusNode.addListener(() {
      if (_modeloFocusNode.hasFocus) _revisado('modelo');
    });
    _profesionalFocusNode.addListener(() {
      if (_profesionalFocusNode.hasFocus) _revisado('profesional');
    });
  }

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _marcaCtrl.dispose();
    _marcaFocusNode.dispose();
    _modeloCtrl.dispose();
    _modeloFocusNode.dispose();
    _costeCtrl.dispose();
    _profesionalCtrl.dispose();
    _profesionalFocusNode.dispose();
    _intervaloCtrl.dispose();
    _datosDocumento?.dispose();
    _contactosSub?.cancel();
    _elementosSub?.cancel();
    super.dispose();
  }

  Future<void> _sugerirIntervalo() async {
    final nombre = _nombreCtrl.text.trim();
    if (nombre.isEmpty) {
      AppError.show(context, 'Escribe antes el nombre del elemento.');
      return;
    }
    setState(() => _sugiriendo = true);
    try {
      final sugerencia = await ElementoService.sugerirIntervaloMantenimiento(
        nombre: nombre,
        marca: _marcaCtrl.text.trim().isEmpty ? null : _marcaCtrl.text.trim(),
        modelo: _modeloCtrl.text.trim().isEmpty
            ? null
            : _modeloCtrl.text.trim(),
      );
      if (!mounted) return;
      if (sugerencia.intervaloMeses == null) {
        AppError.show(
          context,
          sugerencia.motivo ??
              'La IA no sugiere una revisión periódica para esto.',
        );
      } else {
        setState(() {
          _intervaloCtrl.text = sugerencia.intervaloMeses.toString();
          _revisar.remove('intervalo');
        });
        AppError.showSuccess(
          context,
          sugerencia.motivo ??
              'Sugerencia: revisar cada ${sugerencia.intervaloMeses} meses.',
        );
      }
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        AppError.show(
          context,
          e.code == 'resource-exhausted'
              ? (e.message ??
                    'Has alcanzado el límite diario de análisis con IA.')
              : 'No se pudo contactar con el servicio de IA.',
        );
      }
    } catch (e) {
      if (mounted) {
        AppError.show(context, 'No se pudo contactar con el servicio de IA.');
      }
    } finally {
      if (mounted) setState(() => _sugiriendo = false);
    }
  }

  Future<void> _guardar() async {
    final nombre = _nombreCtrl.text.trim();
    if (nombre.isEmpty) {
      setState(() => _mostrarErrorNombre = true);
      AppError.show(context, 'Escribe un nombre para el elemento.');
      return;
    }
    final errorCoste = validarImporte(_costeCtrl.text);
    if (errorCoste != null) {
      setState(() => _errorCoste = errorCoste);
      return;
    }
    final datos = _datosDocumento;
    if (datos != null && !datos.validarImportes()) {
      setState(() {});
      return;
    }
    final intervaloMeses = int.tryParse(_intervaloCtrl.text.trim());
    if (datos != null) {
      await _guardarConDocumento(datos, nombre, intervaloMeses);
      return;
    }
    setState(() => _guardando = true);
    try {
      final coste = importeDe(_costeCtrl.text);
      final profesional = _profesionalCtrl.text.trim().isEmpty
          ? null
          : _profesionalCtrl.text.trim();

      if (widget.existente != null) {
        // Si el intervalo no ha cambiado, conserva la próxima revisión tal
        // cual estaba guardada -- pudo ajustarse a mano o avanzar al marcar
        // una revisión como hecha, y no debe recalcularse desde cero solo
        // porque se ha corregido un typo en otro campo (p.ej. la marca).
        DateTime? proximoMantenimiento;
        if (intervaloMeses == widget.existente!.intervaloMantenimientoMeses) {
          proximoMantenimiento = widget.existente!.proximoMantenimiento;
        } else {
          final base = _fechaInstalacion ?? DateTime.now();
          proximoMantenimiento = intervaloMeses == null
              ? null
              : DateTime(base.year, base.month + intervaloMeses, base.day);
        }
        await ElementoService.actualizar(
          widget.casa.id,
          widget.existente!.id,
          Elemento(
            id: widget.existente!.id,
            nombre: nombre,
            habitacionId: _habitacionId,
            marca: _marcaCtrl.text.trim().isEmpty
                ? null
                : _marcaCtrl.text.trim(),
            modelo: _modeloCtrl.text.trim().isEmpty
                ? null
                : _modeloCtrl.text.trim(),
            fechaInstalacion: _fechaInstalacion,
            coste: coste,
            profesionalNombre: profesional,
            garantiaHasta: _garantiaHasta,
            intervaloMantenimientoMeses: intervaloMeses,
            proximoMantenimiento: proximoMantenimiento,
          ),
        );
      } else {
        final base = _fechaInstalacion ?? DateTime.now();
        final proximoMantenimiento = intervaloMeses == null
            ? null
            : DateTime(base.year, base.month + intervaloMeses, base.day);
        final elemento = Elemento(
          id: '',
          nombre: nombre,
          habitacionId: _habitacionId,
          marca: _marcaCtrl.text.trim().isEmpty ? null : _marcaCtrl.text.trim(),
          modelo: _modeloCtrl.text.trim().isEmpty
              ? null
              : _modeloCtrl.text.trim(),
          fechaInstalacion: _fechaInstalacion,
          coste: coste,
          profesionalNombre: profesional,
          garantiaHasta: _garantiaHasta,
          intervaloMantenimientoMeses: intervaloMeses,
          proximoMantenimiento: proximoMantenimiento,
        );
        await ElementoService.crear(widget.casa.id, elemento);
        unawaited(AnalyticsService.firstElementCreated());
      }
      _guardadoConExito = true;
      if (mounted) Navigator.pop(context);
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo guardar el elemento.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  String? _texto(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  /// Crear el elemento con su documento escaneado: el elemento, el evento de
  /// compra, el documento enlazado al evento y, si la factura ya está
  /// pagada, su pago -- mismo orden y servicios que la revisión del
  /// documento (nuevo_documento_flow.dart).
  Future<void> _guardarConDocumento(
    DatosDocumentoForm datos,
    String nombre,
    int? intervaloMeses,
  ) async {
    final documento = _documento!;
    final coste = importeDe(_costeCtrl.text);
    final profesional = _texto(_profesionalCtrl);
    // Avisos suaves (diseño 2026-12-22, sección 2.8): nunca bloquean.
    final fecha = _fechaInstalacion;
    if (fechaDocumentoFutura(fecha)) {
      final seguir = await avisoFechaFutura(context, fecha!);
      if (!seguir || !mounted) return;
    }
    setState(() => _guardando = true);
    try {
      if (_elementoCreadoId == null) {
        final seguir = await confirmarSiDocumentoDuplicado(
          context,
          casaId: widget.casa.id,
          proveedor: profesional,
          importe: coste,
          fecha: fecha,
        );
        if (!seguir || !mounted) return;
      }
      var elementoId = _elementoCreadoId;
      if (elementoId == null) {
        final base = fecha ?? DateTime.now();
        elementoId = await ElementoService.crear(
          widget.casa.id,
          Elemento(
            id: '',
            nombre: nombre,
            habitacionId: _habitacionId,
            marca: _texto(_marcaCtrl),
            modelo: _texto(_modeloCtrl),
            fechaInstalacion: fecha,
            coste: coste,
            profesionalNombre: profesional,
            garantiaHasta: _garantiaHasta,
            intervaloMantenimientoMeses: intervaloMeses,
            proximoMantenimiento: intervaloMeses == null
                ? null
                : DateTime(base.year, base.month + intervaloMeses, base.day),
          ),
        );
        _elementoCreadoId = elementoId;
        unawaited(AnalyticsService.firstElementCreated());
      }
      final urls = _urlsSubidas ??= await subirPaginasDocumento(
        widget.casa.id,
        documento.paginas,
        elementoId: elementoId,
      );
      var registroId = _registroCreadoId;
      if (registroId == null) {
        registroId = await RegistroService.crear(
          widget.casa.id,
          elementoId,
          Registro(
            id: '',
            elementoNombre: nombre,
            tipo: _tipoEvento,
            esConProfesional: false,
            titulo: tituloEventoDeDocumento(datos.tipo, datos.numero),
            estado: estadoInicialRegistroSimple(coste),
            fecha: fecha ?? DateTime.now(),
            descripcion: datos.descripcion,
            garantiaHasta: _garantiaHasta,
            coste: coste,
            profesionalNombre: profesional,
          ),
          createdBy: FirebaseAuth.instance.currentUser?.uid ?? '',
        );
        _registroCreadoId = registroId;
      }
      final guardado = await archivarDocumentoAdjunto(
        casaId: widget.casa.id,
        elementoId: elementoId,
        registroId: registroId,
        documento: datos.construir(
          urls: urls,
          paginas: documento.paginas,
          fecha: fecha,
          proveedor: profesional,
          importe: coste,
          descripcion: datos.descripcion,
          elementoId: elementoId,
          registroId: registroId,
          habitacionId: _habitacionId,
          creadoPorIA: documento.creadoPorIA,
          // En una garantía, «Válida hasta» es la garantía del elemento.
          fechaVencimientoForzada: datos.tipo == TipoDocumento.garantia
              ? _garantiaHasta
              : null,
        ),
        registrarPago: _preguntarSiPagada && _yaPagada,
      );
      _guardadoConExito = true;
      if (!mounted) return;
      AppError.showSuccess(
        context,
        mensajeDocumentoArchivado(pagoFallido: guardado.pagoFallido),
      );
      Navigator.pop(context);
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo guardar el elemento.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  /// La IA reconoce en el documento un elemento que ya está en la casa:
  /// se sigue como evento de ese elemento, con el mismo documento.
  void _anadirComoEvento(ElementoResumen elemento) {
    _guardadoConExito = true;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => NuevoRegistroScreen(
          casa: widget.casa,
          casaId: widget.casa.id,
          elementoId: elemento.id,
          elementoNombre: elemento.nombre,
          documento: widget.documento,
        ),
      ),
    );
  }

  Future<void> _elegirFecha({required bool esGarantia}) async {
    final elegida = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (elegida == null) return;
    setState(() {
      if (esGarantia) {
        _garantiaHasta = elegida;
        _revisar.remove('garantiaHasta');
      } else {
        _fechaInstalacion = elegida;
        _revisar.remove('fechaInstalacion');
      }
    });
  }

  // Solo al crear (CEO: "cuando estás creando... pierdes el proceso") -- al
  // editar un elemento existente no se pregunta, para no complicar el caso
  // de corregir un typo y salir.
  bool _hayCambiosSinGuardar() =>
      !_guardadoConExito &&
      widget.existente == null &&
      (widget.documento != null ||
          _nombreCtrl.text.trim().isNotEmpty ||
          _marcaCtrl.text.trim().isNotEmpty ||
          _modeloCtrl.text.trim().isNotEmpty ||
          _costeCtrl.text.trim().isNotEmpty ||
          _profesionalCtrl.text.trim().isNotEmpty ||
          _intervaloCtrl.text.trim().isNotEmpty ||
          _fechaInstalacion != null ||
          _garantiaHasta != null ||
          _habitacionId != widget.habitacionIdInicial);

  /// Documento adjunto arriba y, si la IA reconoce un elemento de la casa
  /// o no encuentra ninguno, el aviso correspondiente.
  List<Widget> _cabeceraDocumento(DocumentoAdjunto documento) {
    final existente = documento.elementoExistenteSugerido;
    return [
      CabeceraDocumentoAdjunto(documento: documento),
      if (existente != null) ...[
        const SizedBox(height: ReparaSpace.s3),
        Container(
          key: const ValueKey('elemento-ya-existe'),
          padding: const EdgeInsets.all(ReparaSpace.s3),
          decoration: BoxDecoration(
            color: context.colors.brandTint,
            borderRadius: BorderRadius.circular(ReparaRadius.md),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ya tienes «${existente.nombre}» en tu casa. Si el documento '
                'es suyo, guárdalo como un evento de ese elemento.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _anadirComoEvento(existente),
                  child: Text('Añadir a ${existente.nombre}'),
                ),
              ),
            ],
          ),
        ),
      ] else if (documento.sugerencia != null &&
          documento.nombreElementoSugerido == null) ...[
        const SizedBox(height: ReparaSpace.s3),
        const AvisoEnLinea(mensaje: textoSinAparatoEnDocumento, esError: false),
      ],
      const SizedBox(height: ReparaSpace.s4),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final editando = widget.existente != null;
    final documento = widget.documento;
    return ConfirmarSalidaFormulario(
      hayCambiosSinGuardar: _hayCambiosSinGuardar,
      child: Scaffold(
        appBar: AppBar(
          title: Text(editando ? 'Editar elemento' : 'Nuevo elemento'),
        ),
        body: ListView(
          padding: const EdgeInsets.all(ReparaSpace.s4),
          children: [
            if (documento != null) ..._cabeceraDocumento(documento),
            SeccionFormulario(
              titulo: 'Datos básicos',
              children: [
                TextField(
                  key: const ValueKey('elemento-nombre'),
                  controller: _nombreCtrl,
                  decoration: InputDecoration(
                    labelText: 'Nombre (p.ej. Aire acondicionado)',
                    errorText: _mostrarErrorNombre
                        ? 'Escribe un nombre para el elemento.'
                        : null,
                    suffixIcon: sufijoRevisalo(_revisar.contains('nombre')),
                  ),
                  onTap: () => _revisado('nombre'),
                  onChanged: (_) {
                    _revisado('nombre');
                    if (_mostrarErrorNombre) {
                      setState(() => _mostrarErrorNombre = false);
                    }
                  },
                ),
                const SizedBox(height: ReparaSpace.s3),
                StreamBuilder<List<Habitacion>>(
                  stream: HabitacionService.streamHabitaciones(widget.casa.id),
                  builder: (context, snapshot) {
                    final creada = _habitacionCreada;
                    final habitaciones = [
                      ...?snapshot.data,
                      if (creada != null &&
                          !(snapshot.data ?? const <Habitacion>[]).any(
                            (h) => h.id == creada.id,
                          ))
                        creada,
                    ];
                    final existe =
                        _habitacionId == null ||
                        habitaciones.any((h) => h.id == _habitacionId);
                    return DropdownButtonFormField<String?>(
                      key: ValueKey(
                        'ubicacion-$_reinicioUbicacion-'
                        '${habitaciones.map((h) => h.id).join(',')}',
                      ),
                      initialValue: existe ? _habitacionId : null,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Ubicación'),
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          child: Text('Sin ubicación concreta'),
                        ),
                        ...habitaciones.map(
                          (h) => DropdownMenuItem(
                            value: h.id,
                            child: Text(h.nombre, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                        const DropdownMenuItem(
                          value: valorNuevaHabitacion,
                          child: Text(textoNuevaHabitacion),
                        ),
                      ],
                      onChanged: (v) {
                        if (v == valorNuevaHabitacion) {
                          _nuevaHabitacion(habitaciones);
                          return;
                        }
                        setState(() => _habitacionId = v);
                      },
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: ReparaSpace.s4),
            SeccionFormulario(
              titulo: 'Detalles',
              children: [
                Row(
                  children: [
                    Expanded(
                      child: AutocompletadoTexto(
                        controller: _marcaCtrl,
                        focusNode: _marcaFocusNode,
                        labelText: 'Marca',
                        sugerencias: _marcasSugeridas,
                        suffixIcon: sufijoRevisalo(_revisar.contains('marca')),
                      ),
                    ),
                    const SizedBox(width: ReparaSpace.s3),
                    Expanded(
                      child: AutocompletadoTexto(
                        controller: _modeloCtrl,
                        focusNode: _modeloFocusNode,
                        labelText: 'Modelo',
                        sugerencias: _modelosSugeridas,
                        suffixIcon: sufijoRevisalo(
                          _revisar.contains('modelo'),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: ReparaSpace.s3),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: _costeCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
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
                              errorMaxLines: 3,
                              suffixIcon: sufijoRevisalo(
                                _revisar.contains('coste'),
                              ),
                            ),
                          ),
                          ImporteSeGuardara(controller: _costeCtrl),
                        ],
                      ),
                    ),
                    const SizedBox(width: ReparaSpace.s3),
                    Expanded(
                      child: RawAutocomplete<Contacto>(
                        textEditingController: _profesionalCtrl,
                        focusNode: _profesionalFocusNode,
                        displayStringForOption: (c) => c.nombre,
                        // Vacío (campo recién tocado) -> todos los contactos
                        // guardados, no solo los que coinciden con lo tecleado.
                        optionsBuilder: (value) => value.text.isEmpty
                            ? _contactos
                            : _contactos.where(
                                (c) => c.nombre.toLowerCase().contains(
                                  value.text.toLowerCase(),
                                ),
                              ),
                        onSelected: (c) => _profesionalCtrl.text = c.nombre,
                        fieldViewBuilder:
                            (
                              context,
                              controller,
                              focusNode,
                              onFieldSubmitted,
                            ) => TextField(
                              controller: controller,
                              focusNode: focusNode,
                              decoration: InputDecoration(
                                labelText: 'Profesional (opcional)',
                                suffixIcon: sufijoRevisalo(
                                  _revisar.contains('profesional'),
                                ),
                              ),
                            ),
                        optionsViewBuilder: (context, onSelected, options) =>
                            Align(
                              alignment: Alignment.topLeft,
                              child: Material(
                                elevation: 4,
                                borderRadius: BorderRadius.circular(10),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxHeight: 220,
                                    minWidth: 220,
                                  ),
                                  child: ListView.builder(
                                    padding: EdgeInsets.zero,
                                    shrinkWrap: true,
                                    itemCount: options.length,
                                    itemBuilder: (context, i) {
                                      final c = options.elementAt(i);
                                      return ListTile(
                                        dense: true,
                                        title: Text(c.nombre),
                                        subtitle: c.especialidad != null
                                            ? Text(c.especialidad!)
                                            : null,
                                        onTap: () => onSelected(c),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                      ),
                    ),
                  ],
                ),
                if (_preguntarSiPagada)
                  SwitchListTile(
                    key: const ValueKey('elemento-ya-pagada'),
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
              ],
            ),
            const SizedBox(height: ReparaSpace.s4),
            SeccionFormulario(
              titulo: 'Fechas',
              children: [
                ConRevisalo(
                  mostrar: _revisar.contains('fechaInstalacion'),
                  child: OutlinedButton.icon(
                    key: const ValueKey('elemento-fecha-instalacion'),
                    onPressed: () => _elegirFecha(esGarantia: false),
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    label: Text(
                      _fechaInstalacion == null
                          ? 'Fecha de instalación'
                          : '${_fechaInstalacion!.day}/${_fechaInstalacion!.month}/${_fechaInstalacion!.year}',
                    ),
                  ),
                ),
                const SizedBox(height: ReparaSpace.s2),
                ConRevisalo(
                  mostrar: _revisar.contains('garantiaHasta'),
                  child: OutlinedButton.icon(
                    key: const ValueKey('elemento-garantia-hasta'),
                    onPressed: () => _elegirFecha(esGarantia: true),
                    icon: const Icon(Icons.shield_outlined, size: 18),
                    label: Text(
                      _garantiaHasta == null
                          ? 'Garantía hasta (opcional)'
                          : '${_garantiaHasta!.day}/${_garantiaHasta!.month}/${_garantiaHasta!.year}',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: ReparaSpace.s4),
            SeccionFormulario(
              titulo: 'Revisión periódica (opcional)',
              subtitulo:
                  'Repara te avisará cuando toque revisarlo. Puedes escribir el número a mano o pedirle una sugerencia a la IA según el tipo de elemento.',
              children: [
                TextField(
                  controller: _intervaloCtrl,
                  keyboardType: TextInputType.number,
                  onTap: () => _revisado('intervalo'),
                  onChanged: (_) => _revisado('intervalo'),
                  decoration: InputDecoration(
                    labelText: 'Revisar cada cuántos meses',
                    suffixIcon: sufijoRevisalo(_revisar.contains('intervalo')),
                  ),
                ),
                const SizedBox(height: ReparaSpace.s2),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _sugiriendo ? null : _sugerirIntervalo,
                    icon: _sugiriendo
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome_outlined, size: 18),
                    label: const Text('Sugerir con IA'),
                  ),
                ),
              ],
            ),
            if (_datosDocumento != null) ...[
              const SizedBox(height: ReparaSpace.s4),
              SeccionDatosDocumento(
                datos: _datosDocumento!,
                onChanged: () => setState(() {}),
                mostrarDescripcion: true,
                // En una garantía, «Válida hasta» es «Garantía hasta».
                mostrarVencimiento:
                    _datosDocumento!.tipo != TipoDocumento.garantia,
                extra: [
                  const SizedBox(height: ReparaSpace.s3),
                  DropdownButtonFormField<TipoRegistro>(
                    key: const ValueKey('elemento-tipo-evento'),
                    initialValue: _tipoEvento,
                    decoration: const InputDecoration(
                      labelText: 'Aparecerá en el historial del elemento como',
                    ),
                    items: TipoRegistro.values
                        .map(
                          (t) => DropdownMenuItem(
                            value: t,
                            child: Text(nombreTipoRegistro(t)),
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setState(() => _tipoEvento = v ?? _tipoEvento),
                  ),
                ],
              ),
            ],
            const SizedBox(height: ReparaSpace.s6),
            SizedBox(
              width: double.infinity,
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
                    : Text(editando ? 'Guardar cambios' : 'Guardar elemento'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
