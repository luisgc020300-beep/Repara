// lib/services/registro_service.dart
//
// Octubre 2026 -- reemplaza TrabajoService (y la mitad de EventoService que
// vivía como "nota" ligada a un trabajo): un registro es cada suceso de un
// Elemento, casas/{casaId}/elementos/{elementoId}/registros/{registroId}.
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:repara_core/storage_upload.dart';
import 'package:flutter/foundation.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/stream_error_logging.dart';
import 'package:repara_core/stream_sharing.dart';

import 'package:repara_core/pago_service.dart';

class RegistroService {
  /// Seam de solo test -- nunca se asigna en código de producción. Ver
  /// casa_service.dart para el criterio general.
  @visibleForTesting
  static FirebaseFirestore? debugFirestoreOverride;

  /// Seam de solo test para [streamRegistro]: FakeFirebaseFirestore no
  /// aplica reglas, así que no hay otra forma de simular el
  /// permission-denied que da un registro borrado al profesional (trabajos
  /// fantasma en Pro, 2026-12-09). Nunca se asigna en producción.
  @visibleForTesting
  static Stream<Registro?> Function(
    String casaId,
    String elementoId,
    String registroId,
  )?
  debugStreamRegistroOverride;

  static FirebaseFirestore get _db =>
      debugFirestoreOverride ?? FirebaseFirestore.instance;
  static const _region = 'europe-west1';

  static CollectionReference<Map<String, dynamic>> _col(
    String casaId,
    String elementoId,
  ) => _db
      .collection('casas')
      .doc(casaId)
      .collection('elementos')
      .doc(elementoId)
      .collection('registros');

  static Stream<List<Registro>> streamRegistros(
    String casaId,
    String elementoId,
  ) {
    return _col(casaId, elementoId)
        .orderBy('fecha', descending: true)
        .snapshots()
        .map((s) => s.docs.map(Registro.fromDoc).toList())
        .conRegistroDeErrores();
  }

  static Stream<Registro?> streamRegistro(
    String casaId,
    String elementoId,
    String registroId,
  ) {
    final override = debugStreamRegistroOverride;
    if (override != null) return override(casaId, elementoId, registroId);
    return _col(casaId, elementoId)
        .doc(registroId)
        .snapshots()
        .map((d) => d.exists ? Registro.fromDoc(d) : null)
        .conRegistroDeErrores()
        .compartido('registro:$casaId:$elementoId:$registroId');
  }

  /// "Trabajo activo o pendiente" en el sentido de sección 25 del spec
  /// (aviso de Inicio) y, desde la auditoría R5 (octubre 2026), también el
  /// criterio que bloquea archivar un elemento: un registro con profesional
  /// todavía no cerrado, un registro simple todavía sin realizar (`enCurso`,
  /// CEO noviembre 2026 -- antes un registro simple nacía siempre dando por
  /// hecho que el trabajo ya había pasado), O CUALQUIER registro (con o sin
  /// profesional) en `pendientePago` -- trabajo hecho pero sin cobrar, CEO
  /// octubre 2026, no debe poder "olvidarse" una vez el trabajo está
  /// físicamente terminado. Mismo criterio, repetido server-side en
  /// functions/index.js (tieneTrabajoActivo) porque la decisión de bloquear
  /// el archivado tiene que tomarse en servidor, no solo aquí -- esta
  /// función de aquí es solo para que la UI pueda mostrar u ocultar el
  /// botón sin tener que llamar a la Cloud Function a ciegas.
  static bool esTrabajoActivo(Registro r) =>
      r.estado == EstadoRegistro.pendientePago ||
      (!r.esConProfesional && r.estado == EstadoRegistro.enCurso) ||
      (r.esConProfesional &&
          r.estado != EstadoRegistro.terminado &&
          r.estado != EstadoRegistro.archivado);

  /// Mismo criterio y MISMA tolerancia (0.01) que ya usa el servidor para
  /// bloquear el archivado por saldo sin cobrar (tieneSaldoPendiente en
  /// functions/index.js) -- repetido aquí SOLO como ayuda visual para
  /// deshabilitar el botón de archivar, nunca como autoridad: la Cloud
  /// Function vuelve a comprobarlo de cero en su propia transacción.
  /// presupuesto == null nunca cuenta como saldo pendiente (mismo criterio
  /// que registrarPago: "sin presupuesto fijado, se deja pagar libremente").
  /// Se evalúa en TODOS los registros, no solo los activos -- un trabajo ya
  /// terminado con un saldo sin cobrar sigue siendo una deuda real.
  static Future<bool> tieneSaldoPendiente(
    String casaId,
    String elementoId,
    List<Registro> registros,
  ) async {
    for (final r in registros) {
      final presupuesto = r.presupuesto;
      if (presupuesto == null) continue;
      final totalPagado = await PagoService.totalPagado(
        casaId,
        elementoId,
        r.id,
      );
      final saldo = ((presupuesto - totalPagado) * 100).round() / 100;
      if (saldo > 0.01) return true;
    }
    return false;
  }

