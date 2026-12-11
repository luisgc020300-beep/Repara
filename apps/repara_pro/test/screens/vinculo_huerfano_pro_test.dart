// apps/repara_pro/test/screens/vinculo_huerfano_pro_test.dart
//
// Vínculo huérfano (prueba del CEO, 2026-12-11): un trabajo privado
// vinculado a REPARA Hogar cuyo Registro ya no existe (el cliente borró el
// trabajo o su casa) seguía saliendo en verde como «Vinculado» y su botón
// llevaba a «Este trabajo ya no existe». Ahora la lista lo enseña con un
// texto neutro y la hoja ofrece «Quitar vínculo». Nunca se marca como
// huérfano mientras el Registro se está comprobando ni por un error de red.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/profesional.dart';
import 'package:repara_core/profesional_service.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_pro/screens/trabajos_pro_tab.dart';
import 'package:repara_pro/services/trabajo_profesional_service.dart';

const _uid = 'pro-1';
const _huerfano = 'Ana · El cliente ya no tiene este trabajo en Repara';
const _aviso =
    'Este trabajo ya no existe en REPARA Hogar: el cliente lo ha eliminado o '
    'ha borrado su casa. Tus datos de este trabajo siguen aquí.';

/// Un privado vinculado al Registro casa-1/elem-1/reg-1, con
/// registrosProRefs vacío: el Registro nunca está entre los compartidos,
/// así que la lista siempre tiene que comprobarlo.
Future<(FakeFirebaseFirestore, DocumentReference<Map<String, dynamic>>)>
_seed({bool registroExiste = false}) async {
  final db = FakeFirebaseFirestore();
  await db.collection('users').doc(_uid).set({'registrosProRefs': []});
  final ref = await db
      .collection('profesionales')
      .doc(_uid)
      .collection('trabajosPro')
      .add({
        'clienteId': 'cliente-1',
        'clienteNombre': 'Ana',
        'titulo': 'Reparación tele',
        'tipo': 'reparacion',
        'estado': 'abierto',
        'presupuestoEstimado': 80,
        'createdAt': Timestamp.now(),
        'vinculo': {
          'casaId': 'casa-1',
          'elementoId': 'elem-1',
          'elementoNombre': 'Tele',
          'registroId': 'reg-1',
          'registroTitulo': 'Reparación tele',
          'casaNombre': 'Casa de Ana',
        },
      });
  if (registroExiste) {
    await db
        .collection('casas')
        .doc('casa-1')
        .collection('elementos')
        .doc('elem-1')
        .collection('registros')
        .doc('reg-1')
        .set({
          'elementoNombre': 'Tele',
          'tipo': 'reparacion',
          'esConProfesional': true,
          'titulo': 'Reparación tele',
          'estado': 'nuevo',
          'fecha': Timestamp.now(),
        });
  }
  ProfesionalService.debugFirestoreOverride = db;
  ProfesionalService.debugUidOverride = _uid;
  RegistroService.debugFirestoreOverride = db;
  PagoService.debugFirestoreOverride = db;
  PresupuestoService.debugFirestoreOverride = db;
  CambioAlcanceService.debugFirestoreOverride = db;
  TrabajoProfesionalService.debugFirestoreOverride = db;
  TrabajoProfesionalService.debugUidOverride = _uid;
  return (db, ref);
}

void _registro(Future<bool?> Function(RegistroProRef v) lectura) =>
    TrabajoProfesionalService.debugExisteRegistroVinculadoOverride = lectura;

Future<bool?> _error(String code) =>
    Future.error(FirebaseException(plugin: 'cloud_firestore', code: code));

