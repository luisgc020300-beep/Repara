// lib/screens/casa_shell_screen.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:repara_core/push_pendiente.dart';

import '../models/casa.dart';
import '../services/casa_service.dart';
import '../services/compra_fundador.dart';
import '../services/fcm_service.dart';
import '../services/notificacion_router_hogar.dart';
import 'contactos_tab.dart';
import 'casa_tab.dart';
import 'gestionar_vivienda_screen.dart';
import 'home_tab.dart';

/// Registrado en main.dart junto a AnalyticsService.observer (CEO,
/// 2026-12-17): toda la navegación de Hogar -- incluida la que abre una
/// notificación push directamente sobre una pantalla, vía `navigatorKey`,
/// sin pasar por las pestañas -- usa el Navigator raíz. `_homeRefreshTick`
/// solo se incrementaba al CAMBIAR de página en el PageView hacia Inicio,
/// así que volver a Inicio tras confirmar una cita desde el detalle del
/// trabajo (p. ej. abierto desde una notificación, con Inicio ya como
/// página activa de fondo) no disparaba ningún refresco: el usuario tenía
/// que cerrar y reabrir la app para ver la cita ya confirmada. Este
/// observer avisa a CasaShellScreen en cuanto se vuelve de CUALQUIER
/// pantalla empujada por encima, haya cambiado o no la pestaña activa.
final homeRouteObserver = RouteObserver<ModalRoute<void>>();

class CasaShellScreen extends StatefulWidget {
  const CasaShellScreen({
    required this.casaId,
    this.pedirNotificacionesAlMontar = true,
    super.key,
  });

  final String casaId;

  /// `false` solo desde _TransicionFotoCabecera (casa_gate_screen.dart):
  /// allí el shell se monta DEBAJO de la animación de la foto, y el aviso
  /// de permiso de notificaciones saldría encima a mitad de transición --
  /// la propia transición llama a FcmService.inicializar() cuando termina.
  /// El resto de sitios que montan el shell siguen como siempre.
  final bool pedirNotificacionesAlMontar;

  @override
  State<CasaShellScreen> createState() => _CasaShellScreenState();
}

class _CasaShellScreenState extends State<CasaShellScreen> with RouteAware {
  int _index = 0;
  // Controla el PageView del cuerpo -- permite deslizar entre pestañas con
  // el dedo, no solo tocando la barra de abajo (mismo patrón que Convive).
  final _pageController = PageController();
  // "En curso"/garantías/revisiones de Inicio usan Future.wait (lectura
  // puntual), no Stream -- un registro vive en la subcolección de su
  // elemento, cambiarlo (p.ej. terminar un trabajo al cobrarlo del todo)
  // nunca dispara el stream de elementos que ya escucha Inicio. Sin esto,
  // _KeepAlivePage mantiene HomeTab montado al cambiar de pestaña (a
  // propósito, para no perder la posición de scroll) y ese Future.wait no
  // se repetía nunca más -- el usuario tenía que cerrar y reabrir la app
  // entera para verlo actualizado (CEO, octubre 2026). Incrementar esto
  // cada vez que se vuelve a Inicio hace que _ResumenCasa relance esa
  // lectura sin necesidad de un stream combinado de todas las
  // subcolecciones de registros de la casa.
  final _homeRefreshTick = ValueNotifier<int>(0);

  @override
  void dispose() {
    PushPendiente.dejarDeEscuchar(_abrirPushPendiente);
    homeRouteObserver.unsubscribe(this);
    _pageController.dispose();
    _homeRefreshTick.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // Aquí y no en main.dart (auditoría de producto, octubre 2026): el
    // usuario ya ha nombrado/unido su casa y está viendo la app de verdad --
    // mejor momento para pedir el permiso de notificaciones que nada más
    // iniciar sesión, antes de que haya visto nada.
    if (widget.pedirNotificacionesAlMontar) {
      unawaited(FcmService.inicializar());
    }
    // Push tocada con la app cerrada o en segundo plano (QA 2026-12-21,
    // M-2): main.dart solo la guarda; aquí ya hay sesión y casa, así que se
    // abre su destino tras el primer frame. consumir() la vacía: una sola
    // navegación por push.
    PushPendiente.escuchar(_abrirPushPendiente);
    // Fundador (2027-01-02): verifica compras pagadas que se quedaron sin
    // confirmar (solo Android y si aún no es Fundador).
    unawaited(revisarComprasFundadorAlArrancar());
  }

