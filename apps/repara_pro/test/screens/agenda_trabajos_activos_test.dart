// apps/repara_pro/test/screens/agenda_trabajos_activos_test.dart
//
// Filtro «Trabajos activos» de la Agenda (prueba del padre del CEO,
// diciembre 2026).
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_pro/screens/agenda_pro_tab.dart';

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
}
