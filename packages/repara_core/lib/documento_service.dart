// lib/services/documento_service.dart
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:repara_core/storage_upload.dart';
import 'package:flutter/foundation.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/importe_entrada.dart';
import 'package:repara_core/stream_error_logging.dart';
import 'package:repara_core/stream_sharing.dart';

/// Partida de un presupuesto leída por la IA (classifyDocument, diciembre
/// 2026). Ya viene saneada del servidor (functions/sugerencia_documento.js):
/// cantidad > 0, precio sin IVA y no negativo, IVA en {0, 4, 10, 21} o null
/// si el documento no lo dice. Solo es una propuesta: el profesional la ve y
/// la edita antes de enviar nada.
class LineaSugerida {
  const LineaSugerida({
    required this.descripcion,
    required this.cantidad,
    required this.precioUnitario,
    this.ivaPorcentaje,
  });

  final String descripcion;
  final double cantidad;
  final double precioUnitario;
  final double? ivaPorcentaje;

  /// Null si la línea no trae lo mínimo (descripción y precio) -- se
  /// descarta en vez de reventar toda la sugerencia.
  static LineaSugerida? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final descripcion = SugerenciaIA.textoTolerante(raw['descripcion']);
    final precio = SugerenciaIA.numeroTolerante(raw['precioUnitario']);
    final cantidad = SugerenciaIA.numeroTolerante(raw['cantidad']);
    final iva = SugerenciaIA.numeroTolerante(raw['ivaPorcentaje']);
    if (descripcion == null) return null;
    if (precio == null || precio < 0) return null;
    final cant = cantidad != null && cantidad > 0 ? cantidad : 1.0;
    return LineaSugerida(
      descripcion: descripcion,
      cantidad: cant,
      precioUnitario: precio,
      ivaPorcentaje: iva,
    );
  }
}

/// Aparato o producto que describe el documento y que no está en la casa
/// (classifyDocument, CEO 2026-12-30): sirve para proponer el nombre del
/// elemento nuevo; el propietario siempre lo confirma o lo cambia.
class ElementoNuevoSugerido {
  const ElementoNuevoSugerido({required this.nombre, this.marca, this.modelo});

  final String nombre;
  final String? marca;
  final String? modelo;

  /// Null si no trae un nombre (o no es un mapa).
  static ElementoNuevoSugerido? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final nombre = SugerenciaIA.textoTolerante(raw['nombre']);
    if (nombre == null) return null;
    return ElementoNuevoSugerido(
      nombre: nombre,
      marca: SugerenciaIA.textoTolerante(raw['marca']),
      modelo: SugerenciaIA.textoTolerante(raw['modelo']),
    );
  }

  /// «Altavoz Sony SRS-XB13»: el nombre con la marca y el modelo si los hay
  /// y no están ya en el nombre.
  String get nombreCompleto {
    final partes = [nombre];
    for (final extra in [marca, modelo]) {
      if (extra != null && !nombre.toLowerCase().contains(extra.toLowerCase())) {
        partes.add(extra);
      }
    }
    return partes.join(' ');
  }
}

class SugerenciaIA {
  const SugerenciaIA({
    required this.tipo,
    this.fecha,
    this.fechaVencimiento,
    this.proveedor,
    this.nifCif,
    this.numeroReferencia,
    this.importe,
    this.baseImponible,
    this.impuestos,
    this.moneda,
    this.descripcionTrabajo,
    this.garantiaTexto,
    this.observaciones,
    this.elementoSugerido,
    this.elementoNuevo,
    this.proveedorSugerido,
    this.confianza,
    this.titulo,
    this.descripcion,
    this.notas,
    this.lineas,
    this.garantiaMeses,
    this.revisionMeses,
  });

  final TipoDocumento tipo;
  final DateTime? fecha;
  final DateTime? fechaVencimiento;
  final String? proveedor;
  final String? nifCif;
  final String? numeroReferencia;
  final double? importe;
  final double? baseImponible;
  final double? impuestos;
  final String? moneda;
  final String? descripcionTrabajo;
  final String? garantiaTexto;
  final String? observaciones;
  final String? elementoSugerido;

