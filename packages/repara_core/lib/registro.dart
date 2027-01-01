// lib/models/registro.dart
//
// Un registro es cada suceso de un Elemento (octubre 2026, fusión de lo que
// antes eran Trabajo y Evento por separado): desde "compré una freidora"
// (registro simple, sin profesional) hasta "me cambiaron la depuradora de
// la piscina" (con presupuesto, pagos, invitación de profesional y modelo
// de dos pasos). [esConProfesional] es lo que decide, al crearlo, cuál de
// los dos flujos se activa -- no se deriva solo de [tipo], porque una
// "reparación" puede ser tanto DIY como contratada.
//
// El profesional puede ser solo texto libre (nombre/contacto, sin cuenta --
// cumple el principio de "no obligar a un marketplace") o, si se invita a
// una cuenta profesional real de Repara y acepta (ver InvitacionService),
// quedar vinculado por [profesionalUid]. Cuando hay [profesionalUid], ese
// profesional puede leer ESTE registro (nunca el Elemento padre) y
// actualizar su estado aunque no sea miembro de la casa (ver
// firestore.rules) -- por eso [elementoNombre] va denormalizado aquí: el
// lado Pro nunca necesita permiso de lectura sobre el elemento en sí.
import 'package:cloud_firestore/cloud_firestore.dart';

enum TipoRegistro {
  compra,
  averia,
  reparacion,
  mantenimiento,
  instalacion,
  reforma,
  sustitucion,
  nota,
}

TipoRegistro tipoRegistroFromString(String? s) => TipoRegistro.values
    .firstWhere((t) => t.name == s, orElse: () => TipoRegistro.nota);

String nombreTipoRegistro(TipoRegistro t) => switch (t) {
  TipoRegistro.compra => 'Compra',
  TipoRegistro.averia => 'Avería',
  TipoRegistro.reparacion => 'Reparación',
  TipoRegistro.mantenimiento => 'Mantenimiento',
  TipoRegistro.instalacion => 'Instalación',
  TipoRegistro.reforma => 'Reforma/Mejora',
  TipoRegistro.sustitucion => 'Sustitución',
  TipoRegistro.nota => 'Nota',
};

/// El rol de quien mira un registro CON profesional -- decide qué puede
/// editar y qué acciones ve (presupuestos_section.dart, cambio_alcance_
/// section.dart, pagos_section.dart). Vivía dentro de presupuestos_section.
/// dart hasta la Fase 2B.4 (noviembre 2026): al mover las otras dos
/// secciones a repara_ui, un enum tan simple no podía seguir atado a una
/// sola pantalla de Hogar.
enum RolEnTrabajo { propietario, profesional }

// pendienteConfirmacion: el profesional dice que ha terminado, pero el
// propietario todavía no lo ha confirmado ni rechazado -- modelo de dos
// pasos (auditoría de producto, octubre 2026) en vez de que cualquiera de
// las dos partes pueda cerrar el registro unilateralmente sin que la otra
// esté de acuerdo. Solo aplica cuando esConProfesional es true.
//
// pendientePago (CEO, octubre 2026): "terminado" significa el proceso
// entero -- trabajo hecho Y cobrado -- no solo el trabajo. Un registro
// llega aquí en vez de a "terminado" cuando el trabajo ya está confirmado
// pero coste/presupuesto todavía no está cubierto por la suma de sus pagos
// (ver montoDebido en registro_service.dart/functions/index.js). Cuenta
// como "trabajo activo" a todos los efectos (RegistroService.esTrabajoActivo,
// aviso de Inicio, bloqueo de archivado) para que no se olvide que falta
// cobrar. Transición automática en ambos sentidos, gestionada siempre por
// Cloud Function al registrar/editar/borrar un pago o al finalizar: nunca
// se escribe a mano desde el cliente (ver _estadoControlado en
// registro_detail_screen.dart).
enum EstadoRegistro {
  nuevo,
  presupuestado,
  enCurso,
  pendienteConfirmacion,
  pendientePago,
  terminado,
  archivado,
}

