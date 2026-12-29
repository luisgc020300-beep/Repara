// lib/screens/home_tab.dart
//
// Inicio: registro de Elementos de la casa (octubre 2026, fusión Elemento/
// Trabajo/Evento) -- cada elemento es la unidad que se ve aquí, con su
// propio historial de Registros dentro de su ficha. Arriba, tres accesos
// directos (garantías, mantenimiento, trabajos pendientes) que antes vivían
// en la pestaña Casa -- tienen más sentido en Inicio, que es donde se mira
// a diario (CEO, octubre 2026); debajo, el listado filtrable por ubicación.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:intl/intl.dart';

import '../models/casa.dart';
import '../models/elemento.dart';
import '../models/habitacion.dart';
import '../models/invitacion_hogar.dart';
import '../services/casa_service.dart';
import '../services/elemento_service.dart';
import '../services/habitacion_service.dart';
import '../services/invitacion_hogar_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_error.dart';
import '../widgets/boton_ajustes.dart';
import '../widgets/boton_notificaciones.dart';
import 'package:repara_ui/ios_list.dart';
import 'elemento_detail_screen.dart';
import 'elemento_para_solicitud.dart';
import 'citas_pendientes_screen.dart';
import 'expediente_vivienda_screen.dart';
import 'garantias_proximas_screen.dart';
import 'gestionar_vivienda_screen.dart';
import 'codigo_profesional_flow.dart';
import 'menu_anadir.dart';
import 'registro_detail_screen.dart' show RegistroDetailScreen;
import 'revisiones_pendientes_screen.dart';
import 'trabajos_pendientes_screen.dart';

// Rediseño de Inicio (CEO, 2026-12-16, demo aprobada «Repara Hogar ·
// Inicio»): cabecera con foto grande de una casa, «Hola, <nombre>» y el
// selector de vivienda encima; debajo, una hoja blanca con esquinas
// superiores redondeadas que se monta sobre la foto. Solo cambia lo
// visual: mismos datos, mismas consultas y mismas pantallas de destino.

// Foto de la cabecera de Inicio: la del login, de día o de noche según el
// tema ([fondoCabeceraSegunTema]), como antes del rediseño (CEO, 2026-12-16).