  /// Producto que no está en la casa (ver [ElementoNuevoSugerido]), o null.
  final ElementoNuevoSugerido? elementoNuevo;
  // Integración de Contactos en el escaneo documental (CEO, noviembre
  // 2026): mismo criterio que elementoSugerido -- uno de los nombres
  // EXACTOS de los contactos que se le pasaron a la IA, o null si ninguno
  // encaja. Nunca se guarda solo: el cliente lo usa solo para proponer un
  // contacto ya guardado como proveedor, pidiendo confirmación expresa.
  final String? proveedorSugerido;
  final String? confianza;

  // Campos opcionales nuevos (diciembre 2026, «Añadir foto o documento» en
  // el presupuesto y el cambio de alcance de Pro). Un servidor antiguo no
  // los manda: quedan en null y todo sigue como antes.
  final String? titulo;
  final String? descripcion;
  final String? notas;

  /// Null si el documento no enumera partidas (p. ej. solo trae el total).
  final List<LineaSugerida>? lineas;

  /// «Terminar trabajo» de Pro (CEO, 2026-12-10): meses de garantía y de
  /// próxima revisión que dice el documento (enteros 1-120, saneados en
  /// servidor), o null. Solo pre-seleccionan un botón en la hoja de
  /// finalizar; el profesional siempre confirma.
  final int? garantiaMeses;
  final int? revisionMeses;

  /// Lectura tolerante (CEO, 2026-12-30): la IA a veces devuelve un
  /// importe como texto («12,50 €»), una fecha vacía o un número donde se
  /// esperaba texto. Nada de casts estrictos que lancen TypeError: lo que no
  /// se entiende queda en null y el propietario lo rellena a mano.
  factory SugerenciaIA.fromMap(Map<String, dynamic> map) {
    return SugerenciaIA(
      tipo: tipoDocumentoFromString(textoTolerante(map['tipo'])),
      fecha: fechaTolerante(map['fecha']),
      fechaVencimiento: fechaTolerante(map['fechaVencimiento']),
      proveedor: textoTolerante(map['proveedor']),
      nifCif: textoTolerante(map['nifCif']),
      numeroReferencia: textoTolerante(map['numeroReferencia']),
      importe: numeroTolerante(map['importe']),
      baseImponible: numeroTolerante(map['baseImponible']),
      impuestos: numeroTolerante(map['impuestos']),
      moneda: textoTolerante(map['moneda']),
      descripcionTrabajo: textoTolerante(map['descripcionTrabajo']),
      garantiaTexto: textoTolerante(map['garantiaTexto']),
      observaciones: textoTolerante(map['observaciones']),
      elementoSugerido: textoTolerante(map['elementoSugerido']),
      elementoNuevo: ElementoNuevoSugerido.fromMap(map['elementoNuevo']),
      proveedorSugerido: textoTolerante(map['proveedorSugerido']),
      confianza: textoTolerante(map['confianza']),
      titulo: textoTolerante(map['titulo']),
      descripcion: textoTolerante(map['descripcion']),
      notas: textoTolerante(map['notas']),
      lineas: _parsearLineas(map['lineas']),
      garantiaMeses: mesesSugeridos(map['garantiaMeses']),
      revisionMeses: mesesSugeridos(map['revisionMeses']),
    );
  }

  /// Texto recortado, o null si viene vacío, null o no es texto/número.
  static String? textoTolerante(Object? raw) {
    if (raw is num) return raw.toString();
    if (raw is! String) return null;
    final t = raw.trim();
    return t.isEmpty || t.toLowerCase() == 'null' ? null : t;
  }

