// Portada antes/después de un trabajo (CEO, 2026-12-22).
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/registro.dart';

void main() {
  test('lectura tolerante: falta, vacío o mal formado = sin portada', () {
    expect(FotosCabecera.fromMap(null), isNull);
    expect(FotosCabecera.fromMap('x'), isNull);
    expect(FotosCabecera.fromMap({'antes': '', 'despues': 3}), isNull);
    final f = FotosCabecera.fromMap({'despues': 'https://x/d.jpg'})!;
    expect(f.antes, isNull);
    expect(f.urls, ['https://x/d.jpg']);
  });

  test('sin(url): al borrar una foto, la portada deja de apuntarla', () {
    const f = FotosCabecera(antes: 'a', despues: 'd');
    expect(f.sin('a')!.urls, ['d']);
    expect(f.sin('otra')!.urls, ['a', 'd']);
    expect(const FotosCabecera(antes: 'a').sin('a'), isNull);
    expect(f.toMap(), {'antes': 'a', 'despues': 'd'});
  });
}
