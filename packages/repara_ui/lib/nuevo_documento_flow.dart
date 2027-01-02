// packages/repara_ui/lib/nuevo_documento_flow.dart
//
// Flujo de "Escanear factura o documento" con extracción por IA (secciones
// 3-8 del spec de producto). La IA solo SUGIERE -- el propietario siempre ve
// y puede corregir cada campo en una pantalla de revisión completa antes de
// guardar nada (sección 61: nunca se asume información no confirmada).
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/importe_entrada.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/registro.dart';

import 'package:repara_core/registro_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/sugerencias_recientes.dart';
import 'abrir_protegido.dart';
import 'app_dialog.dart';
import 'app_error.dart';
import 'autocompletado_texto.dart';
import 'importe_se_guardara.dart';
import 'ios_list.dart';
import 'limite_ia.dart';
import 'nueva_habitacion_dialog.dart';
import 'pago_detail_screen.dart';
import 'seccion_formulario.dart';

/// Datos mínimos de un elemento para las sugerencias de este flujo -- evita
/// que este archivo compartido (Hogar + Pro) dependa del modelo `Elemento`
/// ni de `ElementoService`, exclusivos de Hogar (Fase 2B.1, noviembre 2026).
typedef ElementoResumen = ({String id, String nombre});

/// Datos mínimos para crear un elemento nuevo desde este flujo, inyectados
/// por el llamador vía [CrearElementoNuevo] -- mismo motivo que
/// [ElementoResumen].
typedef ElementoNuevoBorrador = ({
  String nombre,
  String? habitacionId,
  double? coste,
  DateTime? fechaInstalacion,
  DateTime? garantiaHasta,
  String? profesionalNombre,
});

typedef CargarElementosDisponibles =
    Future<List<ElementoResumen>> Function(String casaId);

/// Habitaciones de la casa para elegir dónde va un elemento nuevo creado
/// desde este flujo (CEO, 2026-12-30). Un stream, no una carga única: una
/// habitación creada hace un momento tiene que salir. Inyectado por Hogar,
/// igual que [CargarElementosDisponibles], para que este archivo no dependa
/// de HabitacionService.
typedef HabitacionResumen = ({String id, String nombre});
typedef StreamHabitacionesDisponibles =
    Stream<List<HabitacionResumen>> Function(String casaId);

/// Texto de las entradas que sirven para crear un elemento escaneando.
const textoEscanearParaCrearElemento = 'Escanear factura, ticket o garantía';

/// Aviso cuando, al crear un elemento escaneando, la IA no encuentra un
/// aparato en el documento.
const textoSinAparatoEnDocumento =
    'No hemos encontrado un aparato en este documento. Puedes escribir el '
    'nombre a mano.';

/// Tamaño máximo de un PDF para la IA: más grande no cabe en la petición.
const int maxBytesPdfParaIA = 4500000;
const textoPdfDemasiadoGrande =
    'Este PDF es demasiado grande para que la IA lo lea (máximo 4,5 MB). '
    'Rellena los datos a mano o súbelo como fotos.';

/// Mensajes de error de la IA (CEO, 2026-12-30): distinguir un archivo que
/// no vale de un fallo de la IA.
const textoIAArchivoNoValido =
    'Este archivo no se puede analizar: formato no admitido o demasiado '
    'grande. Puedes rellenar los datos a mano.';
const textoIAFallo =
    'La IA no ha podido leer el documento. Inténtalo de nuevo o rellena los '
    'datos a mano.';
const textoIASinConexion =
    'No se pudo contactar con el servicio de IA. Puedes rellenar los datos a mano.';

/// Mensaje para un error al pedir la sugerencia a la IA.
String mensajeErrorIA(Object error) {
  if (error is FirebaseFunctionsException) {
    switch (error.code) {
      case 'resource-exhausted':
      case 'unavailable':
        return error.message ?? textoIASinConexion;
      case 'invalid-argument':
        return textoIAArchivoNoValido;
      case 'internal':
        return textoIAFallo;
    }
  }
  return textoIASinConexion;
}

/// true si alguna página es un PDF demasiado grande para la IA.
bool hayPdfDemasiadoGrande(List<PaginaDocumento> paginas) => paginas.any((p) {
  if (p.mediaType != 'application/pdf') return false;
  try {
    return p.archivo.lengthSync() > maxBytesPdfParaIA;
  } catch (_) {
    return false;
  }
});
typedef CrearElementoNuevo =
    Future<String> Function(String casaId, ElementoNuevoBorrador borrador);

/// Proveedores ya usados en documentos anteriores de esta casa, para
/// sugerirlos en el campo "Profesional / empresa emisora" (CEO, noviembre
/// 2026, Fase 1 de reutilización de datos) -- opcional, igual que
/// [CargarElementosDisponibles]: quien no lo pase (p.ej. Pro, o un
/// profesional invitado sin acceso a listar todos los documentos de la
/// casa) simplemente no ve sugerencias, sin que el flujo se rompa.
typedef CargarProveedoresSugeridos = Future<List<String>> Function(String casaId);

/// Datos mínimos de un contacto para la integración con Contactos en el
/// escaneo documental (CEO, noviembre 2026) -- mismo motivo que
/// [ElementoResumen]: evita que este archivo compartido (Hogar + Pro)
/// dependa del modelo `Contacto`, exclusivo de Hogar. Sin teléfono/notas --
/// ninguno de los dos hace falta ni para sugerir ni para mostrar la
/// sugerencia, y no hay motivo para que este archivo compartido los maneje.
typedef ContactoResumen = ({String id, String nombre, String? especialidad});

typedef CargarContactosDisponibles =
    Future<List<ContactoResumen>> Function(String casaId);

/// Busca, entre [contactos], el que corresponde a [nombreSugerido] -- el
/// nombre que la IA devolvió en `proveedorSugerido`, se asume ya EXACTO
/// salvo mayúsculas/espacios (la propia IA ya tolera errores de OCR/escritura
/// al elegirlo, ver el prompt de classifyDocument en functions/index.js).
/// Mismo criterio de comparación que `_buscarIdPorNombre` ya usa para
/// `elementoSugerido`, con trim además de minúsculas -- más tolerante a
/// espacios de más al final/principio del nombre.
///
/// Si [nombreSugerido] es null, o no coincide con ningún contacto, devuelve
/// null -- nunca se inventa ni se fuerza una coincidencia dudosa (sección 4
/// del encargo: "una coincidencia dudosa debe quedar como sugerencia no
/// confirmada", lo que en la práctica significa "no hay sugerencia").
///
/// LIMITACIÓN DOCUMENTADA: si dos contactos de esta casa comparten
/// exactamente el mismo nombre (duplicado real, poco habitual), se propone
/// el primero que aparece en [contactos] -- no hay forma de distinguirlos
/// solo por el nombre, y no se guarda ninguna relación con un id de
/// contacto en ningún sitio (el proveedor sigue siendo solo texto), así que
/// la ambigüedad no afecta a lo que el usuario ve ni a lo que se guarda.
ContactoResumen? buscarContactoSugerido(
  List<ContactoResumen> contactos,
  String? nombreSugerido,
) {
  if (nombreSugerido == null) return null;
  final buscado = nombreSugerido.trim().toLowerCase();
  if (buscado.isEmpty) return null;
  for (final contacto in contactos) {
    if (contacto.nombre.trim().toLowerCase() == buscado) return contacto;
  }
  return null;
}

/// Banner de sugerencia cuando la IA cree que el proveedor extraído de un
/// documento coincide con un contacto ya guardado (CEO, noviembre 2026,
/// integración de Contactos en el escaneo documental) -- nunca asocia nada
/// por sí solo: [onConfirmar] y [onDescartar] son la única forma de que
/// cambie algo, y ambos los decide el usuario, nunca este widget.
class SugerenciaContactoProveedor extends StatelessWidget {
  const SugerenciaContactoProveedor({
    required this.contacto,
    required this.onConfirmar,
    required this.onDescartar,
    super.key,
  });

  final ContactoResumen contacto;
  final VoidCallback onConfirmar;
  final VoidCallback onDescartar;

