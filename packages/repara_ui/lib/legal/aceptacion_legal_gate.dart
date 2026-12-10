// packages/repara_ui/lib/legal/aceptacion_legal_gate.dart
//
// Puerta de aceptación legal (feat/legal-nativo, diciembre 2026). Va justo
// después del inicio de sesión, antes de crear o abrir nada más (vivienda
// en Hogar, perfil profesional en Pro):
//
//  - Si el usuario acaba de marcar la casilla al registrarse
//    (AceptacionLegalService.aceptadaAlRegistrarse), guarda la aceptación
//    sin volver a preguntar.
//  - Si en users/{uid} falta la versión vigente (cuentas anteriores, una
//    cuenta nueva de Google creada desde «Entrar», o textos actualizados),
//    muestra una pantalla bloqueante con la casilla. Tras aceptar no vuelve
//    a salir.
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/aceptacion_legal.dart';
import 'package:repara_core/cuenta_service.dart';
import 'package:repara_core/design_tokens.dart';

import 'casilla_aceptacion_legal.dart';

class AceptacionLegalGate extends StatefulWidget {
  const AceptacionLegalGate({
    required this.app,
    required this.child,
    this.estado,
    this.aceptar,
    this.cerrarSesion,
    super.key,
  });

  final AppRepara app;

  /// Lo que se muestra una vez aceptados los textos.
  final Widget child;

  /// Seams de test: por defecto AceptacionLegalService / FirebaseAuth.
  final Stream<EstadoAceptacionLegal>? estado;
  final Future<void> Function(AppRepara app)? aceptar;
  final Future<void> Function()? cerrarSesion;

  @override
  State<AceptacionLegalGate> createState() => _AceptacionLegalGateState();
}

class _AceptacionLegalGateState extends State<AceptacionLegalGate> {
  late final Stream<EstadoAceptacionLegal> _estado;

  Future<void> _aceptar(AppRepara app) =>
      (widget.aceptar ?? AceptacionLegalService.registrarAceptacion)(app);

  @override
  void initState() {
    super.initState();
    _estado = widget.estado ?? AceptacionLegalService.streamEstado();
    // Casilla marcada en el registro: se guarda ya, sin esperar a saber si
    // el documento existía (así no parpadea la pantalla de aceptación).
    final app = AceptacionLegalService.aceptadaAlRegistrarse;
    if (app != null) {
      AceptacionLegalService.aceptadaAlRegistrarse = null;
      unawaited(_aceptar(app).catchError((Object _) {
        // Si falla, el estado seguirá «pendiente» y se preguntará de nuevo.
      }));
    }
  }

  Future<void> _aceptarDesdePantalla() async {
    await _aceptar(widget.app);
    final nombre = AceptacionLegalService.nombrePendienteDeGoogle;
    AceptacionLegalService.nombrePendienteDeGoogle = null;
    if (nombre != null && nombre.isNotEmpty) {
      // Best-effort, igual que en el registro (login_screen.dart).
      unawaited(
        CuentaService.actualizarNombrePerfil(nombre).catchError((Object _) {}),
      );
    }
  }

  Future<void> _cerrarSesion() async {
    AceptacionLegalService.nombrePendienteDeGoogle = null;
    await (widget.cerrarSesion ?? FirebaseAuth.instance.signOut)();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<EstadoAceptacionLegal>(
      stream: _estado,
      builder: (context, snapshot) {
        // Si no se puede leer el perfil (sin red y sin caché, permisos...),
        // no se bloquea el uso de la app: se volverá a comprobar al abrirla.
        if (snapshot.hasError) return widget.child;
        return switch (snapshot.data) {
          EstadoAceptacionLegal.aceptada => widget.child,
          EstadoAceptacionLegal.pendiente => AceptarTextosLegalesScreen(
            onAceptar: _aceptarDesdePantalla,
            onCerrarSesion: _cerrarSesion,
          ),
          EstadoAceptacionLegal.cargando || null => const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
        };
      },
    );
  }
}

/// Pantalla bloqueante: no se puede seguir sin marcar la casilla. La única
/// otra salida es cerrar sesión.
class AceptarTextosLegalesScreen extends StatefulWidget {
  const AceptarTextosLegalesScreen({
    required this.onAceptar,
    required this.onCerrarSesion,
    super.key,
  });

  final Future<void> Function() onAceptar;
  final Future<void> Function() onCerrarSesion;

  @override
  State<AceptarTextosLegalesScreen> createState() => _AceptarTextosLegalesScreenState();
}

class _AceptarTextosLegalesScreenState extends State<AceptarTextosLegalesScreen> {
  bool _marcada = false;
  bool _enviando = false;
  String? _error;

  Future<void> _continuar() async {
    if (!_marcada) {
      setState(() => _error = kErrorAceptacionLegal);
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await widget.onAceptar();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'No se pudo guardar. Revisa tu conexión e inténtalo de nuevo.');
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(ReparaSpace.s6),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.privacy_tip_outlined, size: 48, color: context.colors.brand),
                    const SizedBox(height: ReparaSpace.s4),
                    Semantics(
                      header: true,
                      child: Text(
                        'Antes de seguir',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.displaySmall,
                      ),
                    ),
                    const SizedBox(height: ReparaSpace.s3),
                    Text(
                      'Para usar Repara tienes que aceptar los Términos de uso y '
                      'leer la Política de privacidad. Puedes abrirlos tocando '
                      'su nombre.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.inkMuted),
                    ),
                    const SizedBox(height: ReparaSpace.s6),
                    CasillaAceptacionLegal(
                      valor: _marcada,
                      habilitada: !_enviando,
                      onChanged: (v) => setState(() {
                        _marcada = v;
                        if (v) _error = null;
                      }),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: ReparaSpace.s3),
                      Row(
                        children: [
                          Icon(Icons.error_outline, size: 18, color: context.colors.error),
                          const SizedBox(width: ReparaSpace.s2),
                          Expanded(
                            child: Text(
                              _error!,
                              style: TextStyle(color: context.colors.errorText),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: ReparaSpace.s5),
                    FilledButton(
                      onPressed: _enviando ? null : _continuar,
                      child: _enviando
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Text('Continuar'),
                    ),
                    const SizedBox(height: ReparaSpace.s2),
                    TextButton(
                      onPressed: _enviando ? null : widget.onCerrarSesion,
                      child: const Text('Cerrar sesión'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