Future<void> _abrirTab(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(theme: buildReparaLightTheme(), home: const TrabajosProTab()),
  );
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    ProfesionalService.debugFirestoreOverride = null;
    ProfesionalService.debugUidOverride = null;
    RegistroService.debugFirestoreOverride = null;
    PagoService.debugFirestoreOverride = null;
    PresupuestoService.debugFirestoreOverride = null;
    CambioAlcanceService.debugFirestoreOverride = null;
    TrabajoProfesionalService.debugFirestoreOverride = null;
    TrabajoProfesionalService.debugUidOverride = null;
    TrabajoProfesionalService.debugExisteRegistroVinculadoOverride = null;
    TrabajoProfesionalService.debugLimpiarComprobacionesVinculo();
  });

  group('lista de Trabajos', () {
    testWidgets('Registro borrado: deja de salir como «Vinculado»', (
      tester,
    ) async {
      await _seed();
      _registro((_) async => false);
      await _abrirTab(tester);

      expect(find.text('Reparación tele'), findsOneWidget);
      expect(find.text(_huerfano), findsOneWidget);
      expect(find.textContaining('Vinculado a REPARA Hogar'), findsNothing);
      expect(find.byIcon(Icons.link_off), findsOneWidget);
      expect(find.byIcon(Icons.link), findsNothing);
    });

    testWidgets(
      'permission-denied (casa borrada) también cuenta como huérfano',
      (tester) async {
        await _seed();
        _registro((_) => _error('permission-denied'));
        await _abrirTab(tester);

        expect(find.text(_huerfano), findsOneWidget);
        expect(find.textContaining('Vinculado a REPARA Hogar'), findsNothing);
      },
    );

    testWidgets(
      'Registro vivo aunque no esté entre los compartidos: sigue «Vinculado»',
      (tester) async {
        // Lectura real contra Firestore (sin seam).
        await _seed(registroExiste: true);
        await _abrirTab(tester);

        expect(find.text('Ana · Vinculado a REPARA Hogar'), findsOneWidget);
        expect(find.text(_huerfano), findsNothing);
      },
    );

    testWidgets('mientras se comprueba el Registro, sigue «Vinculado»', (
      tester,
    ) async {
      await _seed();
      final pendiente = Completer<bool?>();
      _registro((_) => pendiente.future);
      await _abrirTab(tester);

      expect(find.text('Ana · Vinculado a REPARA Hogar'), findsOneWidget);
      expect(find.text(_huerfano), findsNothing);

      pendiente.complete(false);
      await tester.pumpAndSettle();
      expect(find.text(_huerfano), findsOneWidget);
    });

    testWidgets('un error de red no lo marca como huérfano', (tester) async {
      await _seed();
      _registro((_) => _error('unavailable'));
      await _abrirTab(tester);

      expect(find.text('Ana · Vinculado a REPARA Hogar'), findsOneWidget);
      expect(find.text(_huerfano), findsNothing);
    });
  });

  group('hoja del trabajo privado', () {
    testWidgets('huérfano: aviso y «Quitar vínculo» en vez de abrirlo', (
      tester,
    ) async {
      final (_, ref) = await _seed();
      _registro((_) async => false);
      await _abrirTab(tester);

      await tester.tap(find.text('Reparación tele'));
      await tester.pumpAndSettle();

      expect(find.text(_aviso), findsOneWidget);
      expect(find.text('Quitar vínculo'), findsOneWidget);
      expect(find.text('Abrir el trabajo vinculado'), findsNothing);
      expect(find.text('Vinculado a REPARA Hogar'), findsNothing);

      // Cancelar no toca nada.
      await tester.tap(find.text('Quitar vínculo'));
      await tester.pumpAndSettle();
      expect(find.text('¿Quitar el vínculo?'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect((await ref.get()).data()!.containsKey('vinculo'), isTrue);

      // Confirmar borra solo el vínculo y cierra la hoja.
      await tester.tap(find.text('Quitar vínculo'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Quitar vínculo'),
        ),
      );
      await tester.pumpAndSettle();

      final data = (await ref.get()).data()!;
      expect(data.containsKey('vinculo'), isFalse);
      expect(data['titulo'], 'Reparación tele');
      expect(data['presupuestoEstimado'], 80);
      expect(data['clienteNombre'], 'Ana');

      expect(find.text(_aviso), findsNothing);
      // Vuelve a ser un privado normal, con su candado.
      expect(find.text('Ana · Privado · Abierto'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    });

    testWidgets('Registro vivo: «Abrir el trabajo vinculado», sin aviso', (
      tester,
    ) async {
      await _seed(registroExiste: true);
      await _abrirTab(tester);

      await tester.tap(find.text('Reparación tele'));
      await tester.pumpAndSettle();

      expect(find.text('Abrir el trabajo vinculado'), findsOneWidget);
      expect(find.text('en Casa de Ana'), findsOneWidget);
      expect(find.text(_aviso), findsNothing);
      expect(find.text('Quitar vínculo'), findsNothing);
    });
  });
}
