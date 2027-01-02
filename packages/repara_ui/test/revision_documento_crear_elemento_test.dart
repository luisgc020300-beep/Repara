// Documentos de la casa: escanear un documento que acaba creando un
// elemento o un evento ya no se guarda en la revisión (CEO, 2027-01-02):
// «Continuar» lleva al formulario de siempre de ese elemento o evento, con
// lo revisado aquí. Lo que solo se archiva sigue guardándose aquí.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_ui/documento_adjunto.dart';
import 'package:repara_ui/nueva_habitacion_dialog.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';

/// Formulario falso: enseña lo que le llega.
class _FormularioFalso extends StatelessWidget {
  const _FormularioFalso(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Scaffold(body: Text(texto));
}

DocumentoAdjunto? _recibido;

Future<void> _abrir(
  WidgetTester tester, {
  SugerenciaIA? sugerencia,
  bool conFormularios = true,
  String? habitacionIdInicial,
}) async {
  _recibido = null;
  tester.view.physicalSize = const Size(800 * 3, 3000 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: RevisionDocumentoScreen(
        casaId: 'c1',
        paginas: [
          PaginaDocumento(
            archivo: File('no-existe.pdf'),
            mediaType: 'application/pdf',
            nombre: 'ticket.pdf',
          ),
        ],
        sugerencia: sugerencia,
        elementos: const [(id: 'e1', nombre: 'Caldera')],
        habitacionIdInicial: habitacionIdInicial,
        construirFormularioElemento: conFormularios
            ? (documento, habitacionId) {
                _recibido = documento;
                return _FormularioFalso('elemento en $habitacionId');
              }
            : null,
        construirFormularioEvento: conFormularios
            ? (documento, elemento) {
                _recibido = documento;
                return _FormularioFalso('evento de ${elemento.nombre}');
              }
            : null,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('la IA propone un aparato que no está: «Continuar» abre el formulario del elemento', (
    tester,
  ) async {
    await _abrir(
      tester,
      habitacionIdInicial: 'h1',
      sugerencia: const SugerenciaIA(
        tipo: TipoDocumento.factura,
        importe: 49.9,
        elementoNuevo: ElementoNuevoSugerido(nombre: 'Altavoz', marca: 'Sony'),
      ),
    );
    expect(find.byKey(const ValueKey('revision-crear-elemento')), findsOneWidget);
    expect(find.textContaining('«Altavoz Sony»'), findsOneWidget);
    // Ni nombre ni habitación aquí: se completan en el formulario.
    expect(find.byKey(const ValueKey('revision-nombre-elemento')), findsNothing);
    // La pregunta de si está pagada se hace en el formulario.
    expect(find.byKey(const ValueKey('documento-ya-pagada')), findsNothing);

    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(find.text('elemento en h1'), findsOneWidget);
    expect(find.byType(RevisionDocumentoScreen), findsNothing);
    expect(_recibido!.sugerencia!.importe, 49.9);
    expect(_recibido!.nombreElementoSugerido, 'Altavoz');
    // Ya revisado en esta pantalla: sin «Revísalo» en el formulario.
    expect(_recibido!.revisar, isFalse);
    expect(_recibido!.creadoPorIA, isTrue);
  });

  testWidgets('«+ Crear elemento nuevo» siempre está en el desplegable; «No crear» vuelve', (
    tester,
  ) async {
    await _abrir(tester);
    expect(find.byKey(const ValueKey('revision-crear-elemento')), findsNothing);
    expect(find.text('Guardar en el historial'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('revision-elemento')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ Crear elemento nuevo').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('revision-crear-elemento')), findsOneWidget);
    expect(find.text('Continuar'), findsOneWidget);
    await tester.tap(find.text('No crear, elegir uno que ya existe'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('revision-elemento')), findsOneWidget);
    expect(find.text('Guardar en el historial'), findsOneWidget);
  });

  testWidgets('documento de un elemento que ya existe: «Continuar» abre el formulario del evento', (
    tester,
  ) async {
    await _abrir(
      tester,
      sugerencia: const SugerenciaIA(
        tipo: TipoDocumento.factura,
        elementoSugerido: 'Caldera',
        numeroReferencia: 'F-9',
      ),
    );
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(find.text('evento de Caldera'), findsOneWidget);
    expect(_recibido!.tipoRegistro, TipoRegistro.reparacion);
    expect(_recibido!.tituloEventoSugerido, 'Factura · F-9');
  });

  testWidgets('sin formularios (Pro) no se ofrece crear elementos y se guarda aquí', (
    tester,
  ) async {
    await _abrir(tester, conFormularios: false);
    await tester.tap(find.byKey(const ValueKey('revision-elemento')));
    await tester.pumpAndSettle();
    expect(find.text('+ Crear elemento nuevo'), findsNothing);
  });

  test('validarNombreHabitacion', () {
    expect(validarNombreHabitacion('  ', const []), isNotNull);
    expect(validarNombreHabitacion('a' * 41, const []), isNotNull);
    expect(validarNombreHabitacion('COCINA', const ['Cocina']), isNotNull);
    expect(validarNombreHabitacion(' Gimnasio ', const ['Cocina']), isNull);
  });

  test('mensajes de error de la IA', () {
    expect(mensajeErrorIA(StateError('x')), textoIASinConexion);
  });
}
