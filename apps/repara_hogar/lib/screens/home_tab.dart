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
import 'garantias_proximas_screen.dart';
import 'menu_anadir.dart';
import 'registro_detail_screen.dart' show RegistroDetailScreen;
import 'revisiones_pendientes_screen.dart';
import 'trabajos_pendientes_screen.dart';

// Acento verde salvia solo para la tarjeta "En curso" (CEO, 2026-12-11:
// sustituye al morado #8B7FD1, que no pegaba con la paleta y en modo claro
// no llegaba a 4.5:1 de contraste) -- no es un token de ReparaColors porque
// no tiene ningún significado semántico propio (ni éxito, ni aviso, ni
// error), es puramente decorativo. Un tono por modo: el oscuro se lee mal
// sobre fondo negro y el claro, sobre fondo claro.
Color _colorEnCurso(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF9DBB86)
        : const Color(0xFF536C42);

// Saludo según la hora del dispositivo -- sin dato nuevo, nada que no supiera
// ya el propio teléfono; da a Inicio el tono de "bienvenida" que no tiene
// sentido repetir en el resto de fichas (CEO, octubre 2026: "personalidad
// propia, pero que se reconozca como la misma app").
String _saludo() {
  final hora = DateTime.now().hour;
  if (hora < 6) return 'Buenas noches';
  if (hora < 13) return 'Buenos días';
  if (hora < 20) return 'Buenas tardes';
  return 'Buenas noches';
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
  const HomeTab({required this.casa, this.refreshTick, super.key});

  final Casa casa;
  // Se incrementa cada vez que se vuelve a esta pestaña (ver
  // casa_shell_screen.dart) -- _ResumenCasa lo escucha para relanzar su
  // Future.wait, que si no se queda obsoleto mientras HomeTab sigue
  // montado por _KeepAlivePage. Opcional (null en los sitios que no lo
  // necesitan, p.ej. tests) -- sin él, _ResumenCasa simplemente no se
  // refresca más que al construirse la primera vez.
  final ValueListenable<int>? refreshTick;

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
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                            child: TextField(
                              controller: _busquedaCtrl,
                              decoration: InputDecoration(
                                hintText: 'Buscar elemento...',
                                prefixIcon: const Icon(Icons.search, size: 20),
                                isDense: true,
                                filled: true,
                                fillColor: context.colors.surfaceMuted,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: BorderSide.none,
                                ),
                              ),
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

/// Resumen de Inicio (añadido al adaptar el rediseño "REPARA Professional"
/// al código real): antes solo estaban las 3 tiles de acceso rápido -- el
/// maquetado de referencia abre con una tarjeta de estado general y, si
/// hace falta, un aviso puntual debajo de las tiles. Nunca se inventa el
/// mensaje "todo en orden" cuando no es cierto: ambas piezas salen de los
/// mismos datos reales que ya alimentaban las tiles, en una sola consulta.
class _ResumenCasa extends StatelessWidget {
  const _ResumenCasa({required this.casa, this.refreshTick});

  final Casa casa;
  final ValueListenable<int>? refreshTick;

  @override
  Widget build(BuildContext context) {
    final tick = refreshTick;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, ReparaSpace.s4),
      child: tick == null
          ? _futureBuilder(context)
          : ValueListenableBuilder<int>(
              valueListenable: tick,
              builder: (context, value, child) => _futureBuilder(context),
            ),
    );
  }

  // Future.wait nuevo en cada reconstrucción -- volver a Inicio incrementa
  // refreshTick, lo que reconstruye este FutureBuilder con una lectura
  // fresca en vez de quedarse con la de la primera vez que se montó
  // HomeTab (ver nota de _homeRefreshTick en casa_shell_screen.dart).
  Widget _futureBuilder(BuildContext context) {
    return FutureBuilder(
      future: Future.wait([
        ElementoService.conGarantiaProximaAVencer(casa.id),
        ElementoService.conRevisionPendiente(casa.id),
        ElementoService.registrosConTrabajoPendiente(casa.id),
        ElementoService.conGarantia(casa.id),
        ElementoService.conMantenimientoConfigurado(casa.id),
        // Cuarta tarjeta «Citas» (prueba del padre del CEO, diciembre
        // 2026): todas las citas pendientes de la casa.
        ElementoService.citasPendientes(casa.id),
      ]),
      builder: (context, snapshot) {
        // "garantias"/"revisiones" (próximas a vencer/pendientes) deciden el
        // aviso urgente y el resaltado de color de la tarjeta -- el NÚMERO
        // que se ve en la tarjeta usa en cambio el total real guardado
        // (CEO, noviembre 2026: "aunque tengas garantías/revisiones,
        // aparece un 0 en ambas a no ser que te acerques a la fecha" --
        // antes el número Y el resaltado venían de la misma lista
        // "próxima", así que una garantía guardada para dentro de mucho no
        // se reflejaba en absoluto en la tarjeta, aunque al entrar sí
        // aparecía en "Todas las garantías"/"Todo el mantenimiento").
        final garantias = (snapshot.data?[0] as List<Elemento>?) ?? const [];
        final revisiones = (snapshot.data?[1] as List<Elemento>?) ?? const [];
        final pendientes =
            (snapshot.data?[2]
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
        final garantiasTotal =
            (snapshot.data?[3] as List<Elemento>?) ?? const [];
        final revisionesTotal =
            (snapshot.data?[4] as List<Elemento>?) ?? const [];
        final citas =
            (snapshot.data?[5] as List<CitaPendienteHogar>?) ?? const [];
        final avisoMasUrgente = _avisoMasUrgente(garantias, revisiones);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _StatCard(
                    icon: Icons.shield_outlined,
                    iconColor: context.colors.brand,
                    numero: garantiasTotal.length,
                    etiqueta: 'Garantías',
                    destacado: garantias.isNotEmpty,
                    // Ya tenemos el total cargado arriba (garantiasTotal) --
                    // reutilizarlo evita repetir la misma consulta a
                    // Firestore que ya se acaba de resolver.
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => GarantiasProximasScreen(
                          casa: casa,
                          elementos: garantiasTotal,
                          titulo: 'Todas las garantías',
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: ReparaSpace.s2),
                Expanded(
                  child: _StatCard(
                    icon: Icons.build_circle_outlined,
                    iconColor: context.colors.warning,
                    numero: revisionesTotal.length,
                    etiqueta: 'Revisión',
                    destacado: revisiones.isNotEmpty,
                    // Ya tenemos el total cargado arriba (revisionesTotal).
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
                const SizedBox(width: ReparaSpace.s2),
                Expanded(
                  child: _StatCard(
                    icon: Icons.hourglass_top_outlined,
                    iconColor: _colorEnCurso(context),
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
                const SizedBox(width: ReparaSpace.s2),
                Expanded(
                  child: _StatCard(
                    key: const ValueKey('inicio-tarjeta-citas'),
                    icon: Icons.event_outlined,
                    iconColor: context.colors.brand,
                    numero: citas.length,
                    etiqueta: 'Citas',
                    destacado: citas.isNotEmpty,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CitasPendientesScreen(
                          casa: casa,
                          items: citas,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            if (avisoMasUrgente != null) ...[
              const SizedBox(height: ReparaSpace.s3),
              _BannerAviso(casa: casa, aviso: avisoMasUrgente),
            ],
          ],
        );
      },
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

/// Altura del bloque saludo + nombre de la casa actual, estimada a partir
/// de los tamaños de letra (y la escala de texto del sistema). Si se queda
/// algo corta, el bloque se recorta abajo en vez de desbordar.
double _alturaBloqueSaludoCabecera(TextScaler textScaler, bool conNombre) =>
    6 + // separación con la fila de iconos (ya más alta, 68)
    textScaler.scale(15) * 1.4 + // "Buenas tardes,"
    (conNombre ? textScaler.scale(22) * 1.3 : 0) + // nombre del usuario
    10 +
    textScaler.scale(12.5) * 1.45 + // nombre de la casa actual
    20; // padding inferior

double alturaCabeceraExpandida({
  required double topPadding,
  required TextScaler textScaler,
  required bool conNombre,
}) =>
    alturaCabeceraCompacta(topPadding) +
    _alturaBloqueSaludoCabecera(textScaler, conNombre);

// Fondo fotográfico de la cabecera -- la misma foto del login
// (login_screen.dart, LoginScreen.backgroundImageAsset), reutilizada tal
// cual para que la transición entre una pantalla y otra no se note
// (_TransicionFotoCabecera en casa_gate_screen.dart).
const String fondoCabeceraInicio = 'assets/images/login_background.jpg';

// Versión nocturna de la misma foto para modo oscuro (noviembre 2026) --
// también es la que usa el login en oscuro (main.dart).
const String fondoCabeceraInicioOscuro =
    'assets/images/login_background_dark.png';

/// Foto de la cabecera según el tema -- la misma regla que el login, así la
/// transición de casa_gate_screen.dart sigue arrancando con la foto exacta
/// que se veía en el login, tanto en claro como en oscuro.
String fondoCabeceraSegunTema(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? fondoCabeceraInicioOscuro
    : fondoCabeceraInicio;

/// Velo sobre la foto de la cabecera (noviembre 2026): degradado VERTICAL y
/// en negro neutro, en vez del azul diagonal de antes -- el azul "lavaba" la
/// foto de día (CEO: "la del modo claro se ve más opaca"). Algo oscuro arriba
/// para que se lean la hora y los iconos, casi transparente en el centro para
/// que se vea la casa, y más oscuro abajo, donde va el saludo. La foto de día
/// es más luminosa y necesita un poco más de velo que la de noche.
/// [intensidad] va de 0 (sin velo) a 1 (velo completo de la cabecera
/// expandida) -- la transición de casa_gate_screen.dart lo sube de 0 a 1 y
/// termina exactamente igual que la cabecera real.
const List<double> paradasVeloCabecera = [0.0, 0.45, 1.0];

List<Color> coloresVeloCabecera(BuildContext context, double intensidad) {
  final oscuro = Theme.of(context).brightness == Brightness.dark;
  final alphas = oscuro ? const [0.30, 0.05, 0.60] : const [0.35, 0.10, 0.62];
  return [
    for (final a in alphas) Colors.black.withValues(alpha: a * intensidad),
  ];
}

/// Cabecera de Inicio (rediseño visual, noviembre 2026, sobre una
/// referencia concreta) -- se superpone al ListView (ver HomeTab.build) y
/// se compacta con su scroll: expandida muestra marca + notificaciones +
/// ajustes, el saludo y el nombre de la casa actual; al bajar, el bloque
/// del saludo sube y se desvanece mientras la cabecera se encoge hasta
/// quedar solo la fila de iconos (CEO, noviembre 2026: "que no tape
/// información al hacer scroll"). Degradado navy (incluye brandStrong, el
/// mismo azul de Casa/Contactos, para que se reconozca como la misma
/// familia de color) con la esquina inferior muy redondeada solo
/// expandida -- compacta queda recta, como la cabecera de Casa. Saludo
/// por hora del día (_saludo()) más el nombre real del usuario (de
/// memberProfiles, que el servidor ya rellena al crear/unirse a la casa
/// -- nunca un nombre inventado), y el nombre de la casa actual (CEO,
/// noviembre 2026: quien tiene varias casas debe saber en cuál está nada
/// más entrar a la app, sin tener que ir a la pestaña Casa a comprobarlo
/// -- antes había aquí un mensaje de confianza fijo sin dato real detrás).
///
/// Fondo fotográfico (noviembre 2026, "la foto del login vuela hasta la
/// cabecera"): expandida, la foto se ve con un velo negro vertical suave
/// (coloresVeloCabecera); al compactarse, una capa del azul de la barra va
/// tapándola hasta quedar el mismo azul liso de siempre, idéntico al AppBar
/// de Casa (el requisito que ya exigía el comentario de arriba).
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

  @override
  Widget build(BuildContext context) {
    final saludo = _saludo();
    final nombreUsuario = nombreUsuarioActualEnCasa(casa);
    final recorrido = alturaExpandida - alturaCompacta;
    final alturaBloque = recorrido;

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
        // Compacta, el degradado se convierte en el mismo azul liso del
        // AppBar de Casa (mismo origen: el tema de AppBar), para que las
        // dos pestañas tengan exactamente el mismo color de barra.
        final colorBarra =
            Theme.of(context).appBarTheme.backgroundColor ??
            context.colors.brandStrong;
        // En modo oscuro, `brand` es el azul claro de iconos y enlaces --
        // como final del degradado quedaba demasiado claro (CEO, noviembre
        // 2026: "azules más oscuros, navy corporativo"); se usa un navy
        // intermedio entre brandStrong y brand. El claro no cambia.
        final finDegradado = Theme.of(context).brightness == Brightness.dark
            ? Color.lerp(context.colors.brandStrong, context.colors.brand, 0.3)!
            : context.colors.brand;

        // Encima del velo negro, una capa del azul de la barra que va de
        // invisible (expandida, foto a la vista) a opaca (compacta: el mismo
        // azul liso de siempre, idéntico al AppBar de Casa).

        final radioInferior = Radius.circular(28 * (1 - t));

        return Container(
          width: double.infinity,
          height: alturaExpandida - recorrido * t,
          // La sombra vive en este Container exterior, sin recortar --
          // un ClipRRect puesto encima la recortaría por completo. El
          // redondeado de abajo se repite aquí (mismo valor) solo para que
          // la sombra se vea con la misma forma que el contenido recortado
          // de dentro.
          decoration: BoxDecoration(
            borderRadius: BorderRadius.vertical(bottom: radioInferior),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15 * t),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.vertical(bottom: radioInferior),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  fondoCabeceraSegunTema(context),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  // Degradado de marca de toda la vida si el recurso no está
                  // disponible (p.ej. el monolito de desarrollo, que no
                  // empaqueta esta foto) -- nunca una pantalla rota.
                  errorBuilder: (context, error, stackTrace) => DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color.lerp(
                            context.colors.brandStrong,
                            colorBarra,
                            t,
                          )!,
                          Color.lerp(finDegradado, colorBarra, t)!,
                        ],
                      ),
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: coloresVeloCabecera(context, 1),
                      stops: paradasVeloCabecera,
                    ),
                  ),
                ),
                ColoredBox(color: colorBarra.withValues(alpha: t)),
                Padding(
                  padding: EdgeInsets.only(top: topPadding),
                  child: Column(
                    children: [
                      // Fila de iconos: siempre visible, con "Inicio" centrado
                      // cuando está compacta.
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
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
                                  // Doble función (CEO, noviembre 2026): el
                                  // icono de casa de la cabecera, que ya
                                  // estaba ahí, es también el acceso para
                                  // volver arriba del todo -- no un botón
                                  // flotante nuevo encima del listado.
                                  Material(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(10),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () => scroll.animateTo(
                                        0,
                                        duration: const Duration(
                                          milliseconds: 350,
                                        ),
                                        curve: Curves.easeOutCubic,
                                      ),
                                      child: const SizedBox(
                                        width: 34,
                                        height: 34,
                                        child: Icon(
                                          Icons.home_rounded,
                                          color: Colors.white,
                                          size: 18,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  IconTheme.merge(
                                    data: const IconThemeData(
                                      color: Colors.white,
                                    ),
                                    child: BotonNotificaciones(
                                      modoPro: false,
                                      casa: casa,
                                    ),
                                  ),
                                  IconTheme.merge(
                                    data: const IconThemeData(
                                      color: Colors.white,
                                    ),
                                    child: BotonAjustes(casa: casa),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Saludo + confianza: se encoge, sube y se desvanece.
                      Expanded(
                        child: ClipRect(
                          child: OverflowBox(
                            alignment: Alignment.topLeft,
                            minHeight: alturaBloque,
                            maxHeight: alturaBloque,
                            child: ExcludeSemantics(
                              excluding: opacidadSaludo == 0,
                              child: Opacity(
                                opacity: opacidadSaludo,
                                child: Transform.translate(
                                  offset: Offset(0, -16 * t),
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      6,
                                      12,
                                      20,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          nombreUsuario != null &&
                                                  nombreUsuario.isNotEmpty
                                              ? '$saludo,'
                                              : saludo,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        if (nombreUsuario != null &&
                                            nombreUsuario.isNotEmpty)
                                          Text(
                                            nombreUsuario,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 22,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        const SizedBox(height: 10),
                                        Row(
                                          children: [
                                            Icon(
                                              Icons.home_outlined,
                                              size: 15,
                                              color: Colors.white.withValues(
                                                alpha: 0.85,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                casa.nombre,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.85),
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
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
    return Material(
      color: context.colors.warning.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(ReparaRadius.sm),
      child: InkWell(
        borderRadius: BorderRadius.circular(ReparaRadius.sm),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                ElementoDetailScreen(casa: casa, elementoId: elemento.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(ReparaSpace.s3),
          child: Row(
            children: [
              Icon(icono, size: 20, color: context.colors.warningText),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  mensaje,
                  style: TextStyle(
                    color: context.colors.warningText,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: context.colors.warningText,
                size: 18,
              ),
            ],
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
    required this.iconColor,
    required this.numero,
    required this.etiqueta,
    required this.destacado,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final int numero;
  final String etiqueta;
  final bool destacado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: iconColor.withValues(alpha: 0.1),
      child: InkWell(
        onTap: onTap,
        child: Semantics(
          label: '$etiqueta: $numero',
          button: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 18, color: iconColor),
                ),
                const SizedBox(height: 8),
                Text(
                  '$numero',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontSize: 22,
                    height: 1,
                    color: destacado ? iconColor : null,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  etiqueta.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    letterSpacing: 0.4,
                    color: context.colors.inkMuted,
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
    return Card(
      margin: const EdgeInsets.only(bottom: ReparaSpace.s2),
      clipBehavior: Clip.antiAlias,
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
    );
  }
}
