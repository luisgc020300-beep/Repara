// apps/repara_hogar/test/widgets/documento_abrir_test.dart
//
// Hogar usa la misma ficha de documento que Pro (CEO, 2026-12-10), con
// todas las páginas y, solo aquí, las acciones del propietario (adjuntar o
// sustituir archivo, editar, eliminar).
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_hogar/widgets/documento_abrir.dart';
import 'package:repara_ui/documento_ficha.dart';

const _foto1 =
    'https://firebasestorage.googleapis.com/v0/b/x/o/casas%2Fc1%2Fdocumentos%2FporRegistro%2Fe1%2Fr1%2F1_IMG_1.jpg?alt=media';
const _foto2 =
    'https://firebasestorage.googleapis.com/v0/b/x/o/casas%2Fc1%2Fdocumentos%2FporRegistro%2Fe1%2Fr1%2F2_IMG_2.jpg?alt=media';

Documento _documento({String? createdBy = 'pro-1', String url = _foto1}) => Documento(
  id: 'd1',
  url: url,
  nombreArchivo: 'IMG_1.jpg',
  tipo: TipoDocumento.otro,
  fecha: DateTime(2026, 12, 10),
  descripcionTrabajo: 'Cambio: Válvula',
  archivosAdicionales: url.isEmpty ? const [] : const [_foto2],
  elementoId: 'e1',
  registroId: 'r1',
  createdBy: createdBy,
);

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  tearDown(() {
    DocumentoService.debugFirestoreOverride = null;
    DocumentoService.debugUidOverride = null;
    PagoService.debugFirestoreOverride = null;
  });

  test('textoSubidoPorEnHogar: tú, el profesional, otro de casa o nada', () {
    expect(textoSubidoPorEnHogar(_documento(createdBy: 'yo'), miUid: 'yo'), textoSubidoPorTi);
    expect(
      textoSubidoPorEnHogar(_documento(), miUid: 'yo', profesionalUid: 'pro-1'),
      'Del profesional',
    );
    // Otro miembro de la casa (diseño 2026-12-22).
    expect(
      textoSubidoPorEnHogar(_documento(createdBy: 'otro'), miUid: 'yo', profesionalUid: 'pro-1'),
      'Subido en casa',
    );
    expect(textoSubidoPorEnHogar(_documento(createdBy: null), miUid: 'yo'), isNull);
  });

  test('subtítulo de la lista: autoría y aviso si una factura supera el presupuesto', () {
    const factura = Documento(
      id: 'f',
      url: '',
      nombreArchivo: 'f.pdf',
      tipo: TipoDocumento.factura,
      importe: 2400,
      createdBy: 'yo',
    );
    expect(
      subtituloDocumentoEnHogar(factura, miUid: 'yo', profesionalUid: 'pro-1', presupuesto: 242),
      'Subido por ti\n¿Es de otro gasto? Supera el presupuesto (242,00 €)',
    );
    // Una factura menor no avisa: puede ser un anticipo o material.
    expect(
      subtituloDocumentoEnHogar(factura, miUid: 'yo', presupuesto: 3000),
      'Subido por ti',
    );
  });

  Future<void> abrir(WidgetTester tester, Documento documento) async {
    DocumentoService.debugFirestoreOverride = FakeFirebaseFirestore();
    DocumentoService.debugUidOverride = 'yo';
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => mostrarAccionesDocumento(
                context,
                casaId: 'c1',
                documento: documento,
                profesionalUid: 'pro-1',
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  testWidgets('un documento del profesional se ve, pero no se edita ni se borra desde Hogar', (
    tester,
  ) async {
    await abrir(tester, _documento());

    expect(find.byType(DocumentoFichaScreen), findsOneWidget);
    expect(find.text('Del profesional'), findsWidgets);
    expect(find.text('Cambio: Válvula'), findsOneWidget);
    expect(find.text('Editar datos'), findsNothing);
    expect(find.text('Eliminar documento'), findsNothing);
    expect(find.text('Sustituir archivo'), findsNothing);
  });

  testWidgets('tocar un documento abre la ficha con todas las páginas y las acciones del propietario', (
    tester,
  ) async {
    await abrir(tester, _documento(createdBy: 'yo'));

    expect(find.byType(DocumentoFichaScreen), findsOneWidget);
    expect(find.text('Subido por ti'), findsWidgets);
    expect(find.text('Cambio: Válvula'), findsOneWidget);
    expect(find.text('Foto 1 de 2'), findsOneWidget);
    expect(find.text('Foto 2 de 2'), findsOneWidget);
    expect(find.text('Sustituir archivo'), findsOneWidget);
    expect(find.text('Editar datos'), findsOneWidget);
    expect(find.text('Eliminar documento'), findsOneWidget);
    expect(find.text(textoDocumentoSoloLectura), findsNothing);
  });

  testWidgets('sin archivo: ofrece «Adjuntar PDF o foto» en vez de sustituir', (tester) async {
    await abrir(tester, _documento(createdBy: 'yo', url: ''));

    expect(find.text(textoDocumentoSinArchivo), findsOneWidget);
    expect(find.text('Adjuntar PDF o foto'), findsOneWidget);
    expect(find.text('Sustituir archivo'), findsNothing);
  });

  testWidgets('«Eliminar documento» cierra la ficha y pide confirmación', (tester) async {
    await abrir(tester, _documento(createdBy: 'yo'));

    await tester.tap(find.text('Eliminar documento'));
    await tester.pumpAndSettle();

    expect(find.byType(DocumentoFichaScreen), findsNothing);
    expect(find.text('¿Eliminar este documento?'), findsOneWidget);
  });

  // CEO, 2026-12-11: el justificante, con título legible y el dinero del
  // pago (leído del pago; el Documento no guarda importe, o Hogar lo sumaría
  // dos veces).
  testWidgets('justificante de pago: «Justificante · concepto» y el importe del pago', (tester) async {
    final db = FakeFirebaseFirestore();
    await db
        .collection('casas')
        .doc('c1')
        .collection('elementos')
        .doc('e1')
        .collection('registros')
        .doc('r1')
        .collection('pagos')
        .doc('pg1')
        .set({
          'fecha': Timestamp.fromDate(DateTime(2026, 12, 9)),
          'importe': 2400,
          'metodo': 'efectivo',
          'concepto': 'Señal',
          'createdBy': 'yo',
        });
    PagoService.debugFirestoreOverride = db;
    const doc = Documento(
      id: 'dj',
      url: _foto1,
      nombreArchivo: 'image_picker_33828362-A9E3.jpg',
      tipo: TipoDocumento.justificante,
      descripcionTrabajo: 'Pago: Señal',
      elementoId: 'e1',
      registroId: 'r1',
      createdBy: 'yo',
      origen: OrigenDocumento.pago,
      origenId: 'pg1',
    );
    await abrir(tester, doc);

    expect(find.text('Justificante · Señal'), findsOneWidget);
    expect(find.textContaining('image_picker'), findsNothing);
    expect(find.text('2.400,00 €'), findsOneWidget);
    expect(find.text('Efectivo'), findsOneWidget);
    // Las acciones del propietario siguen ahí.
    expect(find.text('Editar datos'), findsOneWidget);
  });
}
