// lib/screens/pro/repara_pro_shell_screen.dart
//
// Shell de REPARA Pro (sección 40 del spec de producto). Se abre como una
// pantalla normal desde el Perfil de REPARA Hogar -- misma cuenta, misma
// sesión, mismo proyecto Firebase; no es una app aparte ni cambia la
// navegación de Hogar.
//
// 5 pestañas (ampliación funcional, Fase 2 y 4 -- CEO, noviembre 2026):
// Inicio, Trabajos, Clientes, Agenda, Control económico -- el objetivo de
// navegación final del encargo. "Presupuestos" se retiró como pestaña
// propia en la Fase 2 (su contenido, agrupado por estado, se mudó dentro
// de Control económico) para no crecer a 6 pestañas al añadir Agenda aquí.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:repara_core/push_pendiente.dart';

import '../services/fcm_service.dart';
import '../services/notificacion_router_pro.dart';
import 'agenda_pro_tab.dart';
import 'clientes_pro_tab.dart';
import 'control_economico_pro_tab.dart';
import 'inicio_pro_tab.dart';
import 'trabajos_pro_tab.dart';

class ReparaProShellScreen extends StatefulWidget {
  const ReparaProShellScreen({this.initialIndex = 0, super.key});

  /// Pestaña con la que arranca (0 = Inicio) -- usado al llegar desde una
  /// notificación que debe abrir directamente Trabajos/Clientes (ver
  /// notificacion_router_pro.dart).
  final int initialIndex;

  /// Pestaña que debe mostrar el shell ya montado (QA 2026-12-21, M-1). Las
  /// notificaciones de invitación ya no empujan un shell nuevo con
  /// `pushAndRemoveUntil(..., (r) => false)` -- eso borraba la ruta raíz
  /// (sesión, aviso legal, activación) y al cerrar sesión no volvía el
  /// login. Ahora se vuelve a la raíz con `popUntil(isFirst)` y se pide la
  /// pestaña aquí. Si el shell aún no está montado, la aplica al montarse.
  static final pestanaSolicitada = ValueNotifier<int?>(null);

  static void irAPestana(int indice) {
    pestanaSolicitada.value = null;
    pestanaSolicitada.value = indice;
  }

  @override
  State<ReparaProShellScreen> createState() => _ReparaProShellScreenState();
}

class _ReparaProShellScreenState extends State<ReparaProShellScreen> {
  late int _index;
  // Mismo patrón que CasaShellScreen (Hogar) y Convive: deslizar con el
  // dedo entre pestañas, no solo tocar la barra de abajo.
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    // Una pestaña pedida antes de montarse (ver irAPestana) gana a
    // initialIndex; se consume aquí mismo.
    _index = ReparaProShellScreen.pestanaSolicitada.value ?? widget.initialIndex;
    ReparaProShellScreen.pestanaSolicitada.value = null;
    _pageController = PageController(initialPage: _index);
    // Permiso de notificaciones + registro de token (noviembre 2026) --
    // mismo momento que CasaShellScreen en Hogar: el profesional ya activó
    // su cuenta y está viendo la app de verdad, mejor momento para pedirlo
    // que nada más iniciar sesión. A diferencia de Hogar, aquí no hay
    // ninguna transición de foto que pueda solaparse con el diálogo nativo,
    // así que no hace falta ningún retraso.
    unawaited(FcmService.inicializar());
    ReparaProShellScreen.pestanaSolicitada.addListener(_aplicarPestanaSolicitada);
    // Push tocada con la app cerrada o en segundo plano (QA 2026-12-21,
    // M-2): main.dart solo la guarda; aquí ya hay sesión y perfil, así que
    // se abre su destino tras el primer frame. consumir() la vacía: una
    // sola navegación por push.
    PushPendiente.escuchar(_abrirPushPendiente);
  }

  @override
  void dispose() {
    PushPendiente.dejarDeEscuchar(_abrirPushPendiente);
    ReparaProShellScreen.pestanaSolicitada.removeListener(_aplicarPestanaSolicitada);
    _pageController.dispose();
    super.dispose();
  }

  void _aplicarPestanaSolicitada() {
    final indice = ReparaProShellScreen.pestanaSolicitada.value;
    if (indice == null || !mounted) return;
    ReparaProShellScreen.pestanaSolicitada.value = null;
    if (_pageController.hasClients) {
      _pageController.jumpToPage(indice);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageController.hasClients) _pageController.jumpToPage(indice);
      });
    }
  }

  void _abrirPushPendiente() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final datos = PushPendiente.consumir();
      final tipo = datos?['tipo'];
      if (datos == null || tipo is! String) return;
      unawaited(abrirDestinoNotificacionPro(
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

  void _onPageChanged(int i) => setState(() => _index = i);

  void _cambiarPestana(int i) => _pageController.jumpToPage(i);

  @override
  Widget build(BuildContext context) {
    const tabs = [
      _KeepAlivePage(child: InicioProTab()),
      _KeepAlivePage(child: TrabajosProTab()),
      _KeepAlivePage(child: ClientesProTab()),
      _KeepAlivePage(child: AgendaProTab()),
      _KeepAlivePage(child: ControlEconomicoProTab()),
    ];
    return Scaffold(
      body: PageView(
        controller: _pageController,
        onPageChanged: _onPageChanged,
        children: tabs,
      ),
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        currentIndex: _index,
        onTap: _cambiarPestana,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.dashboard_outlined),
            activeIcon: Icon(Icons.dashboard),
            label: 'Inicio',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.build_outlined),
            activeIcon: Icon(Icons.build),
            label: 'Trabajos',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.people_outline),
            activeIcon: Icon(Icons.people),
            label: 'Clientes',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.event_outlined),
            activeIcon: Icon(Icons.event),
            label: 'Agenda',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.pie_chart_outline),
            activeIcon: Icon(Icons.pie_chart),
            label: 'Económico',
          ),
        ],
      ),
    );
  }
}

// Sin esto, el PageView desmonta cada pestaña al deslizar y las reconstruye
// desde cero al volver -- ver la misma nota en casa_shell_screen.dart.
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
