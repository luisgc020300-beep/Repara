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

    // «Añadir foto o documento» en Pro (diciembre 2026): partidas, título,
    // descripción y notas, opcionales y retrocompatibles.
    test('sin los campos nuevos (servidor antiguo) quedan en null', () {
      final sugerencia = SugerenciaIA.fromMap({'tipo': 'presupuesto', 'importe': 121});
      expect(sugerencia.lineas, isNull);
      expect(sugerencia.titulo, isNull);
      expect(sugerencia.descripcion, isNull);
      expect(sugerencia.notas, isNull);
      expect(sugerencia.importe, 121);
      expect(sugerencia.garantiaMeses, isNull);
      expect(sugerencia.revisionMeses, isNull);
    });

    // «Terminar trabajo» de Pro (CEO, 2026-12-10).
    test('lee garantiaMeses y revisionMeses; fuera de 1-120 quedan en null', () {
      final s = SugerenciaIA.fromMap({'tipo': 'presupuesto', 'garantiaMeses': 24, 'revisionMeses': 12.0});
      expect(s.garantiaMeses, 24);
      expect(s.revisionMeses, 12);
      final malo = SugerenciaIA.fromMap({'tipo': 'presupuesto', 'garantiaMeses': 0, 'revisionMeses': '12'});
      expect(malo.garantiaMeses, isNull);
      expect(malo.revisionMeses, isNull);
    });

    test('lee las partidas, también con mapas sin tipar (iOS)', () {
      final sugerencia = SugerenciaIA.fromMap({
        'tipo': 'presupuesto',
        'titulo': 'Cambio de grifo',
        'descripcion': 'Sustitución del grifo de la cocina.',
        'notas': 'Validez 30 días.',
        'lineas': <Object?>[
          <Object?, Object?>{'descripcion': 'Grifo', 'cantidad': 1, 'precioUnitario': 89.9, 'ivaPorcentaje': 21},
          <Object?, Object?>{'descripcion': 'Mano de obra', 'cantidad': 2, 'precioUnitario': 35, 'ivaPorcentaje': null},
          <Object?, Object?>{'descripcion': '', 'cantidad': 1, 'precioUnitario': 5},
          'basura',
        ],
      });
      expect(sugerencia.titulo, 'Cambio de grifo');
      expect(sugerencia.notas, 'Validez 30 días.');
      expect(sugerencia.lineas, hasLength(2));
      expect(sugerencia.lineas![0].precioUnitario, 89.9);
      expect(sugerencia.lineas![0].ivaPorcentaje, 21);
      expect(sugerencia.lineas![1].cantidad, 2);
      expect(sugerencia.lineas![1].ivaPorcentaje, isNull);
    });

    test('una lista sin ninguna partida válida se lee como null', () {
      final sugerencia = SugerenciaIA.fromMap({
        'tipo': 'presupuesto',
        'lineas': [
          {'descripcion': 'Sin precio'},
        ],
      });
      expect(sugerencia.lineas, isNull);
    });

    // CEO, 2026-12-30: la lectura no puede romperse por un tipo inesperado.
    test('lectura tolerante: importes como texto, vacíos y tipos raros', () {
      final sugerencia = SugerenciaIA.fromMap({
        'tipo': 'factura',
        'fecha': '',
        'fechaVencimiento': 12,
        'proveedor': 42,
        'importe': '1.234,50 €',
        'baseImponible': '100',
        'impuestos': 'no se ve',
        'numeroReferencia': '  ',
        'confianza': null,
        'elementoSugerido': ['raro'],
      });
      expect(sugerencia.fecha, isNull);
      expect(sugerencia.fechaVencimiento, isNull);
      expect(sugerencia.proveedor, '42');
      expect(sugerencia.importe, 1234.5);
      expect(sugerencia.baseImponible, 100);
      expect(sugerencia.impuestos, isNull);
      expect(sugerencia.numeroReferencia, isNull);
      expect(sugerencia.confianza, isNull);
      expect(sugerencia.elementoSugerido, isNull);
    });

    test('lee elementoNuevo; sin nombre o mal formado queda en null', () {
      final s = SugerenciaIA.fromMap({
        'tipo': 'factura',
        'elementoNuevo': <Object?, Object?>{
          'nombre': 'Altavoz',
          'marca': 'Sony',
          'modelo': null,
        },
      });
      expect(s.elementoNuevo?.nombre, 'Altavoz');
      expect(s.elementoNuevo?.marca, 'Sony');
      expect(s.elementoNuevo?.modelo, isNull);
      expect(s.elementoNuevo?.nombreCompleto, 'Altavoz Sony');
      expect(
        SugerenciaIA.fromMap({'elementoNuevo': {'marca': 'Sony'}}).elementoNuevo,
        isNull,
      );
      expect(
        SugerenciaIA.fromMap({'elementoNuevo': 'Altavoz'}).elementoNuevo,
        isNull,
      );
      expect(SugerenciaIA.fromMap({}).elementoNuevo, isNull);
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
