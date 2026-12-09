// test/documento_service_test.dart
//
// Integración de Contactos en el escaneo documental (CEO, noviembre 2026):
// SugerenciaIA.fromMap debe leer el nuevo campo proveedorSugerido igual que
// ya lee elementoSugerido -- misma forma, mismo criterio (null si falta o
// si la IA no encontró ninguna coincidencia razonable).
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/documento_service.dart';

void main() {
  group('SugerenciaIA.fromMap', () {
    test('lee proveedorSugerido cuando la IA propone un contacto', () {
      final sugerencia = SugerenciaIA.fromMap({
        'tipo': 'factura',
        'proveedor': 'Fontaneria Lopez S.L.',
        'proveedorSugerido': 'Fontanería López',
      });

      expect(sugerencia.proveedor, 'Fontaneria Lopez S.L.');
      expect(sugerencia.proveedorSugerido, 'Fontanería López');
    });

    test('proveedorSugerido queda en null si la IA no lo incluye', () {
      final sugerencia = SugerenciaIA.fromMap({
        'tipo': 'factura',
        'proveedor': 'Alguien sin contacto guardado',
      });

      expect(sugerencia.proveedorSugerido, isNull);
      expect(sugerencia.proveedor, 'Alguien sin contacto guardado');
    });

    test('proveedorSugerido explícitamente null se lee como null', () {
      final sugerencia = SugerenciaIA.fromMap({
        'tipo': 'factura',
        'proveedor': 'Alguien sin contacto guardado',
        'proveedorSugerido': null,
      });

      expect(sugerencia.proveedorSugerido, isNull);
    });

    test('proveedor y proveedorSugerido son independientes -- el texto libre nunca se pierde', () {
      final sugerencia = SugerenciaIA.fromMap({
        'tipo': 'factura',
        'proveedor': 'Texto exacto leído del documento',
        'proveedorSugerido': null,
      });

      expect(sugerencia.proveedor, 'Texto exacto leído del documento');
      expect(sugerencia.proveedorSugerido, isNull);
    });
  });

  group('streamDocumentos con elemento + registro (consulta de Pro)', () {
    tearDown(() => DocumentoService.debugFirestoreOverride = null);

    test('filtra por los dos y ordena en cliente, más recientes primero', () async {
      final db = FakeFirebaseFirestore();
      DocumentoService.debugFirestoreOverride = db;
      final col = db.collection('casas').doc('c1').collection('documentos');
      Map<String, dynamic> d(String nombre, String rid, int dia) => {
            'url': 'u',
            'nombreArchivo': nombre,
            'tipo': 'factura',
            'elementoId': 'e1',
            'registroId': rid,
            'createdAt': Timestamp.fromDate(DateTime(2026, 12, dia)),
          };
      await col.add(d('viejo.pdf', 'r1', 1));
      await col.add(d('nuevo.pdf', 'r1', 9));
      await col.add(d('otro-registro.pdf', 'r2', 5));

      final docs = await DocumentoService.streamDocumentos('c1', elementoId: 'e1', registroId: 'r1').first;
      expect(docs.map((x) => x.nombreArchivo).toList(), ['nuevo.pdf', 'viejo.pdf']);
    });
  });

  group('posibleDuplicado', () {
    tearDown(() => DocumentoService.debugFirestoreOverride = null);

    test('detecta mismo proveedor, importe y fecha', () async {
      final db = FakeFirebaseFirestore();
      DocumentoService.debugFirestoreOverride = db;
      await db.collection('casas').doc('c1').collection('documentos').add({
        'url': 'u', 'nombreArchivo': 'f.pdf', 'tipo': 'factura', 'proveedor': 'Metalis',
        'importe': 859.10, 'fecha': Timestamp.fromDate(DateTime(2026, 10, 30)),
        'elementoId': 'e1', 'registroId': 'r1',
      });
      final dup = await DocumentoService.posibleDuplicado('c1',
          proveedor: 'Metalis', importe: 859.10, fecha: DateTime(2026, 10, 30), elementoId: 'e1', registroId: 'r1');
      expect(dup, isTrue);
    });
  });
}
