// packages/repara_ui/lib/adjunto_ia.dart
//
// «Añadir foto o documento» con lectura por IA (CEO, diciembre 2026), para
// las hojas «Nuevo presupuesto» y «Solicitar cambio del evento» de Pro. El
// profesional adjunta su presupuesto (foto o PDF) y la IA (classifyDocument)
// rellena el formulario: líneas, notas, título, descripción, coste.
//
// La IA solo PROPONE: rellena campos editables y nada se envía solo. El
// dinero que cuenta lo siguen calculando y validando crearPresupuesto y
// crearCambioAlcance en Cloud Functions. El archivo se guarda como Documento
// del evento (visible en Hogar y Pro), igual que en PR #12. Desde
// 2026-12-10 (decisión del CEO) TODO adjunto de un evento -- fotos y PDF de
// cambios y presupuestos, fotos de «Terminar trabajo» -- acaba también en
// Documentos (ver guardarDocumentoDelEvento).

import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/presupuesto.dart';

import 'app_error.dart';
import 'aviso_en_linea.dart';
import 'nuevo_documento_flow.dart' show elegirPaginasDocumento;
import 'presupuesto_desde_documento.dart' show lineaDesdeImporte;

typedef ElegirPaginasAdjunto =
    Future<List<PaginaDocumento>?> Function(BuildContext context);
typedef ClasificarPaginasAdjunto =
    Future<SugerenciaIA?> Function(List<PaginaDocumento> paginas);

/// Seams de solo test -- nunca se asignan en código de producción (mismo
/// criterio que `debugFirestoreOverride` en los servicios). Sin ellos, un
/// test de widget no puede abrir la cámara ni llamar a la Cloud Function.
class AdjuntoIA {
  AdjuntoIA._();

  @visibleForTesting
  static ElegirPaginasAdjunto? debugElegir;

  @visibleForTesting
  static ClasificarPaginasAdjunto? debugClasificar;

  @visibleForTesting
  static void debugReset() {
    debugElegir = null;
    debugClasificar = null;
  }
}

/// Texto del botón en las dos hojas.
const textoBotonAdjuntoIA = 'Añadir foto o documento';

/// Aviso bajo las fotos de un cambio: además de fotos del cambio, van a
/// Documentos del evento (CEO, 2026-12-10).
const textoFotosTambienEnDocumentos =
    'Las fotos también se guardarán en Documentos del trabajo';

bool esPaginaPdf(PaginaDocumento p) => p.mediaType == 'application/pdf';

/// Cámara, galería o PDF (la misma hoja que el escaneo de documentos).
Future<List<PaginaDocumento>?> elegirFotoODocumento(BuildContext context) =>
    (AdjuntoIA.debugElegir ?? elegirPaginasDocumento)(context);

/// Resultado de pedir a la IA que lea un adjunto: [sugerencia] null y
/// [error] con el mensaje para el usuario si no se pudo.
typedef LecturaIA = ({SugerenciaIA? sugerencia, String? error});

const _sufijoAMano = 'Puedes rellenarlo a mano.';

/// Llama a classifyDocument con las páginas. Nunca lanza: cualquier fallo
/// (sin conexión, límite diario, respuesta ilegible) vuelve como [error]
/// para mostrarlo en la propia hoja y que el profesional siga a mano.
Future<LecturaIA> leerAdjuntoConIA(List<PaginaDocumento> paginas) async {
  try {
    final ClasificarPaginasAdjunto clasificar =
        AdjuntoIA.debugClasificar ?? DocumentoService.clasificarConIA;
    // 55 s: por encima de los 45 s del servidor contra Anthropic, por
    // debajo de su timeoutSeconds: 60 (ver iniciarNuevoDocumento).
    final sugerencia = await clasificar(paginas).timeout(const Duration(seconds: 55));
    if (sugerencia == null) {
      return (
        sugerencia: null,
        error: 'No se pudieron leer los datos del documento. $_sufijoAMano',
      );
    }
    return (sugerencia: sugerencia, error: null);
  } on FirebaseFunctionsException catch (e) {
    return (sugerencia: null, error: mensajeErrorLecturaIA(e.code, e.message));
  } catch (_) {
    return (sugerencia: null, error: mensajeErrorLecturaIA(null, null));
  }
}

