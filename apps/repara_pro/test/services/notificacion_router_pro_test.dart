// test/services/notificacion_router_pro_test.dart
//
// Corrige el problema #1 de la auditoría de comunicación cruzada (noviembre
// 2026): tocar la notificación "tu cliente ha rechazado vincular tu
// trabajo" no hacía nada -- el guard `if (casaId == null...) return` cortaba
// el flujo antes de llegar siquiera a mirar el tipo. Ahora
// invitacion_hogar_rechazada se gestiona ANTES de ese guard (su `extra` no
// trae casaId/elementoId/registroId porque el vínculo nunca llegó a
// crearse) y lleva al profesional a la pestaña Trabajos del shell.
//
// QA 2026-12-21 (M-1): ya no se reemplaza la pila con pushAndRemoveUntil
// (borraba la ruta raíz con el gate de sesión y, al cerrar sesión, no
// volvía el login). Se vuelve a la raíz con popUntil(isFirst) y se cambia
// la pestaña del shell que ya estaba montado.
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/historial_service.dart';
import 'package:repara_core/invitacion_service.dart';
import 'package:repara_core/notificacion_service.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/profesional_service.dart';
import 'package:repara_core/push_pendiente.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_pro/screens/registro_pro_detail_screen.dart';
import 'package:repara_pro/screens/repara_pro_shell_screen.dart';
import 'package:repara_pro/services/cliente_profesional_service.dart';
import 'package:repara_pro/services/notificacion_router_pro.dart';
import 'package:repara_pro/services/trabajo_profesional_service.dart';

const _uid = 'pro-1';

void _limpiarOverrides() {
  ProfesionalService.debugFirestoreOverride = null;
  ProfesionalService.debugUidOverride = null;
  RegistroService.debugFirestoreOverride = null;
  PagoService.debugFirestoreOverride = null;
  PresupuestoService.debugFirestoreOverride = null;
  CambioAlcanceService.debugFirestoreOverride = null;
  InvitacionService.debugFirestoreOverride = null;
  InvitacionService.debugUidOverride = null;
  HistorialService.debugFirestoreOverride = null;
  NotificacionService.debugFirestoreOverride = null;
  NotificacionService.debugUidOverride = null;
  TrabajoProfesionalService.debugFirestoreOverride = null;
  TrabajoProfesionalService.debugUidOverride = null;
  ClienteProfesionalService.debugFirestoreOverride = null;
  ClienteProfesionalService.debugUidOverride = null;
  CitaService.debugFirestoreOverride = null;
  CitaService.debugUidOverride = null;
}

void _aplicarOverrides(FakeFirebaseFirestore db) {
  ProfesionalService.debugFirestoreOverride = db;
  ProfesionalService.debugUidOverride = _uid;
  RegistroService.debugFirestoreOverride = db;
  PagoService.debugFirestoreOverride = db;
  PresupuestoService.debugFirestoreOverride = db;
  CambioAlcanceService.debugFirestoreOverride = db;
  InvitacionService.debugFirestoreOverride = db;
  InvitacionService.debugUidOverride = _uid;
  HistorialService.debugFirestoreOverride = db;
  NotificacionService.debugFirestoreOverride = db;
  NotificacionService.debugUidOverride = _uid;
  TrabajoProfesionalService.debugFirestoreOverride = db;
  TrabajoProfesionalService.debugUidOverride = _uid;
  ClienteProfesionalService.debugFirestoreOverride = db;
  ClienteProfesionalService.debugUidOverride = _uid;
  CitaService.debugFirestoreOverride = db;
  CitaService.debugUidOverride = _uid;
}

/// Raíz como la de main.dart: con sesión, el shell; sin sesión, el login.
/// Encima se apila una pantalla (como Notificaciones) con el botón que
/// dispara el router.
Future<ValueNotifier<bool>> _montarAppConShellYPantallaEncima(
  WidgetTester tester, {
  required String tipo,
}) async {
  final sesion = ValueNotifier<bool>(true);
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigatorKey,
      theme: buildReparaLightTheme(),
      home: ValueListenableBuilder<bool>(
        valueListenable: sesion,
        builder: (context, conSesion, _) =>
            conSesion ? const ReparaProShellScreen() : const Text('login'),
      ),
    ),
  );
  await tester.pump();
  unawaited(_apilarPantallaConBoton(navigatorKey.currentState!, tipo));
  await tester.pumpAndSettle();
  expect(find.text('abrir'), findsOneWidget);
  return sesion;
}

Future<void> _apilarPantallaConBoton(NavigatorState navigator, String tipo) {
  return navigator.push<void>(
    MaterialPageRoute(
      builder: (context) => Scaffold(
        body: ElevatedButton(
          onPressed: () => abrirDestinoNotificacionPro(context, tipo: tipo),
          child: const Text('abrir'),
        ),
      ),
    ),
  );
}

