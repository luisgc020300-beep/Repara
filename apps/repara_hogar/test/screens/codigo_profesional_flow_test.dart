// «Código de un profesional» desde Hogar (CEO, 2026-12-23).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_hogar/models/casa.dart';
import 'package:repara_hogar/models/invitacion_hogar.dart';
import 'package:repara_hogar/screens/codigo_profesional_flow.dart';

InvitacionHogar _inv(String id, String titulo, DateTime creada) =>
    InvitacionHogar(
      id: id,
      titulo: titulo,
      propietarioUid: 'yo',
      profesionalUid: 'pro-1',
      profesionalNombre: 'Paco',
      estado: EstadoInvitacionHogar.pendiente,
      createdAt: creada,
    );

void main() {
  tearDown(() {
    debugCanjearCodigoProfesional = null;
    debugPendientesHogar = null;
    debugAceptarEnElemento = null;
  });

  test('la invitación del canje es la más reciente con ese título', () {
    final inv = invitacionDelCanje(
      [
        _inv('vieja', 'Pérgola', DateTime(2026, 12, 1)),
        _inv('nueva', 'Pérgola', DateTime(2026, 12, 20)),
        _inv('otra', 'Baño', DateTime(2026, 12, 22)),
      ],
      titulo: 'Pérgola',
      profesionalNombre: 'Paco',
    );
    expect(inv?.id, 'nueva');
  });

  testWidgets(
    'desde un elemento: pide el código, pregunta y acepta en ese elemento',
    (tester) async {
      String? aceptadaEn;
      debugCanjearCodigoProfesional = (codigo) async {
        expect(codigo, 'AB12CD');
        return (titulo: 'Pérgola', profesionalNombre: 'Paco');
      };
      debugPendientesHogar = () async => [
        _inv('i1', 'Pérgola', DateTime(2026, 12, 20)),
      ];
      debugAceptarEnElemento = (invitacionId, elementoId) async {
        aceptadaEn = '$invitacionId@$elementoId';
        return null; // sin navegar a la ficha en el test
      };
      const casa = Casa(
        id: 'c1',
        nombre: 'Mi casa',
        ownerUid: 'yo',
        members: ['yo'],
        memberProfiles: {},
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => anadirTrabajoConCodigo(
                  context,
                  casa: casa,
                  elementoId: 'e1',
                  elementoNombre: 'Jardín',
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ab12cd');
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();

      expect(find.text('Paco te invita a «Pérgola»'), findsOneWidget);
      expect(find.text('¿Lo guardamos en Jardín?'), findsOneWidget);
      await tester.tap(find.text('Guardar aquí'));
      await tester.pumpAndSettle();
      expect(aceptadaEn, 'i1@e1');
    },
  );
}
