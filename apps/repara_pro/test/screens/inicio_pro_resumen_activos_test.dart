// apps/repara_pro/test/screens/inicio_pro_resumen_activos_test.dart
//
// Inicio de Pro (prueba del padre del CEO, diciembre 2026): total
// presupuestado (presupuesto + cambios), cobrado y diferencia, SOLO de los
// trabajos activos.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cita.dart';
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

    test('este mes: las tres cifras cuadran sobre los trabajos del mes', () {
      final r = ResumenActividadPro.de(
        trabajos,
        PeriodoInicioPro.esteMes,
        ahora,
      );
      // Sin el archivado: 1250 + 300 + 9999 y 500 + 100 + 9999.
      expect(r.presupuestado, 11549);
      expect(r.cobrado, 10599);
      expect(r.pendiente, r.presupuestado - r.cobrado);
    });

    test('mes anterior: ningún trabajo del periodo, todo a cero', () {
      final r = ResumenActividadPro.de(
        trabajos,
        PeriodoInicioPro.mesAnterior,
        ahora,
      );
      expect(r.presupuestado, 0);
      expect(r.cobrado, 0);
      expect(r.pendiente, 0);
    });

    test('el pendiente nunca es negativo', () {
      final r = ResumenActividadPro.de(
        [_t('demas', EstadoRegistro.terminado, 100, [150])],
        PeriodoInicioPro.todo,
        ahora,
      );
      expect(r.pendiente, 0);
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

  group('Subtítulos vivos de los botones', () {
    final ahora = DateTime(2026, 12, 15, 10);
    Cita cita(String id, DateTime fecha, {bool completada = false}) => Cita(
      id: id,
      titulo: 'Visita',
      fecha: fecha,
      todoElDia: false,
      completada: completada,
    );

    test('Citas', () {
      expect(subtituloCitasInicioPro(const [], ahora), 'Sin citas hoy');
      expect(
        subtituloCitasInicioPro([
          cita('a', DateTime(2026, 12, 15, 9)),
          cita('b', DateTime(2026, 12, 15, 16, 30)),
          cita('c', DateTime(2026, 12, 15, 12)),
          cita('d', DateTime(2026, 12, 15, 11), completada: true),
          cita('e', DateTime(2026, 12, 16, 9)),
        ], ahora),
        'Hoy: 3 · próxima 12:00',
      );
      expect(
        subtituloCitasInicioPro([cita('a', DateTime(2026, 12, 15, 9))], ahora),
        'Hoy: 1',
      );
    });

    test('Pagos, Presupuestos y Documentos', () {
      expect(
        subtituloPagosInicioPro([
          _t('cobro', EstadoRegistro.pendientePago, 300, [100]),
        ]),
        '200,00 € pendiente',
      );
      expect(
        subtituloPagosInicioPro([
          _t('pagado', EstadoRegistro.terminado, 300, [300]),
        ]),
        'Todo cobrado',
      );
      expect(subtituloPresupuestosInicioPro(const []), 'Ninguno esperando');
      expect(subtituloDocumentosInicioPro(1), '1 documento');
      expect(subtituloDocumentosInicioPro(4), '4 documentos');
    });
  });
}