/// Texto claro para cada fallo de classifyDocument. El límite diario
/// (`resource-exhausted`) y el servicio caído (`unavailable`) ya traen un
/// mensaje del servidor; se les añade que se puede seguir a mano.
@visibleForTesting
String mensajeErrorLecturaIA(String? codigo, String? mensaje) {
  final delServidor = mensaje?.trim() ?? '';
  if ((codigo == 'resource-exhausted' || codigo == 'unavailable') &&
      delServidor.isNotEmpty) {
    return delServidor.contains('a mano')
        ? delServidor
        : '$delServidor $_sufijoAMano';
  }
  return 'No se pudo contactar con el servicio de IA. $_sufijoAMano';
}

/// Líneas de presupuesto a partir de lo que leyó la IA:
/// 1. Sus partidas, tal cual (IVA 21 % si el documento no lo dice).
/// 2. Sin partidas pero con total: UNA línea «<título o tipo del
///    documento>» cuyo total recalculado en Functions cuadra al céntimo
///    (misma lógica que PR #12, ver lineaDesdeImporte).
/// 3. Ni partidas ni total: lista vacía (el profesional sigue a mano).
List<LineaPresupuesto> lineasDesdeSugerencia(SugerenciaIA s) {
  final partidas = s.lineas;
  if (partidas != null && partidas.isNotEmpty) {
    return partidas
        .map(
          (l) => LineaPresupuesto(
            descripcion: l.descripcion,
            cantidad: l.cantidad,
            precioUnitario: l.precioUnitario,
            ivaPorcentaje: l.ivaPorcentaje ?? 21,
          ),
        )
        .toList();
  }
  final titulo = s.titulo?.trim() ?? '';
  final linea = lineaDesdeImporte(
    importe: s.importe,
    baseImponible: s.baseImponible,
    impuestos: s.impuestos,
    descripcion: titulo.isNotEmpty ? titulo : nombreTipoDocumento(s.tipo),
  );
  return linea == null ? const [] : [linea];
}

/// Lo que la IA propone para «Solicitar cambio del evento». Cualquier campo
/// puede ser null (no se pudo leer). El motivo no se propone: un documento
/// casi nunca dice POR QUÉ cambia el trabajo, y inventarlo sería peor que
/// dejarlo vacío.
typedef DatosCambioIA = ({String? titulo, String? descripcion, double? coste});

/// Título, descripción y coste adicional de un cambio a partir de lo que
/// leyó la IA. El coste es el total del documento (lo que se suma al
/// presupuesto del trabajo al aprobarse); sin total pero con partidas, la
/// suma de las partidas con su IVA (21 % si no lo dice, como en el
/// presupuesto). crearCambioAlcance lo vuelve a validar y redondear.
DatosCambioIA datosCambioDesdeSugerencia(SugerenciaIA s) {
  String? limpio(String? t, int max) {
    final v = t?.trim() ?? '';
    if (v.isEmpty) return null;
    return v.length > max ? v.substring(0, max) : v;
  }

  double? coste;
  final importe = s.importe;
  if (importe != null && importe.isFinite && importe > 0) {
    coste = importe;
  } else if (s.lineas != null && s.lineas!.isNotEmpty) {
    var total = 0.0;
    for (final l in s.lineas!) {
      total += l.cantidad * l.precioUnitario * (1 + (l.ivaPorcentaje ?? 21) / 100);
    }
    if (total > 0) coste = total;
  }
  return (
    titulo: limpio(s.titulo, 120),
    descripcion: limpio(s.descripcion ?? s.descripcionTrabajo, 1000),
    coste: coste == null ? null : (coste * 100).roundToDouble() / 100,
  );
}

/// Número como lo vería el profesional en un campo: sin ".0" sobrante y
/// con coma decimal (formato español, prueba del padre del CEO, diciembre
/// 2026). Sin separador de miles: es un campo editable y todos sus
/// parseadores ya aceptan la coma.
String numeroParaCampo(double n, {int decimales = 2}) {
  if (n == n.roundToDouble()) return n.toStringAsFixed(0);
  final texto = n.toStringAsFixed(decimales);
  return (texto.contains('.')
          ? texto.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
          : texto)
      .replaceAll('.', ',');
}