// Importe del que depende si un registro está realmente cobrado: el
// presupuesto cuando va con profesional, el coste cuando es simple -- nunca
// los dos a la vez en la práctica. Mismo criterio en los tres sitios que lo
// necesitan (aquí, expediente_vivienda_screen.dart y, repetido en servidor
// porque la decisión de cambiar `estado` se toma ahí, functions/index.js).
double? montoDebidoRegistro(Registro r) => r.presupuesto ?? r.coste;

// Un registro simple (sin profesional) solo tiene algo que cobrar si se le
// puso un coste > 0 al crearlo -- si no, nace "terminado" directo, nunca
// "pendientePago" sin nada pendiente de verdad. [yaRealizado] = false (CEO,
// noviembre 2026: "a veces el trabajo no está hecho al registrarlo, deberías
// poder poner en qué estado se encuentra de inicio") -- nace en enCurso,
// pendiente de que "Marcar como realizado" lo pase a pendientePago/
// terminado según toque, igual que hace finalizarTrabajoPropietario.
EstadoRegistro estadoInicialRegistroSimple(
  double? coste, {
  bool yaRealizado = true,
}) {
  if (!yaRealizado) return EstadoRegistro.enCurso;
  return (coste != null && coste > 0)
      ? EstadoRegistro.pendientePago
      : EstadoRegistro.terminado;
}

/// El trabajo todavía admite dinero nuevo: crear o responder presupuestos
/// y cambios de presupuesto (QA 2027-01-01, D-07 y B-02). Mismo criterio
/// que `estadoControlado` en servidor: con el trabajo pendiente de
/// confirmar, pendiente de pago, terminado o archivado, el servidor lo
/// rechaza, así que la app no lo ofrece.
bool admiteCambiosDeDinero(EstadoRegistro e) =>
    e == EstadoRegistro.nuevo ||
    e == EstadoRegistro.presupuestado ||
    e == EstadoRegistro.enCurso;

EstadoRegistro estadoRegistroFromString(String? s) => EstadoRegistro.values
    .firstWhere((t) => t.name == s, orElse: () => EstadoRegistro.nuevo);

/// Un profesional asociado a un registro (CEO, noviembre 2026: "un trabajo
/// lo pueden estar haciendo más de un profesional"). Puede venir de la
/// libreta de contactos de la casa ([contactoId] != null) o haberse escrito
/// a mano ([contactoId] == null). No es una cuenta de Repara -- eso sigue
/// siendo [Registro.profesionalUid].
class ProfesionalRegistro {
  const ProfesionalRegistro({
    required this.nombre,
    this.telefono,
    this.contactoId,
  });

  final String nombre;
  final String? telefono;
  final String? contactoId;

  factory ProfesionalRegistro.fromMap(Map<String, dynamic> m) =>
      ProfesionalRegistro(
        nombre: m['nombre'] as String? ?? '',
        telefono: m['telefono'] as String?,
        contactoId: m['contactoId'] as String?,
      );

  Map<String, dynamic> toMap() => {
    'nombre': nombre,
    if ((telefono ?? '').isNotEmpty) 'telefono': telefono,
    if (contactoId != null) 'contactoId': contactoId,
  };
}

/// Quién declaró una garantía o recomendó una revisión al terminar un
/// trabajo en Pro (CEO, 2026-12-10). Lo escribe solo la Cloud Function
/// finalizarTrabajoPro (uid y nombre, nunca el teléfono de su ficha
/// privada: para contactarle, Hogar usa el contacto que el propietario ya
/// tiene guardado); Repara no emite ni valida la garantía, solo deja
/// constancia de quién la dio.
class DeclaracionProfesional {
  const DeclaracionProfesional({
    required this.nombre,
    this.uid,
    this.registroId,
    this.alcance,
    this.fecha,
  });

  final String nombre;
  final String? uid;
  final String? registroId;
  final String? alcance;

