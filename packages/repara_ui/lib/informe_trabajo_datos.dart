// packages/repara_ui/lib/informe_trabajo_datos.dart
//
// Datos del Informe de intervención (CEO, 2026-12-11: «los PDF tienen que
// estar perfectos, ordenados, limpios y sobre todo completos»). Hogar y Pro
// leen exactamente lo mismo -- pagos, presupuestos, cambios de alcance y
// documentos del trabajo -- con este único helper, y se lo pasan como
// listas a RegistroResumenPdf (que así sigue siendo testeable sin Firestore).
//
// Todo lo que se lee aquí ya lo permiten las reglas al profesional asignado
// (firestore.rules: presupuestos/, cambiosAlcance/ y pagos/ del registro con
// su profesionalUid; documentos/ con elementoId + registroId fijados -- por
// eso streamDocumentos recibe los dos).
import 'dart:async';

import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/presupuesto_service.dart';

class DatosInformeTrabajo {
  const DatosInformeTrabajo({
    required this.pagos,
    this.presupuestos = const [],
    this.cambios = const [],
    this.documentos = const [],
  });

  final List<Pago> pagos;
  final List<Presupuesto> presupuestos;
  final List<CambioAlcance> cambios;
  final List<Documento> documentos;

  double get totalPagado => pagos.fold<double>(0, (acc, p) => acc + p.importe);

  /// Tope de espera: si la red no responde, el botón muestra el error con
  /// AppError en vez de quedarse girando para siempre.
  static const tiempoMaximo = Duration(seconds: 20);

  /// Lee todo lo del trabajo en paralelo. [pagos]: los que la pantalla ya
  /// tiene en directo (Hogar), para no volver a leerlos. Cualquier fallo
  /// se propaga: quien llama lo enseña con AppError.
  static Future<DatosInformeTrabajo> cargar({
    required String casaId,
    required String elementoId,
    required String registroId,
    List<Pago>? pagos,
  }) async {
    final resultados = await Future.wait<Object>([
      pagos != null
          ? Future<List<Pago>>.value(pagos)
          : PagoService.streamPagos(casaId, elementoId, registroId).first,
      PresupuestoService.streamPresupuestos(casaId, elementoId, registroId).first,
      CambioAlcanceService.streamCambios(casaId, elementoId, registroId).first,
      DocumentoService.streamDocumentos(
        casaId,
        elementoId: elementoId,
        registroId: registroId,
      ).first,
    ]).timeout(tiempoMaximo);
    return DatosInformeTrabajo(
      pagos: resultados[0] as List<Pago>,
      presupuestos: resultados[1] as List<Presupuesto>,
      cambios: resultados[2] as List<CambioAlcance>,
      documentos: resultados[3] as List<Documento>,
    );
  }
}