/// Sube las páginas a la carpeta del registro -- la única donde las reglas
/// de Storage dejan escribir al profesional.
Future<List<String>> subirPaginasDelRegistro({
  required String casaId,
  required String elementoId,
  required String registroId,
  required List<PaginaDocumento> paginas,
}) async {
  final urls = <String>[];
  for (final p in paginas) {
    urls.add(
      await DocumentoService.subirArchivo(
        casaId,
        p.archivo,
        p.nombre,
        elementoId: elementoId,
        registroId: registroId,
      ),
    );
  }
  return urls;
}

/// Descripción del Documento según de dónde viene el adjunto (CEO,
/// 2026-12-10: «todo lo que se adjunte esté en documentos»). Así, en la
/// lista de Documentos se sabe de un vistazo qué es cada cosa.
String descripcionDocumentoCambio(String tituloCambio) => 'Cambio: ${tituloCambio.trim()}';

/// «Presupuesto», o «Presupuesto: <lo que leyó la IA>» si leyó qué trabajo
/// cubre (o su título).
String descripcionDocumentoPresupuesto(SugerenciaIA? s) {
  final descripcion = s?.descripcionTrabajo?.trim() ?? '';
  final titulo = s?.titulo?.trim() ?? '';
  final detalle = descripcion.isNotEmpty ? descripcion : titulo;
  return detalle.isEmpty ? 'Presupuesto' : 'Presupuesto: $detalle';
}

const descripcionDocumentoFinDeTrabajo = 'Fin de trabajo';

/// «Pago: <concepto>», o «Pago» sin concepto.
String descripcionDocumentoPago(String? concepto) {
  final c = concepto?.trim() ?? '';
  return c.isEmpty ? 'Pago' : 'Pago: $c';
}

/// Nombre legible de un archivo ya subido a Storage a partir de su URL de
/// descarga («…/o/casas%2F…%2F1733_recibo.jpg?alt=media» -> «recibo.jpg»).
/// Quita el prefijo numérico que añade la subida. [porDefecto] si no se
/// puede sacar nada.
String nombreArchivoDeUrl(String url, {String porDefecto = 'archivo'}) {
  try {
    final segmentos = Uri.parse(url).pathSegments;
    if (segmentos.isEmpty) return porDefecto;
    // pathSegments ya viene decodificado: «casas/…/1733_recibo.jpg».
    final nombre = segmentos.last.split('/').last;
    final sinPrefijo = nombre.replaceFirst(RegExp(r'^\d+_'), '');
    return sinPrefijo.isEmpty ? porDefecto : sinPrefijo;
  } catch (_) {
    return porDefecto;
  }
}

/// Nombre del archivo tal como se sube (sin la carpeta local).
String nombreDeArchivoLocal(File archivo) =>
    archivo.path.split(Platform.pathSeparator).last;

/// El Documento del evento con los archivos ya subidos ([urls], el primero
/// es el principal). Función pura: lo que se guarda, sin tocar Firebase.
///
/// [conImporte] false en todo lo que no es el propio presupuesto: el dinero
/// de un cambio lo lleva el cambio (aprobado en servidor) y unas fotos no
/// tienen importe; nunca se duplica aquí (mismo criterio que PR #12).
Documento documentoDelEvento({
  required String elementoId,
  required String registroId,
  required List<String> urls,
  required String nombreArchivo,
  required TipoDocumento tipo,
  required String? descripcionTrabajo,
  required OrigenDocumento origen,
  String? origenId,
  SugerenciaIA? sugerencia,
  bool conImporte = true,
  EstadoIA estadoIA = EstadoIA.confirmado,
  DateTime? fecha,
  DateTime? ahora,
}) {
  final s = sugerencia;
  return Documento(
    id: '',
    url: urls.first,
    nombreArchivo: nombreArchivo,
    tipo: tipo,
    fecha: fecha ?? s?.fecha ?? ahora ?? DateTime.now(),
    proveedor: s?.proveedor,
    importe: conImporte ? s?.importe : null,
    numeroReferencia: s?.numeroReferencia,
    fechaVencimiento: s?.fechaVencimiento,
    nifCif: s?.nifCif,
    baseImponible: conImporte ? s?.baseImponible : null,
    impuestos: conImporte ? s?.impuestos : null,
    moneda: conImporte ? s?.moneda : null,
    descripcionTrabajo: descripcionTrabajo,
    garantiaTexto: s?.garantiaTexto,
    archivosAdicionales: urls.skip(1).toList(),
    elementoId: elementoId,
    registroId: registroId,
    estadoIA: estadoIA,
    creadoPorIA: s != null,
    origen: origen,
    origenId: origenId,
  );
}

