// apps/repara_pro/test/screens/inicio_pro_resumen_activos_test.dart
//
// Inicio de Pro (prueba del padre del CEO, diciembre 2026): total
// presupuestado (presupuesto + cambios), cobrado y diferencia, SOLO de los
// trabajos activos.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/profesional.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_pro/screens/inicio_pro_tab.dart';
import 'package:repara_pro/screens/trabajo_pro_agregado.dart';

TrabajoProAgregado _t(String id, EstadoRegistro estado, double? presupuesto, List<double> pagos) =>
    TrabajoProAgregado(
      ref: RegistroProRef(
        casaId: 'c1',
        elementoId: 'e1',
        elementoNombre: 'Caldera',
        registroId: id,
        registroTitulo: 'Trabajo $id',
        casaNombre: 'Casa',
      ),
      registro: Registro(
        id: id,
        elementoNombre: 'Caldera',
        tipo: TipoRegistro.reparacion,
        esConProfesional: true,
        titulo: 'Trabajo $id',
        estado: estado,
        fecha: DateTime(2026, 12, 1),
        // Lo que deja el servidor: presupuesto aceptado + cambios aprobados.
        presupuesto: presupuesto,
      ),
      pagos: [
        for (var i = 0; i < pagos.length; i++)
          Pago(id: '$id-$i', fecha: DateTime(2026, 12, 2), importe: pagos[i]),
      ],
    );

void main() {
  test('solo cuentan los trabajos activos', () {
    final trabajos = [
      _t('enCurso', EstadoRegistro.enCurso, 1250, [500]),
      _t('cobro', EstadoRegistro.pendientePago, 300, [100]),
      _t('terminado', EstadoRegistro.terminado, 9999, [9999]),
      _t('archivado', EstadoRegistro.archivado, 5000, [5000]),
    ];
    final activos = trabajosActivosPro(trabajos);
    expect(activos.map((t) => t.ref.registroId), ['enCurso', 'cobro']);
    final r = ResumenEconomicoActivos.de(activos);
    expect(r.presupuestado, 1550);
    expect(r.cobrado, 600);
    expect(r.diferencia, 950);
  });

  group('Resumen de actividad de Inicio', () {
    final trabajos = [
      _t('enCurso', EstadoRegistro.enCurso, 1250, [500]),
      _t('cobro', EstadoRegistro.pendientePago, 300, [100]),
      _t('terminado', EstadoRegistro.terminado, 9999, [9999]),
      _t('archivado', EstadoRegistro.archivado, 5000, [5000]),
    ];
    final ahora = DateTime(2026, 12, 15);

    test('este mes: lo acordado y lo cobrado del mes, sin archivados', () {
      final r = ResumenActividadPro.de(
        trabajos,
        PeriodoInicioPro.esteMes,
        ahora,
      );
      expect(r.presupuestado, 11549);
      expect(r.cobrado, 10599);
      // Pendiente = Pagos > Pendiente (trabajosConSaldoPro).
      expect(r.pendiente, 950);
    });

    test('mes anterior: nada en el periodo, pero el pendiente es el de hoy', () {
      final r = ResumenActividadPro.de(
        trabajos,
        PeriodoInicioPro.mesAnterior,
        ahora,
      );
      expect(r.presupuestado, 0);
      expect(r.cobrado, 0);
      expect(r.pendiente, 950);
    });

    test('rangos de periodo', () {
      expect(
        rangoPeriodoInicioPro(PeriodoInicioPro.ultimosTresMeses, ahora),
        (DateTime(2026, 10), DateTime(2027)),
      );
      expect(rangoPeriodoInicioPro(PeriodoInicioPro.todo, ahora), (null, null));
      expect(nombrePeriodoInicioPro(PeriodoInicioPro.esteMes), 'Este mes');
    });
  });
}