  /// Número finito a partir de un num o de un texto («1.234,50 €»).
  static double? numeroTolerante(Object? raw) {
    if (raw is num) return raw.isFinite ? raw.toDouble() : null;
    if (raw is! String) return null;
    // Misma lectura que los campos de importe (B-03): «1.200» son 1200.
    return leerNumeroEs(raw, permitirNegativo: true, maxDecimales: 4).valor;
  }

  /// Fecha «YYYY-MM-DD» (o cualquier formato que entienda DateTime.parse).
  static DateTime? fechaTolerante(Object? raw) {
    final t = textoTolerante(raw);
    return t == null ? null : DateTime.tryParse(t);
  }

  /// Entero 1-120 o null (el servidor ya lo sanea; esto es por si acaso).
  static int? mesesSugeridos(Object? raw) {
    if (raw is! num || !raw.isFinite) return null;
    final n = raw.round();
    return n >= 1 && n <= 120 ? n : null;
  }

  static List<LineaSugerida>? _parsearLineas(Object? raw) {
    if (raw is! List) return null;
    final lineas = raw.map(LineaSugerida.fromMap).whereType<LineaSugerida>().toList();
    return lineas.isEmpty ? null : lineas;
  }
}

class PaginaDocumento {
  const PaginaDocumento({required this.archivo, required this.mediaType, required this.nombre});
  final File archivo;
  final String mediaType;
  final String nombre;
}

class DocumentoService {
  /// Seam de solo test -- nunca se asigna en código de producción. Ver
  /// casa_service.dart para el criterio general.
  @visibleForTesting
  static FirebaseFirestore? debugFirestoreOverride;

  static FirebaseFirestore get _db => debugFirestoreOverride ?? FirebaseFirestore.instance;

  /// Seam de solo test para [uidActual] (mismo criterio que
  /// NotificacionService: solo cuenta cuando [debugFirestoreOverride] está
  /// puesto, así un test nunca toca FirebaseAuth real).
  @visibleForTesting
  static String? debugUidOverride;

  /// Uid de quien usa la app: el `createdBy` de los documentos que crea y
  /// lo que distingue «Subido por ti» de «Subido por el cliente».
  static String? get uidActual =>
      debugFirestoreOverride != null ? debugUidOverride : FirebaseAuth.instance.currentUser?.uid;

  static const _region = 'europe-west1';

  static CollectionReference<Map<String, dynamic>> _col(String casaId) =>
      _db.collection('casas').doc(casaId).collection('documentos');

  /// Con [elementoId] Y [registroId] a la vez (lo que usa Pro), la consulta
  /// va SIN orderBy y se ordena aquí: las reglas solo dejan al profesional
  /// listar documentos si la consulta fija las dos cosas (la regla hace un
  /// get() del registro a partir de ambas), y con dos igualdades + orderBy
  /// Firestore pediría un índice compuesto nuevo. Sin orderBy no hace falta
  /// ninguno (bug real, diciembre 2026: la lista de Documentos de Pro salía
  /// siempre vacía porque solo filtraba por registroId).
  static Stream<List<Documento>> streamDocumentos(
    String casaId, {
    String? elementoId,
    String? registroId,
  }) {
    final ambos = elementoId != null && registroId != null;
    Query<Map<String, dynamic>> q = ambos ? _col(casaId) : _col(casaId).orderBy('createdAt', descending: true);
    if (elementoId != null) q = q.where('elementoId', isEqualTo: elementoId);
    if (registroId != null) q = q.where('registroId', isEqualTo: registroId);
    return q
        .snapshots()
        .map((s) {
          final docs = s.docs.map(Documento.fromDoc).toList();
          if (ambos) {
            // Más recientes primero; createdAt null (escritura pendiente de
            // confirmar en servidor) arriba, como haría el orderBy.
            docs.sort((a, b) {
              final ca = a.createdAt, cb = b.createdAt;
              if (ca == null && cb == null) return 0;
              if (ca == null) return -1;
              if (cb == null) return 1;
              return cb.compareTo(ca);
            });
          }
          return docs;
        })
        .conRegistroDeErrores()
        .compartido('documentos:$casaId:${elementoId ?? ''}:${registroId ?? ''}');
  }

