// CEO 2027-01-01 (MB-10): el propietario quita miembros; quien no lo es
// puede salir de la casa.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_hogar/models/casa.dart';
import 'package:repara_hogar/screens/gestionar_vivienda_screen.dart';

const _casa = Casa(
  id: 'c1',
  nombre: 'Casa del pueblo',
  ownerUid: 'dueno',
  members: ['dueno', 'ana'],
  memberProfiles: {
    'dueno': MiembroCasa(displayName: 'Luis'),
    'ana': MiembroCasa(displayName: 'Ana'),
  },
);

Future<List<String>> _montar(WidgetTester tester, {required String miUid}) async {
  final llamadas = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: SeccionMiembrosCasa(
            casa: _casa,
            miUid: miUid,
            onQuitar: (uid, nombre) => llamadas.add('quitar:$uid:$nombre'),
            onSalir: () => llamadas.add('salir'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return llamadas;
}

void main() {
  testWidgets('el propietario ve «Quitar de la casa» en los demás, no en sí mismo', (
    tester,
  ) async {
    final llamadas = await _montar(tester, miUid: 'dueno');
    expect(find.byKey(const ValueKey('miembro-quitar-ana')), findsOneWidget);
    expect(find.byKey(const ValueKey('miembro-quitar-dueno')), findsNothing);
    expect(find.text('Salir de esta casa'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('miembro-quitar-ana')));
    expect(llamadas, ['quitar:ana:Ana']);
  });

  testWidgets('un miembro que no es el propietario ve «Salir de esta casa»', (
    tester,
  ) async {
    final llamadas = await _montar(tester, miUid: 'ana');
    expect(find.text('Quitar de la casa'), findsNothing);
    expect(find.text('Salir de esta casa'), findsOneWidget);

    await tester.tap(find.text('Salir de esta casa'));
    expect(llamadas, ['salir']);
  });

  test('la pregunta de quitar nombra al miembro', () {
    expect(preguntaQuitarMiembro('Ana'), '¿Quitar a Ana de la casa?');
  });
}