void main() {
  tearDown(() {
    _limpiarOverrides();
    ReparaProShellScreen.pestanaSolicitada.value = null;
    PushPendiente.debugReiniciar();
    RegistroService.debugStreamRegistroOverride = null;
  });

  // Retirada la pestaña Agenda (2026-12-22): los avisos de citas siguen
  // abriendo la ficha del trabajo, que es donde está la cita.
  for (final tipo in [
    'cita_confirmada',
    'cita_rechazada',
    'cita_contrapropuesta',
    'recordatorio_cita_profesional',
  ]) {
    testWidgets('$tipo abre la ficha del trabajo de la cita', (tester) async {
      RegistroService.debugStreamRegistroOverride = (_, _, _) =>
          Stream<Registro?>.error(
            FirebaseException(plugin: 'cloud_firestore', code: 'not-found'),
          );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => abrirDestinoNotificacionPro(
                  context,
                  tipo: tipo,
                  casaId: 'c1',
                  elementoId: 'e1',
                  registroId: 'r1',
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      expect(find.byType(RegistroProDetailScreen), findsOneWidget);
    });
  }

  testWidgets(
    'invitacion_hogar_rechazada vuelve al shell raíz en la pestaña Trabajos',
    (tester) async {
      final db = FakeFirebaseFirestore();
      await db.collection('users').doc(_uid).set({'registrosProRefs': []});
      _aplicarOverrides(db);

      await _montarAppConShellYPantallaEncima(tester, tipo: 'invitacion_hogar_rechazada');
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      expect(find.byType(ReparaProShellScreen), findsOneWidget);
      final bottomNav = tester.widget<BottomNavigationBar>(
        find.byType(BottomNavigationBar),
      );
      expect(bottomNav.currentIndex, 1);
      // popUntil(isFirst): la pantalla de encima ya no está.
      expect(find.text('abrir'), findsNothing);
    },
  );

  // BUG-06 (QA conexión Hogar-Pro, diciembre 2026): la invitación directa
  // del propietario no trae casaId/elementoId/registroId (el profesional
  // aún no tiene acceso al registro) -- debe llevar a Inicio, donde están
  // las invitaciones pendientes, en vez de no hacer nada.
  testWidgets(
    'invitacion_recibida vuelve al shell raíz en Inicio',
    (tester) async {
      final db = FakeFirebaseFirestore();
      await db.collection('users').doc(_uid).set({'registrosProRefs': []});
      _aplicarOverrides(db);

      await _montarAppConShellYPantallaEncima(tester, tipo: 'invitacion_recibida');
      // Se cambia antes de pestaña para comprobar que el aviso devuelve a
      // Inicio aunque se estuviera en otra.
      ReparaProShellScreen.irAPestana(2);
      await tester.pumpAndSettle();
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      expect(find.byType(ReparaProShellScreen), findsOneWidget);
      final bottomNav = tester.widget<BottomNavigationBar>(
        find.byType(BottomNavigationBar),
      );
      expect(bottomNav.currentIndex, 0);
      expect(find.text('abrir'), findsNothing);
    },
  );

  // QA 2026-12-21 (M-1): tras tocar el aviso de invitación, cerrar sesión
  // debe llevar al login -- la ruta raíz con el gate de sesión sigue viva.
  testWidgets(
    'tras tocar el aviso de invitación, cerrar sesión muestra el login',
    (tester) async {
      final db = FakeFirebaseFirestore();
      await db.collection('users').doc(_uid).set({'registrosProRefs': []});
      _aplicarOverrides(db);

      final sesion = await _montarAppConShellYPantallaEncima(tester, tipo: 'invitacion_recibida');
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      sesion.value = false;
      await tester.pumpAndSettle();
      expect(find.text('login'), findsOneWidget);
      expect(find.byType(ReparaProShellScreen), findsNothing);
    },
  );

  // QA 2026-12-21 (M-2): push tocada con la app cerrada -- main() la guarda
  // antes de que exista el shell y el shell la abre al montarse.
  testWidgets(
    'una push guardada antes de montar el shell se abre al montarlo, una sola vez',
    (tester) async {
      final db = FakeFirebaseFirestore();
      await db.collection('users').doc(_uid).set({'registrosProRefs': []});
      _aplicarOverrides(db);

      PushPendiente.guardar({'tipo': 'invitacion_hogar_rechazada'}, id: 'm1');
      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const ReparaProShellScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final bottomNav = tester.widget<BottomNavigationBar>(
        find.byType(BottomNavigationBar),
      );
      expect(bottomNav.currentIndex, 1);
      expect(PushPendiente.hayPendiente, isFalse);
    },
  );
}