  @override
  Widget build(BuildContext context) {
    final especialidad = contacto.especialidad;
    return Container(
      padding: const EdgeInsets.all(ReparaSpace.s3),
      decoration: BoxDecoration(
        color: context.colors.brandTint,
        borderRadius: BorderRadius.circular(ReparaRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.person_search_outlined,
                color: context.colors.brand,
                size: 20,
              ),
              const SizedBox(width: ReparaSpace.s2),
              Expanded(
                child: Text(
                  especialidad == null
                      ? '¿Es tu contacto "${contacto.nombre}"?'
                      : '¿Es tu contacto "${contacto.nombre}" ($especialidad)?',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: ReparaSpace.s2),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(onPressed: onDescartar, child: const Text('No es él')),
              const SizedBox(width: ReparaSpace.s2),
              FilledButton(
                onPressed: onConfirmar,
                child: const Text('Sí, es este contacto'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Lo que devuelve el flujo de documento al guardar (CEO, diciembre 2026:
/// "añadir presupuesto/cambio añadiendo documento") -- el llamador decide si
/// hace algo más con él (p. ej. Pro ofrece enviarlo como presupuesto formal,
/// ver presupuesto_desde_documento.dart). Null si se canceló o falló.
typedef DocumentoGuardado = ({String id, Documento documento});

Future<DocumentoGuardado?> iniciarNuevoDocumento(
  BuildContext context, {
  required String casaId,
  String? elementoId,
  String? registroId,
  String? habitacionId,
  // Preselecciona el tipo por encima de lo que diga la IA -- p. ej.
  // "Subir PDF del presupuesto" (Pro) siempre es un presupuesto.
  TipoDocumento? tipoInicial,
  CargarElementosDisponibles? cargarElementosDisponibles,
  CrearElementoNuevo? crearElementoNuevo,
  StreamHabitacionesDisponibles? habitacionesDisponibles,
  CrearHabitacion? crearHabitacion,
  // true desde «Escanear factura, ticket o garantía» del menú de añadir: lo
  // que se quiere es crear el elemento (CEO, 2026-12-30).
  bool paraCrearElemento = false,
  CargarProveedoresSugeridos? cargarProveedoresSugeridos,
  CargarContactosDisponibles? cargarContactosDisponibles,
  // Tipos que se pueden elegir (null = todos). En un trabajo con
  // profesional conectado, el propietario solo sube «Otro documento mío»:
  // sin Presupuesto ni Justificante (decisión del CEO, 2026-12-22).
  List<TipoDocumento>? tiposPermitidos,
  // Presupuesto del trabajo: si una factura lo supera, se avisa (sin
  // bloquear) al guardar. Ver [avisoFacturaSuperaPresupuesto].
  double? importeDeReferencia,
  String textoNoCambiaImportes = textoNoCambiaLoQueDebes,
}) async {
  final paginas = await _elegirPaginas(context);
  if (paginas == null || paginas.isEmpty || !context.mounted) return null;

  final confirmadas = await Navigator.push<List<PaginaDocumento>>(
    context,
    MaterialPageRoute(
      builder: (_) => _VistaPreviaScreen(paginasIniciales: paginas),
    ),
  );
  if (confirmadas == null || confirmadas.isEmpty || !context.mounted) {
    return null;
  }

  // Un profesional invitado a un registro concreto no tiene permiso para
  // listar TODOS los elementos de la casa (solo lee su propio registro) --
  // en ese caso se sigue sin lista de sugerencias en vez de reventar el flujo.
  // Pro (y cualquier llamador sin capacidad de Hogar) no pasa
  // cargarElementosDisponibles -- se sigue igual sin sugerencias.
  List<ElementoResumen> elementos = const [];
  if (cargarElementosDisponibles != null) {
    try {
      elementos = await cargarElementosDisponibles(casaId);
    } catch (e) {
      // sin acceso al listado completo -- se continúa sin sugerencias.
    }
  }
  // Integración de Contactos (CEO, noviembre 2026): mismo criterio de
  // tolerancia a fallos que arriba -- sin permiso o sin conexión, se sigue
  // sin sugerencia de contacto en vez de romper el escaneo.
  List<ContactoResumen> contactos = const [];
  if (cargarContactosDisponibles != null) {
    try {
      contactos = await cargarContactosDisponibles(casaId);
    } catch (e) {
      // sin acceso a la libreta de contactos -- se continúa sin sugerencias.
    }
  }
  if (!context.mounted) return null;

  SugerenciaIA? sugerencia;
  String? errorIA;
  var limiteIA = false;
  // OJO: no se hace `await` aquí -- este diálogo es solo un indicador de
  // carga (sin botones, sin cierre al tocar fuera) y se cierra a mano en el
  // finally de abajo. Si se espera a que showDialog se resuelva antes de
  // seguir, el código nunca llega a llamar a la IA (nada lo puede cerrar
  // antes) y el "Analizando documento…" se queda para siempre.
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      shape: AppDialog.shape(),
      content: const Row(
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 16),
          Expanded(child: Text('Analizando documento…')),
        ],
      ),
    ),
  );
  final pdfGrande = hayPdfDemasiadoGrande(confirmadas);
  try {
    // Un PDF demasiado grande no se manda: se avisa y se rellena a mano.
    if (pdfGrande) throw const _PdfDemasiadoGrande();
    // 55s, no 30s: la Cloud Function (classifyDocument) tiene
    // timeoutSeconds: 60 -- con un timeout de cliente más corto que el del
    // servidor, el cliente podía rendirse y mostrar "no se pudo contactar"
    // mientras la IA todavía estaba trabajando dentro de su propio margen
    // (confirmado en logs de producción, noviembre 2026: una llamada sin
    // ningún error de servidor, solo más lenta de lo habitual).
    sugerencia = await DocumentoService.clasificarConIA(
      confirmadas,
      elementosDisponibles: elementos.map((e) => e.nombre).toList(),
      contactosDisponibles: contactos.map((c) => c.nombre).toList(),
    ).timeout(const Duration(seconds: 55));
  } on _PdfDemasiadoGrande {
    errorIA = textoPdfDemasiadoGrande;
  } catch (e, st) {
    // 'resource-exhausted' (límite diario) y 'unavailable' (sin conexión
    // con la IA) traen un mensaje claro del servidor; 'invalid-argument' es
    // un archivo que no vale; 'internal', que la IA falló (CEO,
    // 2026-12-30). Nunca en silencio: se registra.
    if (!(e is FirebaseFunctionsException && e.code == 'resource-exhausted')) {
      AppError.registrar(e, st);
    }
    errorIA = mensajeErrorIA(e);
    limiteIA = LimiteIA.esLimite(e);
  } finally {
    if (context.mounted) Navigator.pop(context);
  }
  unawaited(
    AnalyticsService.documentAiExtractionCompleted(
      exito: errorIA == null,
      confianza: sugerencia?.confianza,
    ),
  );

  if (!context.mounted) return null;
  if (errorIA != null) {
    // Límite diario: Hogar ofrece además «Hazte Fundador» (limite_ia.dart).
    if (limiteIA) {
      LimiteIA.mostrar(context, errorIA);
    } else {
      AppError.show(context, errorIA);
    }
  }

  return Navigator.push<DocumentoGuardado>(
    context,
    MaterialPageRoute(
      builder: (_) => RevisionDocumentoScreen(
        casaId: casaId,
        paginas: confirmadas,
        sugerencia: sugerencia,
        elementos: elementos,
        contactos: contactos,
        elementoIdInicial: elementoId,
        registroIdInicial: registroId,
        habitacionIdInicial: habitacionId,
        tipoInicial: tipoInicial,
        crearElementoNuevo: crearElementoNuevo,
        habitacionesDisponibles: habitacionesDisponibles,
        crearHabitacion: crearHabitacion,
        paraCrearElemento: paraCrearElemento,
        cargarProveedoresSugeridos: cargarProveedoresSugeridos,
        tiposPermitidos: tiposPermitidos,
        importeDeReferencia: importeDeReferencia,
        textoNoCambiaImportes: textoNoCambiaImportes,
      ),
    ),
  );
}

/// Tipos de «Otro documento mío» en un trabajo con profesional conectado:
/// lo que el propietario compró o firmó él (diseño 2026-12-22, sección 2.7).
const tiposDocumentoPropietarioConProfesional = [
  TipoDocumento.factura,
  TipoDocumento.garantia,
  TipoDocumento.manual,
  TipoDocumento.contrato,
  TipoDocumento.otro,
];

const textoNoCambiaLoQueDebes = 'Guardarla no cambia lo que debes.';
const textoValidaHasta = 'Válida hasta';
const textoNoCambiaLoQueTeDeben = 'Guardarla no cambia lo que te deben.';

/// true si [importe] de una factura supera el presupuesto del trabajo
/// ([referencia]) en más de un céntimo. Una factura menor no avisa: puede
/// ser un anticipo o material.
bool facturaSuperaPresupuesto({
  required TipoDocumento tipo,
  required double? importe,
  required double? referencia,
}) =>
    tipo == TipoDocumento.factura &&
    importe != null &&
    referencia != null &&
    referencia > 0 &&
    importe > referencia + 0.01;

/// Fecha del documento posterior a hoy (el vencimiento no cuenta).
bool fechaDocumentoFutura(DateTime? fecha, {DateTime? ahora}) {
  if (fecha == null) return false;
  final hoy = ahora ?? DateTime.now();
  return fecha.isAfter(DateTime(hoy.year, hoy.month, hoy.day, 23, 59, 59));
}

/// Aviso suave «¿Es de otro gasto?» (diseño 2026-12-22, sección 2.8). true =
/// guardar así; false = volver a corregir el importe.
Future<bool> avisoFacturaSuperaPresupuesto(
  BuildContext context, {
  required double importe,
  required double referencia,
  String textoNoCambiaImportes = textoNoCambiaLoQueDebes,
}) => AppDialog.confirm(
  context,
  title: '¿Es de otro gasto?',
  message:
      'No coincide con el presupuesto (${referencia.euros} €): esta factura '
      'es de ${importe.euros} €. $textoNoCambiaImportes',
  cancelLabel: 'Corregir importe',
  confirmLabel: 'Es correcta, guardar',
);

/// Aviso suave «La fecha es futura». true = guardar así.
Future<bool> avisoFechaFutura(BuildContext context, DateTime fecha) =>
    AppDialog.confirm(
      context,
      title: 'La fecha es futura',
      message: 'Has puesto ${fechaCortaEs(fecha)}. ¿Es correcta?',
      cancelLabel: 'Corregir fecha',
      confirmLabel: 'Guardar así',
    );

/// Rellenar un presupuesto/factura a mano, sin escanear nada (CEO, noviembre
/// 2026: "un usuario también puede poner o escanear un presupuesto que le
/// haya dado un profesional que no use la app -- los mismos campos que un
/// documento, pero a mano, sin archivo obligatorio"). Mismo formulario de
/// revisión que el flujo con IA (RevisionDocumentoScreen), sin páginas ni
/// sugerencia -- paginas: const [] es la señal de "sin archivo adjunto".
Future<DocumentoGuardado?> iniciarNuevoDocumentoManual(
  BuildContext context, {
  required String casaId,
  String? elementoId,
  String? registroId,
  String? habitacionId,
  TipoDocumento? tipoInicial,
  CargarElementosDisponibles? cargarElementosDisponibles,
  CrearElementoNuevo? crearElementoNuevo,
  StreamHabitacionesDisponibles? habitacionesDisponibles,
  CrearHabitacion? crearHabitacion,
  CargarProveedoresSugeridos? cargarProveedoresSugeridos,
  CargarContactosDisponibles? cargarContactosDisponibles,
}) async {
  List<ElementoResumen> elementos = const [];
  if (cargarElementosDisponibles != null) {
    try {
      elementos = await cargarElementosDisponibles(casaId);
    } catch (e) {
      // Mismo motivo que en iniciarNuevoDocumento: un profesional invitado no
      // puede listar todos los elementos de la casa -- se sigue sin sugerencias.
    }
  }
  List<ContactoResumen> contactos = const [];
  if (cargarContactosDisponibles != null) {
    try {
      contactos = await cargarContactosDisponibles(casaId);
    } catch (e) {
      // sin acceso a la libreta de contactos -- se continúa sin sugerencias.
    }
  }
  if (!context.mounted) return null;
  return Navigator.push<DocumentoGuardado>(
    context,
    MaterialPageRoute(
      builder: (_) => RevisionDocumentoScreen(
        casaId: casaId,
        paginas: const [],
        sugerencia: null,
        elementos: elementos,
        contactos: contactos,
        elementoIdInicial: elementoId,
        registroIdInicial: registroId,
        habitacionIdInicial: habitacionId,
        tipoInicial: tipoInicial,
        crearElementoNuevo: crearElementoNuevo,
        habitacionesDisponibles: habitacionesDisponibles,
        crearHabitacion: crearHabitacion,
        cargarProveedoresSugeridos: cargarProveedoresSugeridos,
      ),
    ),
  );
}

/// Señal interna: el PDF no se manda a la IA por tamaño.
class _PdfDemasiadoGrande implements Exception {
  const _PdfDemasiadoGrande();
}

/// Elegir cómo añadir un presupuesto/factura-nota a un evento (CEO,
/// noviembre 2026): escanear (con IA) o rellenar a mano -- mismo patrón que
/// "+ Añadir evento" en elemento_detail_screen.dart. [tipoInicial] preselecciona
/// la categoría al rellenar a mano (Presupuestos -> presupuesto, Facturas/
/// Notas -> factura, editable igualmente desde el desplegable "Tipo").
Future<void> elegirFormaDeAnadirDocumento(
  BuildContext context, {
  required String casaId,
  String? elementoId,
  String? registroId,
  String? habitacionId,
  TipoDocumento? tipoInicial,
  CargarElementosDisponibles? cargarElementosDisponibles,
  CrearElementoNuevo? crearElementoNuevo,
  CargarProveedoresSugeridos? cargarProveedoresSugeridos,
  CargarContactosDisponibles? cargarContactosDisponibles,
}) {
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
        child: IosSection(
          rows: [
            IosRow(
              icon: Icons.document_scanner_outlined,
              iconColor: ctx.colors.brand,
              title: 'Escanear',
              subtitle: 'La IA rellena los datos por ti',
              onTap: () {
                Navigator.pop(ctx);
                iniciarNuevoDocumento(
                  context,
                  casaId: casaId,
                  elementoId: elementoId,
                  registroId: registroId,
                  habitacionId: habitacionId,
                  cargarElementosDisponibles: cargarElementosDisponibles,
                  crearElementoNuevo: crearElementoNuevo,
                  cargarProveedoresSugeridos: cargarProveedoresSugeridos,
                  cargarContactosDisponibles: cargarContactosDisponibles,
                );
              },
            ),
            IosRow(
              icon: Icons.edit_outlined,
              iconColor: ctx.colors.brand,
              title: 'Rellenar a mano',
              subtitle:
                  'Sin escanear nada, p. ej. lo que te han dicho de palabra',
              onTap: () {
                Navigator.pop(ctx);
                iniciarNuevoDocumentoManual(
                  context,
                  casaId: casaId,
                  elementoId: elementoId,
                  registroId: registroId,
                  habitacionId: habitacionId,
                  tipoInicial: tipoInicial,
                  cargarElementosDisponibles: cargarElementosDisponibles,
                  crearElementoNuevo: crearElementoNuevo,
                  cargarProveedoresSugeridos: cargarProveedoresSugeridos,
                  cargarContactosDisponibles: cargarContactosDisponibles,
                );
              },
            ),
          ],
        ),
      ),
    ),
  );
}

/// Elegir cómo añadir un pago: escanear (con IA) o rellenar a mano -- mismo
/// patrón que elegirFormaDeAnadirDocumento, para Pagos (CEO, noviembre 2026:
/// "Presupuestos y Facturas/Notas ya dejan escanear, Pagos solo dejaba
/// rellenar a mano").
Future<void> elegirFormaDeAnadirPago(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required String registroId,
  required String registroTitulo,
  required double? presupuesto,
  required String conceptoSugerido,
  VerificarAccesoDocumento? verificarAcceso,
}) {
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
        child: IosSection(
          rows: [
            IosRow(
              icon: Icons.document_scanner_outlined,
              iconColor: ctx.colors.brand,
              title: 'Escanear',
              subtitle: 'La IA rellena el importe y la fecha por ti',
              onTap: () {
                Navigator.pop(ctx);
                iniciarEscaneoPago(
                  context,
                  casaId: casaId,
                  elementoId: elementoId,
                  registroId: registroId,
                  registroTitulo: registroTitulo,
                  presupuesto: presupuesto,
                  conceptoSugeridoPorDefecto: conceptoSugerido,
                  verificarAcceso: verificarAcceso,
                );
              },
            ),
            IosRow(
              icon: Icons.edit_outlined,
              iconColor: ctx.colors.brand,
              title: 'Rellenar a mano',
              subtitle: 'Sin escanear nada',
              onTap: () {
                Navigator.pop(ctx);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PagoDetailScreen(
                      casaId: casaId,
                      elementoId: elementoId,
                      registroId: registroId,
                      registroTitulo: registroTitulo,
                      presupuesto: presupuesto,
                      editable: true,
                      conceptoSugerido: conceptoSugerido,
                      verificarAcceso: verificarAcceso,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    ),
  );
}

/// Escanear un recibo/justificante para registrar un pago -- mismo flujo de
/// IA que los Documentos (elegir origen, previsualizar, "Analizando
/// documento…"). La lectura solo prerellena el recibo de PagoDetailScreen
/// (importe/fecha/concepto), que el propietario siempre revisa y confirma
/// como con cualquier otro pago (sección 61 del spec: nunca se asume
/// información no confirmada). Si la IA falla, cae a PagoDetailScreen sin
/// prerellenar -- igual que iniciarNuevoDocumento cae al formulario manual.
///
/// Desde 2026-12-10 (CEO) el justificante SÍ acaba en Documentos del
/// evento, pero al GUARDAR el pago en PagoDetailScreen (ver
/// guardarJustificanteDePago), nunca aquí: si el propietario cancela, no
/// queda ningún documento huérfano.
/// Aviso cuando el comprobante escaneado no se pudo subir.
const textoComprobanteNoSubido =
    'No se pudo subir el comprobante. Puedes registrar el pago igualmente '
    'y adjuntarlo después desde el pago.';

Future<void> iniciarEscaneoPago(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required String registroId,
  required String registroTitulo,
  required double? presupuesto,
  required String conceptoSugeridoPorDefecto,
  VerificarAccesoDocumento? verificarAcceso,
}) async {
  final paginas = await _elegirPaginas(context);
  if (paginas == null || paginas.isEmpty || !context.mounted) return;

  final confirmadas = await Navigator.push<List<PaginaDocumento>>(
    context,
    MaterialPageRoute(
      builder: (_) => _VistaPreviaScreen(paginasIniciales: paginas),
    ),
  );
  if (confirmadas == null || confirmadas.isEmpty || !context.mounted) return;

  SugerenciaIA? sugerencia;
  String? comprobanteUrl;
  String? errorIA;
  var limiteIA = false;
  var comprobanteFallido = false;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      shape: AppDialog.shape(),
      content: const Row(
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 16),
          Expanded(child: Text('Analizando documento…')),
        ],
      ),
    ),
  );
  // Clasificar y subir arrancan juntos (ambos son awaits sobre Futures ya
  // en marcha) -- no se combinan con Future.wait porque un fallo de
  // clasificar no debe tirar también la subida: aunque la IA no acierte a
  // leer el recibo, el comprobante en sí puede quedar guardado igual.
  final clasificarFuture = hayPdfDemasiadoGrande(confirmadas)
      ? Future<SugerenciaIA?>.error(const _PdfDemasiadoGrande())
      : DocumentoService.clasificarConIA(
          confirmadas,
        ).timeout(const Duration(seconds: 55));
  final subirFuture = DocumentoService.subirArchivo(
    casaId,
    confirmadas.first.archivo,
    confirmadas.first.nombre,
    elementoId: elementoId,
    registroId: registroId,
  );
  try {
    sugerencia = await clasificarFuture;
  } on _PdfDemasiadoGrande {
    errorIA = textoPdfDemasiadoGrande;
  } catch (e, st) {
    if (!(e is FirebaseFunctionsException && e.code == 'resource-exhausted')) {
      AppError.registrar(e, st);
    }
    errorIA = mensajeErrorIA(e);
    limiteIA = LimiteIA.esLimite(e);
  }
  try {
    comprobanteUrl = await subirFuture;
  } catch (e, st) {
    // No bloquea el flujo -- el pago se puede registrar igual, solo sin
    // comprobante adjunto. Pero nunca en silencio: se registra y se avisa
    // (antes era un debugPrint y el propietario creía que el comprobante
    // estaba guardado).
    AppError.registrar(e, st);
    comprobanteFallido = true;
  }
  if (context.mounted) Navigator.pop(context);

  if (!context.mounted) return;
  if (errorIA != null) {
    // Límite diario: Hogar ofrece además «Hazte Fundador» (limite_ia.dart).
    if (limiteIA) {
      LimiteIA.mostrar(context, errorIA);
    } else {
      AppError.show(context, errorIA);
    }
  }
  if (comprobanteFallido) AppError.show(context, textoComprobanteNoSubido);

  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => PagoDetailScreen(
        casaId: casaId,
        elementoId: elementoId,
        registroId: registroId,
        registroTitulo: registroTitulo,
        presupuesto: presupuesto,
        editable: true,
        fechaSugerida: sugerencia?.fecha,
        importeSugerido: sugerencia?.importe,
        comprobanteSugerido: comprobanteUrl,
        comprobanteNombreSugerido: confirmadas.first.nombre,
        conceptoSugerido:
            sugerencia?.proveedor ??
            sugerencia?.descripcionTrabajo ??
            conceptoSugeridoPorDefecto,
        verificarAcceso: verificarAcceso,
      ),
    ),
  );
}

