// test/screens/vincular_hogar_sheet_test.dart
//
// Prueba del CEO (2026-12-05): «Vincular con REPARA Hogar» genera el código
// nada más abrirse, sin pedir antes el correo del cliente; el correo queda
// como opción para quien ya usa Repara.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_pro/models/trabajo_profesional.dart';
import 'package:repara_pro/screens/trabajo_profesional_sheet.dart';
import 'package:repara_pro/services/trabajo_profesional_service.dart';

const _trabajo = TrabajoProfesional(
  id: 'trabajo-1',
  clienteId: 'cliente-1',
  clienteNombre: 'Pedri',
  titulo: 'Reparación tele',
  tipo: TipoRegistro.reparacion,
  estado: EstadoTrabajoProfesional.abierto,
);

Future<void> _abrir(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: const Scaffold(body: VincularHogarSheet(trabajo: _trabajo)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final llamadas = <String?>[];

  setUp(llamadas.clear);
  tearDown(() => TrabajoProfesionalService.debugInvitarAHogarOverride = null);

  testWidgets('genera el código al abrir, sin pedir el correo', (
    tester,
  ) async {
    TrabajoProfesionalService.debugInvitarAHogarOverride =
        ({required trabajoProfesionalId, emailCliente}) async {
          llamadas.add(emailCliente);
          return const ResultadoInvitacionHogar(
            esDirecta: false,
            codigo: 'AB12CD',
          );
        };
    await _abrir(tester);

    expect(llamadas, [null]);
    expect(find.text('AB12CD'), findsOneWidget);
    expect(find.text('Compartir por WhatsApp u otra app'), findsOneWidget);
    expect(
      find.text(
        'Si tu cliente ya usa Repara, pon su correo y le llega directamente.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('el correo es opcional: vacío avisa en la propia hoja', (
    tester,
  ) async {
    TrabajoProfesionalService.debugInvitarAHogarOverride =
        ({required trabajoProfesionalId, emailCliente}) async {
          llamadas.add(emailCliente);
          return const ResultadoInvitacionHogar(
            esDirecta: false,
            codigo: 'AB12CD',
          );
        };
    await _abrir(tester);

    await tester.tap(find.text('Enviar a su cuenta'));
    await tester.pumpAndSettle();
    expect(find.text('Escribe el correo de tu cliente.'), findsOneWidget);
    expect(llamadas, [null], reason: 'no debe llamar a la función');
  });

  testWidgets('con un correo con cuenta, la invitación va directa', (
    tester,
  ) async {
    TrabajoProfesionalService.debugInvitarAHogarOverride =
        ({required trabajoProfesionalId, emailCliente}) async {
          llamadas.add(emailCliente);
          return emailCliente == null
              ? const ResultadoInvitacionHogar(
                  esDirecta: false,
                  codigo: 'AB12CD',
                )
              : const ResultadoInvitacionHogar(esDirecta: true);
        };
    await _abrir(tester);

    await tester.enterText(find.byType(TextField), 'pedri@correo.es');
    await tester.tap(find.text('Enviar a su cuenta'));
    await tester.pumpAndSettle();

    expect(llamadas, [null, 'pedri@correo.es']);
    expect(
      find.text(
        'Invitación enviada a pedri@correo.es. Le llegará en su app de Repara.',
      ),
      findsOneWidget,
    );
    expect(find.text('AB12CD'), findsNothing);
  });

  testWidgets('si falla al generar, avisa dentro de la hoja y deja reintentar', (
    tester,
  ) async {
    var intentos = 0;
    TrabajoProfesionalService.debugInvitarAHogarOverride =
        ({required trabajoProfesionalId, emailCliente}) async {
          intentos++;
          if (intentos == 1) throw Exception('sin red');
          return const ResultadoInvitacionHogar(
            esDirecta: false,
            codigo: 'ZX98YW',
          );
        };
    await _abrir(tester);

    expect(
      find.text(
        'No se pudo generar el código. Revisa tu conexión e inténtalo de nuevo.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('ZX98YW'), findsOneWidget);
  });
}