  /// En el elemento: la fecha (fin de garantía o próxima revisión) que
  /// declaró. Si el propietario la cambia luego, deja de coincidir con la
  /// del elemento y [vigentePara] devuelve false.
  final DateTime? fecha;

  /// true si esta declaración corresponde a [fechaActual] (mismo día).
  bool vigentePara(DateTime? fechaActual) {
    final f = fecha;
    if (f == null || fechaActual == null) return false;
    return f.year == fechaActual.year &&
        f.month == fechaActual.month &&
        f.day == fechaActual.day;
  }

  /// Null si no hay mapa o no trae nombre.
  static DeclaracionProfesional? fromMap(Object? raw, {String campoFecha = 'fecha'}) {
    if (raw is! Map) return null;
    final nombre = raw['nombre'];
    if (nombre is! String || nombre.trim().isEmpty) return null;
    final fecha = raw[campoFecha];
    return DeclaracionProfesional(
      nombre: nombre.trim(),
      uid: raw['uid'] as String?,
      registroId: raw['registroId'] as String?,
      alcance: raw['alcance'] as String?,
      fecha: fecha is Timestamp ? fecha.toDate() : null,
    );
  }
}

class Registro {
  const Registro({
    required this.id,
    required this.elementoNombre,
    required this.tipo,
    required this.esConProfesional,
    required this.titulo,
    required this.estado,
    required this.fecha,
    this.descripcion,
    this.garantiaHasta,
    this.coste,
    this.fotoUrl,
    this.fotoUrls = const [],
    this.documentoIds = const [],
    this.profesionalNombre,
    this.profesionalContacto,
    this.profesionales = const [],
    this.profesionalUid,
    this.presupuesto,
    this.plazoFrecuenciaMeses,
    this.plazoImporte,
    this.createdAt,
    this.createdBy,
    this.garantiaMeses,
    this.garantiaAlcance,
    this.revisionMeses,
    this.proximaRevision,
    this.garantiaDeclaradaPor,
    this.fotosFinalizacion = const [],
    this.fechaFinalizacionPro,
    this.fotosCabecera,
  });

  final String id;
  final String elementoNombre;
  final TipoRegistro tipo;
  final bool esConProfesional;
  final String titulo;
  final EstadoRegistro estado;
  final DateTime fecha;
  final String? descripcion;
  final DateTime? garantiaHasta;
  final double? coste;
  // Foto única heredada -- se conserva tal cual para la ficha del elemento
  // (Elemento.fotoUrl, que sigue siendo de una sola foto) y para
  // registros creados antes de la galería nueva. [fotoUrls] es la galería
  // (CEO, octubre 2026: primero solo en el registro simple, ahora también
  // en el de con profesional -- ver RegistroCabecera, compartida entre
  // ambos) -- ver [fotos] más abajo para el criterio de compatibilidad con
  // los registros antiguos que solo tienen [fotoUrl].
  final String? fotoUrl;
  final List<String> fotoUrls;
  final List<String> documentoIds;
  // Campos heredados de cuando solo había un profesional de texto libre. Se
  // siguen escribiendo (nombres unidos con coma y teléfono del primero) para
  // que listados, notificaciones y el mensaje de compartir sigan mostrando
  // algo coherente sin cambios -- la fuente de verdad ahora es [profesionales]
  // (ver [listaProfesionales]).
  final String? profesionalNombre;
  final String? profesionalContacto;
  // Lista de profesionales (contactos de la libreta o escritos a mano) --
  // vacía en los registros anteriores a esta mejora.
  final List<ProfesionalRegistro> profesionales;
  final String? profesionalUid;
  final double? presupuesto;
  // Pago a plazos (CEO, octubre 2026) -- puramente informativo, para que la
  // ficha pueda calcular un "próximo pago estimado"; no cambia en nada
  // cuándo pasa a terminado (eso sigue dependiendo solo de los pagos reales
  // en Pagos, ver estadoTrasCambioDePago). Los dos van juntos o ninguno --
  // no tiene sentido una frecuencia sin importe ni al revés.
  final int? plazoFrecuenciaMeses;
  final double? plazoImporte;
  final DateTime? createdAt;
  final String? createdBy;

