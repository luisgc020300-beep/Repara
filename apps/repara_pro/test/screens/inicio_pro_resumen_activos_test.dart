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
}