  /// `casaId` se guarda también como campo (no solo en la ruta) porque el
  /// resumen de "pendientes" lo necesita para su consulta collectionGroup
  /// del lado servidor (ver onRegistroEstadoCambiado en functions/index.js).
  static Future<String> crear(
    String casaId,
    String elementoId,
    Registro registro, {
    required String createdBy,
  }) async {
    final ref = await _col(
      casaId,
      elementoId,
    ).add({...registro.toMap(), 'casaId': casaId, 'createdBy': createdBy});
    return ref.id;
  }

  static Future<void> actualizarEstado(
    String casaId,
    String elementoId,
    String registroId,
    EstadoRegistro estado,
  ) async {
    await _col(
      casaId,
      elementoId,
    ).doc(registroId).update({'estado': estado.name});
  }

  /// Galería de un registro (CEO, octubre 2026: ahora también con
  /// profesional, no solo simple) -- cada foto vive en su propio archivo bajo
  /// "fotos/", igual que DocumentoService.subirArchivo (timestamp +
  /// nombre, nunca se pisan entre sí). [fotosActuales] es Registro.fotos
  /// (ya incluye, si hace falta, la [fotoUrl] antigua de un registro
  /// creado antes de esta mejora, ver ese getter) -- se escribe la lista
  /// COMPLETA resultante en vez de un FieldValue.arrayUnion sobre el campo
  /// en bruto, para que la primera foto que se añada a un registro antiguo
  /// "migre" sola esa foto heredada al array nuevo. Sube todos los
  /// archivos primero y solo entonces escribe, para que un fallo a mitad
  /// de la subida nunca deje en Firestore una URL que no llegó a existir.
  static Future<void> agregarFotos(
    String casaId,
    String elementoId,
    String registroId,
    List<String> fotosActuales,
    List<File> archivosNuevos,
  ) async {
    final urls = [...fotosActuales];
    for (final archivo in archivosNuevos) {
      final ref = FirebaseStorage.instance.ref().child(
        'casas/$casaId/elementos/$elementoId/registros/$registroId/fotos/'
        '${DateTime.now().microsecondsSinceEpoch}_${urls.length}',
      );
      urls.add(await subirArchivoConReintento(ref, archivo));
    }
    // fotoUrl (campo antiguo) se borra aquí -- a partir de la primera vez
    // que se toca la galería nueva, [fotoUrls] pasa a ser la única fuente
    // de verdad para este registro; dejar fotoUrl vivo podría "resucitar"
    // una foto ya borrada si fotoUrls llega a quedar vacío (ver el
    // criterio de compatibilidad de Registro.fotos).
    await _col(casaId, elementoId).doc(registroId).update({
      'fotoUrls': urls,
      'fotoUrl': FieldValue.delete(),
    });
  }

  /// Borra una foto de la galería: el archivo real en Storage primero (si
  /// ese borrado falla, se corta aquí -- mejor un archivo huérfano que
  /// hacer creer que se borró sin haberlo hecho de verdad) y solo entonces
  /// se escribe la lista restante -- mismo criterio de "lista completa,
  /// nunca arrayRemove en bruto" que [agregarFotos], por si la foto que se
  /// borra era la heredada de la [fotoUrl] antigua.
  ///
  /// [fotosCabecera]: la portada actual; si apuntaba a la foto borrada, se
  /// limpia en la misma escritura (nunca queda una portada rota).
  static Future<void> eliminarFoto(
    String casaId,
    String elementoId,
    String registroId,
    List<String> fotosActuales,
    String url, {
    FotosCabecera? fotosCabecera,
  }) async {
    await FirebaseStorage.instance.refFromURL(url).delete();
    final restantes = fotosActuales.where((u) => u != url).toList();
    await _col(casaId, elementoId).doc(registroId).update({
      'fotoUrls': restantes,
      'fotoUrl': FieldValue.delete(),
      if (fotosCabecera != null && fotosCabecera.urls.contains(url))
        ...cambioFotosCabecera(fotosCabecera.sin(url)),
    });
  }

  /// Campo a escribir para guardar la portada (o borrarla si es null).
  static Map<String, dynamic> cambioFotosCabecera(FotosCabecera? f) => {
    'fotosCabecera': f == null ? FieldValue.delete() : f.toMap(),
  };

