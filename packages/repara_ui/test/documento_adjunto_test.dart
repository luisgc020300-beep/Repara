// Un formulario para cada cosa (CEO, 2027-01-02): lo común a los formularios
// de elemento y de evento cuando llevan un documento escaneado -- qué
// propone la IA, la insignia «Revísalo», la cabecera «Documento adjunto» y
// la sección plegada «Datos del documento», que se adapta al tipo.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_ui/documento_adjunto.dart';

final _pdf = PaginaDocumento(
  archivo: File('no-existe.pdf'),
  mediaType: 'application/pdf',
  nombre: 'factura.pdf',
);

DocumentoAdjunto _adjunto(SugerenciaIA? sugerencia, {bool revisar = true}) =>
    DocumentoAdjunto(
      paginas: [_pdf],
      sugerencia: sugerencia,
      elementos: const [(id: 'e1', nombre: 'Caldera')],
      contactos: const [(id: 'c1', nombre: 'Fontanería López', especialidad: null)],
      marcarRevisar: revisar,
    );

Future<void> _seccion(WidgetTester tester, DatosDocumentoForm datos) async {
  tester.view.physicalSize = const Size(800 * 3, 2400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => ListView(
            children: [
              SeccionDatosDocumento(
                datos: datos,
                onChanged: () => setState(() {}),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('DocumentoAdjunto: lo que propone la IA', () {
    test('elemento nuevo: su nombre, sin marca ni modelo (van en sus campos)', () {
      final d = _adjunto(
        const SugerenciaIA(
          tipo: TipoDocumento.factura,
          elementoNuevo: ElementoNuevoSugerido(
            nombre: 'Altavoz',
            marca: 'Sony',
            modelo: 'XB13',
          ),
        ),
      );
      expect(d.nombreElementoSugerido, 'Altavoz');
      expect(d.elementoExistenteSugerido, isNull);
    });

    test('un elemento que ya está en la casa se reconoce, sin proponer crearlo', () {
      final d = _adjunto(
        const SugerenciaIA(tipo: TipoDocumento.factura, elementoSugerido: 'caldera'),
      );
      expect(d.elementoExistenteSugerido?.id, 'e1');
      expect(d.nombreElementoSugerido, isNull);
    });

    test('el emisor: el contacto reconocido o el texto leído', () {
      expect(
        _adjunto(
          const SugerenciaIA(
            tipo: TipoDocumento.factura,
            proveedor: 'FONTANERIA LOPEZ SL',
            proveedorSugerido: 'Fontanería López',
          ),
        ).emisor,
        'Fontanería López',
      );
      expect(
        _adjunto(
          const SugerenciaIA(tipo: TipoDocumento.factura, proveedor: 'Otro SL'),
        ).emisor,
        'Otro SL',
      );
    });

    test('garantía hasta: «Válida hasta» de una garantía o fecha + meses', () {
      expect(
        _adjunto(
          SugerenciaIA(
            tipo: TipoDocumento.garantia,
            fechaVencimiento: DateTime(2029, 5, 1),
          ),
        ).garantiaHastaDeducida,
        DateTime(2029, 5, 1),
      );
      expect(
        _adjunto(
          SugerenciaIA(
            tipo: TipoDocumento.factura,
            fecha: DateTime(2026, 3, 10),
            garantiaMeses: 36,
          ),
        ).garantiaHastaDeducida,
        DateTime(2029, 3, 10),
      );
      // El vencimiento de una factura es el de pago, no la garantía.
      expect(
        _adjunto(
          SugerenciaIA(
            tipo: TipoDocumento.factura,
            fechaVencimiento: DateTime(2026, 4, 1),
          ),
        ).garantiaHastaDeducida,
        isNull,
      );
    });

    test('evento: tipo y título como los proponía la revisión', () {
      final d = _adjunto(
        const SugerenciaIA(tipo: TipoDocumento.factura, numeroReferencia: 'F-7'),
      );
      expect(d.tipoRegistroSugerido, TipoRegistro.reparacion);
      expect(d.tituloEventoSugerido, 'Factura · F-7');
      expect(
        _adjunto(const SugerenciaIA(tipo: TipoDocumento.manual)).tipoRegistroSugerido,
        TipoRegistro.nota,
      );
    });

    test('sin IA (falló) no se marca nada para revisar', () {
      expect(_adjunto(null).revisar, isFalse);
      expect(_adjunto(const SugerenciaIA(tipo: TipoDocumento.otro)).revisar, isTrue);
      expect(
        _adjunto(const SugerenciaIA(tipo: TipoDocumento.otro), revisar: false).revisar,
        isFalse,
      );
    });
  });

  group('«Datos del documento»', () {
    testWidgets('empieza plegada, con «Revísalo», y se despliega al tocarla', (
      tester,
    ) async {
      final datos = DatosDocumentoForm(
        _adjunto(
          const SugerenciaIA(
            tipo: TipoDocumento.factura,
            numeroReferencia: 'F-7',
            nifCif: 'B12345678',
            baseImponible: 100,
            impuestos: 21,
          ),
        ),
      );
      addTearDown(datos.dispose);
      await _seccion(tester, datos);
      expect(find.text('Datos del documento'), findsOneWidget);
      expect(find.text(InsigniaRevisalo.texto), findsOneWidget);
      expect(find.text('NIF/CIF (opcional)'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('datos-documento-cabecera')));
      await tester.pumpAndSettle();
      expect(find.text(InsigniaRevisalo.texto), findsNothing);
      expect(find.widgetWithText(TextField, 'B12345678'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'F-7'), findsOneWidget);
      expect(find.text('Base imponible (€)'), findsOneWidget);
      expect(find.text('Impuestos (€)'), findsOneWidget);
      expect(find.text('Garantía indicada (opcional)'), findsOneWidget);
      expect(find.text('Observaciones'), findsOneWidget);
    });

    testWidgets('un manual solo enseña lo que aplica', (tester) async {
      final datos = DatosDocumentoForm(
        _adjunto(const SugerenciaIA(tipo: TipoDocumento.manual, nifCif: 'B1')),
      )..expandida = true;
      addTearDown(datos.dispose);
      await _seccion(tester, datos);
      expect(find.text('NIF/CIF (opcional)'), findsNothing);
      expect(find.text('Base imponible (€)'), findsNothing);
      expect(find.text('Número de referencia'), findsNothing);
      expect(find.text('Garantía indicada (opcional)'), findsNothing);
      expect(find.text('Observaciones'), findsOneWidget);
    });

    testWidgets('una garantía: referencia, «Válida hasta» y garantía indicada', (
      tester,
    ) async {
      final datos = DatosDocumentoForm(
        _adjunto(const SugerenciaIA(tipo: TipoDocumento.garantia)),
      )..expandida = true;
      addTearDown(datos.dispose);
      await _seccion(tester, datos);
      expect(find.text('Número de referencia'), findsOneWidget);
      expect(find.text('Válida hasta'), findsOneWidget);
      expect(find.text('Garantía indicada (opcional)'), findsOneWidget);
      expect(find.text('NIF/CIF (opcional)'), findsNothing);
    });

    test('una base que no se entiende no deja guardar y despliega la sección', () {
      final datos = DatosDocumentoForm(
        _adjunto(const SugerenciaIA(tipo: TipoDocumento.factura)),
      );
      addTearDown(datos.dispose);
      datos.baseCtrl.text = 'abc';
      expect(datos.validarImportes(), isFalse);
      expect(datos.errorBase, isNotNull);
      expect(datos.expandida, isTrue);
      datos.baseCtrl.text = '100';
      expect(datos.validarImportes(), isTrue);
    });

    test('se guarda en el Documento solo lo que aplica a su tipo', () {
      final datos = DatosDocumentoForm(
        _adjunto(
          const SugerenciaIA(
            tipo: TipoDocumento.factura,
            nifCif: 'B1',
            numeroReferencia: 'F-1',
            baseImponible: 100,
          ),
        ),
      );
      addTearDown(datos.dispose);
      Documento construir() => datos.construir(
        urls: const ['u1', 'u2'],
        paginas: [_pdf],
        fecha: DateTime(2026, 1, 2),
        proveedor: 'López',
        importe: 121,
        descripcion: null,
        elementoId: 'e1',
        registroId: 'r1',
        habitacionId: null,
        creadoPorIA: true,
      );
      final factura = construir();
      expect(factura.url, 'u1');
      expect(factura.archivosAdicionales, ['u2']);
      expect(factura.nifCif, 'B1');
      expect(factura.numeroReferencia, 'F-1');
      expect(factura.baseImponible, 100);
      expect(factura.estadoIA, EstadoIA.confirmado);
      expect(factura.registroId, 'r1');

      datos.tipo = TipoDocumento.manual;
      final manual = construir();
      expect(manual.nifCif, isNull);
      expect(manual.numeroReferencia, isNull);
      expect(manual.baseImponible, isNull);
    });

    test('«¿Ya está pagada?» solo en factura o justificante con importe', () {
      final datos = DatosDocumentoForm(
        _adjunto(const SugerenciaIA(tipo: TipoDocumento.factura)),
      );
      addTearDown(datos.dispose);
      expect(datos.preguntarSiPagada(120), isTrue);
      expect(datos.preguntarSiPagada(null), isFalse);
      datos.tipo = TipoDocumento.garantia;
      expect(datos.preguntarSiPagada(120), isFalse);
    });
  });

  testWidgets('cabecera: «Documento adjunto» con su nombre y «Ver»', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Scaffold(
          body: CabeceraDocumentoAdjunto(
            documento: _adjunto(
              const SugerenciaIA(tipo: TipoDocumento.factura, confianza: 'baja'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Documento adjunto'), findsOneWidget);
    expect(find.text('factura.pdf'), findsOneWidget);
    expect(find.textContaining('no está muy segura'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('documento-adjunto-ver')));
    await tester.pumpAndSettle();
    expect(find.byType(PaginasDocumentoScreen), findsOneWidget);
  });
}
