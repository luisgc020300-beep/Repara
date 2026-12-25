// Aviso de cliente duplicado (CEO, 2026-12-23).
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_pro/models/cliente_profesional.dart';
import 'package:repara_pro/screens/cliente_profesional_sheet.dart';

void main() {
  const ana = ClienteProfesional(
    id: 'k1',
    nombre: 'Ana',
    telefono: '+34 600 11 22 33',
    email: 'Ana@Correo.es',
  );

  test('mismo correo sin distinguir mayúsculas', () {
    final d = buscarClienteDuplicado(
      [ana],
      email: 'ana@correo.es',
      telefono: '',
    )!;
    expect(d.cliente.id, 'k1');
    expect(d.porCorreo, isTrue);
  });

  test('mismo teléfono con o sin prefijo y espacios', () {
    final d = buscarClienteDuplicado([ana], email: '', telefono: '600112233')!;
    expect(d.porCorreo, isFalse);
    expect(normalizarTelefono('0034 600-11-22-33'), '600112233');
  });

  test('al editar no se cuenta a sí mismo; distinto no avisa', () {
    expect(
      buscarClienteDuplicado(
        [ana],
        email: 'ana@correo.es',
        telefono: '',
        excluirId: 'k1',
      ),
      isNull,
    );
    expect(
      buscarClienteDuplicado([ana], email: 'otro@x.es', telefono: '699'),
      isNull,
    );
  });
}