  // «Terminar trabajo» de Pro (CEO, 2026-12-10). Solo los escribe la Cloud
  // Function finalizarTrabajoPro. 0 = el profesional dijo explícitamente
  // «Sin garantía» / «Ninguna»; null = trabajo finalizado antes de esto.
  final int? garantiaMeses;
  final String? garantiaAlcance;
  final int? revisionMeses;
  final DateTime? proximaRevision;
  final DeclaracionProfesional? garantiaDeclaradaPor;
  final List<String> fotosFinalizacion;

  /// Portada de la ficha elegida por el propietario (CEO, 2026-12-22): una
  /// foto de «antes» y otra de «después» entre las suyas ([fotoUrls]) y las
  /// del profesional ([fotosFinalizacion]). null si no ha elegido ninguna.
  final FotosCabecera? fotosCabecera;
  final DateTime? fechaFinalizacionPro;

  /// true si el profesional declaró una garantía al terminar.
  bool get tieneGarantiaDeclarada =>
      (garantiaMeses ?? 0) > 0 && garantiaHasta != null && garantiaDeclaradaPor != null;

  factory Registro.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return Registro(
      id: doc.id,
      elementoNombre: data['elementoNombre'] as String? ?? '',
      tipo: tipoRegistroFromString(data['tipo'] as String?),
      esConProfesional: data['esConProfesional'] as bool? ?? false,
      titulo: data['titulo'] as String? ?? '',
      estado: estadoRegistroFromString(data['estado'] as String?),
      fecha: (data['fecha'] as Timestamp?)?.toDate() ?? DateTime.now(),
      descripcion: data['descripcion'] as String?,
      garantiaHasta: (data['garantiaHasta'] as Timestamp?)?.toDate(),
      coste: (data['coste'] as num?)?.toDouble(),
      fotoUrl: data['fotoUrl'] as String?,
      fotoUrls: List<String>.from(data['fotoUrls'] as List? ?? []),
      documentoIds: List<String>.from(data['documentoIds'] as List? ?? []),
      profesionalNombre: data['profesionalNombre'] as String?,
      profesionalContacto: data['profesionalContacto'] as String?,
      profesionales: (data['profesionales'] as List? ?? [])
          .map(
            (e) => ProfesionalRegistro.fromMap(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(),
      profesionalUid: data['profesionalUid'] as String?,
      presupuesto: (data['presupuesto'] as num?)?.toDouble(),
      plazoFrecuenciaMeses: (data['plazoFrecuenciaMeses'] as num?)?.toInt(),
      plazoImporte: (data['plazoImporte'] as num?)?.toDouble(),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      createdBy: data['createdBy'] as String?,
      garantiaMeses: (data['garantiaMeses'] as num?)?.toInt(),
      garantiaAlcance: data['garantiaAlcance'] as String?,
      revisionMeses: (data['revisionMeses'] as num?)?.toInt(),
      proximaRevision: (data['proximaRevision'] as Timestamp?)?.toDate(),
      garantiaDeclaradaPor: DeclaracionProfesional.fromMap(data['garantiaDeclaradaPor']),
      fotosFinalizacion: List<String>.from(data['fotosFinalizacion'] as List? ?? []),
      fechaFinalizacionPro: (data['fechaFinalizacionPro'] as Timestamp?)?.toDate(),
      fotosCabecera: FotosCabecera.fromMap(data['fotosCabecera']),
    );
  }

  Map<String, dynamic> toMap() => {
    'elementoNombre': elementoNombre,
    'tipo': tipo.name,
    'esConProfesional': esConProfesional,
    'titulo': titulo,
    'estado': estado.name,
    'fecha': Timestamp.fromDate(fecha),
    if (descripcion != null) 'descripcion': descripcion,
    if (garantiaHasta != null)
      'garantiaHasta': Timestamp.fromDate(garantiaHasta!),
    if (coste != null) 'coste': coste,
    if (fotoUrl != null) 'fotoUrl': fotoUrl,
    if (fotoUrls.isNotEmpty) 'fotoUrls': fotoUrls,
    'documentoIds': documentoIds,
    if (profesionalNombre != null) 'profesionalNombre': profesionalNombre,
    if (profesionalContacto != null) 'profesionalContacto': profesionalContacto,
    if (profesionales.isNotEmpty)
      'profesionales': profesionales.map((p) => p.toMap()).toList(),
    if (profesionalUid != null) 'profesionalUid': profesionalUid,
    if (presupuesto != null) 'presupuesto': presupuesto,
    if (plazoFrecuenciaMeses != null)
      'plazoFrecuenciaMeses': plazoFrecuenciaMeses,
    if (plazoImporte != null) 'plazoImporte': plazoImporte,
    'createdAt': FieldValue.serverTimestamp(),
  };

  // Galería del registro simple (CEO, octubre 2026): [fotoUrls] si ya se
  // usó la galería nueva; si no, cae a la [fotoUrl] única de un registro
  // creado antes de esta mejora -- así un evento antiguo con una sola foto
  // se ve exactamente igual en la nueva galería, sin ninguna migración de
  // datos.
  List<String> get fotos => fotoUrls.isNotEmpty ? fotoUrls : [?fotoUrl];

  // Profesionales del evento (CEO, noviembre 2026): [profesionales] si ya se
  // usó la lista nueva; si no, cae al único profesional de texto libre
  // (profesionalNombre/profesionalContacto) de un registro creado antes de
  // esta mejora -- mismo criterio de compatibilidad que [fotos], sin
  // ninguna migración de datos.
  List<ProfesionalRegistro> get listaProfesionales {
    if (profesionales.isNotEmpty) return profesionales;
    final nombre = profesionalNombre;
    if (nombre == null || nombre.isEmpty) return const [];
    return [ProfesionalRegistro(nombre: nombre, telefono: profesionalContacto)];
  }

  // Próximo pago estimado: fecha del último pago registrado (o, si todavía
  // no hay ninguno, la fecha de creación del registro) + la frecuencia del
  // plan. Mismo patrón que proximoMantenimiento en nuevo_elemento_screen.
  // dart -- DateTime normaliza el desbordamiento de mes él solo, sin
  // necesidad de un cálculo de calendario más elaborado.
  DateTime? proximoPagoEstimado(DateTime? fechaUltimoPago) {
    final frecuencia = plazoFrecuenciaMeses;
    if (frecuencia == null) return null;
    final base = fechaUltimoPago ?? fecha;
    return DateTime(base.year, base.month + frecuencia, base.day);
  }
}

/// Fotos de portada de un trabajo: [antes] y [despues], cada una opcional.
/// Lectura tolerante: un dato que falte o venga mal se ignora.
class FotosCabecera {
  const FotosCabecera({this.antes, this.despues});

  final String? antes;
  final String? despues;

  static FotosCabecera? fromMap(Object? raw) {
    if (raw is! Map) return null;
    String? url(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
    final f = FotosCabecera(antes: url(raw['antes']), despues: url(raw['despues']));
    return f.vacia ? null : f;
  }

  bool get vacia => antes == null && despues == null;

  /// En orden: antes y después (solo las que hay).
  List<String> get urls => [?antes, ?despues];

  Map<String, dynamic> toMap() => {
    if (antes != null) 'antes': antes,
    if (despues != null) 'despues': despues,
  };

  /// La misma portada sin [url] (al borrar esa foto del trabajo); null si
  /// se queda vacía.
  FotosCabecera? sin(String url) {
    final f = FotosCabecera(
      antes: antes == url ? null : antes,
      despues: despues == url ? null : despues,
    );
    return f.vacia ? null : f;
  }
}
