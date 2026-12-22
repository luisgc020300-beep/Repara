// Portada de la ficha: una foto, o «Antes» ↔ «Después» deslizando.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_ui/ficha_trabajo/ficha_trabajo_widgets.dart';

Widget _app(FotosCabecera f) => MaterialApp(
  theme: buildReparaLightTheme(),
  home: Scaffold(
    body: SizedBox(
      height: 280,
      child: PortadaTrabajo(fotos: f, colorFondo: Colors.blue),
    ),
  ),
);

void main() {
  setUp(() {
    PortadaTrabajo.debugImagen = (url) =>
        ColoredBox(key: ValueKey('img-$url'), color: Colors.grey);
  });
  tearDown(() => PortadaTrabajo.debugImagen = null);

  testWidgets('una sola foto: se ve sin etiqueta ni puntos', (tester) async {
    await tester.pumpWidget(_app(const FotosCabecera(despues: 'd')));
    expect(find.byKey(const ValueKey('img-d')), findsOneWidget);
    expect(find.byKey(const ValueKey('ficha-portada-etiqueta')), findsNothing);
  });

  testWidgets('dos fotos: «Antes» y, al deslizar, «Después»', (tester) async {
    await tester.pumpWidget(_app(const FotosCabecera(antes: 'a', despues: 'd')));
    expect(find.text('Antes'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('ficha-portada-paginas')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Después'), findsOneWidget);
    expect(find.text('Antes'), findsNothing);
  });
}
