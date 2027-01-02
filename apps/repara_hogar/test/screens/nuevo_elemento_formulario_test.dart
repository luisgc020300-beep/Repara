// Un solo formulario de elemento (CEO, 2027-01-02): el mismo para crear a
// mano, editar y crear escaneando. Al escanear llega relleno por la IA, con
// el documento adjunto arriba, «Revísalo» en lo que rellenó la IA hasta que
// se toca y los datos de la factura en «Datos del documento», plegada.
//
// No se pulsa «Guardar» con documento: el guardado sube archivos a Storage
// y lee FirebaseAuth, que no tienen dobles en este repositorio (ver
// nuevo_registro_screen_repetir_test.dart).
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_hogar/models/casa.dart';
import 'package:repara_hogar/models/elemento.dart';
import 'package:repara_hogar/screens/nuevo_elemento_screen.dart';
import 'package:repara_hogar/screens/nuevo_registro_screen.dart';
import 'package:repara_hogar/services/contacto_service.dart';
import 'package:repara_hogar/services/elemento_service.dart';
import 'package:repara_hogar/services/habitacion_service.dart';
import 'package:repara_ui/documento_adjunto.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';

const _casa = Casa(
  id: 'c1',
  nombre: 'Mi casa',
  ownerUid: 'u1',
  members: ['u1'],
  memberProfiles: {},
);

final _pagina = PaginaDocumento(
  archivo: File('no-existe.pdf'),
  mediaType: 'application/pdf',
  nombre: 'ticket-altavoz.pdf',
);

DocumentoAdjunto _escaneado({
  SugerenciaIA? sugerencia,
  List<ElementoResumen> elementos = const [],
}) => DocumentoAdjunto(
  paginas: [_pagina],
  sugerencia: sugerencia,
  elementos: elementos,
);

const _factura = SugerenciaIA(
  tipo: TipoDocumento.factura,
  proveedor: 'Tienda Sonido SL',
  importe: 49.9,
  nifCif: 'B11111111',
  numeroReferencia: 'T-77',
  elementoNuevo: ElementoNuevoSugerido(
    nombre: 'Altavoz',
    marca: 'Sony',
    modelo: 'SRS-XB13',
  ),
);