  /// Guarda la portada elegida por el propietario. Lo permiten las reglas
  /// actuales: un miembro puede escribir cualquier campo del registro salvo
  /// profesionalUid, presupuesto, presupuestoAceptadoId y
  /// estadoPrevioAPendiente.
  static Future<void> guardarFotosCabecera(
    String casaId,
    String elementoId,
    String registroId,
    FotosCabecera? fotos,
  ) async {
    await _col(
      casaId,
      elementoId,
    ).doc(registroId).update(cambioFotosCabecera(fotos));
  }

  static Future<void> actualizar(
    String casaId,
    String elementoId,
    String registroId,
    Map<String, dynamic> cambios,
  ) async {
    await _col(casaId, elementoId).doc(registroId).update(cambios);
  }

  /// Borrado real (CEO, octubre 2026, cierre de R7/R8): la Cloud Function
  /// hace en servidor lo que un borrado directo del cliente nunca podía
  /// hacer bien -- limpiar también la foto del registro en Storage y los
  /// documentos (con sus archivos) que lo referencian, con Admin SDK.
  /// firestore.rules sigue bloqueando el `delete` directo del cliente a
  /// propósito (ver esas reglas): esta función es la única vía legítima.
  /// Rechaza con `failed-precondition` un registro con profesional -- ver
  /// la propia Cloud Function para el motivo.
  static Future<void> eliminar(
    String casaId,
    String elementoId,
    String registroId,
  ) async {
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('eliminarRegistro');
    await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
    });
  }

  /// Un miembro quita al profesional del trabajo (CEO, 2027-01-01): solo
  /// si aún no ha enviado ningún presupuesto. El servidor lo comprueba y,
  /// si no se puede, responde `failed-precondition` con el motivo.
  static Future<void> quitarProfesional(
    String casaId,
    String elementoId,
    String registroId,
  ) async {
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('quitarProfesionalTrabajo');
    await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
    });
  }

  /// El propietario cierra el registro directamente, o confirma que el
  /// profesional de verdad ha terminado (modelo de dos pasos).
  static Future<void> finalizar(
    String casaId,
    String elementoId,
    String registroId,
  ) async {
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('finalizarTrabajoPropietario');
    await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
    });
  }

  /// El profesional dice que ha terminado -- no cierra el registro todavía,
  /// solo lo deja pendiente de que el propietario lo confirme o lo rechace
  /// (modelo de dos pasos, auditoría de producto, octubre 2026).
  static Future<void> marcarFinalizadoProfesional(
    String casaId,
    String elementoId,
    String registroId,
  ) async {
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('marcarTrabajoFinalizadoProfesional');
    await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
    });
  }

  /// «Terminar trabajo» de Pro (CEO, 2026-12-10): igual que
  /// [marcarFinalizadoProfesional] (deja el registro pendiente de que el
  /// propietario confirme) y además guarda la garantía declarada, la próxima
  /// revisión recomendada y las fotos del final ([fotos]: URLs ya subidas a
  /// la carpeta del registro). Todo lo valida y escribe la Cloud Function.
  static Future<void> finalizarTrabajoPro(
    String casaId,
    String elementoId,
    String registroId, {
    required int garantiaMeses,
    required int revisionMeses,
    required String fechaFin,
    String? garantiaAlcance,
    List<String> fotos = const [],
  }) async {
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('finalizarTrabajoPro');
    await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
      'garantiaMeses': garantiaMeses,
      'revisionMeses': revisionMeses,
      'fechaFin': fechaFin,
      'garantiaAlcance': ?garantiaAlcance,
      'fotos': fotos,
    });
  }

  /// El propietario dice que todavía no está terminado -- devuelve el
  /// registro al estado en que estaba antes de que el profesional lo
  /// marcara, y avisa al profesional.
  static Future<void> rechazarFinalizacionProfesional(
    String casaId,
    String elementoId,
    String registroId,
  ) async {
    final callable = FirebaseFunctions.instanceFor(
      region: _region,
    ).httpsCallable('rechazarFinalizacionProfesional');
    await callable.call<Map<String, dynamic>>({
      'casaId': casaId,
      'elementoId': elementoId,
      'registroId': registroId,
    });
  }

  /// Banner de "pendientes" en Inicio -- un único documento mantenido por
  /// la Cloud Function onRegistroEstadoCambiado (ver el porqué, evitando
  /// una consulta collectionGroup directa, en firestore.rules).
  static Stream<List<Map<String, dynamic>>> streamPendientes(String casaId) {
    return _db
        .collection('casas')
        .doc(casaId)
        .collection('resumen')
        .doc('pendientes')
        .snapshots()
        .map(
          (d) => List<Map<String, dynamic>>.from(
            (d.data()?['registros'] as List?)?.map(
                  (e) => Map<String, dynamic>.from(e as Map),
                ) ??
                const [],
          ),
        )
        .conRegistroDeErrores();
  }
}