  /// Todos los documentos de la casa -- incluye los borradores sin elemento
  /// ni registro asociado (sección 2 del spec: "sección de documentos").
  static Stream<List<Documento>> streamTodos(String casaId) {
    return _col(casaId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((s) => s.docs.map(Documento.fromDoc).toList())
        .conRegistroDeErrores();
  }

  /// [elementoId]/[registroId] cambian la carpeta de destino en Storage --
  /// un profesional no miembro de la casa solo tiene permiso de escritura
  /// (storage.rules) bajo la carpeta de SU registro concreto, nunca en la
  /// carpeta general de documentos de la casa. Sin esto, aunque Firestore
  /// permitiera crear el registro del documento, la subida del archivo en
  /// sí fallaría por permisos de Storage.
  static Future<String> subirArchivo(
    String casaId,
    File archivo,
    String nombreArchivo, {
    String? elementoId,
    String? registroId,
  }) async {
    final carpeta = (elementoId != null && registroId != null) ? 'porRegistro/$elementoId/$registroId' : 'generales';
    final ref = FirebaseStorage.instance
        .ref()
        .child('casas/$casaId/documentos/$carpeta/${DateTime.now().millisecondsSinceEpoch}_$nombreArchivo');
    return subirArchivoConReintento(ref, archivo);
  }

  /// Pide a la IA una sugerencia a partir de las páginas del propio
  /// documento (no del archivo ya subido) -- así funciona igual antes de
  /// decidir si el documento se guarda o se descarta. Varias páginas se
  /// tratan como el mismo documento (sección 3 del spec).
  static Future<SugerenciaIA?> clasificarConIA(
    List<PaginaDocumento> paginas, {
    List<String> elementosDisponibles = const [],
    // Integración de Contactos (CEO, noviembre 2026): solo nombres, mismo
    // criterio que elementosDisponibles -- nunca teléfono/especialidad/
    // notas, que la IA no necesita para identificar quién emitió el
    // documento. Misma llamada de siempre a classifyDocument, no una nueva.
    List<String> contactosDisponibles = const [],
  }) async {
    final paginasCodificadas = await Future.wait(paginas.map((p) async {
      final bytes = await p.archivo.readAsBytes();
      return {'data': base64Encode(bytes), 'mediaType': p.mediaType};
    }));
    final callable = FirebaseFunctions.instanceFor(region: _region).httpsCallable('classifyDocument');
    final result = await callable.call<Map<String, dynamic>>({
      'paginas': paginasCodificadas,
      'elementosDisponibles': elementosDisponibles,
      'contactosDisponibles': contactosDisponibles,
    });
    // Nunca "as Map<String, dynamic>?" directo (CEO, noviembre 2026: el
    // servidor respondía bien -- status 200, JSON válido, confirmado en
    // logs -- pero el cliente seguía mostrando "no se pudo contactar"). En
    // iOS, un mapa anidado que llega por el canal de la plataforma suele
    // tener tipo real Map<Object?, Object?>, no Map<String, dynamic> --
    // forzar ese cast revienta con un TypeError que NO es
    // FirebaseFunctionsException, así que caía en el catch genérico de
    // iniciarNuevoDocumento() aunque la IA hubiera respondido sin problema.
    // Map<String, dynamic>.from(...) reconstruye el mapa con el tipo
    // correcto sin importar cuál fuera el tipo real de origen.
    final rawSugerencia = result.data['sugerencia'];
    if (rawSugerencia == null) return null;
    return SugerenciaIA.fromMap(Map<String, dynamic>.from(rawSugerencia as Map));
  }

  static Future<String> crear(String casaId, Documento documento, {required String createdBy}) async {
    final ref = await _col(casaId).add({...documento.toMap(), 'createdBy': createdBy});
    return ref.id;
  }

  static Future<void> confirmar(String casaId, String documentoId) async {
    await _col(casaId).doc(documentoId).update({'estadoIA': EstadoIA.confirmado.name});
  }

  /// Corregir los datos de un documento ya guardado (CEO, noviembre 2026:
  /// "si he subido uno donde no era o me he equivocado en algo"). Solo los
  /// campos propios del documento -- nunca el archivo en sí (url/
  /// nombreArchivo/archivosAdicionales) ni a qué elemento/registro
  /// pertenece, eso es una reubicación, no una corrección de datos.
  static Future<void> actualizar(
    String casaId,
    String documentoId,
    Map<String, dynamic> cambios,
  ) async {
    await _col(casaId).doc(documentoId).update(cambios);
  }

  static Future<void> eliminar(String casaId, String documentoId) async {
    await _col(casaId).doc(documentoId).delete();
  }

  /// El profesional borra un documento que subió él (CEO, 2027-01-01:
  /// documento equivocado, MB-12). Las reglas solo lo permiten si
  /// `createdBy` es él y es de su trabajo. El archivo se borra solo si el
  /// documento es manual: los de un cambio, un presupuesto o un pago
  /// comparten la URL con ese registro y se quedarían sin foto. Un archivo
  /// que no se pueda borrar (subidas antiguas sin autoría) no impide borrar
  /// el documento.
  static Future<void> eliminarDocumentoPropio(
    String casaId,
    Documento documento,
  ) async {
    await _col(casaId).doc(documento.id).delete();
    if (documento.origen != OrigenDocumento.manual) return;
    for (final url in [documento.url, ...documento.archivosAdicionales]) {
      if (url.isEmpty) continue;
      try {
        await FirebaseStorage.instance.refFromURL(url).delete();
      } catch (e, st) {
        debugPrint('eliminarDocumentoPropio: archivo no borrado: $e\n$st');
      }
    }
  }

  /// Heurística simple de duplicado (sección 10 del spec): mismo proveedor,
  /// mismo importe (±1 céntimo) y misma fecha exacta. No es infalible --
  /// solo evita el caso más común de volver a escanear la misma factura sin
  /// darse cuenta, no sustituye un sistema de deduplicación real.
  ///
  /// Bug real (CEO, diciembre 2026): en Pro, guardar un documento con
  /// proveedor+importe+fecha fallaba con "No se pudo guardar el documento".
  /// Esta consulta recorría TODOS los documentos de la casa y el profesional
  /// solo puede leer los de su registro -- las reglas rechazaban la
  /// consulta entera. Ahora: si no hay permiso para toda la casa, se
  /// comprueba solo dentro del registro; y si aun así falla, se guarda sin
  /// comprobar (es una ayuda, nunca debe impedir guardar).
  static Future<bool> posibleDuplicado(
    String casaId, {
    required String? proveedor,
    required double? importe,
    required DateTime? fecha,
    String? elementoId,
    String? registroId,
  }) async {
    if (proveedor == null || importe == null || fecha == null) return false;
    bool coincide(QuerySnapshot<Map<String, dynamic>> snap) => snap.docs.any((doc) {
          final d = Documento.fromDoc(doc);
          if (d.importe == null || d.fecha == null) return false;
          final mismaFecha = d.fecha!.year == fecha.year && d.fecha!.month == fecha.month && d.fecha!.day == fecha.day;
          return mismaFecha && (d.importe! - importe).abs() < 0.01;
        });
    try {
      return coincide(await _col(casaId).where('proveedor', isEqualTo: proveedor).get());
    } catch (_) {
      if (elementoId == null || registroId == null) return false;
    }
    try {
      // Las dos igualdades hacen falta para que las reglas lo permitan.
      return coincide(await _col(casaId)
          .where('elementoId', isEqualTo: elementoId)
          .where('registroId', isEqualTo: registroId)
          .where('proveedor', isEqualTo: proveedor)
          .get());
    } catch (e) {
      debugPrint('posibleDuplicado: no se pudo comprobar ($e) -- se guarda sin comprobar');
      return false;
    }
  }
}
