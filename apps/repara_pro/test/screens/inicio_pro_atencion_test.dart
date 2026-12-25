// «Necesita tu atención» de Inicio Pro (CEO, 2026-12-24): cada trabajo con
// su motivo concreto, según el estado derivado de la ficha, y «+N más».
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/profesional.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_pro/screens/inicio_pro_tab.dart';
import 'package:repara_pro/screens/trabajo_pro_agregado.dart';

final _ahora = DateTime(2026, 12, 15, 10);

Presupuesto _presupuesto(EstadoPresupuesto e) => Presupuesto(
  id: 'p-${e.name}',
  numero: 1,
  version: 1,
  estado: e,
  lineas: const [],
  subtotal: 500,
  iva: 0,
  total: 500,
);

TrabajoProAgregado _t({
  String id = 'r1',
  EstadoRegistro estado = EstadoRegistro.nuevo,
  double? acordado,
  List<double> pagos = const [],
  List<Presupuesto> presupuestos = const [],
  List<CambioAlcance> cambios = const [],
}) => TrabajoProAgregado(
  ref: RegistroProRef(
    casaId: 'c1',
    elementoId: 'e1',
    elementoNombre: 'Caldera',
    registroId: id,
    registroTitulo: 'Trabajo $id',
    casaNombre: 'Casa Norte',
  ),
  registro: Registro(
    id: id,
    elementoNombre: 'Caldera',
    tipo: TipoRegistro.reparacion,
    esConProfesional: true,
    titulo: 'Trabajo $id',
    estado: estado,
    fecha: DateTime(2026, 12, 1),
    presupuesto: acordado,
    profesionalUid: 'pro-1',
  ),
  pagos: [
    for (var i = 0; i < pagos.length; i++)
      Pago(id: '$id-$i', fecha: DateTime(2026, 12, 2), importe: pagos[i]),
  ],
  presupuestos: presupuestos,
  cambiosAlcance: cambios,
);

Cita _cita(DateTime fecha, EstadoCita estado, {String registroId = 'r1'}) =>
    Cita(
      id: 'cita-${fecha.day}',
      titulo: 'Visita',
      fecha: fecha,
      todoElDia: false,
      registroId: registroId,
      casaId: 'c1',
      elementoId: 'e1',
      estado: estado,
    );

List<String> _textos(TrabajoProAgregado t, [List<Cita> citas = const []]) =>
    motivosAtencionPro(t, citas, _ahora).map((m) => m.texto).toList();

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));

  test('aceptado, sin pagos ni cita: pon fecha para empezar', () {
    final t = _t(
      acordado: 500,
      presupuestos: [_presupuesto(EstadoPresupuesto.aceptado)],
    );
    expect(_textos(t), ['Aceptado · pon fecha para empezar']);
  });

  test('un trabajo con pagos nunca dice «sin empezar»: te deben el resto', () {
    final t = _t(
      acordado: 500,
      pagos: [200],
      presupuestos: [_presupuesto(EstadoPresupuesto.aceptado)],
    );
    expect(_textos(t), ['Te deben 300,00 €']);
  });

  test('con una cita por delante sin confirmar, eso primero', () {
    final t = _t(
      acordado: 500,
      presupuestos: [_presupuesto(EstadoPresupuesto.aceptado)],
    );
    final citas = [
      _cita(DateTime(2026, 12, 20, 9), EstadoCita.pendienteConfirmacion),
    ];
    final textos = _textos(t, citas);
    expect(textos, hasLength(1));
    // «Cita del 20 dic sin confirmar» (la abreviatura del mes depende de
    // los datos de intl).
    expect(textos.single, startsWith('Cita del 20 '));
    expect(textos.single, endsWith(' sin confirmar'));
    // Ya con cita (confirmada) no hace falta poner fecha.
    expect(
      _textos(t, [_cita(DateTime(2026, 12, 20, 9), EstadoCita.confirmada)]),
      isEmpty,
    );
  });

  test('cambio enviado, terminado sin confirmar y terminado con saldo', () {
    final cambio = CambioAlcance(
      id: 'ca1',
      titulo: 'Más tubería',
      estado: EstadoCambioAlcance.pendiente,
      importeAdicional: 50,
    );
    expect(
      _textos(
        _t(
          estado: EstadoRegistro.enCurso,
          acordado: 500,
          pagos: [100],
          presupuestos: [_presupuesto(EstadoPresupuesto.aceptado)],
          cambios: [cambio],
        ),
      ),
      ['Esperando que el cliente acepte el cambio', 'Te deben 400,00 €'],
    );
    expect(
      _textos(_t(estado: EstadoRegistro.pendienteConfirmacion, acordado: 500)),
      ['Esperando que el cliente confirme el final'],
    );
    expect(
      _textos(
        _t(estado: EstadoRegistro.pendientePago, acordado: 500, pagos: [100]),
      ),
      ['Te deben 400,00 €'],
    );
    expect(
      _textos(_t(estado: EstadoRegistro.terminado, acordado: 500, pagos: [500])),
      isEmpty,
    );
  });

  test('varios motivos: el más urgente y «+N más»', () {
    final motivos = [
      const MotivoAtencionPro(TipoMotivoAtencionPro.cambioEnviado, 'Uno'),
      const MotivoAtencionPro(TipoMotivoAtencionPro.teDeben, 'Dos'),
    ];
    expect(
      subtituloAtencionPro('Casa Norte', motivos),
      'Casa Norte · Uno · +1 más',
    );
    expect(subtituloAtencionPro('', motivos.take(1).toList()), 'Uno');
  });
}
