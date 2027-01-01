// packages/repara_ui/test/documento_ficha_test.dart
//
// Ficha de un documento del evento en Pro (CEO, 2026-12-10: «que en
// documentos la lista se pueda abrir para ver los documentos y los datos»):
// datos con el importe en formato español, quién lo subió, todas las
// páginas tocables y pasando por el gate, y nada de editar ni borrar.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/documento_ficha.dart';

const _urlPdf =
    'https://firebasestorage.googleapis.com/v0/b/x/o/casas%2Fc1%2Fdocumentos%2FporRegistro%2Fe1%2Fr1%2F1_presupuesto.pdf?alt=media&token=t';
const _urlFoto1 =
    'https://firebasestorage.googleapis.com/v0/b/x/o/casas%2Fc1%2Felementos%2Fe1%2Fregistros%2Fr1%2FcambiosAlcance%2F1_IMG_1.jpg?alt=media&token=t';
const _urlFoto2 =
    'https://firebasestorage.googleapis.com/v0/b/x/o/casas%2Fc1%2Felementos%2Fe1%2Fregistros%2Fr1%2FcambiosAlcance%2F2_IMG_2.jpg?alt=media&token=t';

Documento _documento({
  String url = _urlPdf,
  List<String> adicionales = const [],
  String? createdBy = 'cliente-1',
  double? importe = 320.5,
}) => Documento(
  id: 'd1',
  url: url,
  nombreArchivo: 'presupuesto.pdf',
  tipo: TipoDocumento.presupuesto,
  fecha: DateTime(2026, 12, 3),
  proveedor: 'Fontanería Paco',
  importe: importe,
  descripcionTrabajo: 'Presupuesto: Cambio de grifo',
  observaciones: 'Incluye desplazamiento',
  garantiaTexto: '2 años en mano de obra',
  fechaVencimiento: DateTime(2028, 12, 3),
  archivosAdicionales: adicionales,
  createdBy: createdBy,
);