Future<FakeFirebaseFirestore> _abrir(
  WidgetTester tester, {
  Elemento? existente,
  DocumentoAdjunto? documento,
}) async {
  final db = FakeFirebaseFirestore();
  ElementoService.debugFirestoreOverride = db;
  HabitacionService.debugFirestoreOverride = db;
  ContactoService.debugFirestoreOverride = db;
  addTearDown(() {
    ElementoService.debugFirestoreOverride = null;
    HabitacionService.debugFirestoreOverride = null;
    ContactoService.debugFirestoreOverride = null;
  });
  tester.view.physicalSize = const Size(800 * 3, 3200 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: NuevoElementoScreen(
        casa: _casa,
        existente: existente,
        documento: documento,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

String _texto(WidgetTester tester, String etiqueta) =>
    tester.widget<TextField>(find.widgetWithText(TextField, etiqueta)).controller!.text;

void main() {
  testWidgets('a mano: vacío, sin documento ni «Revísalo»', (tester) async {
    await _abrir(tester);
    expect(find.text('Nuevo elemento'), findsOneWidget);
    expect(find.text('Documento adjunto'), findsNothing);
    expect(find.text('Datos del documento'), findsNothing);
    expect(find.text(InsigniaRevisalo.texto), findsNothing);
    expect(find.text('Guardar elemento'), findsOneWidget);
    expect(find.text('Sugerir con IA'), findsOneWidget);
  });

  testWidgets('editar: el mismo formulario, relleno', (tester) async {
    await _abrir(
      tester,
      existente: Elemento(
        id: 'e1',
        nombre: 'Caldera',
        marca: 'Vaillant',
        coste: 1200,
        fechaInstalacion: DateTime(2024, 5, 3),
        intervaloMantenimientoMeses: 12,
      ),
    );
    expect(find.text('Editar elemento'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Caldera'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Vaillant'), findsOneWidget);
    expect(find.widgetWithText(TextField, '1200'), findsOneWidget);
    expect(find.text('3/5/2024'), findsOneWidget);
    expect(find.text(InsigniaRevisalo.texto), findsNothing);
    expect(find.text('Guardar cambios'), findsOneWidget);
  });

  testWidgets('escaneando: relleno por la IA, con el documento adjunto y «Revísalo»', (
    tester,
  ) async {
    await _abrir(
      tester,
      documento: _escaneado(
        sugerencia: SugerenciaIA(
          tipo: _factura.tipo,
          proveedor: _factura.proveedor,
          importe: _factura.importe,
          nifCif: _factura.nifCif,
          numeroReferencia: _factura.numeroReferencia,
          elementoNuevo: _factura.elementoNuevo,
          fecha: DateTime(2026, 12, 20),
          garantiaMeses: 36,
        ),
      ),
    );
    expect(find.text('Nuevo elemento'), findsOneWidget);
    expect(find.byKey(const ValueKey('documento-adjunto')), findsOneWidget);
    expect(find.text('ticket-altavoz.pdf'), findsOneWidget);

    expect(find.widgetWithText(TextField, 'Altavoz'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Sony'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'SRS-XB13'), findsOneWidget);
    expect(find.widgetWithText(TextField, '49,90'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Tienda Sonido SL'), findsOneWidget);
    // Fecha de compra -> instalación; garantía = fecha + 36 meses.
    expect(find.text('20/12/2026'), findsOneWidget);
    expect(find.text('20/12/2029'), findsOneWidget);
    // Nombre, marca, modelo, coste, profesional, 2 fechas y la sección.
    expect(find.text(InsigniaRevisalo.texto), findsNWidgets(8));

    // Tocar un campo quita su insignia.
    await tester.tap(find.byKey(const ValueKey('elemento-nombre')));
    await tester.pump();
    expect(find.text(InsigniaRevisalo.texto), findsNWidgets(7));

    // Factura con importe: «¿Ya está pagada?», sí por defecto.
    final pagada = find.byKey(const ValueKey('elemento-ya-pagada'));
    expect(pagada, findsOneWidget);
    expect(tester.widget<SwitchListTile>(pagada).value, isTrue);

    // «Datos del documento»: plegada al final, con lo de la factura.
    expect(find.text('Datos del documento'), findsOneWidget);
    expect(find.text('NIF/CIF (opcional)'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('datos-documento-cabecera')));
    await tester.pumpAndSettle();
    expect(_texto(tester, 'NIF/CIF (opcional)'), 'B11111111');
    expect(_texto(tester, 'Número de factura/referencia'), 'T-77');
    expect(find.byKey(const ValueKey('elemento-tipo-evento')), findsOneWidget);

    // La revisión periódica y «Sugerir con IA» siguen ahí.
    expect(find.text('Sugerir con IA'), findsOneWidget);
    expect(find.text('Guardar elemento'), findsOneWidget);
  });

  testWidgets('escaneando sin aparato en el documento: aviso y nombre vacío', (
    tester,
  ) async {
    await _abrir(
      tester,
      documento: _escaneado(
        sugerencia: const SugerenciaIA(tipo: TipoDocumento.garantia),
      ),
    );
    expect(find.text(textoSinAparatoEnDocumento), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('elemento-nombre')))
          .controller!
          .text,
      isEmpty,
    );
    // Una garantía no pregunta si está pagada.
    expect(find.byKey(const ValueKey('elemento-ya-pagada')), findsNothing);
  });

  testWidgets('escaneando un documento de un elemento que ya está: se ofrece añadirlo como evento', (
    tester,
  ) async {
    await _abrir(
      tester,
      documento: _escaneado(
        sugerencia: const SugerenciaIA(
          tipo: TipoDocumento.factura,
          elementoSugerido: 'Caldera',
        ),
        elementos: const [(id: 'e1', nombre: 'Caldera')],
      ),
    );
    expect(find.byKey(const ValueKey('elemento-ya-existe')), findsOneWidget);
    await tester.tap(find.text('Añadir a Caldera'));
    await tester.pumpAndSettle();
    expect(find.byType(NuevoRegistroScreen), findsOneWidget);
    expect(find.byType(NuevoElementoScreen), findsNothing);
    expect(find.text('Documento adjunto'), findsOneWidget);
  });

  testWidgets('la IA falló: el documento sigue adjunto y se rellena a mano', (
    tester,
  ) async {
    await _abrir(tester, documento: _escaneado());
    expect(find.text('Documento adjunto'), findsOneWidget);
    expect(find.text(InsigniaRevisalo.texto), findsNothing);
    expect(find.text(textoSinAparatoEnDocumento), findsNothing);
    expect(find.text('Datos del documento'), findsOneWidget);
  });
}
