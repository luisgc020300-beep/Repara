// Garantías de documentos del propietario (CEO, 2026-12-23).
import 'package:cloud_firestore/cloud_firestore.dart' hide Type;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_hogar/services/elemento_service.dart';
import 'package:repara_hogar/widgets/garantia_documento.dart';

Registro _registro({DateTime? garantiaHasta}) => Registro(
  id: 'r1',
  elementoNombre: 'Caldera',
  tipo: TipoRegistro.compra,
  esConProfesional: false,
  titulo: 'Caldera nueva',
  estado: EstadoRegistro.terminado,
  fecha: DateTime(2026, 12, 1),
  garantiaHasta: garantiaHasta,
);

Documento _garantia(DateTime hasta) => Documento(
  id: 'd1',
  url: '',
  nombreArchivo: 'garantia.pdf',
  tipo: TipoDocumento.garantia,
  proveedor: 'Ferretería Sol',
  fechaVencimiento: hasta,
  registroId: 'r1',
  elementoId: 'e1',
);

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  tearDown(() => ElementoService.debugFirestoreOverride = null);

  test('la garantía del trabajo es la que llega más lejos', () {
    final g = garantiaVigenteDeTrabajo(
      _registro(garantiaHasta: DateTime(2027, 6, 1)),
      [_garantia(DateTime(2028, 3, 12))],
    )!;
    expect(g.hasta, DateTime(2028, 3, 12));
    expect(g.origen, contains('Ferretería Sol'));
    expect(garantiaVigenteDeTrabajo(_registro(), const []), isNull);
  });

  test('solo mejora la del elemento si es posterior', () {
    expect(garantiaMejoraLaDelElemento(DateTime(2028), null), isTrue);
    expect(garantiaMejoraLaDelElemento(DateTime(2028), DateTime(2027)), isTrue);
    expect(garantiaMejoraLaDelElemento(DateTime(2026), DateTime(2027)), isFalse);
  });

  test('historial del elemento: de la más lejana a la más antigua, sin repetir', () {
    final h = historialGarantiasElemento(
      [_registro(garantiaHasta: DateTime(2027, 6, 1))],
      [_garantia(DateTime(2028, 3, 12)), _garantia(DateTime(2028, 3, 12))],
    );
    expect(h.map((g) => g.hasta), [DateTime(2028, 3, 12), DateTime(2027, 6, 1)]);
  });

  testWidgets('pregunta antes de actualizar la garantía del elemento', (
    tester,
  ) async {
    final db = FakeFirebaseFirestore();
    final ref = db.collection('casas').doc('c1').collection('elementos').doc('e1');
    await ref.set({
      'nombre': 'Caldera',
      'garantiaHasta': Timestamp.fromDate(DateTime(2027, 1, 1)),
    });
    ElementoService.debugFirestoreOverride = db;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => ofrecerActualizarGarantiaElemento(
                context,
                casaId: 'c1',
                elementoId: 'e1',
                registro: _registro(),
                documentoId: 'd1',
                documento: _garantia(DateTime(2028, 3, 12)),
              ),
              child: const Text('guardar'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('guardar'));
    await tester.pumpAndSettle();

    expect(find.text('¿Actualizar la garantía de Caldera?'), findsOneWidget);
    expect(find.textContaining('Antes: hasta 1 enero 2027'), findsOneWidget);
    expect(find.textContaining('Ahora: hasta 12 marzo 2028'), findsOneWidget);
    // Sin confirmar no se toca nada.
    expect(
      ((await ref.get()).data()!['garantiaHasta'] as Timestamp).toDate(),
      DateTime(2027, 1, 1),
    );
    await tester.tap(find.text('Actualizar'));
    await tester.pumpAndSettle();

    final datos = (await ref.get()).data()!;
    expect((datos['garantiaHasta'] as Timestamp).toDate(), DateTime(2028, 3, 12));
    expect((datos['garantiaDeclaradaPor'] as Map)['registroId'], 'r1');
    expect((datos['garantiaDeclaradaPor'] as Map)['documentoId'], 'd1');
  });
}