Future<List<String>> _abrir(
  WidgetTester tester,
  Documento documento, {
  String? miUid = 'pro-1',
  List<AccionDocumento> acciones = const [],
}) async {
  final abiertos = <String>[];
  await tester.binding.setSurfaceSize(const Size(800, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: DocumentoFichaScreen(
        documento: documento,
        subidoPor: textoSubidoPor(documento, miUid: miUid),
        acciones: acciones,
        // El gate de la app real (biometría); aquí registra y no deja
        // abrir, así el test no lanza el visor externo.
        verificarAcceso: (_) async {
          abiertos.add('gate');
          return false;
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return abiertos;
}

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));

  group('helpers', () {
    test('textoSubidoPor: tú, el cliente o nada si no se sabe', () {
      expect(textoSubidoPor(_documento(createdBy: 'pro-1'), miUid: 'pro-1'), textoSubidoPorTi);
      expect(textoSubidoPor(_documento(), miUid: 'pro-1'), textoSubidoPorCliente);
      expect(textoSubidoPor(_documento(createdBy: null), miUid: 'pro-1'), isNull);
      expect(textoSubidoPor(_documento(), miUid: null), isNull);
    });

    test('esUrlPdf mira la extensión del objeto, no el token', () {
      expect(esUrlPdf(_urlPdf), isTrue);
      expect(esUrlPdf(_urlFoto1), isFalse);
    });

    test('archivosDelDocumento: principal primero, sin vacíos', () {
      expect(
        archivosDelDocumento(_documento(adicionales: const [_urlFoto1, ''])),
        [_urlPdf, _urlFoto1],
      );
      expect(archivosDelDocumento(_documento(url: '')), isEmpty);
    });
  });

  testWidgets('muestra los datos: tipo, proveedor, fecha, importe con coma, notas, garantía y quién lo subió', (
    tester,
  ) async {
    await _abrir(tester, _documento());

    expect(find.text('Fontanería Paco'), findsWidgets);
    expect(find.text('Presupuesto'), findsWidgets);
    String dia(DateTime d) => DateFormat('d MMM yyyy', 'es_ES').format(d);
    expect(find.text(dia(DateTime(2026, 12, 3))), findsOneWidget);
    expect(find.text('320,50 €'), findsOneWidget);
    expect(find.text('Presupuesto: Cambio de grifo'), findsOneWidget);
    expect(find.text('Incluye desplazamiento'), findsOneWidget);
    expect(
      find.text('2 años en mano de obra · Hasta el ${dia(DateTime(2028, 12, 3))}'),
      findsOneWidget,
    );
    expect(find.text(textoSubidoPorCliente), findsWidgets);
  });

  testWidgets('lo subido por el propio profesional dice «Subido por ti»', (tester) async {
    await _abrir(tester, _documento(createdBy: 'pro-1'));
    expect(find.text(textoSubidoPorTi), findsWidgets);
    expect(find.text(textoSubidoPorCliente), findsNothing);
  });

  testWidgets('solo lectura: no hay editar, sustituir ni eliminar', (tester) async {
    await _abrir(tester, _documento());
    expect(find.text('Editar datos'), findsNothing);
    expect(find.text('Eliminar documento'), findsNothing);
    expect(find.text('Sustituir archivo'), findsNothing);
    expect(find.text(textoDocumentoSoloLectura), findsOneWidget);
  });

  testWidgets('un solo PDF: «Ver PDF», tocable, ≥ 48 px y pasa por el gate', (tester) async {
    final abiertos = await _abrir(tester, _documento());

    final fila = find.byKey(const ValueKey('documento-archivo-0'));
    expect(find.text('Ver PDF'), findsOneWidget);
    expect(tester.getSize(fila).height, greaterThanOrEqualTo(48));

    await tester.tap(fila);
    await tester.pumpAndSettle();
    expect(abiertos, ['gate']);
  });

  testWidgets('varias fotos: una fila por página, todas tocables', (tester) async {
    final abiertos = await _abrir(
      tester,
      _documento(url: _urlFoto1, adicionales: const [_urlFoto2], importe: null),
    );

    expect(find.text('ARCHIVOS'), findsOneWidget);
    expect(find.text('Foto 1 de 2'), findsOneWidget);
    expect(find.text('Foto 2 de 2'), findsOneWidget);
    // Sin importe (fotos de un cambio): ninguna fila de importe.
    expect(find.text('Importe'), findsNothing);

    await tester.tap(find.text('Foto 2 de 2'));
    await tester.pumpAndSettle();
    expect(abiertos, ['gate']);
  });

  testWidgets('sin archivo: lo dice en vez de una fila que no abre nada', (tester) async {
    await _abrir(tester, _documento(url: ''));
    expect(find.text(textoDocumentoSinArchivo), findsOneWidget);
    expect(find.byKey(const ValueKey('documento-archivo-0')), findsNothing);
  });

  testWidgets('las filas de archivo se anuncian como botón al lector de pantalla', (tester) async {
    final handle = tester.ensureSemantics();
    await _abrir(tester, _documento());
    expect(
      tester.getSemantics(find.byKey(const ValueKey('documento-archivo-0'))),
      containsSemantics(isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  // Hogar (CEO, 2026-12-10): la misma ficha, con las acciones del propietario.
  testWidgets('con acciones (Hogar): se ven, y al tocar se cierra la ficha y se ejecuta', (tester) async {
    final pulsadas = <String>[];
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DocumentoFichaScreen(
                    documento: _documento(),
                    subidoPor: 'Subido por el profesional',
                    acciones: [
                      AccionDocumento(icono: Icons.edit_outlined, titulo: 'Editar datos', alPulsar: () => pulsadas.add('editar')),
                      AccionDocumento(
                        icono: Icons.delete_outline,
                        titulo: 'Eliminar documento',
                        destructiva: true,
                        alPulsar: () => pulsadas.add('eliminar'),
                      ),
                    ],
                  ),
                ),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.text('Subido por el profesional'), findsWidgets);
    expect(find.text('Editar datos'), findsOneWidget);
    expect(find.text('Eliminar documento'), findsOneWidget);
    expect(find.text(textoDocumentoSoloLectura), findsNothing);
    // Todas las páginas también en Hogar.
    expect(find.text('Ver PDF'), findsOneWidget);

    await tester.tap(find.text('Editar datos'));
    await tester.pumpAndSettle();
    expect(pulsadas, ['editar']);
    expect(find.byType(DocumentoFichaScreen), findsNothing);
  });

  // CEO, 2026-12-11: el justificante enseña el dinero del pago (leído del
  // propio pago; el Documento nunca guarda ese importe) y un título legible.
  group('justificante de pago', () {
    const tecnico = 'image_picker_33828362-A9E3-4F6B-9C51-1D2E3F4A5B6C.jpg';

    Documento justificante({String? origenId = 'pg1'}) => Documento(
      id: 'dj',
      url: _urlFoto1,
      nombreArchivo: tecnico,
      tipo: TipoDocumento.justificante,
      fecha: DateTime(2026, 12, 9),
      descripcionTrabajo: 'Pago: Señal',
      elementoId: 'e1',
      registroId: 'r1',
      createdBy: 'owner-1',
      origen: OrigenDocumento.pago,
      origenId: origenId,
    );

    late List<Object> registrados;

    setUp(() {
      registrados = [];
      AppError.debugRegistrar = (e, _) => registrados.add(e);
    });

    tearDown(() {
      AppError.debugRegistrar = null;
      PagoService.debugFirestoreOverride = null;
    });

    Future<void> sembrarPago() async {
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
            'metodo': 'bizum',
            'concepto': 'Señal',
            'comprobante': _urlFoto1,
            'createdBy': 'owner-1',
          });
      PagoService.debugFirestoreOverride = db;
    }

    Future<void> abrir(WidgetTester tester, Documento d, {String? casaId = 'c1'}) async {
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: DocumentoFichaScreen(documento: d, casaId: casaId),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('enseña importe, método y concepto del pago, y un título legible', (tester) async {
      await sembrarPago();
      await abrir(tester, justificante());

      expect(find.text('Justificante · Señal'), findsOneWidget);
      expect(find.textContaining('image_picker'), findsNothing);
      expect(find.text('Importe del pago'), findsOneWidget);
      expect(find.text('2.400,00 €'), findsOneWidget);
      expect(find.text('Bizum'), findsOneWidget);
      expect(find.text('Concepto'), findsOneWidget);
      // El Documento no lleva importe propio: no hay fila «Importe».
      expect(find.text('Importe'), findsNothing);
      expect(registrados, isEmpty);
    });

    testWidgets('si el pago ya no existe: sin fila de pago y sin error', (tester) async {
      PagoService.debugFirestoreOverride = FakeFirebaseFirestore();
      await abrir(tester, justificante());

      expect(find.text('Importe del pago'), findsNothing);
      expect(find.text('Justificante · Señal'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(registrados, isEmpty);
    });

    testWidgets('si no se puede leer: sin fila, sin error en pantalla y queda registrado', (tester) async {
      // Sin override: en el test no hay Firebase y la lectura falla de verdad.
      await abrir(tester, justificante());

      expect(find.text('Importe del pago'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(registrados, hasLength(1));
    });

    testWidgets('sin casaId o sin origenId no intenta leer nada', (tester) async {
      await abrir(tester, justificante(), casaId: null);
      expect(find.text('Importe del pago'), findsNothing);
      await abrir(tester, justificante(origenId: null));
      expect(find.text('Importe del pago'), findsNothing);
      expect(registrados, isEmpty);
    });
  });

  group('documentoSubidoPorMi (Pro solo elimina lo suyo)', () {
    Documento doc(String? autor) => Documento(
      id: 'd1',
      url: '',
      nombreArchivo: 'f.pdf',
      tipo: TipoDocumento.otro,
      createdBy: autor,
    );

    test('lo subió él: sí', () {
      expect(documentoSubidoPorMi(doc('pro-1'), 'pro-1'), isTrue);
    });

    test('del propietario, sin autor o sin sesión: no', () {
      expect(documentoSubidoPorMi(doc('dueno'), 'pro-1'), isFalse);
      expect(documentoSubidoPorMi(doc(null), 'pro-1'), isFalse);
      expect(documentoSubidoPorMi(doc('pro-1'), null), isFalse);
      expect(documentoSubidoPorMi(doc('pro-1'), ''), isFalse);
    });
  });
}
