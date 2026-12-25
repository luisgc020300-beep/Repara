// apps/repara_pro/test/screens/citas_trabajos_activos_test.dart
//
// Filtro «Por trabajos» de Citas (antes «Trabajos activos» de la Agenda,
// prueba del padre del CEO, diciembre 2026).
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_pro/screens/citas_pro_screen.dart';

Cita _c(String id, DateTime fecha, {String? registroId = 'r1', bool completada = false}) => Cita(
  id: id,
  titulo: id,
  fecha: fecha,
  casaId: registroId == null ? null : 'c1',
  elementoId: registroId == null ? null : 'e1',
  registroId: registroId,
  completada: completada,
);

void main() {
  test('solo citas de trabajos activos, sin completar y de hoy en adelante, ordenadas', () {
    final ahora = DateTime(2026, 12, 16, 12);
    final citas = [
      _c('lejana', DateTime(2027, 1, 10)),
      _c('hoy', DateTime(2026, 12, 16, 9)),
      _c('pasada', DateTime(2026, 12, 10)),
      _c('hecha', DateTime(2026, 12, 20), completada: true),
      _c('otro-trabajo', DateTime(2026, 12, 20), registroId: 'r-terminado'),
      _c('suelta', DateTime(2026, 12, 20), registroId: null),
    ];
    expect(
      citasDeTrabajosActivos(citas, {'r1'}, ahora: ahora).map((c) => c.id),
      ['hoy', 'lejana'],
    );
  });

  test('«Por trabajos» deja solo la próxima cita de cada trabajo activo', () {
    final ahora = DateTime(2026, 12, 16, 12);
    final citas = [
      _c('r1-lejana', DateTime(2027, 1, 10)),
      _c('r1-proxima', DateTime(2026, 12, 18)),
      _c('r2-unica', DateTime(2026, 12, 17), registroId: 'r2'),
      _c('r3-inactivo', DateTime(2026, 12, 17), registroId: 'r3'),
    ];
    expect(
      proximaCitaPorTrabajo(citas, {'r1', 'r2'}, ahora: ahora).map((c) => c.id),
      ['r2-unica', 'r1-proxima'],
    );
  });
}
