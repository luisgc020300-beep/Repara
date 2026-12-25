// «Elegir fotos de portada» (CEO, 2026-12-22).
import 'package:cloud_firestore/cloud_firestore.dart' hide Type;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_hogar/screens/registro_pro/fotos_portada_sheet.dart';

void main() {
  tearDown(() => RegistroService.debugFirestoreOverride = null);

  testWidgets(
    'elige una tuya de antes y una del profesional de después y la guarda',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final db = FakeFirebaseFirestore();
      final ref = db
          .collection('casas')
          .doc('c1')
          .collection('elementos')
          .doc('e1')
          .collection('registros')
          .doc('r1');
      await ref.set({
        'elementoNombre': 'Baño',
        'tipo': 'reforma',
        'esConProfesional': true,
        'titulo': 'Reforma del baño',
        'estado': 'enCurso',
        'fecha': Timestamp.fromDate(DateTime(2026, 12, 1)),
        'profesionalUid': 'pro-1',
        'fotoUrls': ['https://x/antes.jpg'],
        'fotosFinalizacion': ['https://x/fin.jpg'],
      });
      RegistroService.debugFirestoreOverride = db;
      final registro = Registro.fromDoc(await ref.get());

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => mostrarFotosPortadaSheet(
                  context,
                  casaId: 'c1',
                  elementoId: 'e1',
                  registro: registro,
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      expect(find.text('Del profesional, al terminar'), findsOneWidget);
      // El hueco «Antes» está activo al abrir; elegir pasa al «Después».
      await tester.tap(find.byKey(const ValueKey('portada-foto-https://x/antes.jpg')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('portada-foto-https://x/fin.jpg')));
      await tester.pump();
      expect(find.text('Quitar'), findsNWidgets(2));

      await tester.tap(find.byKey(const ValueKey('portada-guardar')));
      await tester.pumpAndSettle();

      // La hoja se cierra al guardar.
      expect(find.byType(FotosPortadaSheet), findsNothing);
      final datos = (await ref.get()).data()!;
      expect(datos['fotosCabecera'], {
        'antes': 'https://x/antes.jpg',
        'despues': 'https://x/fin.jpg',
      });
    },
  );
}
