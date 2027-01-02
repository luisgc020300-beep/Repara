// packages/repara_ui/test/presupuestos_section_test.dart
//
// Mejoras de presentación y conceptos reutilizables (ampliación REPARA Pro,
// Fase 3, noviembre 2026): la fecha y las observaciones del presupuesto,
// antes guardadas pero nunca mostradas, ahora se ven; y el editor ofrece
// los conceptos frecuentes guardados para insertarlos de un toque.
import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/conceptos_frecuentes_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart'
    show Documento, OrigenDocumento, TipoDocumento;
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/registro.dart' show RolEnTrabajo;
import 'package:repara_ui/adjunto_ia.dart';
import 'package:repara_ui/presupuestos_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    PresupuestoService.debugFirestoreOverride = null;
    DocumentoService.debugFirestoreOverride = null;
  });

  testWidgets('muestra la fecha y las observaciones del presupuesto', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    await db
        .collection('casas')
        .doc('c1')
        .collection('elementos')
        .doc('e1')
        .collection('registros')
        .doc('r1')
        .collection('presupuestos')
        .doc('p1')
        .set({
          'numero': 1,
          'version': 1,
          'estado': 'enviado',
          'lineas': [
            {
              'descripcion': 'Revisión',
              'cantidad': 1,
              'precioUnitario': 50,
              'ivaPorcentaje': 21,
            },
          ],
          'subtotal': 50,
          'iva': 10.5,
          'total': 60.5,
          'notas': 'Incluye repuestos de primera calidad.',
          'fechaCreacion': Timestamp.fromDate(DateTime(2026, 11, 3)),
        });
    PresupuestoService.debugFirestoreOverride = db;
    DocumentoService.debugFirestoreOverride = db;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: const PresupuestosSection(
              casaId: 'c1',
              elementoId: 'e1',
              registroId: 'r1',
              rol: RolEnTrabajo.propietario,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Observaciones'), findsOneWidget);
    expect(find.text('Incluye repuestos de primera calidad.'), findsOneWidget);
    expect(find.textContaining('nov'), findsOneWidget);
  });

  Widget tarjeta(Presupuesto p, RolEnTrabajo rol, {bool cerrado = false}) =>
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: PresupuestoCard(
              casaId: 'c1',
              elementoId: 'e1',
              registroId: 'r1',
              presupuesto: p,
              rol: rol,
              registroCerrado: cerrado,
            ),
          ),
        ),
      );

  const enviado = Presupuesto(
    id: 'p1',
    numero: 1,
    version: 1,
    estado: EstadoPresupuesto.enviado,
    lineas: [],
    subtotal: 100,
    iva: 21,
    total: 121,
  );

  testWidgets('MB-06: aceptar o rechazar un presupuesto pide confirmación', (
    tester,
  ) async {
    DocumentoService.debugFirestoreOverride = FakeFirebaseFirestore();
    await tester.pumpWidget(tarjeta(enviado, RolEnTrabajo.propietario));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Aceptar'));
    await tester.pumpAndSettle();
    expect(find.text('¿Aceptar el presupuesto de 121,00 €?'), findsOneWidget);
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rechazar'));
    await tester.pumpAndSettle();
    expect(find.text('¿Rechazar el presupuesto de 121,00 €?'), findsOneWidget);
  });

  testWidgets('B-02: con el trabajo cerrado no se ofrece responder', (
    tester,
  ) async {
    DocumentoService.debugFirestoreOverride = FakeFirebaseFirestore();
    await tester.pumpWidget(
      tarjeta(enviado, RolEnTrabajo.propietario, cerrado: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('Aceptar'), findsNothing);
    expect(find.text('Rechazar'), findsNothing);
  });

  testWidgets('D-04: un borrador de Pro se puede corregir', (tester) async {
    DocumentoService.debugFirestoreOverride = FakeFirebaseFirestore();
    const borrador = Presupuesto(
      id: 'p1',
      numero: 1,
      version: 1,
      estado: EstadoPresupuesto.borrador,
      lineas: [],
      subtotal: 100,
      iva: 21,
      total: 121,
    );
    await tester.pumpWidget(tarjeta(borrador, RolEnTrabajo.profesional));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('presupuesto-corregir-borrador')),
      findsOneWidget,
    );
  });

  testWidgets(
    'el editor ofrece los conceptos frecuentes guardados y los inserta al tocarlos',
    (tester) async {
      final db = FakeFirebaseFirestore();
      PresupuestoService.debugFirestoreOverride = db;
      DocumentoService.debugFirestoreOverride = db;
      await ConceptosFrecuentesService.guardar(
        const ConceptoFrecuente(
          nombre: 'Desplazamiento',
          precioUnitario: 25,
          ivaPorcentaje: 21,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: const PresupuestosSection(
                casaId: 'c1',
                elementoId: 'e1',
                registroId: 'r1',
                rol: RolEnTrabajo.profesional,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Crear presupuesto'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(InputChip, 'Desplazamiento'), findsOneWidget);

      await tester.tap(find.widgetWithText(InputChip, 'Desplazamiento'));
      await tester.pumpAndSettle();

      // Insertar el concepto añade una línea nueva rellenada -- la
      // descripción de esa línea ahora contiene el nombre del concepto.
      expect(find.text('Desplazamiento'), findsWidgets);
    },
  );

  group('parsearPrecioLinea', () {
    test('acepta coma, punto, símbolo de euro y miles', () {
      expect(parsearPrecioLinea('180'), 180);
      expect(parsearPrecioLinea('180,50'), 180.5);
      expect(parsearPrecioLinea('180.50 €'), 180.5);
      expect(parsearPrecioLinea('1.234,50'), 1234.5);
    });

    // BUG CONOCIDO (informe QA 2027-01-01, B-03): hoy devuelve 1.2.
    test('punto como separador de miles sin decimales: 1.200 son 1200', () {
      expect(parsearPrecioLinea('1.200'), 1200);
      expect(parsearPrecioLinea('12.500 €'), 12500);
    });

    test('vacío, texto o negativo no valen (ya no se guardan como 0 €)', () {
      expect(parsearPrecioLinea(''), isNull);
      expect(parsearPrecioLinea('   '), isNull);
      expect(parsearPrecioLinea('abc'), isNull);
      expect(parsearPrecioLinea('-5'), isNull);
    });

    test('un 0 escrito a propósito sí vale', () {
      expect(parsearPrecioLinea('0'), 0);
    });
  });

  group('erroresLineaPresupuesto (B-03: nada se sustituye en silencio)', () {
    test('una línea bien escrita no da errores', () {
      final e = erroresLineaPresupuesto(
        cantidad: '1.000',
        precio: '1.200,50',
        iva: '10 %',
      );
      expect(e.cantidad, isNull);
      expect(e.precio, isNull);
      expect(e.iva, isNull);
    });

    test('cantidad vacía, «dos» o 0 dan error (antes se guardaba 1)', () {
      for (final c in ['', 'dos', '0']) {
        expect(
          erroresLineaPresupuesto(cantidad: c, precio: '10', iva: '21').cantidad,
          isNotNull,
          reason: '«$c»',
        );
      }
    });

    test('IVA que no se entiende da error (antes «10%» pasaba a 21)', () {
      expect(
        erroresLineaPresupuesto(cantidad: '1', precio: '10', iva: 'diez').iva,
        isNotNull,
      );
      expect(
        erroresLineaPresupuesto(cantidad: '1', precio: '10', iva: '10%').iva,
        isNull,
      );
    });

    test('precio vacío o ilegible da error', () {
      expect(
        erroresLineaPresupuesto(cantidad: '1', precio: '', iva: '21').precio,
        'Pon un precio',
      );
      expect(
        erroresLineaPresupuesto(cantidad: '1', precio: '1.20.0', iva: '21').precio,
        isNotNull,
      );
    });
  });

  Future<void> abrirEditor(WidgetTester tester) async {
    PresupuestoService.debugFirestoreOverride = FakeFirebaseFirestore();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: const PresupuestosSection(
              casaId: 'c1',
              elementoId: 'e1',
              registroId: 'r1',
              rol: RolEnTrabajo.profesional,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear presupuesto'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'el editor tiene «Enviar al propietario» como acción principal y el borrador como secundaria',
    (tester) async {
      await abrirEditor(tester);

      expect(
        find.widgetWithText(FilledButton, 'Enviar al propietario'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(OutlinedButton, 'Guardar como borrador'),
        findsOneWidget,
      );
    },
  );

  // «Añadir foto o documento» (CEO, diciembre 2026): sustituye a «Subir PDF
  // del presupuesto». La IA rellena las líneas; nada se envía solo.
  group('Añadir foto o documento', () {
    tearDown(AdjuntoIA.debugReset);

    final pdf = PaginaDocumento(
      archivo: File('/no/existe/presupuesto-banio.pdf'),
      mediaType: 'application/pdf',
      nombre: 'presupuesto-banio.pdf',
    );

    Finder botonAdjunto() =>
        find.byKey(const ValueKey('presupuesto-anadir-adjunto'));

    Future<Completer<SugerenciaIA?>> anadirDocumento(
      WidgetTester tester,
    ) async {
      final respuesta = Completer<SugerenciaIA?>();
      AdjuntoIA.debugElegir = (_) async => [pdf];
      AdjuntoIA.debugClasificar = (_) => respuesta.future;
      await tester.ensureVisible(botonAdjunto());
      await tester.tap(botonAdjunto());
      await tester.pump();
      return respuesta;
    }

    FilledButton botonEnviar(WidgetTester tester) => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Enviar al propietario'),
    );

    testWidgets(
      'el botón está justo encima de «Enviar al propietario» y ya no hay «Subir PDF»',
      (tester) async {
        await abrirEditor(tester);

        expect(botonAdjunto(), findsOneWidget);
        expect(find.text('Añadir foto o documento'), findsOneWidget);
        expect(find.text('Subir PDF del presupuesto'), findsNothing);
        final yAdjunto = tester.getTopLeft(botonAdjunto()).dy;
        final yEnviar = tester
            .getTopLeft(find.widgetWithText(FilledButton, 'Enviar al propietario'))
            .dy;
        final yNotas = tester
            .getTopLeft(find.widgetWithText(TextField, 'Notas (opcional)'))
            .dy;
        expect(yAdjunto, lessThan(yEnviar));
        expect(yAdjunto, greaterThan(yNotas));
      },
    );

    testWidgets(
      'muestra el documento y «Leyendo…»; la IA rellena líneas y notas, editables y sin enviar',
      (tester) async {
        await abrirEditor(tester);
        final respuesta = await anadirDocumento(tester);

        expect(find.text('presupuesto-banio.pdf'), findsOneWidget);
        expect(find.text('Leyendo…'), findsOneWidget);
        // Mientras lee no se puede enviar: las líneas aún pueden cambiar.
        expect(botonEnviar(tester).onPressed, isNull);

        respuesta.complete(
          const SugerenciaIA(
            tipo: TipoDocumento.presupuesto,
            importe: 193.48,
            notas: 'Validez 30 días.',
            lineas: [
              LineaSugerida(
                descripcion: 'Grifo monomando',
                cantidad: 1,
                precioUnitario: 89.9,
                ivaPorcentaje: 21,
              ),
              LineaSugerida(
                descripcion: 'Mano de obra',
                cantidad: 2,
                precioUnitario: 35,
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Leyendo…'), findsNothing);
        expect(find.text('Grifo monomando'), findsOneWidget);
        expect(find.text('Mano de obra'), findsOneWidget);
        expect(find.text('89,9'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
        // IVA ausente en la partida -> 21 % por defecto, editable.
        expect(find.text('21'), findsNWidgets(2));
        expect(find.text('Validez 30 días.'), findsOneWidget);
        expect(find.text('193,48 €'), findsOneWidget);
        expect(find.textContaining('Revísalas antes de enviar'), findsOneWidget);

        // Editable: el profesional corrige una partida antes de enviar.
        await tester.enterText(find.text('Mano de obra'), 'Mano de obra (2 h)');
        expect(find.text('Mano de obra (2 h)'), findsOneWidget);

        // Nada se envía solo: la hoja sigue abierta con el botón activo.
        expect(find.text('Nuevo presupuesto'), findsOneWidget);
        expect(botonEnviar(tester).onPressed, isNotNull);
      },
    );

    testWidgets(
      'sin partidas pero con total: una línea con el título cuyo total cuadra',
      (tester) async {
        await abrirEditor(tester);
        final respuesta = await anadirDocumento(tester);
        respuesta.complete(
          const SugerenciaIA(
            tipo: TipoDocumento.presupuesto,
            titulo: 'Reforma del baño',
            importe: 1038.18,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Reforma del baño'), findsOneWidget);
        expect(find.text('1.038,18 €'), findsOneWidget);
        expect(find.textContaining('no trae partidas'), findsOneWidget);
      },
    );

    testWidgets(
      'si la IA falla, mensaje claro dentro de la hoja y se sigue a mano',
      (tester) async {
        await abrirEditor(tester);
        final respuesta = await anadirDocumento(tester);
        respuesta.completeError(Exception('sin conexión'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Puedes rellenarlo a mano'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        // El documento se queda adjunto y el formulario sigue utilizable.
        expect(find.text('presupuesto-banio.pdf'), findsOneWidget);
        expect(botonEnviar(tester).onPressed, isNotNull);
      },
    );

    testWidgets('quitar el documento mientras lee ignora la respuesta', (
      tester,
    ) async {
      await abrirEditor(tester);
      final respuesta = await anadirDocumento(tester);
      await tester.tap(find.byTooltip('Quitar documento'));
      await tester.pump();
      respuesta.complete(
        const SugerenciaIA(
          tipo: TipoDocumento.presupuesto,
          titulo: 'No debería aparecer',
          importe: 100,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('presupuesto-banio.pdf'), findsNothing);
      expect(find.text('No debería aparecer'), findsNothing);
    });
  });

  testWidgets(
    'una línea con descripción y sin precio no se envía: error en el campo',
    (tester) async {
      await abrirEditor(tester);

      await tester.enterText(
        find.widgetWithText(TextField, 'Descripción'),
        'Mano de obra',
      );
      final enviar = find.widgetWithText(FilledButton, 'Enviar al propietario');
      await tester.ensureVisible(enviar);
      await tester.tap(enviar);
      await tester.pumpAndSettle();

      // Si hubiera llamado a la Cloud Function, sin Firebase inicializado
      // habría saltado el error genérico de guardar.
      expect(find.text('Pon un precio'), findsOneWidget);
      expect(find.text('No se pudo guardar el presupuesto.'), findsNothing);
      expect(find.text('Nuevo presupuesto'), findsOneWidget);
    },
  );

  // Prueba del CEO (2026-12-05): el aviso salía como SnackBar detrás de la
  // hoja y parecía que «Enviar» no hacía nada.
  testWidgets(
    'enviar sin ninguna línea descrita avisa en el campo, dentro de la hoja',
    (tester) async {
      await abrirEditor(tester);

      final enviar = find.widgetWithText(FilledButton, 'Enviar al propietario');
      await tester.ensureVisible(enviar);
      await tester.tap(enviar);
      await tester.pumpAndSettle();

      expect(
        find.text('Añade al menos una línea con descripción.'),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Nuevo presupuesto'), findsOneWidget);
    },
  );

  // Vista previa del adjunto en la tarjeta del presupuesto (prueba del
  // padre del CEO, diciembre 2026).
  test('documentosDelPresupuesto: el del editor por id y el subido desde Documentos por las notas', () {
    const p = Presupuesto(
      id: 'p1',
      numero: 1,
      version: 1,
      estado: EstadoPresupuesto.enviado,
      lineas: [],
      subtotal: 100,
      iva: 21,
      total: 121,
      notas: 'Detalle completo en el documento adjunto «obra.pdf» (pestaña Documentos).',
    );
    Documento doc(String id, OrigenDocumento origen, {String? origenId, String nombre = 'x.jpg', TipoDocumento tipo = TipoDocumento.presupuesto}) =>
        Documento(id: id, url: 'https://x/$id', nombreArchivo: nombre, tipo: tipo, origen: origen, origenId: origenId);
    final docs = [
      doc('a', OrigenDocumento.presupuesto, origenId: 'p1'),
      doc('b', OrigenDocumento.presupuesto, origenId: 'otro'),
      doc('c', OrigenDocumento.manual, nombre: 'obra.pdf'),
      doc('d', OrigenDocumento.manual, nombre: 'obra.pdf', tipo: TipoDocumento.factura),
      doc('e', OrigenDocumento.cambio, origenId: 'p1'),
    ];
    expect(documentosDelPresupuesto(p, docs).map((d) => d.id), ['a', 'c']);
  });
}
