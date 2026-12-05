// lib/screens/onboarding_casa_screen.dart
//
// Onboarding deliberadamente mínimo (sección 7 del spec de producto): un
// único paso, nombrar la casa. No se pide inventariar nada todavía -- el
// valor se enseña dejando que el propietario añada su primer elemento o
// documento ya dentro de la app, no en un formulario largo antes de entrar.
//
// «Tengo un código» (revisión de Pro, 2026-12-04): un único campo que
// acepta tanto el código de una casa como el que comparte un profesional
// desde REPARA Pro -- ver services/canje_codigo_hogar.dart. Si es de un
// profesional, se vuelve al paso de nombrar la casa con un aviso: la
// solicitud queda pendiente y aparece en Inicio para aceptarla (la
// aceptación explícita del propietario se mantiene).
import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/codigo_invitacion.dart';

import '../services/canje_codigo_hogar.dart';
import '../services/casa_service.dart';
import '../services/fcm_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_error.dart';

class OnboardingCasaScreen extends StatefulWidget {
  const OnboardingCasaScreen({this.canjearCodigo, super.key});

  /// Solo para tests: sustituye a [canjearCodigoHogar] (que llama a las
  /// Cloud Functions).
  final Future<ResultadoCanjeHogar> Function(String codigo)? canjearCodigo;

  @override
  State<OnboardingCasaScreen> createState() => _OnboardingCasaScreenState();
}

class _OnboardingCasaScreenState extends State<OnboardingCasaScreen> {
  final _nombreCtrl = TextEditingController();
  final _codigoCtrl = TextEditingController();
  bool _cargando = false;
  bool _unirse = false;

  /// Aviso tras canjear el código de un profesional (null si no hay).
  String? _avisoCodigoProfesional;

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _codigoCtrl.dispose();
    super.dispose();
  }

  Future<void> _crear() async {
    final nombre = _nombreCtrl.text.trim();
    if (nombre.isEmpty) {
      AppError.show(context, 'Escribe un nombre para tu casa.');
      return;
    }
    setState(() => _cargando = true);
    try {
      await CasaService.createCasa(nombre);
      unawaited(AnalyticsService.homeCreated());
    } on FirebaseFunctionsException catch (e, st) {
      if (mounted) {
        AppError.show(context, e.message ?? 'No se pudo crear la casa. Inténtalo de nuevo.', error: e, stackTrace: st);
      }
    } catch (e, st) {
      if (mounted) AppError.show(context, 'No se pudo crear la casa. Inténtalo de nuevo.', error: e, stackTrace: st);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _usarCodigo() async {
    final codigo = normalizarCodigo(_codigoCtrl.text);
    if (codigo.isEmpty) {
      AppError.show(context, 'Escribe el código que te han dado.');
      return;
    }
    // El campo muestra lo que de verdad se va a enviar (sin espacios ni
    // guiones, en mayúsculas).
    _codigoCtrl.text = codigo;
    setState(() => _cargando = true);
    try {
      final resultado = await (widget.canjearCodigo ?? canjearCodigoHogar)(codigo);
      if (resultado.tipo == TipoCodigoHogar.casa) {
        // CasaGateScreen detecta la casa nueva y sale de aquí solo.
        unawaited(AnalyticsService.homeJoined());
      } else if (mounted) {
        setState(() {
          _avisoCodigoProfesional = textoCodigoProfesionalAceptado(
            titulo: resultado.titulo,
            profesionalNombre: resultado.profesionalNombre,
          );
          _unirse = false;
        });
      }
    } on FirebaseException catch (e, st) {
      // El backend ya distingue ya usado / caducado / casa llena / límite
      // de intentos con un mensaje claro -- se muestra tal cual en vez de
      // uno genérico (auditoría de producto, octubre 2026: el genérico
      // hacía parecer "tu error" a un simple rate-limit).
      if (mounted) {
        final esperado = codigosErrorEsperadosCanjeHogar.contains(e.code);
        AppError.show(
          context,
          mensajeErrorCodigoHogar(e.code, e.message),
          error: esperado ? null : e,
          stackTrace: esperado ? null : st,
        );
      }
    } catch (e, st) {
      if (mounted) AppError.show(context, mensajeErrorCodigoHogar(null, null), error: e, stackTrace: st);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Repara'),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: () async {
              await FcmService.olvidarEsteDispositivo();
              await FirebaseAuth.instance.signOut();
            },
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(ReparaSpace.s6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(color: context.colors.brandTint, shape: BoxShape.circle),
                    child: Icon(Icons.home_work_outlined, size: 30, color: context.colors.brand),
                  ),
                ),
                const SizedBox(height: ReparaSpace.s6),
                Text(
                  'REPARA',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: context.colors.brand),
                ),
                const SizedBox(height: ReparaSpace.s2),
                Text(
                  _unirse ? 'Escribe tu código' : '¿Cómo quieres llamar a tu vivienda?',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                const SizedBox(height: ReparaSpace.s2),
                Text(
                  _unirse
                      ? 'El que te ha enviado tu profesional o el de una casa que ya está en Repara.'
                      : 'Por ejemplo: "Casa Málaga" o "Piso de mis padres".',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.colors.inkMuted),
                ),
                if (!_unirse && _avisoCodigoProfesional != null) ...[
                  const SizedBox(height: ReparaSpace.s4),
                  Container(
                    padding: const EdgeInsets.all(ReparaSpace.s3),
                    decoration: BoxDecoration(
                      color: context.colors.brandTint,
                      borderRadius: BorderRadius.circular(ReparaRadius.sm),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.handshake_outlined, color: context.colors.brand),
                        const SizedBox(width: ReparaSpace.s2),
                        Expanded(child: Text(_avisoCodigoProfesional!)),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: ReparaSpace.s6),
                if (_unirse)
                  TextField(
                    controller: _codigoCtrl,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'Código',
                      hintText: 'Ej. AB12CD',
                      prefixIcon: Icon(Icons.key_outlined),
                    ),
                  )
                else
                  TextField(
                    controller: _nombreCtrl,
                    decoration: const InputDecoration(labelText: 'Nombre de la casa', prefixIcon: Icon(Icons.edit_outlined)),
                  ),
                const SizedBox(height: ReparaSpace.s5),
                FilledButton(
                  onPressed: _cargando ? null : (_unirse ? _usarCodigo : _crear),
                  child: _cargando
                      ? const SizedBox(
                          width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(_unirse ? 'Usar código' : 'Crear mi casa'),
                ),
                const SizedBox(height: ReparaSpace.s2),
                TextButton(
                  onPressed: _cargando ? null : () => setState(() => _unirse = !_unirse),
                  child: Text(_unirse ? 'Prefiero crear una casa nueva' : 'Tengo un código'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