// =============================================================================
// SELECCIÓN DE ORIGEN: cámara, galería (varias páginas) o archivo (PDF)
// =============================================================================

/// La misma hoja de origen (cámara, galería o archivo) que usa el escaneo de
/// documentos, para «Añadir foto o documento» en el presupuesto y el cambio
/// de alcance de Pro (ver adjunto_ia.dart).
Future<List<PaginaDocumento>?> elegirPaginasDocumento(BuildContext context) =>
    _elegirPaginas(context);

Future<List<PaginaDocumento>?> _elegirPaginas(BuildContext context) async {
  final picker = ImagePicker();
  return showModalBottomSheet<List<PaginaDocumento>>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: ctx.colors.inkMuted.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            IosSection(
              rows: [
                IosRow(
                  icon: Icons.photo_camera_outlined,
                  iconColor: ctx.colors.brand,
                  title: 'Hacer una foto',
                  onTap: () async {
                    final navigator = Navigator.of(ctx);
                    final foto = await picker.pickImage(
                      source: ImageSource.camera,
                      imageQuality: 85,
                      maxWidth: 1600,
                      maxHeight: 1600,
                    );
                    if (!ctx.mounted) return;
                    if (foto == null) return navigator.pop(null);
                    navigator.pop([_paginaDesdeXFile(foto)]);
                  },
                ),
                IosRow(
                  icon: Icons.photo_library_outlined,
                  iconColor: ctx.colors.brand,
                  title: 'Elegir de la galería',
                  subtitle:
                      'Puedes seleccionar varias fotos si el documento tiene varias páginas',
                  onTap: () async {
                    final navigator = Navigator.of(ctx);
                    final fotos = await picker.pickMultiImage(
                      imageQuality: 85,
                      maxWidth: 1600,
                      maxHeight: 1600,
                    );
                    if (!ctx.mounted) return;
                    if (fotos.isEmpty) return navigator.pop(null);
                    navigator.pop(fotos.map(_paginaDesdeXFile).toList());
                  },
                ),
                IosRow(
                  icon: Icons.upload_file_outlined,
                  iconColor: ctx.colors.brand,
                  title: 'Subir archivo (PDF o imagen)',
                  onTap: () async {
                    final navigator = Navigator.of(ctx);
                    final resultado = await FilePicker.platform.pickFiles(
                      allowMultiple: true,
                      type: FileType.custom,
                      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
                    );
                    if (!ctx.mounted) return;
                    final paths =
                        resultado?.files
                            .where((f) => f.path != null)
                            .map((f) => f.path!)
                            .toList() ??
                        [];
                    if (paths.isEmpty) return navigator.pop(null);
                    // Las fotos subidas como archivo se reducen a 1600 px
                    // como las de la cámara y la galería (CEO, 2026-12-30).
                    final paginas = await Future.wait(
                      paths.map(_paginaDesdeRuta).map(reducirImagenParaIA),
                    );
                    if (!ctx.mounted) return;
                    navigator.pop(paginas);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

PaginaDocumento _paginaDesdeXFile(XFile foto) => PaginaDocumento(
  archivo: File(foto.path),
  mediaType: foto.path.toLowerCase().endsWith('.png')
      ? 'image/png'
      : 'image/jpeg',
  nombre: foto.name,
);

/// Lado máximo de una foto para la IA, el mismo que usan la cámara y la
/// galería (image_picker con maxWidth/maxHeight 1600).
const int ladoMaximoImagenIA = 1600;

/// Calidad JPEG de las fotos reducidas para la IA.
const int calidadJpegImagenIA = 85;

/// Decodifica [bytes] (JPG/PNG), corrige la orientación EXIF, reduce a
/// [ladoMaximoImagenIA] px de lado como mucho y lo codifica como JPEG de
/// calidad [calidadJpegImagenIA]. Null si no es un JPG/PNG válido o falla
/// cualquier cosa: nunca lanza. Función de nivel superior para poder
/// ejecutarla en otro isolate.
///
/// Se usa el decodificador concreto (JPEG o PNG, según la cabecera) y no
/// img.decodeImage, que prueba todos los formatos y con bytes raros o
/// cortos lanza RangeError desde el de PSD (CI, 2026-12-30).
Uint8List? reducirBytesJpegParaIA(Uint8List bytes) {
  try {
    return _reducirBytesJpeg(bytes);
  } catch (_) {
    return null;
  }
}

Uint8List? _reducirBytesJpeg(Uint8List bytes) {
  final img.Decoder decoder;
  if (img.JpegDecoder().isValidFile(bytes)) {
    decoder = img.JpegDecoder();
  } else if (img.PngDecoder().isValidFile(bytes)) {
    decoder = img.PngDecoder();
  } else {
    return null;
  }
  final original = decoder.decode(bytes);
  if (original == null) return null;
  var imagen = img.bakeOrientation(original);
  final lado = math.max(imagen.width, imagen.height);
  if (lado > ladoMaximoImagenIA) {
    final escala = ladoMaximoImagenIA / lado;
    imagen = img.copyResize(
      imagen,
      width: (imagen.width * escala).round(),
      height: (imagen.height * escala).round(),
      interpolation: img.Interpolation.average,
    );
  }
  return img.encodeJpg(imagen, quality: calidadJpegImagenIA);
}

/// Reduce una foto JPG/PNG para la IA (CEO, 2026-12-30): JPEG de calidad
/// [calidadJpegImagenIA] con [ladoMaximoImagenIA] px de lado como mucho, el
/// mismo tamaño que la cámara y la galería. Se hace en otro isolate para no
/// congelar la app con fotos grandes, y se queda con la más pequeña en bytes
/// (la original o la reducida). Un PDF, o cualquier fallo, devuelve la
/// página tal cual.
Future<PaginaDocumento> reducirImagenParaIA(PaginaDocumento pagina) async {
  if (pagina.mediaType == 'application/pdf') return pagina;
  try {
    final bytes = await pagina.archivo.readAsBytes();
    final reducida = await Isolate.run(() => reducirBytesJpegParaIA(bytes));
    if (reducida == null || reducida.length >= bytes.length) return pagina;
    final salida = File(
      '${Directory.systemTemp.path}/repara_${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await salida.writeAsBytes(reducida, flush: true);
    final base = pagina.nombre.replaceAll(
      RegExp(r'\.(jpe?g|png)$', caseSensitive: false),
      '',
    );
    return PaginaDocumento(
      archivo: salida,
      mediaType: 'image/jpeg',
      nombre: '$base.jpg',
    );
  } catch (e, st) {
    // Se sigue con la página original; nunca en silencio.
    try {
      AppError.registrar(e, st);
    } catch (_) {
      debugPrint('reducirImagenParaIA: $e');
    }
    return pagina;
  }
}

PaginaDocumento _paginaDesdeRuta(String ruta) {
  final extension = ruta.toLowerCase().split('.').last;
  final mediaType = switch (extension) {
    'pdf' => 'application/pdf',
    'png' => 'image/png',
    _ => 'image/jpeg',
  };
  return PaginaDocumento(
    archivo: File(ruta),
    mediaType: mediaType,
    nombre: ruta.split(Platform.pathSeparator).last,
  );
}

bool _esPdf(PaginaDocumento p) => p.mediaType == 'application/pdf';

// =============================================================================
// VISTA PREVIA: revisar páginas seleccionadas antes de analizarlas
// =============================================================================
class _VistaPreviaScreen extends StatefulWidget {
  const _VistaPreviaScreen({required this.paginasIniciales});

  final List<PaginaDocumento> paginasIniciales;

  @override
  State<_VistaPreviaScreen> createState() => _VistaPreviaScreenState();
}

class _VistaPreviaScreenState extends State<_VistaPreviaScreen> {
  late final List<PaginaDocumento> _paginas = List.of(widget.paginasIniciales);

  Future<void> _anadirMas() async {
    final nuevas = await _elegirPaginas(context);
    if (nuevas == null) return;
    setState(() => _paginas.addAll(nuevas));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _paginas.length > 1 ? '${_paginas.length} páginas' : 'Vista previa',
        ),
      ),
      body: _paginas.isEmpty
          ? Center(
              child: Text(
                'No queda ninguna página.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.all(ReparaSpace.s4),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: ReparaSpace.s3,
                crossAxisSpacing: ReparaSpace.s3,
              ),
              itemCount: _paginas.length,
              itemBuilder: (context, i) {
                final p = _paginas[i];
                return Stack(
                  children: [
                    Positioned.fill(
                      child: Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(ReparaRadius.md),
                          border: Border.all(color: context.colors.border),
                        ),
                        child: _esPdf(p)
                            ? Container(
                                color: context.colors.surfaceMuted,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.picture_as_pdf_outlined,
                                      size: 40,
                                      color: context.colors.inkMuted,
                                    ),
                                    const SizedBox(height: ReparaSpace.s1),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: ReparaSpace.s2,
                                      ),
                                      child: Text(
                                        p.nombre,
                                        textAlign: TextAlign.center,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Image.file(
                                p.archivo,
                                fit: BoxFit.cover,
                                width: double.infinity,
                                height: double.infinity,
                              ),
                      ),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: InkWell(
                        onTap: () => setState(() => _paginas.removeAt(i)),
                        child: CircleAvatar(
                          radius: 14,
                          backgroundColor: Colors.black54,
                          child: const Icon(
                            Icons.close,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    if (_paginas.length > 1)
                      Positioned(
                        bottom: 4,
                        left: 4,
                        child: CircleAvatar(
                          radius: 11,
                          backgroundColor: context.colors.brand,
                          child: Text(
                            '${i + 1}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(ReparaSpace.s4),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _anadirMas,
                  icon: const Icon(Icons.add),
                  label: const Text('Añadir más'),
                ),
              ),
              const SizedBox(width: ReparaSpace.s3),
              Expanded(
                child: FilledButton(
                  onPressed: _paginas.isEmpty
                      ? null
                      : () => Navigator.pop(context, _paginas),
                  child: const Text('Continuar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// PANTALLA DE REVISIÓN: "Hemos preparado el registro de tu documento"
// =============================================================================
/// Pantalla de revisión del documento antes de guardarlo. Pública solo para
/// los tests; se abre siempre desde [iniciarNuevoDocumento] o
/// [iniciarNuevoDocumentoManual].
@visibleForTesting
class RevisionDocumentoScreen extends StatefulWidget {
  const RevisionDocumentoScreen({
    required this.casaId,
    required this.paginas,
    required this.sugerencia,
    required this.elementos,
    this.contactos = const [],
    this.elementoIdInicial,
    this.registroIdInicial,
    this.habitacionIdInicial,
    this.tipoInicial,
    this.crearElementoNuevo,
    this.habitacionesDisponibles,
    this.crearHabitacion,
    this.paraCrearElemento = false,
    this.cargarProveedoresSugeridos,
    this.tiposPermitidos,
    this.importeDeReferencia,
    this.textoNoCambiaImportes = textoNoCambiaLoQueDebes,
  });

  final List<TipoDocumento>? tiposPermitidos;
  final double? importeDeReferencia;
  final String textoNoCambiaImportes;
  final String casaId;
  final List<PaginaDocumento> paginas;
  final SugerenciaIA? sugerencia;
  final List<ElementoResumen> elementos;
  final List<ContactoResumen> contactos;
  final String? elementoIdInicial;
  final String? registroIdInicial;
  final String? habitacionIdInicial;
  final CrearElementoNuevo? crearElementoNuevo;

  /// Habitaciones para el elemento nuevo; null = no se ofrece elegir.
  final StreamHabitacionesDisponibles? habitacionesDisponibles;

  /// Crea una habitación nueva sin salir del flujo; null = no se ofrece
  /// «+ Nueva habitación».
  final CrearHabitacion? crearHabitacion;

  /// Se llegó desde «Escanear factura, ticket o garantía»: se quiere crear
  /// el elemento.
  final bool paraCrearElemento;
  final CargarProveedoresSugeridos? cargarProveedoresSugeridos;
  // Categoría ya elegida antes de llegar aquí (CEO, noviembre 2026: "Añadir"
  // desde Presupuestos/Facturas-Notas) -- gana sobre la sugerencia de la IA,
  // que aquí ni siquiera existe (solo se usa desde iniciarNuevoDocumentoManual).
  final TipoDocumento? tipoInicial;

  @override
  State<RevisionDocumentoScreen> createState() =>
      _RevisionDocumentoScreenState();
}

class _RevisionDocumentoScreenState extends State<RevisionDocumentoScreen> {
  late TipoDocumento _tipo = _tipoValido(
    widget.tipoInicial ?? widget.sugerencia?.tipo ?? TipoDocumento.otro,
  );

  /// La IA propone, pero no puede elegir un tipo que aquí no se ofrece.
  TipoDocumento _tipoValido(TipoDocumento t) {
    final permitidos = widget.tiposPermitidos;
    if (permitidos == null || permitidos.contains(t)) return t;
    return permitidos.contains(TipoDocumento.otro)
        ? TipoDocumento.otro
        : permitidos.first;
  }
  late TipoRegistro _tipoRegistro = _tipoRegistroPorDefecto(
    widget.sugerencia?.tipo,
  );
  late final _proveedorCtrl = TextEditingController(
    text: widget.sugerencia?.proveedor ?? '',
  );
  final _proveedorFocusNode = FocusNode();
  // Sugerencias de proveedores ya usados en esta casa (CEO, noviembre 2026,
  // Fase 1 de reutilización de datos) -- carga única al abrir la pantalla,
  // no un stream: nadie más añade un documento a la misma casa mientras se
  // rellena este formulario, así que no hace falta mantenerla viva.
  List<String> _proveedoresSugeridos = const [];
  // Integración de Contactos en el escaneo documental (CEO, noviembre
  // 2026): true en cuanto el usuario confirma o descarta la sugerencia de
  // contacto -- nunca se vuelve a mostrar después, haya aceptado o no
  // (confirmar ya dejó su nombre en el campo; descartar ya dijo que no).
  bool _sugerenciaContactoResuelta = false;
  late final _nifCtrl = TextEditingController(
    text: widget.sugerencia?.nifCif ?? '',
  );
  late final _numeroCtrl = TextEditingController(
    text: widget.sugerencia?.numeroReferencia ?? '',
  );
  late final _importeCtrl = TextEditingController(
    text: _formatoImporte(widget.sugerencia?.importe),
  );
  late final _baseCtrl = TextEditingController(
    text: _formatoImporte(widget.sugerencia?.baseImponible),
  );
  late final _impuestosCtrl = TextEditingController(
    text: _formatoImporte(widget.sugerencia?.impuestos),
  );
  late final _descripcionCtrl = TextEditingController(
    text: widget.sugerencia?.descripcionTrabajo ?? '',
  );
  late final _garantiaCtrl = TextEditingController(
    text: widget.sugerencia?.garantiaTexto ?? '',
  );
  late final _observacionesCtrl = TextEditingController(
    text: widget.sugerencia?.observaciones ?? '',
  );
  late DateTime? _fecha = widget.sugerencia?.fecha;
  late DateTime? _fechaVencimiento = widget.sugerencia?.fechaVencimiento;
  late String? _elementoId =
      widget.elementoIdInicial ??
      _buscarIdPorNombre(widget.elementos, widget.sugerencia?.elementoSugerido);
  late final String? _registroId = widget.registroIdInicial;
  bool _guardando = false;

  /// Errores de los importes al guardar: antes «1.200,50» se perdía sin
  /// avisar (QA 2027-01-01, B-03).
  final Map<TextEditingController, String?> _erroresImporte = {};

  /// «¿Ya está pagada?» (QA 2027-01-01, B-04): una factura escaneada casi
  /// siempre está pagada ya; antes el evento nacía «pendiente de pago» y le
  /// decía al usuario que debía algo que ya había pagado. Sí por defecto.
  bool _yaPagada = true;

  /// Evento y elemento ya creados en un intento anterior que falló después
  /// (p. ej. al subir el archivo): el reintento los reutiliza en vez de
  /// duplicarlos (QA 2027-01-01, J-05).
  String? _registroCreadoEnIntento;

  // Crear elemento (auditoría de producto, octubre 2026; CEO 2026-12-30):
  // si la IA lee en el documento un aparato que no está en la casa
  // (elementoNuevo), o se llegó para crear un elemento, se ofrece crearlo
  // con los datos del documento. Siempre se puede elegir «+ Crear elemento
  // nuevo» en el desplegable. El propietario confirma el nombre.
  late bool _crearElementoNuevo =
      widget.elementoIdInicial == null &&
      widget.crearElementoNuevo != null &&
      _elementoId == null &&
      (_nombreElementoNuevoSugerido != null || widget.paraCrearElemento);
  late final _nuevoElementoNombreCtrl = TextEditingController(
    text: _nombreElementoNuevoSugerido ?? '',
  );
  // Habitación del elemento nuevo («Sin habitación» = null).
  late String? _habitacionNuevoElemento = widget.habitacionIdInicial;
  bool _mostrarErrorNombreElemento = false;
  // Habitación creada desde aquí, para mostrarla elegida aunque el stream
  // aún no la haya traído.
  HabitacionResumen? _habitacionCreada;
  // Al cancelar o fallar «+ Nueva habitación», el desplegable vuelve a la
  // elección anterior (se reconstruye con otra clave).
  int _reinicioSelectorHabitacion = 0;

  Future<void> _nuevaHabitacion(List<HabitacionResumen> existentes) async {
    final crear = widget.crearHabitacion;
    if (crear == null) return;
    final nombre = await pedirNombreNuevaHabitacion(
      context,
      nombresExistentes: existentes.map((h) => h.nombre),
    );
    if (!mounted) return;
    if (nombre == null) {
      setState(() => _reinicioSelectorHabitacion++);
      return;
    }
    try {
      final id = await crear(widget.casaId, nombre);
      if (!mounted) return;
      setState(() {
        _habitacionCreada = (id: id, nombre: nombre);
        _habitacionNuevoElemento = id;
        _reinicioSelectorHabitacion++;
      });
    } catch (e, st) {
      if (!mounted) return;
      setState(() => _reinicioSelectorHabitacion++);
      AppError.show(
        context,
        'No se pudo crear la habitación. Inténtalo de nuevo.',
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Nombre que propone la IA para el elemento nuevo: elementoNuevo o, en
  /// un servidor antiguo, un elementoSugerido que no está en la lista.
  String? get _nombreElementoNuevoSugerido {
    final nuevo = widget.sugerencia?.elementoNuevo;
    if (nuevo != null) return nuevo.nombreCompleto;
    final sugerido = widget.sugerencia?.elementoSugerido;
    if (sugerido != null &&
        _buscarIdPorNombre(widget.elementos, sugerido) == null) {
      return sugerido;
    }
    return null;
  }

  /// Habitación con la que se guarda el documento.
  String? get _habitacionDocumento =>
      _crearElementoNuevo ? _habitacionNuevoElemento : widget.habitacionIdInicial;

  static const _valorCrearElemento = '__crear_elemento_nuevo__';

  static String _formatoImporte(double? v) =>
      v == null ? '' : importeParaEditar(v);

  static String? _buscarIdPorNombre(
    List<ElementoResumen> lista,
    String? nombre,
  ) {
    if (nombre == null) return null;
    for (final item in lista) {
      if (item.nombre.toLowerCase() == nombre.toLowerCase()) return item.id;
    }
    return null;
  }

  ContactoResumen? get _contactoSugerido => _sugerenciaContactoResuelta
      ? null
      : buscarContactoSugerido(
          widget.contactos,
          widget.sugerencia?.proveedorSugerido,
        );

  void _confirmarContactoSugerido(ContactoResumen contacto) {
    setState(() {
      _proveedorCtrl.text = contacto.nombre;
      _sugerenciaContactoResuelta = true;
    });
  }

  void _descartarContactoSugerido() {
    setState(() => _sugerenciaContactoResuelta = true);
  }

  static TipoRegistro _tipoRegistroPorDefecto(TipoDocumento? t) => switch (t) {
    TipoDocumento.factura ||
    TipoDocumento.presupuesto => TipoRegistro.reparacion,
    _ => TipoRegistro.nota,
  };

  String _nombreElementoParaRegistro() {
    if (_crearElementoNuevo) return _nuevoElementoNombreCtrl.text.trim();
    for (final e in widget.elementos) {
      if (e.id == _elementoId) return e.nombre;
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    // Los contactos ya los tenemos (widget.contactos, cargados antes de
    // llegar aquí) -- se ofrecen de inmediato en el autocompletado del
    // proveedor, para poder "elegir otro" sin esperar a nada (integración
    // de Contactos en el escaneo documental, CEO, noviembre 2026).
    _proveedoresSugeridos = valoresRecientesSinDuplicados(
      widget.contactos.map((c) => c.nombre),
    );
    // Un profesional invitado a un registro concreto no tiene permiso para
    // listar todos los documentos de la casa -- igual que con
    // cargarElementosDisponibles, se sigue sin sugerencias en vez de
    // reventar el flujo. Pro (y cualquier llamador que no lo pase) tampoco
    // ve sugerencias -- se sigue exactamente igual que antes.
    final cargar = widget.cargarProveedoresSugeridos;
    if (cargar == null) return;
    cargar(widget.casaId)
        .then((valores) {
          if (mounted) {
            setState(
              () => _proveedoresSugeridos = valoresRecientesSinDuplicados([
                ...widget.contactos.map((c) => c.nombre),
                ...valores,
              ]),
            );
          }
        })
        .catchError((Object _) {
          // sin acceso al listado completo -- se sigue solo con los contactos.
        });
  }

  @override
  void dispose() {
    _proveedorCtrl.dispose();
    _proveedorFocusNode.dispose();
    _nifCtrl.dispose();
    _numeroCtrl.dispose();
    _importeCtrl.dispose();
    _baseCtrl.dispose();
    _impuestosCtrl.dispose();
    _descripcionCtrl.dispose();
    _garantiaCtrl.dispose();
    _observacionesCtrl.dispose();
    _nuevoElementoNombreCtrl.dispose();
    super.dispose();
  }

  Future<void> _elegirFecha({required bool vencimiento}) async {
    final elegida = await showDatePicker(
      context: context,
      initialDate: (vencimiento ? _fechaVencimiento : _fecha) ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (elegida == null) return;
    setState(() {
      if (vencimiento) {
        _fechaVencimiento = elegida;
      } else {
        _fecha = elegida;
      }
    });
  }

  double? get _importe => importeDe(_importeCtrl.text);

  /// Se creará un evento nuevo al guardar (documento sin evento, pero con
  /// elemento): es cuando tiene sentido preguntar si ya está pagada.
  bool get _creaEventoNuevo =>
      _registroId == null && (_elementoId != null || _crearElementoNuevo);

  bool get _preguntarSiPagada =>
      _creaEventoNuevo &&
      (_tipo == TipoDocumento.factura ||
          _tipo == TipoDocumento.justificante) &&
      (_importe ?? 0) > 0;

  bool _validarImportes() {
    var ok = true;
    setState(() {
      for (final c in [_baseCtrl, _impuestosCtrl, _importeCtrl]) {
        _erroresImporte[c] = validarImporte(c.text);
        if (_erroresImporte[c] != null) ok = false;
      }
    });
    return ok;
  }

  void _limpiarErrorImporte(TextEditingController c) {
    if (_erroresImporte[c] != null) {
      setState(() => _erroresImporte[c] = null);
    }
  }
  String? get _proveedor =>
      _proveedorCtrl.text.trim().isEmpty ? null : _proveedorCtrl.text.trim();

  Future<void> _guardar({required bool comoBorrador}) async {
    if (_guardando) return;
    if (!_validarImportes()) return;
    // Con «crear elemento nuevo» abierto, hace falta el nombre (para no
    // crear nada, «No crear, elegir uno que ya existe»).
    if (_crearElementoNuevo && _nuevoElementoNombreCtrl.text.trim().isEmpty) {
      setState(() => _mostrarErrorNombreElemento = true);
      return;
    }
    // Avisos suaves (diseño 2026-12-22, sección 2.8): nunca bloquean, solo
    // dan la opción de corregir antes de guardar.
    if (!comoBorrador) {
      final fecha = _fecha;
      if (fechaDocumentoFutura(fecha)) {
        final seguir = await avisoFechaFutura(context, fecha!);
        if (!seguir || !mounted) return;
      }
      final importe = _importe;
      final referencia = widget.importeDeReferencia;
      if (facturaSuperaPresupuesto(
        tipo: _tipo,
        importe: importe,
        referencia: referencia,
      )) {
        final seguir = await avisoFacturaSuperaPresupuesto(
          context,
          importe: importe!,
          referencia: referencia!,
          textoNoCambiaImportes: widget.textoNoCambiaImportes,
        );
        if (!seguir || !mounted) return;
      }
    }
    setState(() => _guardando = true);
    try {
      if (!comoBorrador) {
        final duplicado = await DocumentoService.posibleDuplicado(
          widget.casaId,
          proveedor: _proveedor,
          importe: _importe,
          fecha: _fecha,
          elementoId: _elementoId,
          registroId: _registroId,
        );
        if (duplicado && mounted) {
          final continuar = await AppDialog.confirm(
            context,
            title: 'Posible documento duplicado',
            message:
                'Ya existe un documento del mismo proveedor, importe y fecha en esta casa. ¿Guardar de todas formas?',
            confirmLabel: 'Guardar igualmente',
          );
          if (!continuar) {
            setState(() => _guardando = false);
            return;
          }
        }
      }

      if (_crearElementoNuevo &&
          _nuevoElementoNombreCtrl.text.trim().isNotEmpty &&
          widget.crearElementoNuevo != null) {
        _elementoId = await widget.crearElementoNuevo!(
          widget.casaId,
          (
            nombre: _nuevoElementoNombreCtrl.text.trim(),
            habitacionId: _habitacionNuevoElemento,
            coste: _importe,
            fechaInstalacion: _fecha,
            garantiaHasta: _fechaVencimiento,
            profesionalNombre: _proveedor,
          ),
        );
        // Ya existe: si algo falla después, el reintento no lo duplica.
        _crearElementoNuevo = false;
      }

      final urls = <String>[];
      for (final p in widget.paginas) {
        urls.add(
          await DocumentoService.subirArchivo(
            widget.casaId,
            p.archivo,
            p.nombre,
            elementoId: _elementoId,
            registroId: _registroId,
          ),
        );
      }
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';

      // Un registro nunca vive sin elemento -- si este documento no venía ya
      // vinculado a un registro concreto pero sí hay un elemento de por
      // medio, se crea aquí su registro fundacional para que el documento
      // quede reflejado en el historial del elemento (octubre 2026, fusión
      // Elemento/Trabajo/Evento). Un documento sin elemento sigue sin tener
      // registro -- se archiva igualmente en Documentos, sin historial.
      String? registroId = _registroId ?? _registroCreadoEnIntento;
      final crearRegistroNuevo =
          !comoBorrador && registroId == null && _elementoId != null;
      // El evento es de este documento: recién creado, o creado en un
      // intento anterior que falló después (el reintento termina el trabajo).
      final registroPropio =
          crearRegistroNuevo ||
          (!comoBorrador &&
              _registroId == null &&
              _registroCreadoEnIntento != null);
      final registrarPago = registroPropio && _preguntarSiPagada && _yaPagada;
      if (crearRegistroNuevo) {
        registroId = await RegistroService.crear(
          widget.casaId,
          _elementoId!,
          Registro(
            id: '',
            elementoNombre: _nombreElementoParaRegistro(),
            tipo: _tipoRegistro,
            esConProfesional: false,
            titulo: _numeroCtrl.text.trim().isNotEmpty
                ? '${nombreTipoDocumento(_tipo)} · ${_numeroCtrl.text.trim()}'
                : nombreTipoDocumento(_tipo),
            estado: estadoInicialRegistroSimple(_importe),
            fecha: _fecha ?? DateTime.now(),
            descripcion: _descripcionCtrl.text.trim().isEmpty
                ? null
                : _descripcionCtrl.text.trim(),
            garantiaHasta: _fechaVencimiento,
            coste: _importe,
            profesionalNombre: _proveedor,
          ),
          createdBy: uid,
        );
        _registroCreadoEnIntento = registroId;
      }

      final documento = Documento(
        id: '',
        // Sin páginas = relleno a mano, sin archivo (CEO, noviembre 2026) --
        // url vacía es la señal de "sin archivo adjunto" en toda la app (ver
        // documento_abrir.dart).
        url: urls.isEmpty ? '' : urls.first,
        nombreArchivo: widget.paginas.isEmpty
            ? nombreTipoDocumento(_tipo)
            : widget.paginas.first.nombre,
        tipo: _tipo,
        fecha: _fecha,
        proveedor: _proveedor,
        importe: _importe,
        numeroReferencia: _numeroCtrl.text.trim().isEmpty
            ? null
            : _numeroCtrl.text.trim(),
        fechaVencimiento: _fechaVencimiento,
        nifCif: _nifCtrl.text.trim().isEmpty ? null : _nifCtrl.text.trim(),
        baseImponible: importeDe(_baseCtrl.text),
        impuestos: importeDe(_impuestosCtrl.text),
        descripcionTrabajo: _descripcionCtrl.text.trim().isEmpty
            ? null
            : _descripcionCtrl.text.trim(),
        garantiaTexto: _garantiaCtrl.text.trim().isEmpty
            ? null
            : _garantiaCtrl.text.trim(),
        observaciones: _observacionesCtrl.text.trim().isEmpty
            ? null
            : _observacionesCtrl.text.trim(),
        archivosAdicionales: urls.skip(1).toList(),
        elementoId: _elementoId,
        registroId: registroId,
        habitacionId: _habitacionDocumento,
        estadoIA: comoBorrador ? EstadoIA.pendiente : EstadoIA.confirmado,
        creadoPorIA: widget.sugerencia != null,
      );

      final documentoId = await DocumentoService.crear(
        widget.casaId,
        documento,
        createdBy: uid,
      );
      unawaited(AnalyticsService.firstDocumentUploaded());
      unawaited(AnalyticsService.documentConfirmed(comoBorrador: comoBorrador));

      if (registroPropio) {
        await RegistroService.actualizar(
          widget.casaId,
          _elementoId!,
          registroId!,
          {
            'documentoIds': [documentoId],
          },
        );
      }

      // Factura ya pagada (B-04): se registra su pago, con la propia
      // factura como comprobante. El servidor pasa el evento a terminado.
      // Si falla, el documento ya está guardado: se avisa, sin deshacer.
      var pagoFallido = false;
      if (registrarPago) {
        try {
          await PagoService.crear(
            widget.casaId,
            _elementoId!,
            registroId!,
            Pago(
              id: '',
              fecha: _fechaPagoFactura(_fecha),
              importe: _importe!,
              concepto: nombreTipoDocumento(_tipo),
              comprobante: urls.isEmpty ? null : urls.first,
            ),
            clientRequestId: 'factura-$documentoId',
          );
        } catch (e, st) {
          AppError.registrar(e, st);
          pagoFallido = true;
        }
      }

      if (mounted) {
        AppError.showSuccess(
          context,
          comoBorrador
              ? 'Guardado como borrador.'
              : pagoFallido
              ? 'Documento guardado, pero no se pudo apuntar el pago. '
                    'Apúntalo desde el evento.'
              : 'Documento archivado en el historial.',
        );
        Navigator.pop<DocumentoGuardado>(context, (
          id: documentoId,
          documento: documento,
        ));
      }
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo guardar el documento. Inténtalo de nuevo.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  /// Bloque «crear elemento nuevo»: de dónde sale el nombre, el nombre, la
  /// habitación y la vuelta a elegir uno que ya existe.
  Widget _bloqueCrearElemento(BuildContext context) {
    final sugerido = _nombreElementoNuevoSugerido;
    final mensaje = sugerido != null
        ? 'La IA ha encontrado «$sugerido» en el documento y no está en tu '
              'casa. Se creará como elemento nuevo con los datos de este '
              'documento.'
        : widget.paraCrearElemento && widget.sugerencia != null
        ? textoSinAparatoEnDocumento
        : 'Se creará un elemento nuevo con los datos de este documento.';
    final cargarHabitaciones = widget.habitacionesDisponibles;
    return Container(
      key: const ValueKey('revision-crear-elemento'),
      padding: const EdgeInsets.all(ReparaSpace.s3),
      decoration: BoxDecoration(
        color: context.colors.brand.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(ReparaRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                sugerido != null
                    ? Icons.auto_awesome_outlined
                    : Icons.add_circle_outline,
                size: 18,
                color: context.colors.brand,
              ),
              const SizedBox(width: ReparaSpace.s2),
              Expanded(
                child: Text(
                  mensaje,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: ReparaSpace.s2),
          TextField(
            key: const ValueKey('revision-nombre-elemento'),
            controller: _nuevoElementoNombreCtrl,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Nombre del elemento nuevo',
              hintText: 'p. ej. Altavoz',
              isDense: true,
              errorText: _mostrarErrorNombreElemento
                  ? 'Escribe el nombre del elemento.'
                  : null,
            ),
            onChanged: (_) {
              if (_mostrarErrorNombreElemento) {
                setState(() => _mostrarErrorNombreElemento = false);
              }
            },
          ),
          if (cargarHabitaciones != null) ...[
            const SizedBox(height: ReparaSpace.s3),
            StreamBuilder<List<HabitacionResumen>>(
              stream: cargarHabitaciones(widget.casaId),
              builder: (context, snapshot) {
                final creada = _habitacionCreada;
                final habitaciones = [
                  ...?snapshot.data,
                  if (creada != null &&
                      !(snapshot.data ?? const []).any((h) => h.id == creada.id))
                    creada,
                ];
                // Mientras no ha llegado la habitación preseleccionada, se
                // muestra «Sin habitación» sin perder la elección.
                final existe = habitaciones.any(
                  (h) => h.id == _habitacionNuevoElemento,
                );
                return DropdownButtonFormField<String?>(
                  key: ValueKey(
                    'revision-habitacion-$_reinicioSelectorHabitacion-'
                    '${habitaciones.map((h) => h.id).join(',')}',
                  ),
                  initialValue: existe ? _habitacionNuevoElemento : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Habitación',
                    isDense: true,
                  ),
                  // Habitaciones que ya existen, «Sin habitación» y «+ Nueva
                  // habitación» (CEO, 2026-12-30).
                  items: [
                    for (final h in habitaciones)
                      DropdownMenuItem(
                        value: h.id,
                        child: Text(h.nombre, overflow: TextOverflow.ellipsis),
                      ),
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Sin habitación'),
                    ),
                    if (widget.crearHabitacion != null)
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
                    setState(() => _habitacionNuevoElemento = v);
                  },
                );
              },
            ),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() {
                _crearElementoNuevo = false;
                _mostrarErrorNombreElemento = false;
              }),
              child: const Text('No crear, elegir uno que ya existe'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final confianza = widget.sugerencia?.confianza;
    final sinArchivo = widget.paginas.isEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(sinArchivo ? 'Añadir a mano' : 'Revisar documento'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(ReparaSpace.s4),
          children: [
            Text(
              sinArchivo
                  ? 'Añade los datos a mano'
                  : widget.sugerencia != null
                  ? 'Hemos preparado los datos de tu documento'
                  : 'No hemos podido leer el documento automáticamente',
              style: Theme.of(context).textTheme.displaySmall,
            ),
            const SizedBox(height: ReparaSpace.s1),
            Text(
              sinArchivo
                  ? 'Sin archivo, solo los datos que tengas a mano, p. ej. un presupuesto que te hayan dado de palabra o en papel.'
                  : widget.sugerencia != null
                  ? 'Revisa los datos y corrige lo que haga falta antes de guardar.'
                  : 'Rellena los datos a mano.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (confianza == 'baja') ...[
              const SizedBox(height: ReparaSpace.s3),
              Container(
                padding: const EdgeInsets.all(ReparaSpace.s3),
                decoration: BoxDecoration(
                  color: context.colors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(ReparaRadius.sm),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: context.colors.warning,
                    ),
                    const SizedBox(width: ReparaSpace.s2),
                    Expanded(
                      child: Text(
                        'La IA no está muy segura de estos datos. Revísalos con más cuidado.',
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: context.colors.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (!sinArchivo) ...[
              const SizedBox(height: ReparaSpace.s4),
              SeccionFormulario(
                titulo: 'Documento original',
                children: [
                  SizedBox(
                    height: 90,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: widget.paginas.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(width: ReparaSpace.s2),
                      itemBuilder: (context, i) {
                        final p = widget.paginas[i];
                        return Container(
                          width: 70,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              ReparaRadius.sm,
                            ),
                            border: Border.all(color: context.colors.border),
                          ),
                          child: _esPdf(p)
                              ? Container(
                                  color: context.colors.surfaceMuted,
                                  child: const Icon(
                                    Icons.picture_as_pdf_outlined,
                                  ),
                                )
                              : Image.file(
                                  p.archivo,
                                  width: 70,
                                  height: 90,
                                  fit: BoxFit.cover,
                                ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: ReparaSpace.s4),
            SeccionFormulario(
              titulo: 'Información del documento',
              children: [
                DropdownButtonFormField<TipoDocumento>(
                  initialValue: _tipo,
                  decoration: const InputDecoration(labelText: 'Tipo'),
                  items: (widget.tiposPermitidos ?? TipoDocumento.values)
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(nombreTipoDocumento(t)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _tipo = v ?? _tipo),
                ),
                const SizedBox(height: ReparaSpace.s3),
                TextField(
                  controller: _numeroCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Número de factura/referencia',
                  ),
                ),
                const SizedBox(height: ReparaSpace.s3),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _elegirFecha(vencimiento: false),
                        icon: const Icon(
                          Icons.calendar_today_outlined,
                          size: 16,
                        ),
                        label: Text(
                          _fecha == null
                              ? 'Fecha'
                              : '${_fecha!.day}/${_fecha!.month}/${_fecha!.year}',
                        ),
                      ),
                    ),
                    const SizedBox(width: ReparaSpace.s3),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('documento-fecha-vencimiento'),
                        onPressed: () => _elegirFecha(vencimiento: true),
                        icon: const Icon(Icons.event_outlined, size: 16),
                        // En una garantía, la fecha de fin es «Válida hasta»
                        // (CEO, 2026-12-23); la IA la propone y se confirma
                        // aquí antes de guardar.
                        label: Text(
                          _fechaVencimiento == null
                              ? (_tipo == TipoDocumento.garantia
                                    ? textoValidaHasta
                                    : 'Vencimiento')
                              : '${_tipo == TipoDocumento.garantia ? '$textoValidaHasta ' : ''}${_fechaVencimiento!.day}/${_fechaVencimiento!.month}/${_fechaVencimiento!.year}',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: ReparaSpace.s3),
                AutocompletadoTexto(
                  controller: _proveedorCtrl,
                  focusNode: _proveedorFocusNode,
                  labelText: 'Profesional / empresa emisora',
                  sugerencias: _proveedoresSugeridos,
                ),
                if (_contactoSugerido != null) ...[
                  const SizedBox(height: ReparaSpace.s2),
                  SugerenciaContactoProveedor(
                    contacto: _contactoSugerido!,
                    onConfirmar: () =>
                        _confirmarContactoSugerido(_contactoSugerido!),
                    onDescartar: _descartarContactoSugerido,
                  ),
                ],
                const SizedBox(height: ReparaSpace.s3),
                TextField(
                  controller: _nifCtrl,
                  decoration: const InputDecoration(
                    labelText: 'NIF/CIF (opcional)',
                  ),
                ),
              ],
            ),
            const SizedBox(height: ReparaSpace.s4),
            SeccionFormulario(
              titulo: 'Información económica',
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _baseCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => _limpiarErrorImporte(_baseCtrl),
                        decoration: InputDecoration(
                          labelText: 'Base imponible (€)',
                          errorText: _erroresImporte[_baseCtrl],
                          errorMaxLines: 3,
                        ),
                      ),
                    ),
                    const SizedBox(width: ReparaSpace.s3),
                    Expanded(
                      child: TextField(
                        controller: _impuestosCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => _limpiarErrorImporte(_impuestosCtrl),
                        decoration: InputDecoration(
                          labelText: 'Impuestos (€)',
                          errorText: _erroresImporte[_impuestosCtrl],
                          errorMaxLines: 3,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: ReparaSpace.s3),
                TextField(
                  controller: _importeCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                  onChanged: (_) {
                    _limpiarErrorImporte(_importeCtrl);
                    // Para mostrar u ocultar «¿Ya está pagada?».
                    setState(() {});
                  },
                  decoration: InputDecoration(
                    labelText: 'Importe total (€)',
                    errorText: _erroresImporte[_importeCtrl],
                    errorMaxLines: 2,
                  ),
                ),
                ImporteSeGuardara(controller: _importeCtrl),
                if (_preguntarSiPagada)
                  SwitchListTile(
                    key: const ValueKey('documento-ya-pagada'),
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
              titulo: 'Información del trabajo',
              children: [
                TextField(
                  controller: _descripcionCtrl,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Descripción del servicio/reparación',
                  ),
                ),
                const SizedBox(height: ReparaSpace.s3),
                TextField(
                  controller: _garantiaCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Garantía indicada (opcional)',
                  ),
                ),
                const SizedBox(height: ReparaSpace.s3),
                TextField(
                  controller: _observacionesCtrl,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Observaciones'),
                ),
              ],
            ),
            const SizedBox(height: ReparaSpace.s4),
            SeccionFormulario(
              titulo: 'Relación con tu casa',
              children: [
                // Si ya se abrió el escáner desde la ficha de un elemento/registro
                // concreto (widget.*Inicial), ese vínculo queda fijo -- no se
                // ofrece un desplegable que además, para un profesional sin
                // permiso para listar TODOS los elementos de la casa, ni
                // siquiera podría rellenarse con opciones.
                if (widget.elementoIdInicial != null)
                  _VinculoFijo(
                    icono: Icons.category_outlined,
                    texto: _tituloElemento(
                      widget.elementos,
                      widget.elementoIdInicial!,
                    ),
                  )
                else if (_crearElementoNuevo)
                  _bloqueCrearElemento(context)
                else
                  DropdownButtonFormField<String?>(
                    key: const ValueKey('revision-elemento'),
                    initialValue: _elementoId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Elemento relacionado (opcional)',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('Sin elemento específico'),
                      ),
                      ...widget.elementos.map(
                        (e) => DropdownMenuItem(
                          value: e.id,
                          child: Text(e.nombre, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                      // Siempre disponible si se pueden crear elementos
                      // (CEO, 2026-12-30).
                      if (widget.crearElementoNuevo != null)
                        const DropdownMenuItem(
                          value: _valorCrearElemento,
                          child: Text('+ Crear elemento nuevo'),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      if (v == _valorCrearElemento) {
                        _crearElementoNuevo = true;
                        _elementoId = null;
                      } else {
                        _elementoId = v;
                      }
                    }),
                  ),
                if (widget.registroIdInicial != null) ...[
                  const SizedBox(height: ReparaSpace.s3),
                  const _VinculoFijo(
                    icono: Icons.build_outlined,
                    texto: 'Este trabajo',
                  ),
                ] else if (_elementoId != null) ...[
                  const SizedBox(height: ReparaSpace.s3),
                  DropdownButtonFormField<TipoRegistro>(
                    initialValue: _tipoRegistro,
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
                        setState(() => _tipoRegistro = v ?? _tipoRegistro),
                  ),
                ],
              ],
            ),
            const SizedBox(height: ReparaSpace.s6),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _guardando
                    ? null
                    : () => _guardar(comoBorrador: false),
                child: _guardando
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Guardar en el historial'),
              ),
            ),
            const SizedBox(height: ReparaSpace.s2),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _guardando
                    ? null
                    : () => _guardar(comoBorrador: true),
                child: const Text('Guardar como borrador'),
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
    );
  }
}

class _VinculoFijo extends StatelessWidget {
  const _VinculoFijo({required this.icono, required this.texto});

  final IconData icono;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: ReparaSpace.s3,
        vertical: ReparaSpace.s3,
      ),
      decoration: BoxDecoration(
        color: context.colors.surfaceMuted,
        borderRadius: BorderRadius.circular(ReparaRadius.md),
      ),
      child: Row(
        children: [
          Icon(icono, size: 18, color: context.colors.inkMuted),
          const SizedBox(width: ReparaSpace.s2),
          Expanded(
            child: Text(texto, style: Theme.of(context).textTheme.bodyLarge),
          ),
        ],
      ),
    );
  }
}

String _tituloElemento(List<ElementoResumen> elementos, String id) {
  for (final e in elementos) {
    if (e.id == id) return e.nombre;
  }
  return 'Elemento de esta ficha';
}

// =============================================================================
// ADJUNTAR ARCHIVO A ALGO YA GUARDADO (presupuesto, factura/nota o pago)
// =============================================================================

/// Adjuntar un PDF o foto a un presupuesto, factura/nota o pago que ya
/// existe (CEO, noviembre 2026: "si lo relleno a mano y después consigo el
/// PDF, quiero añadírselo a ese mismo, no que se cree otro"). Mismo selector
/// de origen que el escáner (cámara, galería o archivo), pero sin IA ni
/// pantalla de revisión: los datos que se rellenaron a mano no se tocan,
/// solo se sube el archivo. Devuelve las URLs subidas (la primera es el
/// archivo principal, el resto páginas adicionales), o null si se cancela o
/// falla la subida -- en ese caso ya se ha mostrado el error.
Future<List<String>?> elegirYSubirArchivosAdjuntos(
  BuildContext context, {
  required String casaId,
  String? elementoId,
  String? registroId,
}) async {
  final paginas = await _elegirPaginas(context);
  if (paginas == null || paginas.isEmpty || !context.mounted) return null;

  // Mismo indicador de carga que "Analizando documento…": sin await, se
  // cierra a mano en el finally.
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      shape: AppDialog.shape(),
      content: const Row(
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 16),
          Expanded(child: Text('Subiendo archivo…')),
        ],
      ),
    ),
  );

  List<String>? urls;
  Object? error;
  StackTrace? stackTrace;
  try {
    final subidas = <String>[];
    for (final p in paginas) {
      subidas.add(
        await DocumentoService.subirArchivo(
          casaId,
          p.archivo,
          p.nombre,
          elementoId: elementoId,
          registroId: registroId,
        ),
      );
    }
    urls = subidas;
  } catch (e, st) {
    error = e;
    stackTrace = st;
  } finally {
    if (context.mounted) Navigator.pop(context);
  }

  if (error != null && context.mounted) {
    AppError.show(
      context,
      'No se pudo subir el archivo. Inténtalo de nuevo.',
      error: error,
      stackTrace: stackTrace,
    );
  }
  return urls;
}

/// Fecha del pago de una factura ya pagada: la de la factura, pero nunca
/// futura (el pago ya se hizo).
DateTime _fechaPagoFactura(DateTime? fechaFactura) {
  final ahora = DateTime.now();
  if (fechaFactura == null || fechaFactura.isAfter(ahora)) return ahora;
  return fechaFactura;
}
