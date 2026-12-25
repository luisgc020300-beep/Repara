import 'package:flutter_test/flutter_test.dart';
import 'package:repara_ui/referencia_trabajo.dart';

void main() {
  test('T- y los 4 últimos caracteres del id, en mayúsculas', () {
    expect(referenciaTrabajo('aBcD12x7k3f'), 'T-7K3F');
    expect(referenciaTrabajo('ab'), 'T-AB');
    expect(referenciaTrabajo(''), 'T-');
  });
}
