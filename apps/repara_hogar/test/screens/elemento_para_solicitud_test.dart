// test/screens/elemento_para_solicitud_test.dart
//
// Prueba del CEO (2026-12-05): al aceptar una solicitud, «Crear un elemento
// nuevo» convertía el trabajo en elemento. Ahora pide el nombre del
// elemento (sugerido a partir del título) y su habitación.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_hogar/models/habitacion.dart';
import 'package:repara_hogar/screens/elemento_para_solicitud.dart';

void main() {
  group('sugerirNombreElemento', () {
    test('quita la acción del título', () {
      expect(sugerirNombreElemento('reparación tele'), 'Tele');
      expect(sugerirNombreElemento('Reparación de la caldera'), 'Caldera');
      expect(
        sugerirNombreElemento('revision del aire acondicionado'),
        'Aire acondicionado',
      );
      expect(
        sugerirNombreElemento('Instalación de placas solares'),
        'Placas solares',
      );
    });

    test('no toca lo que no empieza por una acción', () {
      expect(
        sugerirNombreElemento('Caldera no calienta'),
        'Caldera no calienta',
      );
      expect(sugerirNombreElemento('reparación lavadora'), 'Lavadora');
      expect(sugerirNombreElemento('lavadora'), 'Lavadora');
    });

    test('si solo hay acción, se queda el título', () {
      expect(sugerirNombreElemento('Reparación'), 'Reparación');
      expect(sugerirNombreElemento('   '), '');
    });
  });

  Future<NuevoElementoSolicitud?> abrir(
    WidgetTester tester, {
    required List<Habitacion> habitaciones,
    required Future<void> Function() acciones,
  }) async {
    NuevoElementoSolicitud? resultado;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                resultado = await pedirNuevoElementoParaSolicitud(
                  context,
                  tituloTrabajo: 'reparación tele',
                  habitaciones: habitaciones,
                );
              },
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await acciones();
    return resultado;
  }

  testWidgets('propone el nombre y la primera habitación existente', (
    tester,
  ) async {
    final r = await abrir(
      tester,
      habitaciones: const [
        Habitacion(id: 'h1', nombre: 'Salón', orden: 0),
        Habitacion(id: 'h2', nombre: 'Cocina', orden: 1),
      ],
      acciones: () async {
        expect(find.text('Tele'), findsOneWidget);
        await tester.tap(find.text('Crear y aceptar'));
        await tester.pumpAndSettle();
      },
    );
    expect(r?.nombre, 'Tele');
    expect(r?.habitacionId, 'h1');
    expect(r?.habitacionNuevaNombre, isNull);
  });

  testWidgets('sin habitaciones pide una nueva y avisa en el campo si falta', (
    tester,
  ) async {
    final r = await abrir(
      tester,
      habitaciones: const [],
      acciones: () async {
        await tester.tap(find.text('Crear y aceptar'));
        await tester.pumpAndSettle();
        expect(
          find.text('Escribe el nombre de la habitación.'),
          findsOneWidget,
        );
        expect(find.byType(SnackBar), findsNothing);

        await tester.enterText(
          find.widgetWithText(TextField, 'Nombre de la habitación'),
          'Salón',
        );
        await tester.tap(find.text('Crear y aceptar'));
        await tester.pumpAndSettle();
      },
    );
    expect(r?.nombre, 'Tele');
    expect(r?.habitacionId, isNull);
    expect(r?.habitacionNuevaNombre, 'Salón');
  });

  testWidgets('sin nombre de elemento no confirma y avisa en el campo', (
    tester,
  ) async {
    final r = await abrir(
      tester,
      habitaciones: const [Habitacion(id: 'h1', nombre: 'Salón', orden: 0)],
      acciones: () async {
        await tester.enterText(
          find.widgetWithText(TextField, 'Nombre del elemento'),
          '',
        );
        await tester.tap(find.text('Crear y aceptar'));
        await tester.pumpAndSettle();
        expect(find.text('Escribe el nombre del elemento.'), findsOneWidget);
      },
    );
    expect(r, isNull);
  });
}
