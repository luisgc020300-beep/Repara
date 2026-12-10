// lib/models/elemento.dart
//
// La entidad central de Repara (ver CLAUDE de producto): cada aparato o
// instalación importante de la casa tiene su propia identidad digital, con
// marca/modelo/coste/garantía y un historial de eventos propio. No es un
// campo dentro de "trabajo" -- es al revés, un trabajo puede referenciar un
// elemento.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:repara_core/registro.dart' show DeclaracionProfesional;

class Elemento {
  const Elemento({
    required this.id,
    required this.nombre,
    this.habitacionId,
    this.marca,
    this.modelo,
    this.fechaInstalacion,
    this.coste,
    this.profesionalNombre,
    this.garantiaHasta,
    this.fotoUrl,
    this.intervaloMantenimientoMeses,
    this.proximoMantenimiento,
    this.createdAt,
    this.archivado = false,
    this.archivadoAt,
    this.archivadoPorUid,
    this.garantiaDeclaradaPor,
    this.revisionRecomendadaPor,
  });

  final String id;
  final String nombre;
  final String? habitacionId;
  final String? marca;
  final String? modelo;
  final DateTime? fechaInstalacion;
  final double? coste;
  final String? profesionalNombre;
  final DateTime? garantiaHasta;
  final String? fotoUrl;
  // Archivado (auditoría R5, octubre 2026): un elemento archivado conserva
  // intactos sus registros, pagos, presupuestos, documentos e historial --
  // solo deja de aparecer en los listados de activos. Campo ausente en
  // documentos antiguos == false (ver fromDoc), así que no hace falta
  // ninguna migración: todo lo que ya existe se sigue interpretando como
  // activo. Solo lo escriben archivarElemento/restaurarElemento (Cloud
  // Functions, ver firestore.rules) -- nunca una escritura directa.
  final bool archivado;
  final DateTime? archivadoAt;
  final String? archivadoPorUid;
  // Calendario de mantenimiento autogenerado (idea para diferenciarse de
  // Dwellin): la IA sugiere este intervalo al crear el elemento según su
  // tipo, pero es libremente editable y puede dejarse en blanco -- nunca es
  // una obligación. [proximoMantenimiento] avanza [intervaloMantenimientoMeses]
  // meses cada vez que se marca una revisión como hecha.
  final int? intervaloMantenimientoMeses;
  final DateTime? proximoMantenimiento;
  final DateTime? createdAt;

  // «Terminar trabajo» de Pro (CEO, 2026-12-10): quién declaró la garantía
  // vigente y quién recomendó la próxima revisión. Los escribe solo la Cloud
  // Function finalizarTrabajoPro. Llevan la fecha que declararon: si el
  // propietario edita luego garantiaHasta/proximoMantenimiento, dejan de
  // coincidir y los getters de abajo devuelven null (ya no es lo que dijo
  // el profesional).
  final DeclaracionProfesional? garantiaDeclaradaPor;
  final DeclaracionProfesional? revisionRecomendadaPor;

  DeclaracionProfesional? get garantiaDeclaradaVigente {
    final d = garantiaDeclaradaPor;
    return d != null && d.vigentePara(garantiaHasta) ? d : null;
  }

  DeclaracionProfesional? get revisionRecomendadaVigente {
    final d = revisionRecomendadaPor;
    return d != null && d.vigentePara(proximoMantenimiento) ? d : null;
  }

  bool get garantiaProximaAVencer {
    if (garantiaHasta == null) return false;
    final dias = garantiaHasta!.difference(DateTime.now()).inDays;
    return dias >= 0 && dias <= 30;
  }

  /// true tanto si la revisión está próxima (<=30 días) como si ya está
  /// atrasada (días negativos) -- a diferencia de la garantía, una revisión
  /// atrasada sigue siendo algo accionable, no un dato ya cerrado.
  bool get revisionPendiente {
    if (proximoMantenimiento == null) return false;
    return proximoMantenimiento!.difference(DateTime.now()).inDays <= 30;
  }

  factory Elemento.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    return Elemento(
      id: doc.id,
      nombre: data['nombre'] as String? ?? '',
      habitacionId: data['habitacionId'] as String?,
      marca: data['marca'] as String?,
      modelo: data['modelo'] as String?,
      fechaInstalacion: (data['fechaInstalacion'] as Timestamp?)?.toDate(),
      coste: (data['coste'] as num?)?.toDouble(),
      profesionalNombre: data['profesionalNombre'] as String?,
      garantiaHasta: (data['garantiaHasta'] as Timestamp?)?.toDate(),
      fotoUrl: data['fotoUrl'] as String?,
      intervaloMantenimientoMeses: (data['intervaloMantenimientoMeses'] as num?)?.toInt(),
      proximoMantenimiento: (data['proximoMantenimiento'] as Timestamp?)?.toDate(),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      archivado: data['archivado'] as bool? ?? false,
      archivadoAt: (data['archivadoAt'] as Timestamp?)?.toDate(),
      archivadoPorUid: data['archivadoPorUid'] as String?,
      garantiaDeclaradaPor: DeclaracionProfesional.fromMap(data['garantiaDeclaradaPor'], campoFecha: 'hasta'),
      revisionRecomendadaPor: DeclaracionProfesional.fromMap(data['revisionRecomendadaPor']),
    );
  }

  Map<String, dynamic> toMap() => {
        'nombre': nombre,
        if (habitacionId != null) 'habitacionId': habitacionId,
        if (marca != null) 'marca': marca,
        if (modelo != null) 'modelo': modelo,
        if (fechaInstalacion != null) 'fechaInstalacion': Timestamp.fromDate(fechaInstalacion!),
        if (coste != null) 'coste': coste,
        if (profesionalNombre != null) 'profesionalNombre': profesionalNombre,
        if (garantiaHasta != null) 'garantiaHasta': Timestamp.fromDate(garantiaHasta!),
        if (fotoUrl != null) 'fotoUrl': fotoUrl,
        if (intervaloMantenimientoMeses != null) 'intervaloMantenimientoMeses': intervaloMantenimientoMeses,
        if (proximoMantenimiento != null) 'proximoMantenimiento': Timestamp.fromDate(proximoMantenimiento!),
      };
}