  void _abrirPushPendiente() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final datos = PushPendiente.consumir();
      final tipo = datos?['tipo'];
      if (datos == null || tipo is! String) return;
      unawaited(abrirDestinoNotificacionHogar(
        context,
        tipo: tipo,
        casaId: datos['casaId'] as String?,
        elementoId: datos['elementoId'] as String?,
        registroId: datos['registroId'] as String?,
        pagoId: datos['pagoId'] as String?,
      ));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    homeRouteObserver.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void didPopNext() {
    // Se vuelve a este shell desde una pantalla empujada encima (detalle de
    // trabajo, cita, etc.), con o sin cambio de pestaña. Refresca siempre:
    // si Inicio no es la pestaña visible ahora mismo, _ResumenCasa igual
    // sigue montado (_KeepAlivePage) y se actualiza en segundo plano.
    _homeRefreshTick.value++;
  }

  void _onPageChanged(int i) {
    setState(() => _index = i);
    if (i == 0) _homeRefreshTick.value++;
  }

  void _cambiarPestana(int i) {
    // Salto directo, sin animación -- deslizar con el dedo ya tiene su
    // propia animación nativa del PageView; tocar una pestaña lejana no
    // debería sobrevolar visualmente las de en medio.
    _pageController.jumpToPage(i);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Casa>(
      stream: CasaService.streamCasa(widget.casaId),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final casa = snapshot.data!;
        final tabs = [
          _KeepAlivePage(
            child: HomeTab(
              casa: casa,
              refreshTick: _homeRefreshTick,
              // "Ver más" de «Tus accesos rápidos» (CEO, 2026-12-17): va a
              // «Tu vivienda» (documentos, expediente, miembros, código de
              // invitación...), no a la pestaña Casa de abajo (habitaciones
              // y sus elementos) -- son pantallas distintas aunque las dos
              // empiecen por "Casa".
              onVerCasa: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => GestionarViviendaScreen(casa: casa)),
              ),
            ),
          ),
          _KeepAlivePage(child: CasaTab(casa: casa)),
          _KeepAlivePage(child: ContactosTab(casa: casa)),
        ];
        return Scaffold(
          body: PageView(
            controller: _pageController,
            onPageChanged: _onPageChanged,
            children: tabs,
          ),
          bottomNavigationBar: BottomNavigationBar(
            currentIndex: _index,
            onTap: _cambiarPestana,
            items: const [
              BottomNavigationBarItem(
                icon: Icon(Icons.home_outlined),
                activeIcon: Icon(Icons.home),
                label: 'Inicio',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.house_outlined),
                activeIcon: Icon(Icons.house),
                label: 'Casa',
              ),
              BottomNavigationBarItem(
                icon: Icon(Icons.contact_phone_outlined),
                activeIcon: Icon(Icons.contact_phone),
                label: 'Contactos',
              ),
            ],
          ),
        );
      },
    );
  }
}

// Sin esto, el PageView desmonta cada pestaña en cuanto sale de la pantalla
// al deslizar (a diferencia del IndexedStack de antes, que las mantenía
// todas montadas) -- reconstruiría HomeTab/CasaTab/etc. desde cero cada vez
// que vuelves a ella, perdiendo la posición de scroll y re-suscribiendo sus
// streams sin necesidad.
class _KeepAlivePage extends StatefulWidget {
  const _KeepAlivePage({required this.child});

  final Widget child;

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}