/// Crea el Documento del evento con los archivos ya subidos ([urls]), para
/// que propietario y profesional lo vean en Documentos. Lanza si falla: el
/// llamador decide (ver [guardarDocumentoDelEvento]).
Future<String> crearDocumentoDelEvento({
  required String casaId,
  required String elementoId,
  required String registroId,
  required List<String> urls,
  required String nombreArchivo,
  required TipoDocumento tipo,
  required String? descripcionTrabajo,
  required OrigenDocumento origen,
  String? origenId,
  SugerenciaIA? sugerencia,
  bool conImporte = true,
  EstadoIA estadoIA = EstadoIA.confirmado,
  DateTime? fecha,
}) {
  return DocumentoService.crear(
    casaId,
    documentoDelEvento(
      elementoId: elementoId,
      registroId: registroId,
      urls: urls,
      nombreArchivo: nombreArchivo,
      tipo: tipo,
      descripcionTrabajo: descripcionTrabajo,
      origen: origen,
      origenId: origenId,
      sugerencia: sugerencia,
      conImporte: conImporte,
      estadoIA: estadoIA,
      fecha: fecha,
    ),
    createdBy: DocumentoService.uidActual ?? '',
  );
}

/// Igual que [crearDocumentoDelEvento], pero NUNCA lanza: guardar el
/// adjunto en Documentos es un extra de la acción principal (enviar el
/// cambio, el presupuesto, terminar el trabajo), que ya se ha hecho y no
/// puede darse por fallida por esto. Un fallo se registra con
/// [AppError.registrar] (nunca en silencio) y devuelve null. Sin [urls],
/// no hace nada.
///
/// [origen]/[origenId]: de qué acción viene (cambio, presupuesto, pago...),
/// para que onDocumentoCreado no avise otra vez (un solo aviso por acción,
/// CEO 2026-12-10). Sin [origenId] en cambio/presupuesto/pago, el servidor
/// no puede comprobarlo y avisa como un documento normal.
Future<String?> guardarDocumentoDelEvento({
  required String casaId,
  required String elementoId,
  required String registroId,
  required List<String> urls,
  required String nombreArchivo,
  required TipoDocumento tipo,
  required String? descripcionTrabajo,
  required OrigenDocumento origen,
  String? origenId,
  SugerenciaIA? sugerencia,
  bool conImporte = false,
  DateTime? fecha,
}) async {
  if (urls.isEmpty) return null;
  try {
    return await crearDocumentoDelEvento(
      casaId: casaId,
      elementoId: elementoId,
      registroId: registroId,
      urls: urls,
      nombreArchivo: nombreArchivo,
      tipo: tipo,
      descripcionTrabajo: descripcionTrabajo,
      origen: origen,
      origenId: origenId,
      sugerencia: sugerencia,
      conImporte: conImporte,
      fecha: fecha,
    );
  } catch (e, st) {
    AppError.registrar(e, st);
    return null;
  }
}

