// lib/finalizacion_pro.dart
//
// «Terminar trabajo» de Pro (CEO, 2026-12-10): lo que el profesional
// declara al finalizar (garantía, próxima revisión, fotos del final) y la
// sugerencia que la IA leyó de su presupuesto o cambio aceptado. La
// escritura real la hace la Cloud Function finalizarTrabajoPro (ver
// RegistroService.finalizarTrabajoPro); aquí solo hay lógica pura.
import 'dart:io';

import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/presupuesto.dart';

/// Botones rápidos de la hoja (meses). 0 = «Sin garantía» / «Ninguna».
const mesesRapidosGarantia = [0, 6, 12, 24, 36];
const mesesRapidosRevision = [0, 6, 12];

/// Mismo tope que el servidor (functions/finalizar_trabajo.js).
const mesesMaximosFinalizacion = 120;

/// Meses que la IA leyó del último presupuesto o cambio ACEPTADO del
/// trabajo, o null en cada campo si no hay. Solo pre-selecciona un botón;
/// nunca se guarda sin que el profesional pulse Confirmar.
class SugerenciaFinalizacion {
  const SugerenciaFinalizacion({this.garantiaMeses, this.revisionMeses});

  final int? garantiaMeses;
  final int? revisionMeses;

  bool get vacia => garantiaMeses == null && revisionMeses == null;
}

/// Recorre presupuestos aceptados y cambios aprobados del más reciente al
/// más antiguo y toma, para cada campo, el primer valor que traiga. Así un
/// cambio sin documento no "borra" la garantía que venía en el presupuesto.
/// Null si ninguno trae nada.
SugerenciaFinalizacion? sugerenciaFinalizacion({
  required List<Presupuesto> presupuestos,
  required List<CambioAlcance> cambios,
}) {
  final candidatos = <({DateTime fecha, int? garantia, int? revision})>[
    for (final p in presupuestos)
      if (p.estado == EstadoPresupuesto.aceptado)
        (
          fecha: p.fechaRespuesta ?? p.fechaCreacion ?? DateTime(0),
          garantia: p.garantiaMesesSugerida,
          revision: p.revisionMesesSugerida,
        ),
    for (final c in cambios)
      if (c.estado == EstadoCambioAlcance.aprobado)
        (
          fecha: c.createdAt ?? DateTime(0),
          garantia: c.garantiaMesesSugerida,
          revision: c.revisionMesesSugerida,
        ),
  ]..sort((a, b) => b.fecha.compareTo(a.fecha));

  bool valido(int? m) => m != null && m >= 1 && m <= mesesMaximosFinalizacion;
  int? garantia;
  int? revision;
  for (final c in candidatos) {
    if (garantia == null && valido(c.garantia)) garantia = c.garantia;
    if (revision == null && valido(c.revision)) revision = c.revision;
  }
  final s = SugerenciaFinalizacion(garantiaMeses: garantia, revisionMeses: revision);
  return s.vacia ? null : s;
}

/// Lo que se manda al confirmar la hoja.
class DatosTerminarTrabajo {
  const DatosTerminarTrabajo({
    required this.garantiaMeses,
    required this.revisionMeses,
    required this.desde,
    this.garantiaAlcance,
    this.fotos = const [],
  });

  final int garantiaMeses;
  final int revisionMeses;
  final DateTime desde;
  final String? garantiaAlcance;
  final List<File> fotos;
}

/// 'YYYY-MM-DD' del día local (lo que espera finalizarTrabajoPro).
String fechaDiaIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// «12 meses», «1 año», «2 años», «18 meses».
String textoMeses(int meses) {
  if (meses % 12 == 0 && meses >= 12) {
    final anos = meses ~/ 12;
    return anos == 1 ? '1 año' : '$anos años';
  }
  return meses == 1 ? '1 mes' : '$meses meses';
}