/// Color de la «hoja» de Inicio: blanca en claro; en oscuro, el fondo de
/// la app (una superficie blanca encendida no tendría sentido).
Color colorHojaInicio(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? context.colors.background
        : context.colors.surface;

/// Tarjeta blanca redondeada con sombra suave (accesos rápidos y fichas de
/// elemento de Inicio). En oscuro, la sombra no se ve: borde fino.
BoxDecoration decoracionTarjetaInicio(BuildContext context) {
  final oscuro = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: context.colors.surface,
    borderRadius: BorderRadius.circular(16),
    // En claro antes no había borde, solo la sombra tenue de abajo -- el
    // CEO pidió que se note "un pelín más" sin pasarse, así que se añade
    // un borde muy sutil (alpha bajo) en vez de quitar la sombra.
    border: Border.all(
      color: oscuro
          ? context.colors.border
          : const Color(0xFF142846).withValues(alpha: 0.14),
    ),
    boxShadow: oscuro
        ? null
        : [
            BoxShadow(
              color: const Color(0xFF142846).withValues(alpha: 0.07),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
  );
}

// Nunca un nombre inventado -- memberProfiles lo rellena el servidor al
// crear/unirse a la casa (ver functions/index.js), así que si no hay nadie
// autenticado o su perfil no está (todavía) en memberProfiles, el saludo se
// queda sin nombre en vez de simular uno. try/catch porque acceder a
// FirebaseAuth.instance sin una app de Firebase inicializada (los widget
// tests no la inicializan, solo FakeFirebaseFirestore) lanza -- mismo límite
// de sistema que ya protegen con debugUidOverride los servicios con sesión.
// Nivel superior (no privada) para que _TransicionFotoCabecera
// (casa_gate_screen.dart) calcule el mismo `conNombre` que esta pantalla,
// sin duplicar la lógica.
String? nombreUsuarioActualEnCasa(Casa casa) {
  try {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid != null ? casa.memberProfiles[uid]?.displayName : null;
  } catch (_) {
    return null;
  }
}

class HomeTab extends StatefulWidget {
  const HomeTab({required this.casa, this.refreshTick, this.onVerCasa, super.key});

  final Casa casa;
  // Se incrementa cada vez que se vuelve a esta pestaña (ver
  // casa_shell_screen.dart) -- _ResumenCasa lo escucha para relanzar su
  // Future.wait, que si no se queda obsoleto mientras HomeTab sigue
  // montado por _KeepAlivePage. Opcional (null en los sitios que no lo
  // necesitan, p.ej. tests) -- sin él, _ResumenCasa simplemente no se
  // refresca más que al construirse la primera vez.
  final ValueListenable<int>? refreshTick;

  // Lleva a la pestaña «Casa» (todas las habitaciones y elementos), tocando
  // directamente la barra de abajo en vez de navegar con una ruta nueva
  // (CEO, 2026-12-17: «accesos rápidos» encima de Expediente, para ver
  // todo lo que hay en la vivienda). Opcional (null en tests).
  final VoidCallback? onVerCasa;

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  String? _habitacionFiltro;
  final _busquedaCtrl = TextEditingController();
  String _busqueda = '';
  // Lo escucha _CabeceraNavy para compactarse según el scroll del listado.
  final _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _busquedaCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Cabecera propia fuera del ListView (CEO, noviembre 2026: rediseño
    // visual sobre una referencia concreta) -- no es un Scaffold.appBar
    // porque necesita más alto y una forma propia (degradado + esquina
    // inferior muy redondeada). Se superpone al listado en un Stack: el
    // ListView ocupa toda la pantalla con un padding superior igual a la
    // altura expandida de la cabecera, y la cabecera se compacta según el
    // scroll (CEO, noviembre 2026: al bajar, el saludo debe irse poco a
    // poco y quedar solo una barra con casa + notificaciones + ajustes,
    // sin tapar el listado). La cabecera sigue sin estar DENTRO del scroll,
    // así que el rebote al tirar hacia abajo nunca la despega de arriba ni
    // deja ver un hueco encima -- igual que Casa/Contactos. Y como no cambia
    // el tamaño del ListView al encogerse, no hay saltos en el scroll.
    final topPadding = MediaQuery.paddingOf(context).top;
    final nombreUsuario = nombreUsuarioActualEnCasa(widget.casa);
    final conNombre = nombreUsuario != null && nombreUsuario.isNotEmpty;
    final alturaCompacta = alturaCabeceraCompacta(topPadding);
    final alturaExpandida = alturaCabeceraExpandida(
      topPadding: topPadding,
      textScaler: MediaQuery.textScalerOf(context),
      conNombre: conNombre,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => mostrarMenuAnadir(context, casa: widget.casa),
          icon: const Icon(Icons.add),
          label: const Text('Añadir elemento'),
        ),
        body: Stack(
          children: [
            Positioned.fill(
              // La «hoja» blanca: el listado entero va sobre ella; su borde
              // superior redondeado lo dibuja la propia cabecera (ver
              // _CabeceraNavy), así la hoja parece montarse sobre la foto.
              child: ColoredBox(
                color: colorHojaInicio(context),
                child: StreamBuilder<List<Habitacion>>(
                stream: HabitacionService.streamHabitaciones(widget.casa.id),
                builder: (context, habSnapshot) {
                  final habitaciones = habSnapshot.data ?? const <Habitacion>[];
                  final nombrePorHabitacion = {
                    for (final h in habitaciones) h.id: h.nombre,
                  };
                  return StreamBuilder<List<Elemento>>(
                    stream: ElementoService.streamElementos(
                      widget.casa.id,
                      habitacionId: _habitacionFiltro,
                    ),
                    builder: (context, snapshot) {
                      var elementos = snapshot.data ?? [];
                      if (_busqueda.isNotEmpty) {
                        elementos = elementos
                            .where(
                              (e) => e.nombre.toLowerCase().contains(_busqueda),
                            )
                            .toList();
                      }
                      return ListView(
                        controller: _scrollCtrl,
                        // Arriba, el hueco de la cabecera expandida; abajo,
                        // sitio para que "Añadir elemento" no tape el
                        // último elemento.
                        padding: EdgeInsets.only(
                          top: alturaExpandida,
                          bottom: 88,
                        ),
                        children: [
                          _SolicitudesProfesionales(casa: widget.casa),
                          _ResumenCasa(
                            casa: widget.casa,
                            refreshTick: widget.refreshTick,
                            onVerCasa: widget.onVerCasa,
                            // La misma búsqueda de siempre (por nombre de
                            // elemento), ahora entre el aviso y los accesos
                            // rápidos, como en la demo aprobada.
                            buscador: _Buscador(
                              controller: _busquedaCtrl,
                              onChanged: (v) => setState(
                                () => _busqueda = v.trim().toLowerCase(),
                              ),
                            ),
                          ),
                          if (habitaciones.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    ChoiceChip(
                                      label: const Text('Todo'),
                                      selected: _habitacionFiltro == null,
                                      onSelected: (_) => setState(
                                        () => _habitacionFiltro = null,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    ...habitaciones.map(
                                      (h) => Padding(
                                        padding: const EdgeInsets.only(
                                          right: 8,
                                        ),
                                        child: ChoiceChip(
                                          label: Text(h.nombre),
                                          selected: _habitacionFiltro == h.id,
                                          onSelected: (_) => setState(
                                            () => _habitacionFiltro = h.id,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          if (elementos.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                children: [
                                  Container(
                                    width: 72,
                                    height: 72,
                                    decoration: BoxDecoration(
                                      color: context.colors.brandTint,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.inventory_2_outlined,
                                      size: 32,
                                      color: context.colors.brand,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    'Aquí verás todo lo que tiene tu casa: electrodomésticos, '
                                    'muebles, instalaciones...\nToca "Añadir elemento" para '
                                    'registrar el primero y empezar a llevar su historial.',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: ReparaSpace.s2,
                                    ),
                                    child: Text(
                                      'Tus elementos',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.headlineSmall,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  // Tarjeta propia por elemento, no un único
                                  // contenedor con filas internas (CEO,
                                  // noviembre 2026: rediseño visual sobre
                                  // referencia) -- Historial/Documentos de
                                  // registro_detail_screen.dart y
                                  // elemento_detail_screen.dart siguen con
                                  // IosSection, esto es solo para Inicio.
                                  ...elementos.map(
                                    (e) => _ElementoRow(
                                      casa: widget.casa,
                                      elemento: e,
                                      ubicacion:
                                          nombrePorHabitacion[e.habitacionId],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      );
                    },
                  );
                },
              ),
              ),
            ),
            // Encima del listado: se dibuja por delante y recibe los toques
            // de sus botones.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _CabeceraNavy(
                casa: widget.casa,
                scroll: _scrollCtrl,
                topPadding: topPadding,
                alturaExpandida: alturaExpandida,
                alturaCompacta: alturaCompacta,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Solicitudes de profesionales" (Fase 2, noviembre 2026): un profesional
/// quiere vincular un trabajo privado suyo a esta cuenta. Espejo de
/// "Invitaciones pendientes" en inicio_pro_tab.dart, pero solo se muestra
/// si hay alguna -- a diferencia de Inicio Pro, aquí no tiene sentido un
/// bloque permanente de "no tienes solicitudes" (CEO: "destacar lo que de
/// verdad necesita atención"). Al aceptar, se usa SIEMPRE la casa que se
/// está viendo (widget.casa) -- si el propietario tiene más de una casa y
/// quiere este trabajo en otra, tiene que cambiar de casa primero.
class _SolicitudesProfesionales extends StatelessWidget {
  const _SolicitudesProfesionales({required this.casa});

  final Casa casa;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<InvitacionHogar>>(
      stream: InvitacionHogarService.streamPendientesParaMi(),
      builder: (context, snapshot) {
        final solicitudes = snapshot.data ?? const [];
        if (solicitudes.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Solicitudes de profesionales',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 8),
              ...solicitudes.map(
                (s) => _SolicitudProfesionalCard(solicitud: s, casa: casa),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SolicitudProfesionalCard extends StatefulWidget {
  const _SolicitudProfesionalCard({
    required this.solicitud,
    required this.casa,
  });

  final InvitacionHogar solicitud;
  final Casa casa;

  @override
  State<_SolicitudProfesionalCard> createState() =>
      _SolicitudProfesionalCardState();
}

class _SolicitudProfesionalCardState extends State<_SolicitudProfesionalCard> {
  bool _respondiendo = false;

  /// Antes de aceptar, el propietario elige a qué Elemento pertenece este
  /// trabajo -- uno ya existente (p.ej. "Pérgolas", si el trabajo es una
  /// reparación de algo que ya tenía registrado) o uno nuevo. Sin esto,
  /// aceptar creaba SIEMPRE un Elemento nuevo con el título del trabajo,
  /// duplicando Elementos que ya existían (hallazgo de uso real, noviembre
  /// 2026). Si es nuevo, se pide su nombre y su habitación y el trabajo va
  /// dentro como evento (prueba del CEO, 2026-12-05: antes el elemento nuevo
  /// se llamaba como el trabajo, «reparación tele»).
  Future<void> _elegirElementoYAceptar() async {
    final elementos = await ElementoService.streamElementos(
      widget.casa.id,
    ).first;
    if (!mounted) return;
    // "null" explícito = crear uno nuevo; el modal se cierra sin elegir
    // (pop sin valor) = cancelar, no se acepta nada todavía.
    final eligeCrearNuevo = Object();
    final elegido = await showModalBottomSheet<Object?>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: ReparaSpace.s3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s4),
                child: Text(
                  '¿A qué elemento pertenece "${widget.solicitud.titulo}"?',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
              ),
              const SizedBox(height: ReparaSpace.s2),
              ListTile(
                leading: Icon(Icons.add, color: ctx.colors.brand),
                title: const Text('Crear un elemento nuevo'),
                onTap: () => Navigator.pop(ctx, eligeCrearNuevo),
              ),
              if (elementos.isNotEmpty) ...[
                const Divider(height: 1),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final e in elementos)
                        IosRow(
                          icon: Icons.inventory_2_outlined,
                          iconColor: ctx.colors.brand,
                          title: e.nombre,
                          onTap: () => Navigator.pop(ctx, e.id),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (elegido == null || !mounted) return;
    if (elegido != eligeCrearNuevo) {
      await _responder(true, elementoId: elegido as String);
      return;
    }
    final List<Habitacion> habitaciones;
    try {
      habitaciones = await HabitacionService.streamHabitaciones(
        widget.casa.id,
      ).first;
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudieron cargar las habitaciones.',
          error: e,
          stackTrace: st,
        );
      }
      return;
    }
    if (!mounted) return;
    final nuevo = await pedirNuevoElementoParaSolicitud(
      context,
      tituloTrabajo: widget.solicitud.titulo,
      habitaciones: habitaciones,
    );
    if (nuevo == null || !mounted) return;
    await _responder(
      true,
      nuevoElemento: nuevo,
      ordenHabitacionNueva: habitaciones.length,
    );
  }

  Future<void> _responder(
    bool aceptar, {
    String? elementoId,
    NuevoElementoSolicitud? nuevoElemento,
    int ordenHabitacionNueva = 0,
  }) async {
    setState(() => _respondiendo = true);
    try {
      var habitacionId = nuevoElemento?.habitacionId;
      final habitacionNueva = nuevoElemento?.habitacionNuevaNombre;
      if (habitacionNueva != null) {
        habitacionId = await HabitacionService.crear(
          widget.casa.id,
          habitacionNueva,
          orden: ordenHabitacionNueva,
        );
      }
      final vinculo = await InvitacionHogarService.responder(
        widget.solicitud.id,
        aceptar: aceptar,
        casaId: aceptar ? widget.casa.id : null,
        elementoId: elementoId,
        elementoNombre: nuevoElemento?.nombre,
        habitacionId: habitacionId,
      );
      if (aceptar && vinculo != null && mounted) {
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => RegistroDetailScreen(
              casa: widget.casa,
              elementoId: vinculo.elementoId,
              registroId: vinculo.registroId,
            ),
          ),
        );
      }
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo responder a la solicitud.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _respondiendo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: ReparaSpace.s2),
      child: Padding(
        padding: const EdgeInsets.all(ReparaSpace.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.solicitud.titulo,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: ReparaSpace.s1),
            Text(
              widget.solicitud.profesionalNombre != null
                  ? 'De ${widget.solicitud.profesionalNombre}. Se guardará en "${widget.casa.nombre}".'
                  : 'Se guardará en "${widget.casa.nombre}".',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: ReparaSpace.s3),
            _respondiendo
                ? const Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _responder(false),
                          child: const Text('Rechazar'),
                        ),
                      ),
                      const SizedBox(width: ReparaSpace.s2),
                      Expanded(
                        child: FilledButton(
                          onPressed: _elegirElementoYAceptar,
                          child: const Text('Aceptar'),
                        ),
                      ),
                    ],
                  ),
          ],
        ),
      ),
    );
  }
}

enum _TipoAviso { garantia, revision }

/// Un único aviso puntual a mostrar -- nunca más de uno, para no convertir
/// Inicio en una lista de alertas (CEO: "destacar lo que de verdad necesita
/// atención, sin convertir todo en alerta").
class _Aviso {
  const _Aviso({
    required this.tipo,
    required this.elemento,
    required this.dias,
  });
  final _TipoAviso tipo;
  final Elemento elemento;
  final int dias;
}

/// Elige el aviso más urgente entre garantías y revisiones -- ninguna de las
/// dos listas llega ordenada desde ElementoService (son solo un `where`, sin
/// orderBy), así que se ordena aquí mismo, en memoria, sin ninguna consulta
/// nueva. "Más urgente" = menos días quedan (o más días de retraso si ya
/// pasó la fecha).
_Aviso? _avisoMasUrgente(List<Elemento> garantias, List<Elemento> revisiones) {
  final ahora = DateTime.now();
  _Aviso? mejor;
  for (final e in garantias) {
    final dias = e.garantiaHasta!.difference(ahora).inDays;
    if (mejor == null || dias < mejor.dias) {
      mejor = _Aviso(tipo: _TipoAviso.garantia, elemento: e, dias: dias);
    }
  }
  for (final e in revisiones) {
    final dias = e.proximoMantenimiento!.difference(ahora).inDays;
    if (mejor == null || dias < mejor.dias) {
      mejor = _Aviso(tipo: _TipoAviso.revision, elemento: e, dias: dias);
    }
  }
  return mejor;
}

/// Resumen de Inicio: las cuatro tarjetas (Garantías, Revisiones, En curso,
/// Citas), el aviso más urgente, el buscador y «Tus accesos rápidos»
/// (rediseño de Inicio, CEO 2026-12-16). Nunca se inventa un mensaje: todo
/// sale de los mismos datos reales que ya alimentaban las tarjetas, en una
/// sola carga.
///
/// La carga se guarda en el estado y solo se repite al volver a Inicio
/// ([refreshTick]) o al cambiar de casa -- antes se relanzaba en cada
/// reconstrucción (p. ej. con cada letra del buscador, que ahora vive aquí
/// dentro), y las tarjetas parpadeaban a 0 mientras tanto.
class _ResumenCasa extends StatefulWidget {
  const _ResumenCasa({
    required this.casa,
    required this.buscador,
    this.refreshTick,
    this.onVerCasa,
  });

  final Casa casa;
  final Widget buscador;
  final ValueListenable<int>? refreshTick;
  final VoidCallback? onVerCasa;

  @override
  State<_ResumenCasa> createState() => _ResumenCasaState();
}

class _ResumenCasaState extends State<_ResumenCasa> {
  late Future<List<Object>> _carga = _cargar();

  Future<List<Object>> _cargar() {
    final casaId = widget.casa.id;
    return Future.wait<Object>([
      ElementoService.conGarantiaProximaAVencer(casaId),
      ElementoService.conRevisionPendiente(casaId),
      ElementoService.registrosConTrabajoPendiente(casaId),
      ElementoService.conGarantia(casaId),
      ElementoService.conMantenimientoConfigurado(casaId),
      // Cuarta tarjeta «Citas» (prueba del padre del CEO, diciembre
      // 2026): todas las citas pendientes de la casa.
      ElementoService.citasPendientes(casaId),
    ]);
  }

  void _recargar() => setState(() => _carga = _cargar());

  @override
  void initState() {
    super.initState();
    widget.refreshTick?.addListener(_recargar);
  }

  @override
  void didUpdateWidget(_ResumenCasa old) {
    super.didUpdateWidget(old);
    if (old.refreshTick != widget.refreshTick) {
      old.refreshTick?.removeListener(_recargar);
      widget.refreshTick?.addListener(_recargar);
    }
    if (old.casa.id != widget.casa.id) _carga = _cargar();
  }

  @override
  void dispose() {
    widget.refreshTick?.removeListener(_recargar);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final casa = widget.casa;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, ReparaSpace.s4),
      child: FutureBuilder<List<Object>>(
        future: _carga,
        builder: (context, snapshot) {
          // "garantias"/"revisiones" (próximas a vencer/pendientes) deciden
          // el aviso urgente y el resaltado de la tarjeta -- el NÚMERO usa
          // el total real guardado (CEO, noviembre 2026: una garantía para
          // dentro de mucho también cuenta).
          final datos = snapshot.data;
          final garantias = (datos?[0] as List<Elemento>?) ?? const [];
          final revisiones = (datos?[1] as List<Elemento>?) ?? const [];
          final pendientes =
              (datos?[2]
                  as List<
                    ({
                      Elemento elemento,
                      String registroId,
                      String registroTitulo,
                      DateTime fecha,
                      String? fotoUrl,
                    })
                  >?) ??
              const [];
          final garantiasTotal = (datos?[3] as List<Elemento>?) ?? const [];
          final revisionesTotal = (datos?[4] as List<Elemento>?) ?? const [];
          final citas = (datos?[5] as List<CitaPendienteHogar>?) ?? const [];
          final avisoMasUrgente = _avisoMasUrgente(garantias, revisiones);
          final hoy = DateTime.now();
          final inicioHoy = DateTime(hoy.year, hoy.month, hoy.day);
          final garantiasEnVigor = garantiasTotal
              .where(
                (e) =>
                    e.garantiaHasta != null &&
                    !e.garantiaHasta!.isBefore(inicioHoy),
              )
              .toList();

          void abrirGarantias() => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => GarantiasProximasScreen(
                casa: casa,
                elementos: garantiasEnVigor,
                titulo: 'Garantías en vigor',
              ),
            ),
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _StatCard(
                      icon: Icons.verified_user_outlined,
                      escudo: true,
                      fondo: 1,
                      // Garantías EN VIGOR (CEO, 2026-12-16): una sola cifra
                      // en Inicio; las caducadas siguen en cada elemento.
                      numero: garantiasEnVigor.length,
                      etiqueta: 'Garantías',
                      destacado: garantias.isNotEmpty,
                      onTap: abrirGarantias,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatCard(
                      icon: Icons.build_outlined,
                      fondo: 2,
                      numero: revisionesTotal.length,
                      etiqueta: 'Revisiones',
                      destacado: revisiones.isNotEmpty,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RevisionesPendientesScreen(
                            casa: casa,
                            elementos: revisionesTotal,
                            titulo: 'Todo el mantenimiento',
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatCard(
                      icon: Icons.history,
                      fondo: 3,
                      numero: pendientes.length,
                      etiqueta: 'En curso',
                      destacado: pendientes.isNotEmpty,
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => TrabajosPendientesScreen(
                            casa: casa,
                            items: pendientes,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatCard(
                      key: const ValueKey('inicio-tarjeta-citas'),
                      icon: Icons.calendar_month_outlined,
                      fondo: 4,
                      numero: citas.length,
                      etiqueta: 'Citas',
                      destacado: citas.isNotEmpty,
                      // .then(_recargar) (CEO, 2026-12-17): la pantalla de
                      // Citas pendientes ya se recarga sola al confirmar,
                      // rechazar o proponer otra fecha, pero esta tarjeta
                      // de Inicio sigue viniendo del Future cacheado de
                      // _cargar() -- sin esto, el número de "Citas" se
                      // quedaba con la cuenta vieja hasta cerrar y reabrir
                      // la app.
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => CitasPendientesScreen(
                            casa: casa,
                            items: citas,
                          ),
                        ),
                      ).then((_) => _recargar()),
                    ),
                  ),
                ],
              ),
              // Orden de la referencia del CEO (2026-12-29): tarjetas,
              // aviso, buscador, «Tus accesos rápidos» y «Garantías
              // activas». El buscador sigue filtrando «Tus elementos».
              if (avisoMasUrgente != null) ...[
                const SizedBox(height: ReparaSpace.s4),
                _BannerAviso(casa: casa, aviso: avisoMasUrgente),
              ],
              const SizedBox(height: ReparaSpace.s4),
              widget.buscador,
              // «Ver todos» lleva a todo lo que hay en la vivienda (pestaña
              // Casa), no solo al expediente.
              const SizedBox(height: ReparaSpace.s4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tus accesos rápidos',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.onVerCasa != null)
                    TextButton(
                      key: const ValueKey('inicio-ver-todos'),
                      onPressed: widget.onVerCasa,
                      child: const Text(textoVerTodosAccesos, maxLines: 1),
                    ),
                ],
              ),
              const SizedBox(height: ReparaSpace.s1),
              _TarjetaExpediente(casa: casa),
              const SizedBox(height: ReparaSpace.s2),
              // Acceso fijo al código de un profesional (decisión del CEO,
              // 2026-12-23), con el mismo aspecto que el expediente.
              _TarjetaAcceso(
                key: const ValueKey('inicio-codigo-profesional'),
                miniatura: const _MiniaturaAcceso(
                  icono: Icons.vpn_key_outlined,
                ),
                titulo: textoCodigoProfesional,
                subtitulo: '¿Te ha mandado uno por WhatsApp? Escríbelo aquí',
                iconoSubtitulo: Icons.chat_outlined,
                onTap: () => anadirTrabajoConCodigo(context, casa: casa),
              ),
              if (garantiasEnVigor.isNotEmpty) ...[
                const SizedBox(height: ReparaSpace.s3),
                TarjetaGarantiasActivas(
                  key: const ValueKey('inicio-garantias-activas'),
                  enVigor: garantiasEnVigor.length,
                  onTap: abrirGarantias,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Enlace de «Tus accesos rápidos» a la pestaña Casa (antes «Ver más ›»).
const textoVerTodosAccesos = 'Ver todos ›';

/// «Garantías activas» (referencia del CEO, 2026-12-29): tarjeta azul
/// marino con la foto de la cabecera atenuada detrás, escudo, el número de
/// garantías en vigor y «Ver detalles →». Lleva al mismo sitio que la
/// tarjeta «Garantías» de arriba. Solo se muestra si hay alguna en vigor.
class TarjetaGarantiasActivas extends StatelessWidget {
  const TarjetaGarantiasActivas({
    required this.enVigor,
    required this.onTap,
    super.key,
  });

  final int enVigor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(16);
    const sombra = [Shadow(color: Color(0x66000000), blurRadius: 6)];
    return Semantics(
      button: true,
      label: 'Garantías activas: $enVigor en vigor. Ver detalles',
      excludeSemantics: true,
      child: Material(
        color: const Color(0xFF13294B),
        borderRadius: radio,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Positioned.fill(
                child: Image.asset(
                  fondoCabeceraSegunTema(context),
                  fit: BoxFit.cover,
                  alignment: const Alignment(0.6, 0),
                  cacheWidth: 900,
                  errorBuilder: (context, error, stackTrace) =>
                      const SizedBox.shrink(),
                ),
              ),
              // Velo azul marino: más denso a la izquierda, donde va el texto
              // (texto blanco con contraste AA sobre cualquier foto).
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [Color(0xF2102340), Color(0xCC102340)],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                child: Row(
                  children: [
                    const Icon(
                      Icons.verified_user_outlined,
                      size: 34,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Garantías activas',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              shadows: sombra,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$enVigor en vigor',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 13,
                              shadows: sombra,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Encoge si no cabe (375 pt, texto grande).
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(ReparaRadius.pill),
                        border: Border.all(color: Colors.white, width: 1.2),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Ver detalles',
                            maxLines: 1,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(Icons.arrow_forward, size: 14, color: Colors.white),
                        ],
                      ),
                    ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Buscador redondeado de Inicio -- la misma búsqueda de siempre (filtra
/// «Tus elementos» por nombre), con el aspecto de la demo aprobada.
class _Buscador extends StatelessWidget {
  const _Buscador({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    // Blanco con borde fino, como en la referencia del CEO (2026-12-29); en
    // oscuro, la superficie oscura con el borde del tema.
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final borde = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(
        color: oscuro
            ? context.colors.border
            : const Color(0xFF142846).withValues(alpha: 0.14),
      ),
    );
    return TextField(
      key: const ValueKey('inicio-buscador'),
      controller: controller,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Buscar en tu vivienda...',
        prefixIcon: Icon(Icons.search, size: 22, color: context.colors.inkMuted),
        filled: true,
        fillColor: context.colors.surface,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: borde,
        enabledBorder: borde,
        focusedBorder: borde.copyWith(
          borderSide: BorderSide(color: context.colors.brand, width: 1.5),
        ),
      ),
      onChanged: onChanged,
    );
  }
}

/// Acceso al expediente completo de la vivienda, con la foto de la
/// cabecera (CEO, 2026-12-16): sustituye a «Tus accesos rápidos», que
/// repetían Garantías y la pestaña Casa.
class _TarjetaExpediente extends StatelessWidget {
  const _TarjetaExpediente({required this.casa});

  final Casa casa;

  @override
  Widget build(BuildContext context) {
    return _TarjetaAcceso(
      key: const ValueKey('inicio-acceso-expediente'),
      miniatura: const _MiniaturaAcceso(),
      titulo: 'Expediente de tu vivienda',
      subtitulo: casa.nombre,
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ExpedienteViviendaScreen(casa: casa)),
      ),
    );
  }
}

/// Miniatura de un acceso rápido: la foto de la cabecera con las esquinas
/// redondeadas (referencia del CEO, 2026-12-29). Con [icono], encima un
/// círculo azul marino con ese icono, para distinguir el acceso.
class _MiniaturaAcceso extends StatelessWidget {
  const _MiniaturaAcceso({this.icono});

  final IconData? icono;

  static const double ancho = 104;
  static const double alto = 70;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: ancho,
        height: alto,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              fondoCabeceraSegunTema(context),
              fit: BoxFit.cover,
              cacheWidth: 312,
              errorBuilder: (context, error, stackTrace) => ColoredBox(
                color: context.colors.brandTint,
                child: Icon(Icons.house_outlined, color: context.colors.brand),
              ),
            ),
            if (icono != null) ...[
              const ColoredBox(color: Color(0x660C182C)),
              Center(
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: context.colors.brandStrong,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Icon(icono, size: 18, color: Colors.white),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TarjetaAcceso extends StatelessWidget {
  const _TarjetaAcceso({
    required this.miniatura,
    required this.titulo,
    required this.subtitulo,
    required this.onTap,
    this.iconoSubtitulo = Icons.home_outlined,
    super.key,
  });

  final Widget miniatura;
  final String titulo;
  final String subtitulo;
  final IconData iconoSubtitulo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: decoracionTarjetaInicio(context),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 9, 14, 9),
            child: Row(
              children: [
                miniatura,
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titulo,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700, fontSize: 17),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            iconoSubtitulo,
                            size: 15,
                            color: context.colors.inkMuted,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              subtitulo,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(color: context.colors.inkMuted),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: context.colors.ink,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Mismo alto que el AppBar de Casa (toolbarHeight: 68 en casa_tab.dart),
// para que la barra compacta de Inicio y la de Casa coincidan al cambiar
// de pestaña. Nivel superior (no dentro de _CabeceraNavy, que es privada)
// para que _TransicionFotoCabecera (casa_gate_screen.dart, "la foto del
// login vuela hasta la cabecera", noviembre 2026) calcule exactamente el
// mismo tamaño de destino sin repetir ningún número a mano.
const double alturaFilaIconosCabecera = 68;

double alturaCabeceraCompacta(double topPadding) =>
    topPadding + alturaFilaIconosCabecera;

/// Alto del arranque redondeado de la hoja blanca que se monta sobre la
/// foto (rediseño de Inicio, CEO 2026-12-16).
const double radioHojaInicio = 16; // antes 28 (CEO, 2026-12-17): seguía
// viéndose mucho espacio en blanco entre la foto y la fila de iconos.

/// Altura del bloque «Hola, <nombre>» + «Tu hogar, siempre en orden» + el
/// selector de vivienda, estimada a partir de los tamaños de letra (y la
/// escala de texto del sistema), más el arranque de la hoja. Con la barra
/// de estado de un iPhone, la cabecera expandida mide unos 260-280 pt. Si
/// se queda algo corta, el bloque se recorta abajo en vez de desbordar.
double _alturaBloqueSaludoCabecera(TextScaler textScaler) =>
    4 + // separación con la fila de iconos
    textScaler.scale(30) * 1.2 + // «Hola, Luis»
    4 +
    textScaler.scale(15) * 1.35 + // «Tu hogar, siempre en orden»
    14 +
    _altoSelectorVivienda + // selector de vivienda
    8 + // aire bajo el selector (CEO 2026-12-16: menos que antes, se veía
    // demasiado espacio en blanco hasta la fila de iconos)
    radioHojaInicio; // la hoja se monta sobre la foto

double alturaCabeceraExpandida({
  required double topPadding,
  required TextScaler textScaler,
  // Se mantiene por compatibilidad con casa_gate_screen.dart: «Hola» y
  // «Hola, <nombre>» ocupan lo mismo (una sola línea).
  required bool conNombre,
}) =>
    alturaCabeceraCompacta(topPadding) +
    _alturaBloqueSaludoCabecera(textScaler);

// Fondo fotográfico del LOGIN -- lo sigue usando la transición de
// casa_gate_screen.dart («la foto del login vuela hasta la cabecera»), que
// termina con un fundido sobre la cabecera real de Inicio.
const String fondoCabeceraInicio = 'assets/images/login_background.jpg';

// Versión nocturna de la misma foto para modo oscuro (noviembre 2026) --
// también es la que usa el login en oscuro (main.dart).
const String fondoCabeceraInicioOscuro =
    'assets/images/login_background_dark.png';

/// Fondo de las cuatro tarjetas de Inicio ([n] de 1 a 4), de día o de noche.
/// Cambiar la foto = sustituir el archivo.
String fondoTarjetaInicio(int n, {required bool oscuro}) =>
    'assets/images/inicio_tarjeta_${n}_${oscuro ? 'noche' : 'dia'}.jpg';

/// Foto del login según el tema (ver [fondoCabeceraInicio]). La usan
/// también, como miniatura, los accesos rápidos y, de fondo, la tarjeta
/// «Garantías activas»: al poner una foto nueva en ese archivo, cambia en
/// todos los sitios.
String fondoCabeceraSegunTema(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? fondoCabeceraInicioOscuro
    : fondoCabeceraInicio;

/// Velo vertical de la transición de casa_gate_screen.dart (sin cambios).
const List<double> paradasVeloCabecera = [0.0, 0.45, 1.0];

List<Color> coloresVeloCabecera(BuildContext context, double intensidad) {
  final oscuro = Theme.of(context).brightness == Brightness.dark;
  final alphas = oscuro ? const [0.30, 0.05, 0.60] : const [0.35, 0.10, 0.62];
  return [
    for (final a in alphas) Colors.black.withValues(alpha: a * intensidad),
  ];
}

/// Cabecera de Inicio -- rediseño visual (CEO, 2026-12-16, demo aprobada):
/// foto grande de una casa a todo el ancho con un degradado oscuro a la
/// izquierda para que se lea el texto; arriba, el logo (casa + «REPARA») y
/// notificaciones + ajustes en círculos translúcidos; debajo, «Hola,
/// <nombre>», «Tu hogar, siempre en orden» y el selector de vivienda; abajo
/// del todo, el arranque redondeado de la hoja blanca del listado.
///
/// EL FUNDIDO AL HACER SCROLL ES EL DE SIEMPRE (pedido expreso del CEO): la
/// cabecera sigue superpuesta al ListView en un Stack y escucha su
/// ScrollController con un AnimatedBuilder; con el mismo `t` (offset /
/// recorrido, 0 expandida → 1 compacta), se encoge hasta la barra compacta
/// (alturaCabeceraCompacta), el bloque del saludo sube 16 pt y se desvanece
/// con la misma curva (1 - 1,8·t), una capa del azul de la barra tapa la
/// foto con opacidad t hasta quedar el azul liso del AppBar de Casa, aparece
/// «Inicio» centrado ((t - 0,6) / 0,4) y la sombra crece con t. Lo único
/// nuevo: el arranque de la hoja (que se aplana con 1 - t, igual que antes
/// el redondeado inferior) y el texto «REPARA» del logo, que se va a la vez
/// que aparece «Inicio» para no chocar con él.
class _CabeceraNavy extends StatelessWidget {
  const _CabeceraNavy({
    required this.casa,
    required this.scroll,
    required this.topPadding,
    required this.alturaExpandida,
    required this.alturaCompacta,
  });

  final Casa casa;
  final ScrollController scroll;
  final double topPadding;
  final double alturaExpandida;
  final double alturaCompacta;

  static const _sombraTexto = [
    Shadow(color: Color(0x59000000), blurRadius: 8, offset: Offset(0, 1)),
  ];

  @override
  Widget build(BuildContext context) {
    final nombreUsuario = nombreUsuarioActualEnCasa(casa);
    final conNombre = nombreUsuario != null && nombreUsuario.isNotEmpty;
    final recorrido = alturaExpandida - alturaCompacta;
    final alturaBloque = recorrido;
    final colorHoja = colorHojaInicio(context);

    return AnimatedBuilder(
      animation: scroll,
      builder: (context, _) {
        final offset = scroll.hasClients ? scroll.offset : 0.0;
        // t = 0 → expandida, t = 1 → compacta. El rebote hacia abajo
        // (offset negativo) la deja expandida, sin estirarla.
        final t = recorrido <= 0 ? 1.0 : (offset / recorrido).clamp(0.0, 1.0);
        // El texto se va antes de que la cabecera acabe de encogerse, para
        // que nunca se vea aplastado.
        final opacidadSaludo = (1 - t * 1.8).clamp(0.0, 1.0);
        // "Inicio" aparece al final de la transición, cuando el saludo ya
        // se ha ido.
        final opacidadTitulo = ((t - 0.6) / 0.4).clamp(0.0, 1.0);
        // Compacta, la foto queda tapada por el mismo azul liso del AppBar
        // de Casa (mismo origen: el tema de AppBar).
        final colorBarra =
            Theme.of(context).appBarTheme.backgroundColor ??
            context.colors.brandStrong;
        final finDegradado = Theme.of(context).brightness == Brightness.dark
            ? Color.lerp(context.colors.brandStrong, context.colors.brand, 0.3)!
            : context.colors.brand;
        // Arranque de la hoja: se aplana a la vez que se compacta.
        final altoHoja = radioHojaInicio * (1 - t);

        return Container(
          width: double.infinity,
          height: alturaExpandida - recorrido * t,
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15 * t),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  fondoCabeceraSegunTema(context),
                  fit: BoxFit.cover,
                  // Centrada, como antes del rediseño (CEO, 2026-12-16): con
                  // topCenter solo se veían el cielo y el árbol, y la casa
                  // quedaba cortada.
                  alignment: Alignment.center,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                  // Degradado de marca si el recurso no está disponible
                  // (p.ej. el monolito de desarrollo) -- nunca una pantalla
                  // rota.
                  errorBuilder: (context, error, stackTrace) => DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [context.colors.brandStrong, finDegradado],
                      ),
                    ),
                  ),
                ),
                // Degradado oscuro a la izquierda (demo aprobada), para que
                // se lean el saludo y el selector sobre cualquier foto.
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Color(0x8C0C182C),
                        Color(0x400C182C),
                        Color(0x000C182C),
                      ],
                      stops: [0.0, 0.55, 0.8],
                    ),
                  ),
                ),
                // Un poco de sombra arriba para la hora y los iconos.
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x40000000), Color(0x00000000)],
                      stops: [0.0, 0.35],
                    ),
                  ),
                ),
                ColoredBox(color: colorBarra.withValues(alpha: t)),
                // Arranque redondeado de la hoja blanca (el resto de la
                // hoja es el fondo del listado, justo debajo).
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: altoHoja,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colorHoja,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(altoHoja),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.only(top: topPadding),
                  child: Column(
                    children: [
                      // Fila del logo y los botones: siempre visible, con
                      // "Inicio" centrado cuando está compacta.
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                        child: SizedBox(
                          height: alturaFilaIconosCabecera,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              ExcludeSemantics(
                                excluding: opacidadTitulo == 0,
                                child: Opacity(
                                  opacity: opacidadTitulo,
                                  child: Text(
                                    'Inicio',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ),
                              ),
                              Row(
                                children: [
                                  // El logo hace lo que hacía el icono de
                                  // casa de antes: volver arriba del todo.
                                  Semantics(
                                    button: true,
                                    label: 'Repara. Volver arriba',
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () => scroll.animateTo(
                                        0,
                                        duration: const Duration(
                                          milliseconds: 350,
                                        ),
                                        curve: Curves.easeOutCubic,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 6,
                                        ),
                                        child: ExcludeSemantics(
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.home_outlined,
                                                color: Colors.white,
                                                size: 30,
                                              ),
                                              // «REPARA» junto a la casa, como
                                              // en la referencia del CEO
                                              // (2026-12-29); se va a la vez
                                              // que aparece «Inicio».
                                              Opacity(
                                                opacity: 1 - opacidadTitulo,
                                                child: const Padding(
                                                  padding: EdgeInsets.only(
                                                    left: 6,
                                                  ),
                                                  child: Text(
                                                    'REPARA',
                                                    maxLines: 1,
                                                    style: TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 17,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      letterSpacing: 1.2,
                                                      shadows: _sombraTexto,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  _BotonCircularCabecera(
                                    child: BotonNotificaciones(
                                      modoPro: false,
                                      casa: casa,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  _BotonCircularCabecera(
                                    child: BotonAjustes(casa: casa),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Saludo + selector de vivienda: se encoge, sube y se
                      // desvanece (mismo mecanismo de siempre).
                      Expanded(
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.topLeft,
                            minHeight: alturaBloque,
                            maxHeight: alturaBloque,
                            child: ExcludeSemantics(
                              excluding: opacidadSaludo == 0,
                              child: IgnorePointer(
                                ignoring: opacidadSaludo == 0,
                                child: Opacity(
                                  opacity: opacidadSaludo,
                                  child: Transform.translate(
                                    offset: Offset(0, -16 * t),
                                    child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        20,
                                        4,
                                        20,
                                        8 + radioHojaInicio,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            conNombre
                                                ? 'Hola, $nombreUsuario'
                                                : 'Hola',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 30,
                                              height: 1.2,
                                              fontWeight: FontWeight.w700,
                                              shadows: _sombraTexto,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          const Text(
                                            'Tu hogar, siempre en orden',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w500,
                                              shadows: _sombraTexto,
                                            ),
                                          ),
                                          const SizedBox(height: 14),
                                          _SelectorVivienda(casa: casa),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Zona de 44 pt para notificaciones y ajustes (los botones de siempre,
/// BotonNotificaciones y BotonAjustes, con su punto/contador). Iconos
/// blancos sin círculo de fondo (CEO, 2026-12-16).
class _BotonCircularCabecera extends StatelessWidget {
  const _BotonCircularCabecera({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 44,
      height: 44,
      child: IconTheme.merge(
        data: const IconThemeData(color: Colors.white, size: 22),
        child: Center(child: child),
      ),
    );
  }
}

const _valorAnadirVivienda = '__anadir_vivienda__';

/// Alto de la píldora de la vivienda (también cuenta en el alto de la
/// cabecera, ver [_alturaBloqueSaludoCabecera]).
const double _altoSelectorVivienda = 36;

/// Píldora translúcida con la vivienda actual (rediseño de Inicio, CEO
/// 2026-12-16). Al tocarla se despliega un menú con todas las viviendas
/// del usuario (nombre + una línea secundaria, marca en la actual) y, al
/// final, «Añadir vivienda», que abre el mismo alta de «Tu vivienda»
/// ([crearOtraCasaConDialogo]). Elegir una vivienda la cambia igual que
/// hoy (CasaService.cambiarCasaActiva; CasaGateScreen abre la nueva).
class _SelectorVivienda extends StatefulWidget {
  const _SelectorVivienda({required this.casa});

  final Casa casa;

  @override
  State<_SelectorVivienda> createState() => _SelectorViviendaState();
}

class _SelectorViviendaState extends State<_SelectorVivienda> {
  bool _ocupado = false;
  bool _abierto = false;

  Future<List<Casa>> _misCasas() async {
    final ids = await CasaService.streamCasaIds().first;
    final lista = await Future.wait([
      for (final id in ids.isEmpty ? [widget.casa.id] : ids)
        CasaService.obtenerCasa(id),
    ]);
    final casas = lista.whereType<Casa>().toList();
    return casas.isEmpty ? [widget.casa] : casas;
  }

  Future<void> _abrir() async {
    if (_ocupado || _abierto) return;
    final caja = context.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (caja == null || overlay == null) return;
    setState(() => _abierto = true);
    List<Casa> casas;
    try {
      casas = await _misCasas();
    } catch (e, st) {
      if (mounted) {
        setState(() => _abierto = false);
        AppError.show(
          context,
          'No se pudieron cargar tus viviendas.',
          error: e,
          stackTrace: st,
        );
      }
      return;
    }
    if (!mounted) return;
    final origen = caja.localToGlobal(
      Offset(0, caja.size.height + 6),
      ancestor: overlay,
    );
    final elegido = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        origen.dx,
        origen.dy,
        overlay.size.width - origen.dx,
        0,
      ),
      color: context.colors.surface,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      constraints: const BoxConstraints(minWidth: 268, maxWidth: 300),
      items: [
        PopupMenuItem<String>(
          enabled: false,
          height: 32,
          child: Text(
            'TUS VIVIENDAS',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: context.colors.inkMuted,
              letterSpacing: 0.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        for (final c in casas)
          PopupMenuItem<String>(
            value: c.id,
            height: 56,
            child: _FilaVivienda(casa: c, actual: c.id == widget.casa.id),
          ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: _valorAnadirVivienda,
          height: 52,
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: context.colors.inkMuted),
                ),
                child: Icon(Icons.add, size: 18, color: context.colors.ink),
              ),
              const SizedBox(width: 12),
              Text(
                'Añadir vivienda',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ],
          ),
        ),
      ],
    );
    if (!mounted) return;
    setState(() => _abierto = false);
    if (elegido == null) return;
    if (elegido == _valorAnadirVivienda) {
      await crearOtraCasaConDialogo(
        context,
        onProcesando: (v) {
          if (mounted) setState(() => _ocupado = v);
        },
      );
      return;
    }
    if (elegido == widget.casa.id) return;
    setState(() => _ocupado = true);
    try {
      await CasaService.cambiarCasaActiva(elegido);
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo cambiar de casa.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      expanded: _abierto,
      label: 'Elegir vivienda: ${widget.casa.nombre}',
      excludeSemantics: true,
      child: Material(
        key: const ValueKey('inicio-selector-vivienda'),
        color: const Color(0xFF1E2D46).withValues(alpha: 0.55),
        shape: StadiumBorder(
          side: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _abrir,
          child: SizedBox(
            // Más baja (CEO, 2026-12-16): 36 en vez de 44.
            height: _altoSelectorVivienda,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 14, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.location_on, color: Colors.white, size: 18),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      widget.casa.nombre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (_ocupado)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  else
                    Icon(
                      _abierto
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilaVivienda extends StatelessWidget {
  const _FilaVivienda({required this.casa, required this.actual});

  final Casa casa;
  final bool actual;

  @override
  Widget build(BuildContext context) {
    final miembros = casa.members.length;
    // Línea secundaria con lo que ya sabemos de la casa (no hay dirección
    // ni tipo guardados): la actual se marca como tal; el resto, cuántos
    // miembros tiene.
    final secundaria = actual
        ? 'Vivienda actual'
        : miembros == 1
        ? '1 miembro'
        : '$miembros miembros';
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: context.colors.brandTint,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            Icons.house_outlined,
            size: 18,
            color: context.colors.brand,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                casa.nombre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(
                secundaria,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.colors.inkMuted,
                ),
              ),
            ],
          ),
        ),
        if (actual)
          Icon(Icons.check_rounded, color: context.colors.successText, size: 20),
      ],
    );
  }
}

/// Aviso puntual para lo más urgente de la casa -- garantía o revisión,
/// cualquiera que esté más cerca (o más atrasada). Solo aparece si hay algo
/// real que avisar (_avisoMasUrgente ya filtra por la ventana de aviso),
/// nunca se muestra vacío ni con un mensaje genérico.
class _BannerAviso extends StatelessWidget {
  const _BannerAviso({required this.casa, required this.aviso});

  final Casa casa;
  final _Aviso aviso;

  @override
  Widget build(BuildContext context) {
    final elemento = aviso.elemento;
    final dias = aviso.dias;
    final (icono, mensaje) = switch (aviso.tipo) {
      _TipoAviso.garantia => (
        Icons.verified_outlined,
        dias <= 0
            ? 'La garantía de "${elemento.nombre}" ya ha caducado.'
            : 'La garantía de "${elemento.nombre}" termina en $dias días.',
      ),
      _TipoAviso.revision => (
        Icons.build_circle_outlined,
        dias <= 0
            ? 'La revisión de "${elemento.nombre}" está atrasada.'
            : 'Toca revisar "${elemento.nombre}" en $dias días.',
      ),
    };
    // Franja ámbar con bombilla y flecha (rediseño de Inicio, CEO
    // 2026-12-16); el mensaje y el destino son los de siempre.
    // Azul informativo, como la referencia del CEO (2026-12-16); ámbar solo
    // si ya ha caducado o está atrasado, para no perder la urgencia.
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final urgente = dias <= 0;
    final colorTexto = oscuro
        ? (urgente ? context.colors.warningText : context.colors.ink)
        : const Color(0xFF2A2F38);
    final colorBombilla = urgente
        ? const Color(0xFFF5B82E)
        : context.colors.brand;
    return Material(
      key: const ValueKey('inicio-aviso'),
      color: urgente
          ? (oscuro
                ? context.colors.warning.withValues(alpha: 0.18)
                : const Color(0xFFFCEFD8))
          : (oscuro
                ? context.colors.brand.withValues(alpha: 0.22)
                : const Color(0xFFE3EDFB)),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                ElementoDetailScreen(casa: casa, elementoId: elemento.id),
          ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Semantics(
                  label: icono == Icons.verified_outlined
                      ? 'Aviso de garantía'
                      : 'Aviso de revisión',
                  child: Icon(
                    urgente ? Icons.lightbulb : Icons.lightbulb_outline,
                    size: 24,
                    color: colorBombilla,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    mensaje,
                    style: TextStyle(
                      color: colorTexto,
                      fontWeight: FontWeight.w500,
                      fontSize: 14,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, color: colorTexto, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tarjeta propia por métrica (rediseño visual, noviembre 2026) -- antes las
/// tres vivían como tercios de una única Card con divisores internos; ahora
/// cada una es su propia tarjeta redondeada, con fondo tenue siempre (CEO:
/// "rediseño sobre una referencia con las 3 tarjetas siempre coloreadas",
/// antes solo se teñía con [destacado]) -- reutiliza el mismo [iconColor]
/// semántico que ya tenía cada métrica, solo como fondo en vez de solo como
/// icono. [destacado] (hay algo real que mirar) ahora solo pone el número
/// en negrita extra/con el color de la métrica, en vez de decidir si hay
/// fondo o no.
class _StatCard extends StatelessWidget {
  const _StatCard({
    super.key,
    required this.icon,
    required this.numero,
    required this.etiqueta,
    required this.destacado,
    required this.fondo,
    required this.onTap,
    this.escudo = false,
  });

  final IconData icon;
  final int numero;
  final String etiqueta;
  final bool destacado;

  /// 1..4: recorte desenfocado de la foto de la cabecera (día/noche según
  /// el tema) -- assets/images/inicio_tarjeta_<n>_<dia|noche>.jpg.
  final int fondo;
  final VoidCallback onTap;

  /// Garantías: escudo marino relleno con el contorno y el check en blanco.
  final bool escudo;

  @override
  Widget build(BuildContext context) {
    // Tarjeta con foto (CEO, 2026-12-16, sobre su referencia): recorte
    // desenfocado de la casa, velo oscuro, icono y nombre en blanco, sin
    // flecha. El número de siempre, discreto en una pastilla blanca.
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final asset = fondoTarjetaInicio(fondo, oscuro: oscuro);
    const sombra = [Shadow(color: Color(0x99000000), blurRadius: 6)];
    return Material(
      color: context.colors.brandStrong,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      elevation: 2,
      shadowColor: Colors.black.withValues(alpha: 0.25),
      child: InkWell(
        onTap: onTap,
        child: Semantics(
          label: '$etiqueta: $numero',
          button: true,
          excludeSemantics: true,
          // Cuadrada, como en la referencia del CEO (2026-12-29): icono
          // blanco centrado y, abajo, el nombre con una flecha pequeña.
          child: AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  asset,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (context, error, stackTrace) =>
                      const SizedBox.shrink(),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x4D000000), Color(0x99000000)],
                    ),
                  ),
                ),
                Align(
                  alignment: const Alignment(0, -0.25),
                  child: escudo
                      ? SizedBox(
                          width: 32,
                          height: 32,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Icon(
                                Icons.shield,
                                size: 30,
                                color: context.colors.brandStrong,
                              ),
                              const Icon(
                                Icons.verified_user_outlined,
                                size: 32,
                                color: Colors.white,
                              ),
                            ],
                          ),
                        )
                      : Icon(icon, size: 30, color: Colors.white, shadows: sombra),
                ),
                Positioned(
                  left: 8,
                  right: 4,
                  bottom: 6,
                  child: Row(
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            etiqueta,
                            maxLines: 1,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              shadows: sombra,
                            ),
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right,
                        size: 16,
                        color: Colors.white,
                        shadows: sombra,
                      ),
                    ],
                  ),
                ),
                if (numero > 0)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: destacado
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(ReparaRadius.pill),
                      ),
                      child: Text(
                        '$numero',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                          color: destacado
                              ? context.colors.brandStrong
                              : Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tarjeta propia por elemento (rediseño visual, noviembre 2026, sobre una
/// referencia concreta) -- antes vivía como fila dentro de un IosSection
/// (un único contenedor con divisores); mismos datos y mismo onTap de
/// siempre, solo el envoltorio cambia a una Card suelta con badge circular
/// y chevron, para que cada elemento se lea como su propia tarjeta. El
/// aviso (ámbar) cubre tanto garantía como revisión próximas, igual que el
/// banner de arriba.
class _ElementoRow extends StatelessWidget {
  const _ElementoRow({
    required this.casa,
    required this.elemento,
    this.ubicacion,
  });

  final Casa casa;
  final Elemento elemento;
  final String? ubicacion;

  @override
  Widget build(BuildContext context) {
    final avisado =
        elemento.garantiaProximaAVencer || elemento.revisionPendiente;
    final subtitulo = [
      ?ubicacion,
      if (elemento.garantiaProximaAVencer)
        'garantía termina pronto'
      else if (elemento.revisionPendiente)
        'revisión pendiente'
      else if (elemento.profesionalNombre != null)
        elemento.profesionalNombre!,
      if (elemento.fechaInstalacion != null)
        DateFormat('d MMM yyyy', 'es_ES').format(elemento.fechaInstalacion!),
    ].join(' · ');
    // Tarjeta blanca redondeada con sombra suave (rediseño de Inicio, CEO
    // 2026-12-16): mismos datos y mismo onTap de siempre.
    return Container(
      margin: const EdgeInsets.only(bottom: ReparaSpace.s2),
      clipBehavior: Clip.antiAlias,
      decoration: decoracionTarjetaInicio(context),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                ElementoDetailScreen(casa: casa, elementoId: elemento.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: avisado
                      ? context.colors.warning.withValues(alpha: 0.12)
                      : context.colors.brandTint,
                  shape: BoxShape.circle,
                ),
                child: elemento.fotoUrl != null
                    ? CachedNetworkImage(
                        imageUrl: elemento.fotoUrl!,
                        fit: BoxFit.cover,
                        // Decodificar a ~3x el tamaño real -- ver nota en
                        // ios_list.dart.
                        memCacheWidth: 140,
                        // Igual que en ios_list.dart: mientras carga (o si
                        // la URL está rota) no debe dejar un hueco en
                        // blanco, cae al mismo icono que el estado sin
                        // foto.
                        placeholder: (context, url) => Icon(
                          Icons.category_outlined,
                          size: 21,
                          color: avisado
                              ? context.colors.warning
                              : context.colors.brand,
                        ),
                        errorWidget: (context, url, error) => Icon(
                          Icons.category_outlined,
                          size: 21,
                          color: avisado
                              ? context.colors.warning
                              : context.colors.brand,
                        ),
                      )
                    : Icon(
                        Icons.category_outlined,
                        size: 21,
                        color: avisado
                            ? context.colors.warning
                            : context.colors.brand,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      elemento.nombre,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (subtitulo.isNotEmpty)
                      Text(
                        subtitulo,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: avisado
                              ? context.colors.warningText
                              : context.colors.inkMuted,
                          fontWeight: avisado
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              if (elemento.coste != null) ...[
                const SizedBox(width: 8),
                Text(
                  '${elemento.coste!.euros} €',
                  style: ReparaText.amount(context),
                ),
              ],
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: context.colors.inkFaint,
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