/// Justificante de un pago a Documentos del evento (CEO, 2026-12-10: «es
/// tan importante como presupuestos o facturas»). Se llama al GUARDAR el
/// pago (o al adjuntarle el comprobante después), nunca al escanear: si el
/// propietario cancela, no queda un documento huérfano. Misma URL que el
/// comprobante del pago (no se sube nada dos veces) y sin importe: el dinero
/// ya lo lleva el pago. Nunca lanza (ver [guardarDocumentoDelEvento]).
Future<String?> guardarJustificanteDePago({
  required String casaId,
  required String elementoId,
  required String registroId,
  required String? pagoId,
  required String? comprobanteUrl,
  required String? concepto,
  required DateTime fecha,
  String? nombreArchivo,
}) {
  final url = comprobanteUrl?.trim() ?? '';
  if (url.isEmpty) return Future.value(null);
  final nombre = nombreArchivo?.trim() ?? '';
  return guardarDocumentoDelEvento(
    casaId: casaId,
    elementoId: elementoId,
    registroId: registroId,
    urls: [url],
    nombreArchivo: nombre.isNotEmpty ? nombre : nombreArchivoDeUrl(url, porDefecto: 'justificante'),
    tipo: TipoDocumento.justificante,
    descripcionTrabajo: descripcionDocumentoPago(concepto),
    origen: OrigenDocumento.pago,
    origenId: pagoId,
    fecha: fecha,
  );
}

enum EstadoLecturaIA { leyendo, leido, error }

/// Estado de la lectura bajo el adjunto: «Leyendo…», aviso de que la IA ha
/// rellenado (revísalo) o el error. Dentro de la hoja, nunca un SnackBar
/// (saldría detrás, prueba del CEO 2026-12-05).
class EstadoLecturaIAView extends StatelessWidget {
  const EstadoLecturaIAView({required this.estado, this.mensaje, super.key});

  final EstadoLecturaIA estado;
  final String? mensaje;

  @override
  Widget build(BuildContext context) {
    switch (estado) {
      case EstadoLecturaIA.leyendo:
        return Semantics(
          liveRegion: true,
          child: Row(
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: ReparaSpace.s2),
              Text('Leyendo…', style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        );
      case EstadoLecturaIA.leido:
        return AvisoEnLinea(
          esError: false,
          mensaje:
              mensaje ?? 'Datos rellenados con la IA. Revísalos antes de enviar.',
        );
      case EstadoLecturaIA.error:
        return AvisoEnLinea(
          mensaje: mensaje ?? 'No se pudo leer el documento. $_sufijoAMano',
        );
    }
  }
}

/// Miniatura (foto) o icono (PDF) + nombre del adjunto, con el estado de la
/// lectura debajo y un botón para quitarlo.
class AdjuntoIATile extends StatelessWidget {
  const AdjuntoIATile({
    required this.paginas,
    required this.estado,
    this.mensaje,
    this.onQuitar,
    super.key,
  });

  final List<PaginaDocumento> paginas;
  final EstadoLecturaIA estado;
  final String? mensaje;
  final VoidCallback? onQuitar;

  @override
  Widget build(BuildContext context) {
    final primera = paginas.first;
    final nombre = paginas.length > 1
        ? '${primera.nombre} (+${paginas.length - 1})'
        : primera.nombre;
    return Container(
      padding: const EdgeInsets.all(ReparaSpace.s3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ReparaRadius.sm),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Miniatura(pagina: primera),
              const SizedBox(width: ReparaSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nombre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    Text(
                      'Se guardará en Documentos del trabajo',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (onQuitar != null)
                IconButton(
                  tooltip: 'Quitar documento',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: onQuitar,
                ),
            ],
          ),
          const SizedBox(height: ReparaSpace.s2),
          EstadoLecturaIAView(estado: estado, mensaje: mensaje),
        ],
      ),
    );
  }
}

class _Miniatura extends StatelessWidget {
  const _Miniatura({required this.pagina});

  final PaginaDocumento pagina;

  @override
  Widget build(BuildContext context) {
    Widget icono() => Icon(
      esPaginaPdf(pagina)
          ? Icons.picture_as_pdf_outlined
          : Icons.image_outlined,
      color: context.colors.brand,
    );
    return Container(
      width: 48,
      height: 48,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.colors.surfaceMuted,
        borderRadius: BorderRadius.circular(ReparaRadius.xs),
        border: Border.all(color: context.colors.border),
      ),
      child: esPaginaPdf(pagina)
          ? icono()
          : Image.file(
              pagina.archivo,
              fit: BoxFit.cover,
              cacheWidth: 144,
              errorBuilder: (_, _, _) => icono(),
            ),
    );
  }
}
