// apps/repara_pro/lib/main.dart
//
// Entrada propia de REPARA Pro -- NO depende de lib/main.dart del monolito
// ni de su service_locator.dart (GetIt), que registra CasaContext/
// BiometricService, exclusivos de Hogar. Pro no necesita ese gate
// biométrico (no hay "casa" que proteger aquí).
//
// Notificaciones push (FCM, noviembre 2026): el permiso y el guardado de
// token ocurren en FcmService.inicializar() (llamado desde
// ReparaProShellScreen, igual que CasaShellScreen en Hogar); el
// enrutamiento al tocar una notificación push con la app en frío/segundo
// plano: main() solo guarda el destino en PushPendiente y
// ReparaProShellScreen lo abre cuando ya hay sesión y perfil (QA
// 2026-12-21, M-2), igual que CasaShellScreen en Hogar.
import 'dart:ui';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/aceptacion_legal.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/claims_sync.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/push_pendiente.dart';
import 'package:repara_core/profesional_service.dart';
import 'package:repara_core/theme_controller.dart';
import 'package:repara_ui/keyboard_dismiss_bar.dart';
import 'package:repara_ui/legal/aceptacion_legal_gate.dart';
import 'package:repara_ui/login_screen.dart';

import 'firebase_options.dart';
import 'screens/activar_profesional_gate_screen.dart';

final navigatorKey = GlobalKey<NavigatorState>();

// Push tocada con la app en segundo plano, o que abre la app desde frío
// (QA 2026-12-21, M-2): aquí solo se GUARDA el destino. Con la app cerrada
// esto corre antes de runApp, sin Navigator ni sesión cargada; lo abre el
// shell tras su primer frame (o en el siguiente, si ya estaba montado) con
// la misma ruta que la lista interna (notificacion_router_pro.dart).
void _guardarDestinoPush(RemoteMessage message) {
  PushPendiente.guardar(message.data, id: message.messageId);
}

// Mismo criterio que lib/main.dart del monolito: SOLO cuando se compila con
// `--dart-define=USE_EMULATOR=true`. En cualquier build normal este bloque
// queda eliminado en tiempo de compilación.
const bool _usarEmulador = bool.fromEnvironment('USE_EMULATOR');

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  if (_usarEmulador) {
    FirebaseFirestore.instance.useFirestoreEmulator('127.0.0.1', 8080);
    await FirebaseAuth.instance.useAuthEmulator('127.0.0.1', 9099);
    await FirebaseStorage.instance.useStorageEmulator('127.0.0.1', 9199);
    FirebaseFunctions.instanceFor(
      region: 'europe-west1',
    ).useFunctionsEmulator('127.0.0.1', 5001);
  }
  await initializeDateFormatting('es_ES');
  Intl.defaultLocale = 'es_ES';

  if (!kIsWeb) {
    // Igual criterio que Hogar (apps/repara_hogar/lib/main.dart) -- si
    // falla la activación (p.ej. Play Integrity no disponible en ese
    // dispositivo concreto), no debe tirar abajo el arranque de toda la
    // app. Antes esta llamada no estaba protegida aquí en Pro.
    try {
      await FirebaseAppCheck.instance.activate(
        providerAndroid: kDebugMode
            ? const AndroidDebugProvider()
            : const AndroidPlayIntegrityProvider(),
        providerApple: kDebugMode
            ? const AppleDebugProvider()
            : const AppleAppAttestProvider(),
      );
    } catch (e) {
      debugPrint('App Check no se pudo activar: $e');
    }
  }

  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
  );

  if (!kIsWeb) {
    FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
    PlatformDispatcher.instance.onError = (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return true;
    };
    await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(!kDebugMode);
  }

  final themeController = await ThemeController.load();

  // Backfill de custom claims (casaIds/registrosProId) para cuentas que ya
  // existían antes de que Storage las necesitara (ver storage.rules) --
  // mismo criterio que lib/main.dart del monolito y de Hogar, usando el
  // mecanismo compartido de repara_core (ver claims_sync.dart).
  registrarSincronizacionDeClaims(
    FirebaseAuth.instance.authStateChanges(),
    ProfesionalService.sincronizarClaims,
  );

  // Push tocada con la app en segundo plano, o que abre la app desde frío.
  FirebaseMessaging.onMessageOpenedApp.listen(_guardarDestinoPush);
  final mensajeInicial = await FirebaseMessaging.instance.getInitialMessage();
  if (mensajeInicial != null) _guardarDestinoPush(mensajeInicial);

  runApp(ReparaProApp(themeController: themeController));
}

class ReparaProApp extends StatelessWidget {
  const ReparaProApp({required this.themeController, super.key});

  final ThemeController themeController;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: themeController,
      builder: (context, _) => MaterialApp(
        navigatorKey: navigatorKey,
        debugShowCheckedModeBanner: false,
        title: 'REPARA Pro',
        themeMode: themeController.mode,
        theme: buildReparaLightTheme(),
        darkTheme: buildReparaDarkTheme(),
        navigatorObservers: [AnalyticsService.observer],
        builder: (context, child) => KeyboardDismissBar(child: child!),
        home: StreamBuilder<User?>(
          stream: FirebaseAuth.instance.authStateChanges(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(body: Center(child: CircularProgressIndicator()));
            }
            // Aceptación de Términos/Privacidad antes de activar o abrir el
            // perfil profesional (feat/legal-nativo, diciembre 2026).
            if (snapshot.hasData) {
              return AceptacionLegalGate(
                key: ValueKey(snapshot.data!.uid),
                app: AppRepara.pro,
                child: const ActivarProfesionalGateScreen(),
              );
            }
            return const LoginScreen(app: AppRepara.pro);
          },
        ),
      ),
    );
  }
}
