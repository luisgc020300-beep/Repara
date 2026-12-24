// Filtros Cliente (por personas, con sus viviendas) y Trabajo encadenados
// de Pagos, Presupuestos y Documentos de Pro (CEO, 2026-12-24).
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/profesional.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_pro/models/trabajo_profesional.dart';
import 'package:repara_pro/screens/filtros_trabajo_pro.dart';
import 'package:repara_pro/screens/trabajo_pro_agregado.dart';

RegistroProRef _ref(String id, String casaId, String casa) => RegistroProRef(
  casaId: casaId,
  elementoId: 'e-$id',
  elementoNombre: 'Elemento',
  registroId: id,
  registroTitulo: 'Trabajo $id',
  casaNombre: casa,
);

TrabajoProAgregado _t(String id, String casaId, String casa) =>
    TrabajoProAgregado(ref: _ref(id, casaId, casa));

TrabajoProfesional _privado(String id, String cliente, RegistroProRef v) =>
    TrabajoProfesional(
      id: id,
      clienteId: 'cli-$cliente',
      clienteNombre: cliente,
      titulo: 'Privado $id',
      tipo: TipoRegistro.reparacion,
      estado: EstadoTrabajoProfesional.enCurso,
      vinculo: v,
    );

void main() {
  // Ana tiene dos viviendas (piso y chalet); la casa de Luis no tiene
  // trabajo privado vinculado: «Sin nombre de cliente».
  final piso = _t('r1', 'c1', 'Piso Centro');
  final chalet = _t('r2', 'c2', 'Chalet');
  final piso2 = _t('r3', 'c1', 'Piso Centro');
  final otra = _t('r4', 'c9', 'Casa Luis');
  final trabajos = [piso, chalet, piso2, otra];
  final nombres = nombresClientePorRegistro([
    _privado('p1', 'Ana López', piso.ref),
    _privado('p2', 'Ana López', chalet.ref),
    _privado('p3', 'Ana López', piso2.ref),
  ]);

  test('el nombre del cliente sale del trabajo privado que lo vinculó', () {
    expect(nombres, {'r1': 'Ana López', 'r2': 'Ana López', 'r3': 'Ana López'});
  });

  test('opciones: personas con sus viviendas debajo, sin nombre al final', () {
    final o = opcionesClientePro(trabajos, nombres: nombres);
    expect(o.map((x) => x.texto).toList(), [
      'Todos los clientes',
      'Ana López',
      'Chalet',
      'Piso Centro',
      textoSinNombreCliente,
      'Casa Luis',
    ]);
    expect(o[1].detalle, '2 viviendas');
    expect(o[2].sangrado, isTrue);
    expect(o[1].sangrado, isFalse);
  });

  test('persona = todas sus viviendas; vivienda = solo esa', () {
    final persona = clavePersonaPro(piso, nombres);
    final vivienda = claveViviendaPro(piso, nombres);
    expect(
      trabajos.where((t) => clienteAceptaPro(persona, t, nombres)),
      [piso, chalet, piso2],
    );
    expect(
      trabajos.where((t) => clienteAceptaPro(vivienda, t, nombres)),
      [piso, piso2],
    );
    expect(etiquetaClientePro(persona, trabajos, nombres), 'Ana López');
    expect(
      etiquetaClientePro(vivienda, trabajos, nombres),
      'Piso Centro · Ana López',
    );
    expect(
      etiquetaClientePro(claveViviendaPro(otra, nombres), trabajos, nombres),
      'Casa Luis',
    );
  });

  test('con un cliente elegido, Trabajo solo ofrece sus trabajos', () {
    final o = opcionesTrabajoPro(
      trabajos,
      cliente: claveViviendaPro(chalet, nombres),
      nombres: nombres,
    );
    expect(o.map((x) => x.valor), [null, 'r2']);
    expect(opcionesTrabajoPro(trabajos).length, 5);
  });

  test('cambiar de cliente limpia un trabajo que no es suyo', () {
    expect(
      trabajoTrasElegirClientePro(
        cliente: clavePersonaPro(otra, nombres),
        trabajoId: 'r1',
        trabajos: trabajos,
        nombres: nombres,
      ),
      isNull,
    );
    expect(
      trabajoTrasElegirClientePro(
        cliente: clavePersonaPro(piso, nombres),
        trabajoId: 'r2',
        trabajos: trabajos,
        nombres: nombres,
      ),
      'r2',
    );
    expect(
      trabajoTrasElegirClientePro(
        cliente: null,
        trabajoId: 'r2',
        trabajos: trabajos,
        nombres: nombres,
      ),
      'r2',
    );
  });

  test('elegir primero un trabajo rellena el cliente con el suyo', () {
    expect(
      clienteTrasElegirTrabajoPro(
        cliente: null,
        trabajoId: 'r4',
        trabajos: trabajos,
        nombres: nombres,
      ),
      clavePersonaPro(otra, nombres),
    );
    // Si ya había una vivienda suya elegida, se respeta.
    final vivienda = claveViviendaPro(piso, nombres);
    expect(
      clienteTrasElegirTrabajoPro(
        cliente: vivienda,
        trabajoId: 'r3',
        trabajos: trabajos,
        nombres: nombres,
      ),
      vivienda,
    );
  });
}
