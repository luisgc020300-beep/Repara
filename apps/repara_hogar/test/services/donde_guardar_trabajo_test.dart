// «¿Dónde lo guardo?»: propuesta local, sin IA (CEO, 2026-12-30).
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_hogar/models/elemento.dart';
import 'package:repara_hogar/models/habitacion.dart';
import 'package:repara_hogar/services/donde_guardar_trabajo.dart';

const _cocina = Habitacion(id: 'h-cocina', nombre: 'Cocina', orden: 0);
const _bano = Habitacion(id: 'h-bano', nombre: 'Baño principal', orden: 1);
const _salon = Habitacion(id: 'h-salon', nombre: 'Salón', orden: 2);

void main() {
  test('normaliza tildes, mayúsculas y signos', () {
    expect(normalizarParaComparar('¡Reparación del BAÑO!'), 'reparacion del bano');
  });

  test('propone el elemento que ya existe aunque cambien tildes y plural', () {
    const fregadero = Elemento(
      id: 'e-freg',
      nombre: 'Fregadero',
      habitacionId: 'h-cocina',
    );
    const grifos = Elemento(id: 'e-grifo', nombre: 'Grifos del baño');
    final p = proponerDondeGuardar(
      titulo: 'Reparación fuga del FREGADERO',
      elementos: const [grifos, fregadero],
      habitaciones: const [_cocina, _bano],
    );
    expect(p, isA<PropuestaElementoExistente>());
    p as PropuestaElementoExistente;
    expect(p.elemento.id, 'e-freg');
    expect(p.habitacion?.nombre, 'Cocina');

    final porPlural = elementoQueEncaja(
      'Cambiar grifo',
      null,
      const [fregadero, grifos],
    );
    expect(porPlural?.id, 'e-grifo');
  });

  test('el título pesa más que la descripción', () {
    const tele = Elemento(id: 'e-tele', nombre: 'Tele');
    const sofa = Elemento(id: 'e-sofa', nombre: 'Sofá');
    final e = elementoQueEncaja(
      'Arreglo del sofá',
      'Se movió la tele al mover el sofa',
      const [tele, sofa],
    );
    expect(e?.id, 'e-sofa');
  });

  test('sin coincidencias propone crear el objeto en su habitación', () {
    final p = proponerDondeGuardar(
      titulo: 'Reparación fuga del fregadero',
      elementos: const [Elemento(id: 'e1', nombre: 'Caldera')],
      habitaciones: const [_salon, _cocina],
    );
    expect(p, isA<PropuestaElementoNuevo>());
    p as PropuestaElementoNuevo;
    expect(p.nombre, 'Fregadero');
    expect(p.habitacion?.id, 'h-cocina');
  });

  test('adivina el baño aunque se llame «Baño principal»', () {
    expect(
      habitacionProbable('Cambio de mampara', null, const [_cocina, _bano]),
      _bano,
    );
  });

  test('si la habitación adivinada no existe, no se preselecciona ninguna', () {
    final p = proponerDondeGuardar(
      titulo: 'Instalación de toldo',
      elementos: const [],
      habitaciones: const [_cocina, _bano],
    );
    p as PropuestaElementoNuevo;
    expect(p.nombre, 'Toldo');
    expect(p.habitacion, isNull);
  });

  test('objeto desconocido: el título sin la acción del principio', () {
    final p = proponerDondeGuardar(
      titulo: 'Revisión de la persiana eléctrica',
      elementos: const [],
      habitaciones: const [_salon],
    );
    p as PropuestaElementoNuevo;
    expect(p.nombre, 'Persiana eléctrica');
    expect(p.habitacion, isNull);
  });
}
