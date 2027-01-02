// lib/screens/registro_detail_screen.dart
//
// Expediente de un registro (sección 13 del spec). Rediseño de fidelidad a
// referencia visual (octubre 2026): cabecera con miniatura, tarjeta
// económica de 3 columnas, pestañas Resumen/Cambios/Pagos/Documentos e
// historial real de la reparación -- ver lib/models/historial_evento.dart.
// Diciembre 2026 (CEO, 2026-12-21): el trabajo con profesional pasa a la
// ficha visual de su demo. Desde el 2026-12-30 (diseño de Gemini aprobado
// por el CEO) sin pestañas: cifras, «Qué toca ahora» y cajas que abren
// cada una su pantalla (ver _CuerpoConProfesional).
// Un registro con profesional (esConProfesional) despliega presupuesto/
// pagos/cambios/invitación; uno simple (una compra, una nota) solo muestra
// sus datos con editar/eliminar, con la misma cabecera para que se sienta
// el mismo producto.
import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/analytics_service.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/historial_evento.dart';
import 'package:repara_core/historial_service.dart';
import 'package:repara_core/invitacion.dart';
import 'package:repara_core/invitacion_service.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/perfil_profesional_publico.dart';
import 'package:repara_core/perfil_profesional_service.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/registro.dart';
import 'package:share_plus/share_plus.dart';

import '../models/casa.dart';
import '../models/contacto.dart';
import '../models/elemento.dart';
import '../models/habitacion.dart';
import '../services/contacto_service.dart';
import '../services/elemento_service.dart';
import '../services/habitacion_service.dart';
import 'package:repara_core/documento_gate.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/mensajes_error.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/ficha_trabajo/acciones_ficha_trabajo.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/aviso_pendientes_al_terminar.dart';
import '../widgets/documento_abrir.dart';
import '../widgets/garantia_documento.dart';
import 'package:repara_ui/estado_registro_chip.dart';
import '../widgets/historial_timeline.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/pagos_section.dart';
import 'cercanos_screen.dart';
import 'contacto_acciones.dart';
import 'editar_registro_sheet.dart';
import 'elemento_detail_screen.dart';
import 'nuevo_registro_screen.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';
import 'perfil_profesional_screen.dart';
import 'registro_pro/actividad_item.dart';
import 'registro_pro/ficha_pro_widgets.dart';
import 'registro_pro/fotos_portada_sheet.dart';
import 'registro_simple/registro_cabecera.dart';
import 'package:repara_ui/informe_trabajo_datos.dart';
import 'package:repara_ui/registro_resumen_pdf.dart';
import 'registro_simple/registro_simple_acciones.dart';
import 'registro_simple/registro_simple_progreso.dart';

String _formatoImporte(double v) => v.euros;

/// «Quitar profesional» (CEO, 2027-01-01) solo mientras el profesional no
/// ha enviado ningún presupuesto (enviado, aceptado o rechazado) y el
/// trabajo sigue abierto. El servidor (quitarProfesionalTrabajo) lo vuelve
/// a comprobar.
bool puedeQuitarProfesional(Registro registro, List<Presupuesto> presupuestos) {
  if (registro.profesionalUid == null) return false;
  if (!admiteCambiosDeDinero(registro.estado)) return false;
  if (registro.presupuesto != null) return false;
  return !presupuestos.any(
    (p) =>
        p.estado == EstadoPresupuesto.enviado ||
        p.estado == EstadoPresupuesto.aceptado ||
        p.estado == EstadoPresupuesto.rechazado,
  );
}

const textoQuitarProfesional = 'Quitar profesional';

/// «Invitación enviada a x@y.com»; sin correo (por teléfono o desde
/// Cercanos) salía «Invitación enviada a » en blanco (QA 2027-01-01, MB-08).
String textoInvitacionEnviada(String? destinatario) {
  final d = destinatario?.trim() ?? '';
  return d.isEmpty ? 'Invitación enviada' : 'Invitación enviada a $d';
}

/// Pregunta de «Quitar profesional».
String preguntaQuitarProfesional(String nombre) =>
    '¿Quitar a $nombre de este trabajo? Dejará de verlo.';

/// "Repetir mantenimiento" (CEO, noviembre 2026) solo tiene sentido para
/// mantenimientos/revisiones periódicas -- una avería, compra, instalación,
/// reforma, sustitución, reparación puntual o nota libre no es algo que
/// deba repetirse de un toque. Función pública para poder probar esta
/// regla sin montar toda la pantalla (ver nuevo_registro_screen_repetir_
/// test.dart).
bool puedeRepetirMantenimiento(Registro registro) =>
    registro.tipo == TipoRegistro.mantenimiento;

class RegistroDetailScreen extends StatelessWidget {
  const RegistroDetailScreen({
    required this.casa,
    required this.elementoId,
    required this.registroId,
    super.key,
  });

  final Casa casa;
  final String elementoId;
  final String registroId;

  Future<void> _finalizar(BuildContext context, Registro registro) async {
    // Presupuesto o cambio del profesional sin responder: después ya no se
    // podrá (QA 2027-01-01, B-02).
    if (registro.profesionalUid != null) {
      final seguir = await confirmarTerminarConPendientes(
        context,
        casaId: casa.id,
        elementoId: elementoId,
        registroId: registro.id,
        rol: RolEnTrabajo.propietario,
      );
      if (!seguir || !context.mounted) return;
    }
    final confirmar = await AppDialog.confirm(
      context,
      title: 'Finalizar ${palabraEvento(registro)}',
      message:
          'Se marcará como terminado y quedará guardado en el historial de la casa.',
      confirmLabel: 'Finalizar',
    );
    if (!confirmar || !context.mounted) return;
    await _confirmarFinalizacion(context, registro);
  }

  /// Compartido entre "Finalizar" (el propietario cierra directamente) y
  /// "Confirmar" (el propietario da por buena la finalización que dice
  /// haber hecho el profesional) -- en ambos casos el resultado final es
  /// el mismo, lo único que cambia es si hubo o no un paso previo del
  /// profesional (modelo de dos pasos, auditoría de producto, octubre 2026).
  Future<void> _confirmarFinalizacion(
    BuildContext context,
    Registro registro,
  ) async {
    // Aviso, no bloqueo (decisión del CEO): que falte pago no debe impedir
    // cerrar un registro si el cobro llega más tarde (transferencia,
    // financiación...), pero sí se avisa para no perderlo de vista.
    var pagadoDelTodo = false;
    // Con deuda, el trabajo queda «pendiente de pago», no archivado (QA
    // 2027-01-01, M-07): el mensaje final lo dice.
    var quedaPendienteDePago = false;
    final debido = montoDebidoRegistro(registro);
    if (debido != null && debido > 0) {
      final pagado = await PagoService.totalPagado(
        casa.id,
        elementoId,
        registro.id,
      );
      quedaPendienteDePago = !estaPagadoDelTodo(pagado, debido);
    }
    if (registro.presupuesto != null) {
      final pagado = await PagoService.totalPagado(
        casa.id,
        elementoId,
        registro.id,
      );
      pagadoDelTodo = estaPagadoDelTodo(pagado, registro.presupuesto!);
      if (!pagadoDelTodo && context.mounted) {
        final seguir = await AppDialog.confirm(
          context,
          title: 'Todavía no está pagado del todo',
          message:
              'Llevas pagado ${pagado.euros} € de ${registro.presupuesto!.euros} €. '
              '¿Quieres finalizar igualmente?',
          confirmLabel: 'Finalizar igualmente',
        );
        if (!seguir) return;
      }
    }
    if (!context.mounted) return;
    try {
      // Cloud Function, no escritura directa (auditoría de seguridad,
      // octubre 2026): estado=terminado se escribe atómicamente en servidor
      // -- las reglas de Firestore ya bloquean marcar un registro como
      // terminado por una escritura directa.
      await RegistroService.finalizar(casa.id, elementoId, registro.id);
      unawaited(AnalyticsService.workCompleted(pagadoDelTodo: pagadoDelTodo));
      if (context.mounted) {
        AppError.showSuccess(
          context,
          quedaPendienteDePago
              ? 'Confirmado. Queda pendiente de pago.'
              : '${palabraEvento(registro, mayuscula: true)} archivado en el historial.',
        );
      }

      // Bucle viral en UN solo momento (auditoría de producto, octubre
      // 2026): justo cuando el registro ha ido bien de verdad -- terminado Y
      // pagado del todo, con un profesional real de Repara de por medio.
      // Nunca en ningún otro sitio, nunca con descuentos artificiales.
      if (pagadoDelTodo && registro.profesionalUid != null && context.mounted) {
        await _ofrecerCompartir(context, registro);
      }
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo finalizar el ${palabraEvento(registro)}.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  /// El propietario dice que, en realidad, todavía no está terminado --
  /// devuelve el registro a como estaba antes de que el profesional lo
  /// marcara, y le avisa para que siga con él.
  Future<void> _rechazarFinalizacion(
    BuildContext context,
    Registro registro,
  ) async {
    final confirmar = await AppDialog.confirm(
      context,
      title: '¿Todavía no está terminado?',
      message: 'Se avisará al profesional para que lo siga revisando.',
      confirmLabel: 'Todavía no',
    );
    if (!confirmar || !context.mounted) return;
    try {
      await RegistroService.rechazarFinalizacionProfesional(
        casa.id,
        elementoId,
        registro.id,
      );
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo actualizar el trabajo.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  Future<void> _ofrecerCompartir(
    BuildContext context,
    Registro registro,
  ) async {
    final compartir = await AppDialog.confirm(
      context,
      title: '¿Te ha ido bien?',
      message:
          '${registro.profesionalNombre ?? 'Tu profesional'} también puede recibir más clientes como tú a través de Repara.',
      cancelLabel: 'Ahora no',
      confirmLabel: 'Compartir',
    );
    if (!compartir || !context.mounted) return;
    try {
      // sharePositionOrigin obligatorio en iOS -- ver nota en
      // contacto_acciones.dart.
      await Share.share(
        'He usado Repara para gestionar "${registro.titulo}"${registro.profesionalNombre != null ? ' con ${registro.profesionalNombre}' : ''} '
        '-- presupuesto, cambios y pagos, todo en un sitio. Pruébalo tú también.',
        sharePositionOrigin: Offset.zero & MediaQuery.of(context).size,
      );
    } catch (e) {
      // Decorativo -- que falle el selector de compartir no debe parecer
      // que el registro no se finalizó bien.
    }
  }

  /// Eliminación real (CEO, octubre 2026, cierre de R7/R8): la Cloud
  /// Function limpia también la foto del registro en Storage y los
  /// documentos (con sus archivos) que lo referencian -- RegistroService.
  /// eliminar() ya no hace la escritura insegura que esto deshabilitaba (ver
  /// esa función). Solo disponible para un registro simple -- un registro
  /// con profesional nunca llega a ofrecer esta opción (ver el menú más
  /// abajo), y el servidor la rechaza de todos modos si se intentara saltar
  /// la UI.
  Future<void> _eliminar(BuildContext context, Registro registro) async {
    final confirmar = await AppDialog.confirm(
      context,
      title: '¿Eliminar este ${palabraEvento(registro)}?',
      message:
          'Se eliminará para siempre, junto con su foto y los documentos '
          'que tenga asociados. Esto no se puede deshacer.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!confirmar || !context.mounted) return;
    try {
      await RegistroService.eliminar(casa.id, elementoId, registro.id);
      if (context.mounted) Navigator.pop(context);
    } catch (e, st) {
      if (context.mounted) {
        AppError.show(
          context,
          'No se pudo eliminar el ${palabraEvento(registro)}.',
          error: e,
          stackTrace: st,
        );
      }
    }
  }

  /// Sustituye al "Descargar expediente (PDF)" de la referencia visual --
  /// REPARA no genera un PDF real todavía (ver CLAUDE.md: "Exportación del
  /// Expediente de la vivienda a PDF real... hoy es resumen en pantalla +
  /// compartir como texto"), así que un botón con esa etiqueta prometería
  /// algo que no existe. Reutiliza el mismo patrón de Share.share ya usado
  /// en _ofrecerCompartir, con un resumen de texto real de este registro.
  Future<void> _compartirResumen(
    BuildContext context,
    Registro registro,
    double? pagado,
  ) async {
    final partes = <String>[
      'Expediente de "${registro.titulo}" · ${casa.nombre}',
    ];
    if (registro.presupuesto != null) {
      partes.add('Presupuesto: ${_formatoImporte(registro.presupuesto!)} €');
    } else if (registro.coste != null) {
      // Un registro simple no tiene presupuesto -- su coste es el importe
      // de referencia equivalente (mismo criterio que montoDebidoRegistro).
      partes.add('Coste: ${_formatoImporte(registro.coste!)} €');
    }
    if (pagado != null) partes.add('Pagado: ${_formatoImporte(pagado)} €');
    partes.add('Estado: ${nombreEstadoRegistro(registro.estado)}');
    partes.add('Gestionado con Repara.');
    try {
      await Share.share(
        partes.join('\n'),
        sharePositionOrigin: Offset.zero & MediaQuery.of(context).size,
      );
    } catch (e) {
      // Decorativo -- un fallo del selector de compartir no debe parecer un
      // error de guardado, no hay nada que guardar aquí.
    }
  }

  /// Menú ⋮ de la ficha (editar, repetir mantenimiento, eliminar) -- el
  /// mismo para el registro simple (en su AppBar) y el trabajo con
  /// profesional (en la cabecera con foto).
  Widget _menu(BuildContext context, Registro registro) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      onSelected: (v) {
        if (v == 'editar') {
          mostrarEditarRegistroSheet(
            context,
            casaId: casa.id,
            elementoId: elementoId,
            registro: registro,
          );
        } else if (v == 'eliminar') {
          _eliminar(context, registro);
        } else if (v == 'repetir') {
          abrirNuevoRegistroScreen(
            context,
            casa: casa,
            elementoId: elementoId,
            elementoNombre: registro.elementoNombre,
            plantilla: registro,
          );
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'editar',
          child: Row(
            children: [
              Icon(
                Icons.edit_outlined,
                size: 18,
                color: context.colors.inkMuted,
              ),
              const SizedBox(width: 10),
              Text('Editar ${palabraEvento(registro)}'),
            ],
          ),
        ),
        // "Repetir mantenimiento" (CEO, noviembre 2026): solo para
        // mantenimientos/revisiones -- no tiene sentido repetir una
        // avería, compra, instalación, reforma, etc. (ver
        // nuevo_registro_screen.dart para qué datos se reutilizan).
        if (puedeRepetirMantenimiento(registro))
          PopupMenuItem(
            value: 'repetir',
            child: Row(
              children: [
                Icon(
                  Icons.replay_outlined,
                  size: 18,
                  color: context.colors.inkMuted,
                ),
                const SizedBox(width: 10),
                const Text('Repetir mantenimiento'),
              ],
            ),
          ),
        // "Eliminar evento" se mantiene solo para el registro
        // simple -- un registro con profesional (un trabajo
        // contratado, con posible presupuesto/pagos detrás) no
        // debe poder borrarse de un toque ni aunque el borrado
        // en sí esté deshabilitado (ver _eliminar más arriba).
        if (!registro.esConProfesional)
          PopupMenuItem(
            value: 'eliminar',
            child: Row(
              children: [
                Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: context.colors.inkMuted,
                ),
                const SizedBox(width: 10),
                Text('Eliminar ${palabraEvento(registro)}'),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Registro?>(
      stream: RegistroService.streamRegistro(casa.id, elementoId, registroId),
      builder: (context, snapshot) {
        // Mismo fix que elemento_detail_screen.dart (auditoría R3/R4, octubre
        // 2026): snapshot.data == null por sí solo es ambiguo entre "todavía
        // no ha llegado el primer snapshot", "el registro ya no existe" y
        // "el stream terminó en error" (p.ej. permission-denied si deja de
        // haber acceso mientras la ficha está abierta -- streamRegistro()
        // relanza cualquier fallo de lectura, ver conRegistroDeErrores). Sin
        // distinguir los tres casos, el segundo y el tercero se quedaban
        // enseñando el spinner para siempre, sin botón de volver.
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        // Trabajos fantasma (prueba del CEO, 2026-12-09): un registro
        // borrado llega como permission-denied (la regla evalúa
        // resource.data sobre un documento que ya no existe), no como
        // snapshot vacío -- se trata igual que "no existe". Solo un error
        // de otro tipo (red...) mantiene el aviso genérico.
        if (snapshot.hasError &&
            !esErrorDeDocumentoNoDisponible(snapshot.error)) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('No se pudo cargar este trabajo.')),
          );
        }
        final registro = snapshot.hasError ? null : snapshot.data;
        if (registro == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Este trabajo ya no existe.')),
          );
        }
        final menu = _menu(context, registro);
        // Trabajo con profesional (rediseño visual, CEO 2026-12-21): sin
        // AppBar propia -- la cabecera con la foto de la vivienda (con atrás,
        // vivienda y este mismo menú) vive dentro del scroll del cuerpo y se
        // queda fijada como barra al hacer scroll.
        if (registro.esConProfesional) {
          return Scaffold(
            backgroundColor: context.colors.background,
            body: _CuerpoConProfesional(
              casa: casa,
              elementoId: elementoId,
              registro: registro,
              menu: menu,
              onFinalizar: () => _finalizar(context, registro),
              onConfirmarFinalizacion: () =>
                  _confirmarFinalizacion(context, registro),
              onRechazarFinalizacion: () =>
                  _rechazarFinalizacion(context, registro),
              onCompartirResumen: (pagado) =>
                  _compartirResumen(context, registro, pagado),
            ),
          );
        }
        return Scaffold(
          backgroundColor: context.colors.background,
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.home_outlined,
                  size: 14,
                  color: Colors.white70,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    casa.nombre,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            actions: [menu],
          ),
          body: _CuerpoSimple(
            casa: casa,
            elementoId: elementoId,
            registro: registro,
            onCompartirResumen: (pagado) =>
                _compartirResumen(context, registro, pagado),
            onFinalizar: () => _finalizar(context, registro),
          ),
        );
      },
    );
  }
}

/// Tarjeta económica de 3 columnas (presupuesto/pagado/saldo o completado) --
/// combina la composición de la referencia visual con el tratamiento de
/// importes de pago_detail_screen.dart. Recibe [pagado] ya calculado por el
/// padre (un único `StreamBuilder<List<Pago>>` compartido con la pestaña de
/// Pagos -- nunca una segunda suscripción a la misma colección).
class _TarjetaEconomica extends StatelessWidget {
  const _TarjetaEconomica({
    required this.presupuesto,
    required this.pagado,
    this.etiquetaTotal = 'Presupuesto',
    super.key,
  });

  final double presupuesto;
  final double pagado;
  // "Coste" en un registro simple, "Presupuesto" en uno con profesional --
  // mismo número al fin y al cabo (lo que hay que cubrir), solo cambia
  // cómo se llama (CEO, octubre 2026: pidió la misma barra de progreso
  // para los registros simples con pago pendiente).
  final String etiquetaTotal;

  @override
  Widget build(BuildContext context) {
    final saldo = (presupuesto - pagado).clamp(0, double.infinity).toDouble();
    final completo = pagado >= presupuesto;
    final porcentaje = presupuesto <= 0
        ? 0.0
        : (pagado / presupuesto).clamp(0, 1).toDouble();

    // Caja más "estado de cuenta" que "tarjeta de stat" (CEO, octubre
    // 2026): importes a 15px en vez de los 17/32px de ReparaText.amount
    // (ese token se reutiliza en toda la app -- presupuestos, pagos,
    // documentos -- así que se ajusta solo aquí, por composición, en vez
    // de tocar el token global), caja más baja y alargada, y un fondo
    // sutilmente distinto al resto de la pantalla en vez de un simple
    // borde, para que lea como un resumen y no como un stat card suelto.
    TextStyle importeStyle({Color? color}) => ReparaText.amount(
      context,
    ).copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: color);

    Widget etiqueta(String texto) => Text(
      texto.toUpperCase(),
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: context.colors.inkMuted,
        fontSize: 9.5,
        letterSpacing: 0.8,
      ),
    );

    Widget columna(String texto, Widget valor) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [etiqueta(texto), const SizedBox(height: 5), valor],
      ),
    );

    Widget divisor() => Container(
      width: 1,
      height: 24,
      margin: const EdgeInsets.symmetric(horizontal: 14),
      color: context.colors.border.withValues(alpha: 0.6),
    );

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      decoration: BoxDecoration(
        color: context.colors.surfaceSunken.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(ReparaRadius.md),
        border: Border.all(color: context.colors.border.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              columna(
                etiquetaTotal,
                ReparaText.amountFit(
                  '${_formatoImporte(presupuesto)} €',
                  style: importeStyle(),
                ),
              ),
              divisor(),
              columna(
                'Pagado',
                ReparaText.amountFit(
                  '${_formatoImporte(pagado)} €',
                  style: importeStyle(color: context.colors.successText),
                ),
              ),
              divisor(),
              completo
                  ? columna(
                      'Estado',
                      Row(
                        children: [
                          Icon(
                            Icons.check_circle,
                            size: 14,
                            color: context.colors.success,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'Completado',
                              style: importeStyle(
                                color: context.colors.successText,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    )
                  : columna(
                      'Saldo',
                      ReparaText.amountFit(
                        '${_formatoImporte(saldo)} €',
                        style: importeStyle(),
                      ),
                    ),
            ],
          ),
          if (!completo) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: porcentaje,
                minHeight: 5,
                backgroundColor: context.colors.surfaceSunken,
                color: context.colors.brand,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Trabajo con profesional: pantalla principal nueva (diseño de Gemini
/// aprobado por el CEO, 2026-12-30). De arriba abajo: foto real del trabajo
/// (más baja), bloque de título con el estado encima, tres cifras (solo con
/// presupuesto aceptado), «Qué toca ahora» con una sola acción, cinco cajas
/// que abren cada una su pantalla (Información general, Presupuestos,
/// Pagos, Citas, Documentos), Finalizar / Compartir / Descargar PDF y el
/// botón fijo «Añadir pago, documento o foto». Sin pestañas. Mismas
/// consultas y mismas acciones que antes; las piezas comunes están en
/// repara_ui (ficha_trabajo/ficha_trabajo_principal.dart).
class _CuerpoConProfesional extends StatefulWidget {
  const _CuerpoConProfesional({
    required this.casa,
    required this.elementoId,
    required this.registro,
    required this.menu,
    required this.onFinalizar,
    required this.onConfirmarFinalizacion,
    required this.onRechazarFinalizacion,
    required this.onCompartirResumen,
  });

  final Casa casa;
  final String elementoId;
  final Registro registro;
  final Widget menu;
  final VoidCallback onFinalizar;
  final VoidCallback onConfirmarFinalizacion;
  final VoidCallback onRechazarFinalizacion;
  final void Function(double? pagado) onCompartirResumen;

  @override
  State<_CuerpoConProfesional> createState() => _CuerpoConProfesionalState();
}

class _CuerpoConProfesionalState extends State<_CuerpoConProfesional> {
  // "Descargar PDF" junto a "Compartir resumen" (CEO, octubre 2026) --
  // mismo RegistroResumenPdf que ya usaba el registro simple, aquí con los
  // pagos/totalPagado que ya calcula este cuerpo para las cifras.
  // Informe completo (CEO, 2026-12-11): además lee presupuestos, cambios y
  // documentos del trabajo con el mismo helper que Pro.
  bool _generandoPdf = false;

  // Streams creados una vez (no en build): si se creaban en cada build,
  // cualquier redibujado los resuscribía y la pantalla cambiaba de alto
  // mientras se hacía scroll (rebote, CEO 2026-12-16).
  late Stream<Elemento?> _elementoStream;
  late Stream<List<Habitacion>> _habitacionesStream;
  late Stream<List<Pago>> _pagosStream;
  late Stream<List<Presupuesto>> _presupuestosStream;
  late Stream<List<CambioAlcance>> _cambiosStream;
  late Stream<List<Cita>> _citasStream;
  late Stream<List<Documento>> _documentosStream;

  void _crearStreams() {
    final casaId = widget.casa.id;
    final elementoId = widget.elementoId;
    final registroId = widget.registro.id;
    _elementoStream = ElementoService.streamElemento(casaId, elementoId);
    _habitacionesStream = HabitacionService.streamHabitaciones(casaId);
    _pagosStream = PagoService.streamPagos(casaId, elementoId, registroId);
    _presupuestosStream = PresupuestoService.streamPresupuestos(
      casaId,
      elementoId,
      registroId,
    );
    _cambiosStream = CambioAlcanceService.streamCambios(
      casaId,
      elementoId,
      registroId,
    );
    _documentosStream = DocumentoService.streamDocumentos(
      casaId,
      registroId: registroId,
    );
    _citasStream = _streamCitas();
  }

  /// Cita vive bajo profesionales/{uid}/citas: sin un único profesional
  /// conectado no hay agenda que consultar.
  Stream<List<Cita>> _streamCitas() {
    final uid = widget.registro.profesionalUid;
    if (uid == null) return Stream.value(const <Cita>[]);
    return CitaService.streamCitasCompartidas(
      profesionalUid: uid,
      casaId: widget.casa.id,
      registroId: widget.registro.id,
    );
  }

  @override
  void initState() {
    super.initState();
    _crearStreams();
  }

  @override
  void didUpdateWidget(covariant _CuerpoConProfesional oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.casa.id != widget.casa.id ||
        oldWidget.elementoId != widget.elementoId ||
        oldWidget.registro.id != widget.registro.id) {
      _crearStreams();
    } else if (oldWidget.registro.profesionalUid !=
        widget.registro.profesionalUid) {
      // El profesional acaba de conectarse (o de salir): su agenda cambia.
      _citasStream = _streamCitas();
    }
  }

  Future<void> _descargarPdf(List<Pago> pagos, double totalPagado) async {
    setState(() => _generandoPdf = true);
    try {
      final datos = await DatosInformeTrabajo.cargar(
        casaId: widget.casa.id,
        elementoId: widget.elementoId,
        registroId: widget.registro.id,
        pagos: pagos,
      );
      if (!mounted) return;
      await RegistroResumenPdf.descargar(
        context,
        registro: widget.registro,
        casaNombre: widget.casa.nombre,
        pagos: datos.pagos,
        totalPagado: totalPagado,
        presupuestos: datos.presupuestos,
        cambios: datos.cambios,
        documentos: datos.documentos,
      );
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo generar el PDF.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _generandoPdf = false);
    }
  }

  void _verHistorialCompleto() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _HistorialCompletoScreen(
          casa: widget.casa,
          elementoId: widget.elementoId,
          registro: widget.registro,
        ),
      ),
    );
  }

  /// Abre la pantalla de una caja (AppBar con su nombre, sin la foto). Por
  /// ahora cada una enseña lo que tenía su pestaña; su diseño propio llega
  /// en la parte B.
  void _abrirSeccion(SeccionFichaTrabajo seccion) {
    unawaited(
      abrirSeccionFicha(
        context,
        seccion: seccion,
        registro: widget.registro,
        registroStream: RegistroService.streamRegistro(
          widget.casa.id,
          widget.elementoId,
          widget.registro.id,
        ),
        builder: (context, registro) => _contenidoSeccion(seccion, registro),
      ),
    );
  }

  Widget _contenidoSeccion(SeccionFichaTrabajo seccion, Registro registro) {
    final casa = widget.casa;
    final elementoId = widget.elementoId;
    switch (seccion) {
      case SeccionFichaTrabajo.informacion:
        return _InformacionGeneral(
          casa: casa,
          elementoId: elementoId,
          registro: registro,
          onAbrirActividad: (item) {
            final destino = seccionDeActividad(item.categoria);
            if (destino != null) _abrirSeccion(destino);
          },
          onVerHistorial: _verHistorialCompleto,
          onAnadirFotos: () => _anadir(DestinoAnadir.foto, const []),
        );
      case SeccionFichaTrabajo.presupuestos:
        // Presupuestos y cambios juntos, lo pendiente primero; el
        // propietario no añade nada aquí, solo revisa (parte B, CEO
        // 2026-12-30).
        return SeccionPresupuestosFicha(
          key: const ValueKey('hogar-presupuestos'),
          rol: RolEnTrabajo.propietario,
          casaId: casa.id,
          elementoId: elementoId,
          registro: registro,
          casaNombre: casa.nombre,
          verificarAcceso: verificarAccesoDocumento,
        );
      case SeccionFichaTrabajo.pagos:
        // Cabecera y «+ Añadir pago» comunes a todas las cajas (CEO,
        // 2026-12-31); el botón hace lo mismo que el del botón fijo.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StreamBuilder<List<Pago>>(
              stream: PagoService.streamPagos(
                casa.id,
                elementoId,
                registro.id,
              ),
              builder: (context, snap) {
                final pagos = snap.data ?? const <Pago>[];
                final total = pagos.fold<double>(0, (a, p) => a + p.importe);
                return CabeceraSeccionFicha(
                  titulo: 'Pagos',
                  resumen: total > 0 ? '${total.euros} €' : null,
                  acciones: [
                    BotonAnadirSeccion(
                      texto: textoAnadirSeccion(
                        SeccionFichaTrabajo.pagos,
                        RolEnTrabajo.propietario,
                      )!,
                      onPressed: () => _anadir(DestinoAnadir.pago, pagos),
                    ),
                  ],
                );
              },
            ),
            PagosSection(
              casaId: casa.id,
              elementoId: elementoId,
              registroId: registro.id,
              registroTitulo: registro.titulo,
              presupuesto: registro.presupuesto,
              rol: RolEnTrabajo.propietario,
              verificarAcceso: verificarAccesoDocumento,
              mostrarCabecera: false,
            ),
          ],
        );
      case SeccionFichaTrabajo.citas:
        return SeccionCitasFicha(
          key: const ValueKey('hogar-citas'),
          rol: RolEnTrabajo.propietario,
          casaId: casa.id,
          registro: registro,
        );
      case SeccionFichaTrabajo.facturas:
        return _DocumentosTab(
          key: const ValueKey('hogar-facturas'),
          casa: casa,
          elementoId: elementoId,
          registro: registro,
          seccion: SeccionFichaTrabajo.facturas,
          onAnadir: () => _anadir(DestinoAnadir.factura, const []),
        );
      case SeccionFichaTrabajo.documentos:
        return _DocumentosTab(
          key: const ValueKey('hogar-documentos'),
          casa: casa,
          elementoId: elementoId,
          registro: registro,
          seccion: SeccionFichaTrabajo.documentos,
          onAnadir: () => _anadir(DestinoAnadir.documento, const []),
        );
    }
  }

  void _apuntarPago(List<Pago> pagos) {
    final registro = widget.registro;
    unawaited(
      elegirFormaDeAnadirPago(
        context,
        casaId: widget.casa.id,
        elementoId: widget.elementoId,
        registroId: registro.id,
        registroTitulo: registro.titulo,
        presupuesto: registro.presupuesto,
        conceptoSugerido: 'Pago ${pagos.length + 1}',
        verificarAcceso: verificarAccesoDocumento,
      ),
    );
  }

  /// «Revisar» de «Qué toca ahora»: la hoja con el presupuesto o el cambio
  /// pendiente, con confirmación antes de responder (parte B).
  void _revisarPendiente(
    List<Presupuesto> presupuestos,
    List<CambioAlcance> cambios,
  ) {
    final registro = widget.registro;
    final profesional = nombreProfesionalFicha(registro);
    final presupuesto = presupuestoPorResponder(presupuestos);
    final cambio = cambioPorResponder(cambios);
    final RevisionPendiente revision;
    if (presupuesto != null) {
      revision = RevisionPendiente.presupuesto(
        presupuesto,
        casaId: widget.casa.id,
        elementoId: widget.elementoId,
        registroId: registro.id,
        profesional: profesional,
      );
    } else if (cambio != null) {
      revision = RevisionPendiente.cambio(
        cambio,
        casaId: widget.casa.id,
        elementoId: widget.elementoId,
        registroId: registro.id,
        profesional: profesional,
      );
    } else {
      _abrirSeccion(SeccionFichaTrabajo.presupuestos);
      return;
    }
    unawaited(mostrarHojaRevisar(context, revision: revision));
  }

  /// La acción de «Qué toca ahora».
  void _accionQueToca(
    AccionQueToca accion,
    List<Pago> pagos,
    List<Presupuesto> presupuestos,
    List<CambioAlcance> cambios,
  ) {
    switch (accion) {
      case AccionQueToca.revisarPresupuesto:
        _revisarPendiente(presupuestos, cambios);
      case AccionQueToca.verCita:
        _abrirSeccion(SeccionFichaTrabajo.citas);
      case AccionQueToca.apuntarPago:
        _apuntarPago(pagos);
      case AccionQueToca.crearPresupuesto:
        // Solo Pro emite presupuestos; en Hogar nunca se calcula.
        _abrirSeccion(SeccionFichaTrabajo.presupuestos);
      case AccionQueToca.anadirFactura:
        _anadir(DestinoAnadir.factura, pagos);
    }
  }

  /// Hoja «¿Qué quieres añadir?». Con el profesional conectado
  /// (profesionalUid != null), el propietario solo añade pagos, fotos y
  /// «Otro documento mío»: los presupuestos, cambios y documentos del
  /// trabajo los emite el profesional (decisión del CEO, 2026-12-22). Sin
  /// profesional conectado (contacto o invitación pendiente) sigue
  /// pudiendo subirlo todo, como hasta ahora.
  void _mostrarAnadirActualizacion(List<Pago> pagos) {
    final conectado = widget.registro.profesionalUid != null;
    AccionAnadir accion(DestinoAnadir d) => switch (d) {
      DestinoAnadir.pago => AccionAnadir(
        icono: Icons.payments_outlined,
        titulo: 'Añadir pago',
        subtitulo: conectado
            ? 'Con o sin justificante. Cuenta en Pagado y Pendiente.'
            : null,
        onTap: () => _anadir(d, pagos),
      ),
      DestinoAnadir.foto => AccionAnadir(
        icono: Icons.add_a_photo_outlined,
        titulo: 'Añadir fotos',
        subtitulo: conectado ? 'Se guardan en el trabajo.' : null,
        onTap: () => _anadir(d, pagos),
      ),
      _ => conectado
          ? AccionAnadir(
              icono: Icons.description_outlined,
              titulo: textoOtroDocumentoMio,
              subtitulo: textoAyudaOtroDocumentoMio,
              onTap: () => _anadir(d, pagos),
            )
          : AccionAnadir(
              icono: Icons.document_scanner_outlined,
              titulo: 'Escanear documento',
              onTap: () => _anadir(d, pagos),
            ),
    };
    mostrarHojaAnadirActualizacion(
      context,
      nota: conectado ? textoNotaPapelesProfesional : null,
      acciones: [
        for (final d in destinosHojaAnadirHogar(conectado: conectado))
          accion(d),
      ],
    );
  }

  /// Única puerta de cada «añadir» del trabajo (CEO, 2026-12-31): la usan
  /// el botón fijo de abajo y el botón de cada caja, así que añaden lo
  /// mismo y en el mismo sitio. Con el profesional conectado, el documento
  /// es «Otro documento mío» (nunca presupuestos: los emite el
  /// profesional, decisión del 2026-12-22); sin él, escanear como siempre.
  void _anadir(DestinoAnadir destino, List<Pago> pagos) {
    final casa = widget.casa;
    final elementoId = widget.elementoId;
    final registro = widget.registro;
    switch (destino) {
      case DestinoAnadir.pago:
        _apuntarPago(pagos);
      case DestinoAnadir.foto:
        unawaited(
          anadirFotosRegistro(
            context,
            casaId: casa.id,
            elementoId: elementoId,
            registro: registro,
          ),
        );
      case DestinoAnadir.documento:
        if (registro.profesionalUid != null) {
          unawaited(_otroDocumentoMio(context, registro));
        } else {
          unawaited(
            documentoEnTrabajoHogar(
              context,
              casaId: casa.id,
              elementoId: elementoId,
              registro: registro,
            ),
          );
        }
      case DestinoAnadir.factura:
        // «Facturas» (CEO, 2027-01-02): el mismo flujo que el documento,
        // con el tipo ya puesto en Factura.
        if (registro.profesionalUid != null) {
          unawaited(
            _otroDocumentoMio(
              context,
              registro,
              tipoInicial: TipoDocumento.factura,
            ),
          );
        } else {
          unawaited(
            documentoEnTrabajoHogar(
              context,
              casaId: casa.id,
              elementoId: elementoId,
              registro: registro,
              tipoInicial: TipoDocumento.factura,
            ),
          );
        }
      case DestinoAnadir.presupuesto:
      case DestinoAnadir.cita:
        // Solo Pro: en Hogar no hay botón que lleve aquí.
        break;
    }
  }

  Future<void> _otroDocumentoMio(
    BuildContext context,
    Registro registro, {
    TipoDocumento? tipoInicial,
  }) => iniciarOtroDocumentoMio(
    context,
    casaId: widget.casa.id,
    elementoId: widget.elementoId,
    registro: registro,
    tipoInicial: tipoInicial,
  );

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Elemento?>(
      stream: _elementoStream,
      builder: (context, elementoSnap) => StreamBuilder<List<Habitacion>>(
        stream: _habitacionesStream,
        builder: (context, habitacionesSnap) => StreamBuilder<List<Pago>>(
          stream: _pagosStream,
          builder: (context, pagosSnap) => StreamBuilder<List<Presupuesto>>(
            stream: _presupuestosStream,
            builder: (context, presupuestosSnap) =>
                StreamBuilder<List<CambioAlcance>>(
                  stream: _cambiosStream,
                  builder: (context, cambiosSnap) => StreamBuilder<List<Cita>>(
                    stream: _citasStream,
                    builder: (context, citasSnap) =>
                        StreamBuilder<List<Documento>>(
                          stream: _documentosStream,
                          builder: (context, documentosSnap) => _principal(
                            context,
                            habitacion: _nombreHabitacion(
                              habitacionesSnap.data,
                              elementoSnap.data?.habitacionId,
                            ),
                            pagos: pagosSnap.data ?? const <Pago>[],
                            presupuestos:
                                presupuestosSnap.data ?? const <Presupuesto>[],
                            cambios:
                                cambiosSnap.data ?? const <CambioAlcance>[],
                            citas: citasSnap.data ?? const <Cita>[],
                            documentos:
                                documentosSnap.data ?? const <Documento>[],
                          ),
                        ),
                  ),
                ),
          ),
        ),
      ),
    );
  }

  Widget _principal(
    BuildContext context, {
    required String? habitacion,
    required List<Pago> pagos,
    required List<Presupuesto> presupuestos,
    required List<CambioAlcance> cambios,
    required List<Cita> citas,
    required List<Documento> documentos,
  }) {
    final casa = widget.casa;
    final registro = widget.registro;
    final totalPagado = pagos.fold<double>(0, (acc, p) => acc + p.importe);
    final profesional = nombreProfesionalFicha(registro);
    final queToca = calcularQueTocaAhora(
      rol: RolEnTrabajo.propietario,
      registro: registro,
      presupuestos: presupuestos,
      cambios: cambios,
      citas: citas,
      pagado: totalPagado,
    );
    // Con el teclado abierto (p. ej. el formulario de invitar) el botón
    // fijo solo quitaría sitio.
    final tecladoAbierto = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            key: const ValueKey('ficha-pro-scroll'),
            // Sin rebote elástico: si el contenido cambia de alto en el
            // borde, el rebote podía quedarse oscilando (CEO, 2026-12-16).
            physics: const ClampingScrollPhysics(),
            slivers: [
              CabeceraTrabajoPro(
                casa: casa,
                registro: registro,
                menu: widget.menu,
                // El propietario elige la portada (antes/después).
                onElegirPortada: () => mostrarFotosPortadaSheet(
                  context,
                  casaId: casa.id,
                  elementoId: widget.elementoId,
                  registro: registro,
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                // Keys explícitas: los avisos son condicionales (el estado
                // puede cambiar con la ficha abierta).
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    if (registro.estado == EstadoRegistro.pendienteConfirmacion)
                      Padding(
                        key: const ValueKey('aviso-pendiente-confirmacion'),
                        padding: const EdgeInsets.only(bottom: 16),
                        child: AvisoRegistro(
                          mensaje:
                              'El profesional dice que ha terminado este trabajo. ¿Lo confirmas?',
                          acciones: Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: widget.onRechazarFinalizacion,
                                  child: const Text('Todavía no'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: FilledButton(
                                  onPressed: widget.onConfirmarFinalizacion,
                                  child: const Text('Confirmar'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    // Trabajo confirmado sin pagar del todo: normalmente lo
                    // dice «Qué toca ahora» con «Apuntar pago»; el aviso
                    // solo queda si la tarjeta no lo cubre.
                    if (registro.estado == EstadoRegistro.pendientePago &&
                        queToca.accion != AccionQueToca.apuntarPago)
                      const Padding(
                        key: ValueKey('aviso-pendiente-pago'),
                        padding: EdgeInsets.only(bottom: 16),
                        child: AvisoRegistro(
                          mensaje:
                              'El trabajo está hecho, pero todavía queda por pagar. '
                              'Apunta el pago en Pagos para cerrarlo.',
                        ),
                      ),
                    CifrasFichaTrabajo(
                      rol: RolEnTrabajo.propietario,
                      presupuesto: registro.presupuesto,
                      pagado: totalPagado,
                      presupuestoPorAceptar: presupuestoPorResponder(
                        presupuestos,
                      )?.total,
                    ),
                    const SizedBox(height: 16),
                    TarjetaQueTocaAhora(
                      queToca: queToca,
                      onAccion: (a) =>
                          _accionQueToca(a, pagos, presupuestos, cambios),
                    ),
                    const SizedBox(height: 16),
                    CajasFichaTrabajo(
                      resumenes: {
                        SeccionFichaTrabajo.informacion:
                            resumenInformacionGeneral(
                              registro: registro,
                              profesional: profesional,
                              habitacion: habitacion,
                            ),
                        SeccionFichaTrabajo.presupuestos: resumenPresupuestos(
                          rol: RolEnTrabajo.propietario,
                          registro: registro,
                          presupuestos: presupuestos,
                          cambios: cambios,
                        ),
                        SeccionFichaTrabajo.pagos: resumenPagos(
                          rol: RolEnTrabajo.propietario,
                          presupuesto: registro.presupuesto,
                          pagado: totalPagado,
                        ),
                        SeccionFichaTrabajo.citas: resumenCitas(citas),
                        SeccionFichaTrabajo.facturas: resumenFacturas(
                          facturasFicha(documentos),
                        ),
                        SeccionFichaTrabajo.documentos: resumenDocumentos(
                          documentosRestoFicha(documentos).length,
                        ),
                      },
                      onAbrir: _abrirSeccion,
                    ),
                    const SizedBox(height: 20),
                    // Finalizar, Compartir y Descargar PDF: las mismas
                    // tarjetas que en Pro (CEO, 2026-12-26). Finalizar solo
                    // si hoy el propietario puede finalizar; la
                    // confirmación sigue en _finalizar.
                    AccionesFichaTrabajo(
                      key: const ValueKey('resumen-acciones'),
                      onFinalizar: _estadoControlado(registro.estado)
                          ? null
                          : widget.onFinalizar,
                      onCompartir: () => widget.onCompartirResumen(
                        pagos.isEmpty ? null : totalPagado,
                      ),
                      onDescargarPdf: () => _descargarPdf(pagos, totalPagado),
                      generandoPdf: _generandoPdf,
                    ),
                  ]),
                ),
              ),
            ],
          ),
        ),
        if (!tecladoAbierto)
          BotonAnadirActualizacion(
            onPressed: () => _mostrarAnadirActualizacion(pagos),
          ),
      ],
    );
  }
}

/// Lo que ofrece el botón fijo «Añadir pago, documento o foto», en orden.
/// Cada destino lo abre la misma función que el botón de su caja
/// (destinoAnadirSeccion), así que añaden lo mismo y en el mismo sitio.
List<DestinoAnadir> destinosHojaAnadirHogar({required bool conectado}) =>
    conectado
    ? const [DestinoAnadir.pago, DestinoAnadir.foto, DestinoAnadir.documento]
    : const [DestinoAnadir.pago, DestinoAnadir.documento, DestinoAnadir.foto];

/// Subtítulo de un documento en la lista del trabajo (Hogar): proveedor si
/// aporta, autoría y, si una factura supera el presupuesto, el aviso.
String? subtituloDocumentoTrabajoHogar(
  Documento d, {
  required String? miUid,
  String? profesionalUid,
  double? presupuesto,
}) {
  final base = subtituloDocumentoFicha(
    d,
    autor: textoSubidoPorEnHogar(
      d,
      miUid: miUid,
      profesionalUid: profesionalUid,
    ),
  );
  final lineas = [
    ?base,
    if (facturaSuperaPresupuesto(
      tipo: d.tipo,
      importe: d.importe,
      referencia: presupuesto,
    ))
      '¿Es de otro gasto? Supera el presupuesto (${presupuesto!.euros} €)',
  ];
  return lineas.isEmpty ? null : lineas.join('\n');
}

/// Nombre de la habitación del elemento, si se conoce.
String? _nombreHabitacion(List<Habitacion>? habitaciones, String? id) {
  if (id == null || habitaciones == null) return null;
  for (final h in habitaciones) {
    if (h.id == id) return h.nombre;
  }
  return null;
}

/// Historial completo («Ver todo →» de Actividad reciente): el mismo
/// historial de siempre, con autor y agrupado por día.
class _HistorialCompletoScreen extends StatelessWidget {
  const _HistorialCompletoScreen({
    required this.casa,
    required this.elementoId,
    required this.registro,
  });

  final Casa casa;
  final String elementoId;
  final Registro registro;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(title: const Text('Historial')),
      body: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: _SeccionHistorial(
          casa: casa,
          elementoId: elementoId,
          registro: registro,
          mostrarTitulo: false,
        ),
      ),
    );
  }
}

/// Pantalla «Información general» (parte B, CEO 2026-12-30), en este
/// orden: (1) Profesional, con Llamar / WhatsApp si se tiene su teléfono y
/// «Valorar el trabajo» solo con el trabajo terminado; (2) El trabajo:
/// descripción, elemento · habitación (lleva al elemento), referencia,
/// inicio, estado y la garantía del profesional; (3) Fotos; (4) Actividad.
class _InformacionGeneral extends StatefulWidget {
  const _InformacionGeneral({
    required this.casa,
    required this.elementoId,
    required this.registro,
    required this.onAbrirActividad,
    required this.onVerHistorial,
    required this.onAnadirFotos,
  });

  final Casa casa;
  final String elementoId;
  final Registro registro;
  final ValueChanged<ActividadItem> onAbrirActividad;
  final VoidCallback onVerHistorial;

  /// La misma acción que «Añadir fotos» del botón fijo.
  final VoidCallback onAnadirFotos;

  @override
  State<_InformacionGeneral> createState() => _InformacionGeneralState();
}

class _InformacionGeneralState extends State<_InformacionGeneral> {
  late final Stream<Elemento?> _elementoStream = ElementoService.streamElemento(
    widget.casa.id,
    widget.elementoId,
  );
  late final Stream<List<Habitacion>> _habitacionesStream =
      HabitacionService.streamHabitaciones(widget.casa.id);
  late final Stream<List<HistorialEvento>> _historialStream =
      HistorialService.streamHistorial(
        widget.casa.id,
        widget.elementoId,
        widget.registro.id,
      );
  late final Stream<List<Documento>> _documentosStream =
      DocumentoService.streamDocumentos(
        widget.casa.id,
        registroId: widget.registro.id,
      );

  @override
  Widget build(BuildContext context) {
    final casa = widget.casa;
    final elementoId = widget.elementoId;
    final registro = widget.registro;
    // Profesionales de contacto del evento (CEO, noviembre 2026), solo
    // mientras no hay profesional conectado: con él, su bloque propio.
    final contactosPro = registro.listaProfesionales;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // (1) Profesional.
        const TituloBloqueFicha('Profesional'),
        if (registro.profesionalUid != null)
          _BloqueProfesionalHogar(
            key: const ValueKey('info-profesional'),
            casa: casa,
            elementoId: elementoId,
            registro: registro,
          )
        else ...[
          if (contactosPro.isNotEmpty) ...[
            _SeccionProfesionales(
              key: const ValueKey('resumen-profesionales'),
              lista: contactosPro,
              mostrarTitulo: false,
            ),
            const SizedBox(height: 12),
          ],
          // Con el trabajo pendiente de pago, terminado o archivado el
          // profesional ya no podría aceptar (QA 2027-01-01, MB-13).
          if (admiteCambiosDeDinero(registro.estado))
            _SeccionInvitarProfesional(
              key: const ValueKey('resumen-invitar-profesional'),
              casa: casa,
              elementoId: elementoId,
              registro: registro,
            ),
        ],
        // (2) El trabajo.
        const TituloBloqueFicha('El trabajo'),
        // Con profesional conectado el estado lo marcan los hechos
        // (diseño 2026-12-22): el desplegable solo queda mientras no lo
        // está, y nunca con un estado al que solo se llega con «Finalizar».
        if (!_estadoControlado(registro.estado) &&
            registro.profesionalUid == null) ...[
          DropdownButtonFormField<EstadoRegistro>(
            key: const ValueKey('actividad-estado'),
            initialValue: registro.estado,
            decoration: const InputDecoration(labelText: 'Estado'),
            items: _estadosEditables
                .map(
                  (e) => DropdownMenuItem(
                    value: e,
                    child: Text(nombreEstadoRegistro(e)),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) {
                RegistroService.actualizarEstado(
                  casa.id,
                  elementoId,
                  registro.id,
                  v,
                );
              }
            },
          ),
          const SizedBox(height: 16),
        ],
        StreamBuilder<Elemento?>(
          stream: _elementoStream,
          builder: (context, elementoSnap) => StreamBuilder<List<Habitacion>>(
            stream: _habitacionesStream,
            builder: (context, habitacionesSnap) => BloqueElTrabajo(
              key: const ValueKey('info-el-trabajo'),
              registro: registro,
              habitacion: _nombreHabitacion(
                habitacionesSnap.data,
                elementoSnap.data?.habitacionId,
              ),
              onTapElemento: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      ElementoDetailScreen(casa: casa, elementoId: elementoId),
                ),
              ),
            ),
          ),
        ),
        // Garantía de un documento subido aquí (CEO, 2026-12-23), solo si
        // el profesional no declaró la suya (esa ya va arriba).
        if (!registro.tieneGarantiaDeclarada)
          StreamBuilder<List<Documento>>(
            key: const ValueKey('resumen-garantia-hasta'),
            stream: _documentosStream,
            builder: (context, snap) {
              final documentos = snap.data ?? const <Documento>[];
              final g = garantiaVigenteDeTrabajo(registro, documentos);
              if (g == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: FilaGarantiaTrabajo(
                  registro: registro,
                  documentos: documentos,
                ),
              );
            },
          ),
        const SizedBox(height: 16),
        StreamBuilder<Elemento?>(
          key: const ValueKey('resumen-mantenimiento'),
          stream: _elementoStream,
          builder: (context, snap) => _TarjetaMantenimiento(
            casa: casa,
            elementoId: elementoId,
            elemento: snap.data,
          ),
        ),
        // (3) Fotos.
        const TituloBloqueFicha('Fotos'),
        BloqueFotosFicha(
          key: const ValueKey('info-fotos'),
          fotos: registro.fotos,
          antes: registro.fotosCabecera?.antes,
          despues: registro.fotosCabecera?.despues,
          onAbrir: (i) => abrirGaleriaFotosRegistro(
            context,
            casaId: casa.id,
            elementoId: elementoId,
            registro: registro,
            indiceInicial: i,
          ),
          onAnadir: widget.onAnadirFotos,
          onElegirPortada: () => mostrarFotosPortadaSheet(
            context,
            casaId: casa.id,
            elementoId: elementoId,
            registro: registro,
          ),
        ),
        // (4) Actividad: el título lo pone «Actividad reciente».
        const SizedBox(height: 24),
        StreamBuilder<List<HistorialEvento>>(
          key: const ValueKey('actividad-reciente'),
          stream: _historialStream,
          builder: (context, snapshot) => ActividadRecientePro(
            items: construirActividad(
              registro,
              snapshot.data ?? const [],
              rol: RolEnTrabajo.propietario,
            ),
            cargando: !snapshot.hasData && !snapshot.hasError,
            onVerTodo: widget.onVerHistorial,
            onTapItem: widget.onAbrirActividad,
          ),
        ),
      ],
    );
  }
}

/// Teléfono del profesional conectado que el propietario ya tiene: el de
/// su contacto vinculado a la cuenta (profesionalUidVinculado) o, si no,
/// el que se apuntó en el propio trabajo. Nunca el de la ficha privada del
/// profesional.
String? telefonoProfesionalHogar(Registro registro, List<Contacto> contactos) {
  final uid = registro.profesionalUid;
  if (uid != null) {
    for (final c in contactos) {
      if (c.profesionalUidVinculado == uid && c.telefono.trim().isNotEmpty) {
        return c.telefono.trim();
      }
    }
  }
  for (final p in registro.listaProfesionales) {
    final t = p.telefono?.trim();
    if (t != null && t.isNotEmpty) return t;
  }
  return null;
}

/// Bloque «Profesional» con el profesional conectado: nombre (abre su
/// perfil), Llamar / WhatsApp y, solo con el trabajo terminado, valorar.
class _BloqueProfesionalHogar extends StatefulWidget {
  const _BloqueProfesionalHogar({
    required this.casa,
    required this.elementoId,
    required this.registro,
    super.key,
  });

  final Casa casa;
  final String elementoId;
  final Registro registro;

  @override
  State<_BloqueProfesionalHogar> createState() =>
      _BloqueProfesionalHogarState();
}

class _BloqueProfesionalHogarState extends State<_BloqueProfesionalHogar> {
  late final Stream<List<Contacto>> _contactosStream =
      ContactoService.streamContactos(widget.casa.id);
  late final Stream<MiValoracion?> _valoracionStream =
      PerfilProfesionalService.streamMiValoracion(widget.registro.id);
  late final Stream<List<Presupuesto>> _presupuestosStream =
      PresupuestoService.streamPresupuestos(
        widget.casa.id,
        widget.elementoId,
        widget.registro.id,
      );
  bool _quitando = false;

  Future<void> _quitarProfesional(String nombre) async {
    final confirmado = await AppDialog.confirm(
      context,
      title: preguntaQuitarProfesional(nombre),
      cancelLabel: 'Volver',
      confirmLabel: 'Sí, quitar',
      destructive: true,
    );
    if (!confirmado || !mounted) return;
    setState(() => _quitando = true);
    try {
      await RegistroService.quitarProfesional(
        widget.casa.id,
        widget.elementoId,
        widget.registro.id,
      );
      if (mounted) {
        AppError.showSuccess(context, '$nombre ya no está en este trabajo.');
      }
    } on FirebaseFunctionsException catch (e, st) {
      // failed-precondition trae el motivo («ya ha enviado un
      // presupuesto», trabajo terminado...).
      if (mounted) {
        AppError.show(
          context,
          e.message ?? 'No se pudo quitar al profesional.',
          error: e,
          stackTrace: st,
        );
      }
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo quitar al profesional.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _quitando = false);
    }
  }

  void _abrirValorar(String nombre) {
    final registro = widget.registro;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          backgroundColor: ctx.colors.background,
          appBar: AppBar(title: const Text('Valorar el trabajo')),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: SeccionValorarTrabajo(
              profesionalUid: registro.profesionalUid!,
              nombreProfesional: nombre,
              contexto: ContextoValoracion(
                casaId: widget.casa.id,
                elementoId: widget.elementoId,
                registroId: registro.id,
                tituloTrabajo: registro.titulo,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final registro = widget.registro;
    final nombre = nombreProfesionalFicha(registro) ?? 'Profesional vinculado';
    final valorar = puedeValorarTrabajo(registro, RolEnTrabajo.propietario);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IosSection(
          rows: [
            IosRow(
              icon: Icons.verified_user_outlined,
              iconColor: context.colors.success,
              title: nombre,
              subtitle: 'Toca para ver su perfil.',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PerfilProfesionalScreen(
                    profesionalUid: registro.profesionalUid!,
                    nombreMostrado: nombre,
                  ),
                ),
              ),
            ),
          ],
        ),
        StreamBuilder<List<Contacto>>(
          stream: _contactosStream,
          builder: (context, snap) {
            final telefono = telefonoProfesionalHogar(
              registro,
              snap.data ?? const <Contacto>[],
            );
            if (telefono == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: BotonesLlamarWhatsApp(telefono: telefono),
            );
          },
        ),
        // Valorar solo sobre un trabajo real ya terminado (CLAUDE.md:
        // valoraciones secundarias). Nunca mientras está en curso.
        if (valorar)
          StreamBuilder<MiValoracion?>(
            stream: _valoracionStream,
            builder: (context, snap) {
              final mia = snap.data;
              return Padding(
                padding: const EdgeInsets.only(top: 12),
                child: mia == null
                    ? FilledButton(
                        key: const ValueKey('info-valorar'),
                        onPressed: () => _abrirValorar(nombre),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                        ),
                        child: const ContenidoBotonConIcono(
                          icono: Icons.star_outline_rounded,
                          texto: 'Valorar el trabajo',
                        ),
                      )
                    : InkWell(
                        key: const ValueKey('info-tu-valoracion'),
                        onTap: () => _abrirValorar(nombre),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'Tu valoración: ${estrellasValoracion(mia.puntuacion)}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ),
              );
            },
          ),
        // Profesional equivocado (CEO, 2027-01-01; MB-09): solo mientras no
        // ha enviado ningún presupuesto.
        StreamBuilder<List<Presupuesto>>(
          stream: _presupuestosStream,
          builder: (context, snap) {
            if (!snap.hasData ||
                !puedeQuitarProfesional(registro, snap.data!)) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: TextButton.icon(
                key: const ValueKey('info-quitar-profesional'),
                onPressed: _quitando ? null : () => _quitarProfesional(nombre),
                style: TextButton.styleFrom(
                  foregroundColor: context.colors.errorText,
                ),
                icon: const Icon(Icons.person_remove_outlined, size: 18),
                label: const Text(textoQuitarProfesional),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Tarjeta de mantenimiento del Elemento padre (p.ej. "la caldera"), no del
/// registro -- el intervalo/próxima revisión es un dato del aparato, vive en
/// Elemento (ver models/elemento.dart), no se inventa aquí. Reutiliza la
/// pantalla ya existente para editarlo en vez de duplicar el diálogo de
/// elemento_detail_screen.dart.
class _TarjetaMantenimiento extends StatelessWidget {
  const _TarjetaMantenimiento({
    required this.casa,
    required this.elementoId,
    required this.elemento,
  });

  final Casa casa;
  final String elementoId;
  final Elemento? elemento;

  String? _textoProximaRevision() {
    final fecha = elemento?.proximoMantenimiento;
    if (fecha == null) return null;
    final dias = fecha.difference(DateTime.now()).inDays;
    if (dias < 0) {
      return 'Atrasada desde el ${DateFormat('d MMM yyyy', 'es_ES').format(fecha)}';
    }
    if (dias < 45) return 'En $dias días';
    return 'En ${(dias / 30).round()} meses';
  }

  @override
  Widget build(BuildContext context) {
    if (elemento == null) return const SizedBox.shrink();
    final texto = _textoProximaRevision();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border.all(color: context.colors.border),
        borderRadius: BorderRadius.circular(ReparaRadius.md),
      ),
      // Fila de icono+texto arriba, botón a todo lo ancho debajo -- en vez de
      // los tres en una sola fila: con el botón al lado, el texto se quedaba
      // con tan poco ancho que "Próximo mantenimiento" y el propio valor se
      // partían palabra a palabra (CEO, octubre 2026: "se ve pegado a la
      // izquierda, no se ve limpio").
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.schedule_outlined, color: context.colors.brand),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Próximo mantenimiento',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: context.colors.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      texto ?? 'Sin recordatorio configurado todavía',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    ElementoDetailScreen(casa: casa, elementoId: elementoId),
              ),
            ),
            icon: const Icon(Icons.calendar_month_outlined, size: 16),
            label: Text(
              texto != null ? 'Editar recordatorio' : 'Añadir recordatorio',
            ),
          ),
        ],
      ),
    );
  }
}

/// Historial real de la reparación: combina el único suceso que no tiene
/// evento propio en Firestore (el cierre del registro -- ver
/// firestore.rules, "el propio registro es el historial") con los eventos
/// reales de presupuestos/cambios/pagos (historial_service.dart). El cierre
/// nunca lleva fecha porque no existe ningún timestamp real de cuándo
/// ocurrió -- se muestra sin inventar una.
class _SeccionHistorial extends StatelessWidget {
  const _SeccionHistorial({
    required this.casa,
    required this.elementoId,
    required this.registro,
    this.mostrarTitulo = true,
  });

  final Casa casa;
  final String elementoId;
  final Registro registro;
  // false cuando ya vive dentro de un ExpansionTile con su propio título
  // "Historial" (CEO, noviembre 2026: "que sea un desplegable abajo del
  // todo") -- evita el "Historial" del desplegable seguido de "Historial de
  // la reparación" repitiéndose justo debajo.
  final bool mostrarTitulo;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (mostrarTitulo) ...[
          Row(
            children: [
              Icon(Icons.show_chart, size: 16, color: context.colors.inkMuted),
              const SizedBox(width: 6),
              Text(
                'Historial de la reparación',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        StreamBuilder<List<HistorialEvento>>(
          stream: HistorialService.streamHistorial(
            casa.id,
            elementoId,
            registro.id,
          ),
          builder: (context, snapshot) {
            final eventos = snapshot.data ?? [];
            // Finalización/archivado se sintetizan a partir del estado
            // actual SOLO para registros antiguos que se cerraron antes de
            // que estas transiciones empezaran a dejar su propio evento en
            // el historial (noviembre 2026) -- si ya existe un evento real
            // de entidad "registro", se confía en él y no se duplica.
            final yaTieneEventoDeRegistro = eventos.any(
              (e) => e.entidad == EntidadHistorial.registro,
            );
            // Siempre se muestra todo (CEO, noviembre 2026: "si el
            // historial va a mostrar todo no hace falta que ponga 'todo'")
            // -- antes había chips Todo/Presupuestos/Cambios/... para
            // filtrar; un "Todo" que ya lo era por defecto no aportaba
            // nada, así que se quitó el filtro entero en vez de dejar una
            // opción redundante.
            final todos = <TimelineItem>[
              if (!yaTieneEventoDeRegistro &&
                  (registro.estado == EstadoRegistro.terminado ||
                      registro.estado == EstadoRegistro.archivado))
                TimelineItem(
                  titulo: registro.estado == EstadoRegistro.archivado
                      ? '${palabraEvento(registro, mayuscula: true)} archivado'
                      : '${palabraEvento(registro, mayuscula: true)} finalizado',
                  subtitulo: 'Marcado como terminado',
                  icono: Icons.task_alt,
                  color: context.colors.success,
                  categoria: 'finalizacion',
                ),
              if (!yaTieneEventoDeRegistro &&
                  registro.estado == EstadoRegistro.pendientePago)
                TimelineItem(
                  titulo: 'Trabajo confirmado',
                  subtitulo: 'Queda por pagar',
                  icono: Icons.hourglass_top_outlined,
                  color: context.colors.warningText,
                  categoria: 'finalizacion',
                ),
              ...eventos.map((e) => _eventoATimelineItem(context, e)),
            ];
            if (todos.isEmpty) {
              return const EmptyHint(
                message: 'Sin actividad registrada todavía.',
                icon: Icons.show_chart,
              );
            }
            return HistorialTimeline(items: todos);
          },
        ),
      ],
    );
  }

  TimelineItem _eventoATimelineItem(BuildContext context, HistorialEvento e) {
    final fecha = e.timestamp != null
        ? DateFormat('d MMM yyyy · HH:mm', 'es_ES').format(e.timestamp!)
        : null;
    final importeTexto = e.importe != null
        ? '${_formatoImporte(e.importe!)} €'
        : null;
    switch (e.entidad) {
      case EntidadHistorial.presupuesto:
        final titulo = switch (e.accion) {
          'aceptado' => 'Presupuesto aceptado',
          'rechazado' => 'Presupuesto rechazado',
          'enviado' => 'Presupuesto enviado',
          'nueva_version' => 'Nueva versión de presupuesto',
          'editado' => 'Presupuesto editado',
          _ => 'Presupuesto creado',
        };
        return TimelineItem(
          titulo: titulo,
          subtitulo: e.motivo ?? importeTexto,
          fechaTexto: fecha,
          fecha: e.timestamp,
          autor: e.actorNombre,
          icono: Icons.request_quote_outlined,
          color: e.accion == 'rechazado'
              ? context.colors.errorText
              : context.colors.success,
          categoria: 'presupuestos',
        );
      case EntidadHistorial.cambioAlcance:
        final titulo = switch (e.accion) {
          'aprobado' => 'Cambio de presupuesto aprobado',
          'rechazado' => 'Cambio de presupuesto rechazado',
          'cancelado' => 'Cambio de presupuesto cancelado',
          _ => 'Cambio de presupuesto solicitado',
        };
        return TimelineItem(
          titulo: titulo,
          subtitulo: e.motivo ?? importeTexto,
          fechaTexto: fecha,
          fecha: e.timestamp,
          autor: e.actorNombre,
          icono: Icons.rule_outlined,
          color: (e.accion == 'rechazado' || e.accion == 'cancelado')
              ? context.colors.errorText
              : context.colors.success,
          categoria: 'cambios',
        );
      case EntidadHistorial.pago:
        final titulo = switch (e.accion) {
          'eliminado' => 'Pago eliminado',
          'editado' => 'Pago editado',
          _ => 'Pago registrado',
        };
        return TimelineItem(
          titulo: titulo,
          subtitulo: importeTexto,
          fechaTexto: fecha,
          fecha: e.timestamp,
          autor: e.actorNombre,
          icono: Icons.payments_outlined,
          color: e.accion == 'eliminado'
              ? context.colors.errorText
              : context.colors.success,
          categoria: 'pagos',
        );
      case EntidadHistorial.registro:
        final titulo = switch (e.accion) {
          'confirmado' => 'Trabajo confirmado',
          'pendienteConfirmacion' => 'Profesional marca como terminado',
          'finalizacionRechazada' => 'Finalización rechazada',
          'elementoArchivado' => 'Elemento archivado',
          'elementoRestaurado' => 'Elemento restaurado',
          _ => 'Trabajo actualizado',
        };
        return TimelineItem(
          titulo: titulo,
          fechaTexto: fecha,
          fecha: e.timestamp,
          autor: e.actorNombre,
          icono: e.accion == 'finalizacionRechazada'
              ? Icons.undo_outlined
              : Icons.task_alt,
          color: e.accion == 'finalizacionRechazada'
              ? context.colors.errorText
              : context.colors.success,
          categoria: 'finalizacion',
        );
      case EntidadHistorial.invitacion:
        final titulo = e.accion == 'aceptada'
            ? 'Invitación aceptada'
            : 'Invitación rechazada';
        return TimelineItem(
          titulo: titulo,
          fechaTexto: fecha,
          fecha: e.timestamp,
          autor: e.actorNombre,
          icono: Icons.person_add_alt_outlined,
          color: e.accion == 'aceptada'
              ? context.colors.success
              : context.colors.errorText,
          categoria: 'cambios',
        );
      case EntidadHistorial.documento:
        return TimelineItem(
          titulo: 'Documento añadido',
          fechaTexto: fecha,
          fecha: e.timestamp,
          autor: e.actorNombre,
          icono: Icons.description_outlined,
          color: context.colors.brand,
          categoria: 'documentos',
        );
      case EntidadHistorial.cita:
        final titulo = switch (e.accion) {
          'modificada' => 'Cita modificada',
          'cancelada' => 'Cita cancelada',
          'confirmada' => 'Cita confirmada',
          'rechazada' => 'Cita rechazada',
          'contrapropuesta' => 'Propuesta de nueva fecha',
          'contrapropuestaRechazada' => 'Nueva fecha no aceptada',
          _ => 'Cita programada',
        };
        final color = switch (e.accion) {
          'cancelada' ||
          'rechazada' ||
          'contrapropuestaRechazada' => context.colors.errorText,
          'contrapropuesta' => context.colors.warningText,
          _ => context.colors.success,
        };
        return TimelineItem(
          titulo: titulo,
          fechaTexto: fecha,
          fecha: e.timestamp,
          autor: e.actorNombre,
          icono: Icons.event_outlined,
          color: color,
          categoria: 'citas',
        );
      case EntidadHistorial.desconocida:
        return TimelineItem(
          titulo: e.accion,
          fechaTexto: fecha,
          fecha: e.timestamp,
          autor: e.actorNombre,
          icono: Icons.circle_outlined,
          color: context.colors.inkMuted,
        );
    }
  }
}

/// Pantalla Documentos o Facturas (CEO, 2027-01-02) de un trabajo: título
/// con su resumen, «+ Añadir …» (la misma acción que el botón fijo) y la
/// lista. Facturas: las de [esFacturaFicha]; Documentos: el resto, sin
/// facturas ni presupuestos (ya tienen su caja).
class _DocumentosTab extends StatelessWidget {
  const _DocumentosTab({
    required this.casa,
    required this.elementoId,
    required this.registro,
    required this.seccion,
    required this.onAnadir,
    super.key,
  });

  final Casa casa;
  final String elementoId;
  final Registro registro;
  final SeccionFichaTrabajo seccion;

  /// La misma acción que el botón fijo (_anadir).
  final VoidCallback onAnadir;

  bool get _facturas => seccion == SeccionFichaTrabajo.facturas;

  @override
  Widget build(BuildContext context) {
    final anadir = BotonAnadirSeccion(
      texto: textoAnadirSeccion(
        seccion,
        RolEnTrabajo.propietario,
        sinProfesional: registro.profesionalUid == null,
      )!,
      onPressed: onAnadir,
    );
    return StreamBuilder<List<Documento>>(
      stream: DocumentoService.streamDocumentos(
        casa.id,
        registroId: registro.id,
      ),
      builder: (context, snapshot) {
        final todos = snapshot.data ?? const <Documento>[];
        final documentos = _facturas
            ? facturasFicha(todos)
            : documentosRestoFicha(todos);
        final total = documentos.fold<double>(
          0,
          (a, d) => a + (d.importe ?? 0),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CabeceraSeccionFicha(
              titulo: tituloSeccionFicha(seccion),
              resumen: _facturas
                  ? (total > 0 ? '${total.euros} €' : null)
                  : (documentos.isEmpty ? null : '${documentos.length}'),
              acciones: [anadir],
            ),
            if (documentos.isEmpty)
              EmptyHint(
                message: _facturas
                    ? 'Sin facturas todavía.'
                    : 'Sin documentos todavía.',
                icon: _facturas
                    ? Icons.receipt_long_outlined
                    : Icons.description_outlined,
              )
            else
              ListaDocumentosTrabajoHogar(
                casaId: casa.id,
                registro: registro,
                documentos: documentos,
              ),
          ],
        );
      },
    );
  }
}

/// Filas de documentos de un trabajo en Hogar. Siempre dicen qué son
/// («Factura · 23 dic», «Justificante de pago · 3.000,00 €»…; CEO,
/// 2026-12-31); debajo, proveedor si aporta y autoría (diseño 2026-12-22),
/// y el aviso suave si una factura supera el presupuesto. Cada una abre la
/// ficha con todas sus páginas (CEO, 2026-12-10).
class ListaDocumentosTrabajoHogar extends StatelessWidget {
  const ListaDocumentosTrabajoHogar({
    required this.casaId,
    required this.registro,
    required this.documentos,
    super.key,
  });

  final String casaId;
  final Registro registro;
  final List<Documento> documentos;

  @override
  Widget build(BuildContext context) {
    final miUid = DocumentoService.uidActual;
    return IosSection(
      rows: documentos
          .map(
            (d) => IosRow(
              key: ValueKey('hogar-documento-${d.id}'),
              icon: Icons.insert_drive_file_outlined,
              iconColor: context.colors.brand,
              title: tituloDocumentoFicha(d),
              subtitle: subtituloDocumentoTrabajoHogar(
                d,
                miUid: miUid,
                profesionalUid: registro.profesionalUid,
                presupuesto: registro.presupuesto,
              ),
              trailing: d.importe != null
                  ? Text(
                      '${d.importe!.euros} €',
                      style: ReparaText.amount(context),
                    )
                  : null,
              onTap: () => mostrarAccionesDocumento(
                context,
                casaId: casaId,
                documento: d,
                profesionalUid: registro.profesionalUid,
              ),
            ),
          )
          .toList(),
    );
  }
}

/// Cuerpo de un registro simple (sin profesional): misma cabecera que el
/// cuerpo con profesional, sin pestañas ni tarjeta económica de 3 columnas
/// -- no hay presupuesto, cambios de alcance ni pagos que mostrar aquí.
class _CuerpoSimple extends StatelessWidget {
  const _CuerpoSimple({
    required this.casa,
    required this.elementoId,
    required this.registro,
    required this.onCompartirResumen,
    required this.onFinalizar,
  });

  final Casa casa;
  final String elementoId;
  final Registro registro;
  final void Function(double? pagado) onCompartirResumen;
  // "Marcar como realizado" (CEO, noviembre 2026: "a veces el trabajo no
  // está hecho al registrarlo") -- solo se usa cuando estado == enCurso;
  // reutiliza _finalizar/finalizarTrabajoPropietario tal cual, que ya era
  // genérico (nunca comprobaba esConProfesional) y ya decide terminado vs.
  // pendientePago según si el coste está cubierto por los pagos.
  final VoidCallback onFinalizar;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Elemento?>(
      stream: ElementoService.streamElemento(casa.id, elementoId),
      builder: (context, elementoSnap) {
        return StreamBuilder<List<Pago>>(
          // Un único stream de pagos para toda esta pantalla (igual que
          // _CuerpoConProfesional) -- alimenta la barra de progreso de
          // abajo y el "próximo pago estimado" del plan a plazos; la
          // pestaña Pagos (PagosSection) mantiene su propia suscripción
          // porque es un widget reutilizable independiente (igual que en
          // el lado con profesional).
          stream: PagoService.streamPagos(casa.id, elementoId, registro.id),
          builder: (context, pagosSnap) {
            final pagos = pagosSnap.data ?? const <Pago>[];
            final totalPagado = pagos.fold<double>(
              0,
              (acc, p) => acc + p.importe,
            );
            final coste = registro.coste;
            return ListView(
              padding: EdgeInsets.zero,
              children: [
                RegistroCabecera(
                  casa: casa,
                  elementoId: elementoId,
                  registro: registro,
                  elemento: elementoSnap.data,
                ),
                RegistroSimpleProgreso(registro: registro),
                if (registro.estado == EstadoRegistro.enCurso)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: AvisoRegistro(
                      mensaje: 'Todavía no se ha realizado este evento.',
                      acciones: SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: onFinalizar,
                          child: const Text('Marcar como realizado'),
                        ),
                      ),
                    ),
                  )
                else if (registro.estado == EstadoRegistro.pendientePago)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: AvisoRegistro(
                      mensaje:
                          'Ya está hecho, pero todavía queda por pagar. '
                          'Apunta el pago más abajo para cerrarlo.',
                    ),
                  ),
                Padding(
                  key: const ValueKey('simple-cuerpo'),
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (registro.descripcion != null) ...[
                        Text(
                          key: const ValueKey('simple-descripcion'),
                          registro.descripcion!,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                        const SizedBox(height: 16),
                      ],
                      // Barra de progreso de cobro (CEO, octubre 2026),
                      // igual que ya existía para un registro con
                      // profesional (_TarjetaEconomica/presupuesto) --
                      // "Coste" en vez de "Presupuesto" es la única
                      // diferencia real.
                      // Keys explícitas de aquí en adelante -- mismo
                      // motivo que en _ResumenTab/_CuerpoConProfesional:
                      // `coste`/`listaProfesionales` pueden pasar de
                      // ausentes a presentes mientras la pantalla está
                      // abierta, y sin clave eso desplazaría y podría
                      // romper el StreamBuilder de Documentos y
                      // PagosSection de más abajo.
                      if (coste != null && coste > 0) ...[
                        _TarjetaEconomica(
                          key: const ValueKey('simple-tarjeta-economica'),
                          presupuesto: coste,
                          pagado: totalPagado,
                          etiquetaTotal: 'Coste',
                        ),
                        const SizedBox(height: 20),
                      ],
                      if (registro.listaProfesionales.isNotEmpty) ...[
                        _SeccionProfesionales(
                          key: const ValueKey('simple-profesionales'),
                          lista: registro.listaProfesionales,
                        ),
                        const SizedBox(height: 20),
                      ],
                      // 3 categorías en vez de "Pagos"/"Documentos" sueltos
                      // (CEO, noviembre 2026): Presupuestos y Facturas/Notas
                      // son la misma colección de Documentos de siempre,
                      // separada por su campo `tipo` -- un presupuesto que
                      // te ha dado un profesional ajeno a la app entra aquí
                      // igual, a mano o escaneado, nunca solo por invitación
                      // real (eso sigue siendo exclusivo del registro CON
                      // profesional, ver presupuestos_section.dart).
                      StreamBuilder<List<Documento>>(
                        key: const ValueKey('simple-documentos'),
                        stream: DocumentoService.streamDocumentos(
                          casa.id,
                          registroId: registro.id,
                        ),
                        builder: (context, snapshot) {
                          final documentos =
                              snapshot.data ?? const <Documento>[];
                          final presupuestos = documentos
                              .where((d) => d.tipo == TipoDocumento.presupuesto)
                              .toList();
                          final facturasNotas = documentos
                              .where((d) => d.tipo != TipoDocumento.presupuesto)
                              .toList();
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _SeccionCategoriaDocumentos(
                                casaId: casa.id,
                                titulo: 'Presupuestos',
                                documentos: presupuestos,
                                emptyMensaje: 'Sin presupuestos todavía.',
                                onAnadir: () => elegirFormaDeAnadirDocumento(
                                  context,
                                  casaId: casa.id,
                                  elementoId: elementoId,
                                  registroId: registro.id,
                                  tipoInicial: TipoDocumento.presupuesto,
                                  cargarElementosDisponibles:
                                      _cargarElementosDisponibles,
                                  cargarProveedoresSugeridos:
                                      _cargarProveedoresSugeridos,
                                  cargarContactosDisponibles:
                                      _cargarContactosDisponibles,
                                ),
                              ),
                              const SizedBox(height: 20),
                              _SeccionCategoriaDocumentos(
                                casaId: casa.id,
                                titulo: 'Facturas/Notas',
                                documentos: facturasNotas,
                                emptyMensaje: 'Sin facturas ni notas todavía.',
                                onAnadir: () => elegirFormaDeAnadirDocumento(
                                  context,
                                  casaId: casa.id,
                                  elementoId: elementoId,
                                  registroId: registro.id,
                                  tipoInicial: TipoDocumento.factura,
                                  cargarElementosDisponibles:
                                      _cargarElementosDisponibles,
                                  cargarProveedoresSugeridos:
                                      _cargarProveedoresSugeridos,
                                  cargarContactosDisponibles:
                                      _cargarContactosDisponibles,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 20),
                      // Un registro simple no tiene presupuesto formal
                      // (nunca se fija en esta vía, ver nuevo_registro_
                      // screen.dart/nuevo_elemento_screen.dart) -- el nuevo
                      // apartado "Presupuestos" de arriba es solo Documentos
                      // de ese tipo, así que PagosSection sigue recibiendo
                      // presupuesto: null -- ya está preparada para eso (ver
                      // pago_detail_screen.dart: el tope contra el
                      // presupuesto solo se aplica si no es null), igual
                      // que registrarPago en servidor. No hace falta ningún
                      // cambio de Cloud Function ni de reglas:
                      // registrarPago ya nunca ha exigido esConProfesional,
                      // solo lo usaba quien construía la pantalla.
                      PagosSection(
                        key: const ValueKey('simple-pagos'),
                        casaId: casa.id,
                        elementoId: elementoId,
                        registroId: registro.id,
                        registroTitulo: registro.titulo,
                        presupuesto: null,
                        rol: RolEnTrabajo.propietario,
                        verificarAcceso: verificarAccesoDocumento,
                        onAnadirPago: elegirFormaDeAnadirPago,
                      ),
                      if (registro.plazoFrecuenciaMeses != null) ...[
                        const SizedBox(height: 20),
                        _PlanDePagos(registro: registro, pagos: pagos),
                      ],
                      const SizedBox(height: 24),
                      // Acciones rápidas antes del historial (CEO, octubre
                      // 2026): solo compartir/exportar -- "Añadir pago" y
                      // "Añadir"/"Escanear" ya tienen su propio botón en las
                      // cabeceras de arriba, repetirlos aquí era la misma
                      // acción dos veces.
                      RegistroSimpleAcciones(
                        casa: casa,
                        elementoId: elementoId,
                        registro: registro,
                        pagos: pagos,
                        totalPagado: totalPagado,
                        onCompartir: () => onCompartirResumen(totalPagado),
                      ),
                      const SizedBox(height: 20),
                      // Historial como desplegable cerrado por defecto, al
                      // final de todo (CEO, noviembre 2026: "si el usuario
                      // quiere verlo lo despliegue, si no, no") -- antes
                      // siempre visible entre la tarjeta económica y Pagos.
                      Theme(
                        data: Theme.of(
                          context,
                        ).copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: Row(
                            children: [
                              Icon(
                                Icons.show_chart,
                                size: 16,
                                color: context.colors.inkMuted,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Historial',
                                style: Theme.of(
                                  context,
                                ).textTheme.headlineSmall,
                              ),
                            ],
                          ),
                          children: [
                            _SeccionHistorial(
                              casa: casa,
                              elementoId: elementoId,
                              registro: registro,
                              mostrarTitulo: false,
                            ),
                          ],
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
    );
  }
}

/// Categoría de Documentos dentro de un evento simple (CEO, noviembre 2026:
/// "Presupuestos, Facturas/Notas y Pagos, cada una con su total y su botón
/// de añadir a mano o escaneando"). [documentos] ya viene filtrado por el
/// padre (por `tipo`) -- este widget solo pinta la lista y suma el total,
/// no decide qué pertenece a qué categoría.
class _SeccionCategoriaDocumentos extends StatelessWidget {
  const _SeccionCategoriaDocumentos({
    required this.casaId,
    required this.titulo,
    required this.documentos,
    required this.emptyMensaje,
    required this.onAnadir,
  });

  final String casaId;
  final String titulo;
  final List<Documento> documentos;
  final String emptyMensaje;
  final VoidCallback onAnadir;

  @override
  Widget build(BuildContext context) {
    final total = documentos.fold<double>(
      0,
      (acc, d) => acc + (d.importe ?? 0),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Text(titulo, style: Theme.of(context).textTheme.headlineSmall),
                if (total > 0) ...[
                  const SizedBox(width: 12),
                  Text(
                    '(${total.euros} €)',
                    style: ReparaText.amount(context).copyWith(fontSize: 15),
                  ),
                ],
              ],
            ),
            TextButton.icon(
              onPressed: onAnadir,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Añadir'),
            ),
          ],
        ),
        if (documentos.isEmpty)
          EmptyHint(message: emptyMensaje, icon: Icons.description_outlined)
        else
          IosSection(
            rows: documentos
                .map(
                  (d) => IosRow(
                    icon: Icons.insert_drive_file_outlined,
                    iconColor: context.colors.brand,
                    title: tituloVisibleDocumento(d),
                    subtitle: d.fecha != null
                        ? DateFormat('d MMM yyyy', 'es_ES').format(d.fecha!)
                        : null,
                    trailing: d.importe != null
                        ? Text(
                            '${d.importe!.euros} €',
                            style: ReparaText.amount(context),
                          )
                        : null,
                    onTap: () => mostrarAccionesDocumento(
                      context,
                      casaId: casaId,
                      documento: d,
                    ),
                  ),
                )
                .toList(),
          ),
      ],
    );
  }
}

/// Profesionales de contacto de un evento (CEO, noviembre 2026: "que
/// aparezca el nombre del profesional, como 'Fontanero', y que al pulsarlo
/// salgan todas las opciones"). Cada fila muestra nombre y teléfono; al
/// pulsarla se despliegan sus acciones (llamar, WhatsApp, reportar un
/// problema...) -- las mismas filas de contacto_acciones.dart que usaba el
/// antiguo _SeccionProfesionalSimple, ahora para cada profesional por
/// separado. Solo aparece la flecha de despliegue si tiene teléfono, porque
/// sin número no hay nada que llamar/escribir. No son Contactos de la
/// libreta (nunca se editan desde aquí), así que no hay Editar/Eliminar.
class _SeccionProfesionales extends StatefulWidget {
  const _SeccionProfesionales({
    required this.lista,
    this.mostrarTitulo = true,
    super.key,
  });

  final List<ProfesionalRegistro> lista;
  final bool mostrarTitulo;

  @override
  State<_SeccionProfesionales> createState() => _SeccionProfesionalesState();
}

class _SeccionProfesionalesState extends State<_SeccionProfesionales> {
  int? _abierto;

  @override
  Widget build(BuildContext context) {
    final lista = widget.lista;
    if (lista.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.mostrarTitulo) ...[
          Text(
            lista.length > 1 ? 'Profesionales' : 'Profesional',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
        ],
        IosSection(
          rows: [
            for (var i = 0; i < lista.length; i++) ...[
              IosRow(
                icon: Icons.person_outline,
                iconColor: context.colors.brand,
                title: lista[i].nombre,
                subtitle: lista[i].telefono,
                showChevron: false,
                trailing: (lista[i].telefono ?? '').isEmpty
                    ? null
                    : Icon(
                        _abierto == i ? Icons.expand_less : Icons.expand_more,
                        color: context.colors.inkMuted,
                      ),
                onTap: (lista[i].telefono ?? '').isEmpty
                    ? null
                    : () => setState(() => _abierto = _abierto == i ? null : i),
              ),
              if (_abierto == i)
                ...filasInteraccionTelefono(
                  context: context,
                  nombre: lista[i].nombre,
                  telefono: lista[i].telefono ?? '',
                ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Plan de pago a plazos (CEO, octubre 2026) -- puramente informativo:
/// muestra la frecuencia/importe guardados y calcula un "próximo pago
/// estimado" a partir del último pago real de Pagos (o de la fecha del
/// registro si todavía no hay ninguno). Nunca cambia por su cuenta cuándo
/// el registro pasa a terminado -- eso sigue dependiendo solo de que los
/// pagos reales cubran coste/presupuesto (ver estadoTrasCambioDePago en
/// functions/index.js). [pagos] ya viene calculado del padre -- mismo
/// único `StreamBuilder<List<Pago>>` que alimenta _TarjetaEconomica, nunca
/// una segunda suscripción a la misma colección.
class _PlanDePagos extends StatelessWidget {
  const _PlanDePagos({required this.registro, required this.pagos});

  final Registro registro;
  final List<Pago> pagos;

  @override
  Widget build(BuildContext context) {
    final ultimoPago = pagos.isEmpty ? null : pagos.first.fecha;
    final proximo = registro.proximoPagoEstimado(ultimoPago);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.colors.surfaceMuted,
        borderRadius: BorderRadius.circular(ReparaRadius.md),
      ),
      child: Row(
        children: [
          Icon(Icons.event_repeat_outlined, color: context.colors.inkMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pago a plazos · cada ${registro.plazoFrecuenciaMeses} '
                  '${registro.plazoFrecuenciaMeses == 1 ? 'mes' : 'meses'} · '
                  '${registro.plazoImporte!.euros} €',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (proximo != null)
                  Text(
                    'Próximo pago estimado: ${DateFormat('d MMM yyyy', 'es_ES').format(proximo)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Invitar a un profesional que ya tiene cuenta en Repara (sección 15 del
/// spec, simplificado a solo email -- ver decisión del CEO). Si ya hay un
/// profesional vinculado, muestra quién es en vez del formulario.
class _SeccionInvitarProfesional extends StatefulWidget {
  const _SeccionInvitarProfesional({
    required this.casa,
    required this.elementoId,
    required this.registro,
    super.key,
  });

  final Casa casa;
  final String elementoId;
  final Registro registro;

  @override
  State<_SeccionInvitarProfesional> createState() =>
      _SeccionInvitarProfesionalState();
}

class _SeccionInvitarProfesionalState
    extends State<_SeccionInvitarProfesional> {
  final _emailCtrl = TextEditingController();
  final _telefonoCtrl = TextEditingController();
  bool _enviando = false;
  // El código abierto no se guarda en Firestore para mostrarlo aquí -- el
  // propietario ya lo tiene compartido; esto solo evita que desaparezca de
  // la pantalla en cuanto se genera, mientras sigue en esta ficha.
  String? _ultimoCodigoGenerado;

  // Vinculación de contactos (noviembre 2026): solo se manda contactoId si
  // el teléfono que se va a invitar sigue siendo exactamente el que tenía
  // ese contacto al elegirlo -- si el usuario edita el campo a mano
  // después, _invitar() ya no lo manda (nunca un contactoId que ya no
  // corresponde a lo que de verdad se va a invitar).
  String? _contactoIdSeleccionado;
  String? _telefonoDelContactoSeleccionado;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _telefonoCtrl.dispose();
    super.dispose();
  }

  // Elegir de la libreta en vez de escribir el teléfono a mano (noviembre
  // 2026, mejora de invitaciones) -- solo rellena el campo, la invitación
  // en sí sigue siendo la misma llamada de siempre a invitarProfesional.
  // La propia hoja (_SelectorContactoInvitacion) separa Favoritos, deja
  // buscar, y ofrece un atajo a Cercanos -- aquí solo se interpreta el
  // resultado.
  Future<void> _elegirDeContactos() async {
    List<Contacto> contactos;
    try {
      contactos = await ContactoService.streamContactos(widget.casa.id).first;
    } catch (e) {
      if (mounted) {
        AppError.show(context, 'No se pudo abrir tu libreta de contactos.');
      }
      return;
    }
    if (!mounted) return;
    final resultado = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          _SelectorContactoInvitacion(casaId: widget.casa.id, contactos: contactos),
    );
    if (resultado == null || !mounted) return;
    if (resultado == _SelectorContactoInvitacion.irACercanos) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CercanosScreen(casaId: widget.casa.id),
        ),
      );
      return;
    }
    final elegido = resultado as Contacto;
    setState(() {
      _telefonoCtrl.text = elegido.telefono;
      _emailCtrl.clear();
      _contactoIdSeleccionado = elegido.id;
      _telefonoDelContactoSeleccionado = elegido.telefono;
    });
  }

  Future<void> _invitar() async {
    final email = _emailCtrl.text.trim();
    final telefono = _telefonoCtrl.text.trim();
    if (email.isEmpty && telefono.isEmpty) return;
    final contactoId = (email.isEmpty && telefono == _telefonoDelContactoSeleccionado)
        ? _contactoIdSeleccionado
        : null;
    setState(() => _enviando = true);
    try {
      final resultado = await InvitacionService.invitarProfesional(
        casaId: widget.casa.id,
        elementoId: widget.elementoId,
        registroId: widget.registro.id,
        emailProfesional: email.isEmpty ? null : email,
        telefonoProfesional: telefono.isEmpty ? null : telefono,
        contactoId: contactoId,
      );
      _emailCtrl.clear();
      _telefonoCtrl.clear();
      _contactoIdSeleccionado = null;
      _telefonoDelContactoSeleccionado = null;
      unawaited(
        AnalyticsService.professionalInvited(
          metodo: resultado.esDirecta ? 'email' : 'codigo',
        ),
      );
      if (resultado.esDirecta) {
        if (mounted) AppError.showSuccess(context, 'Invitación enviada.');
      } else if (mounted) {
        setState(() => _ultimoCodigoGenerado = resultado.codigo);
        await _compartirCodigo(resultado.codigo!);
      }
    } on FirebaseFunctionsException catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          e.message ?? 'No se pudo enviar la invitación.',
          error: e,
          stackTrace: st,
        );
      }
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo enviar la invitación.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  bool _cancelando = false;

  Future<void> _cancelarInvitacion(String invitacionId) async {
    final confirmar = await AppDialog.confirm(
      context,
      title: '¿Cancelar invitación?',
      message: 'Podrás invitar a otro profesional para este trabajo.',
      cancelLabel: 'Seguir esperando',
      confirmLabel: 'Cancelar invitación',
    );
    if (!confirmar || !mounted) return;
    setState(() => _cancelando = true);
    try {
      await InvitacionService.cancelar(invitacionId);
    } on FirebaseFunctionsException catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          e.message ?? 'No se pudo cancelar la invitación.',
          error: e,
          stackTrace: st,
        );
      }
    } catch (e, st) {
      if (mounted) {
        AppError.show(
          context,
          'No se pudo cancelar la invitación.',
          error: e,
          stackTrace: st,
        );
      }
    } finally {
      if (mounted) setState(() => _cancelando = false);
    }
  }

  Future<void> _compartirCodigo(String codigo) async {
    final mensaje =
        'Te invito a "${widget.registro.titulo}" en Repara.\n'
        'Descárgate la app, crea tu cuenta y activa el modo profesional, y luego introduce este código de invitación: $codigo';
    if (!mounted) return;
    try {
      // sharePositionOrigin obligatorio en iOS -- ver nota en
      // contacto_acciones.dart.
      await Share.share(
        mensaje,
        sharePositionOrigin: Offset.zero & MediaQuery.of(context).size,
      );
    } catch (e) {
      // El código ya se generó y se muestra en pantalla -- que falle el
      // selector de compartir no debe parecer que la invitación falló.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.registro.profesionalUid != null) {
      final nombreProfesional =
          widget.registro.profesionalNombre ?? 'Profesional vinculado';
      // Acceso visible a valorar (noviembre 2026, unificación del sistema
      // de valoraciones -- CEO: "no resulta intuitivo, el usuario no sabe
      // que ahí puede valorar"). Antes solo se ofrecía dentro del perfil
      // del profesional, al que había que entrar sin ningún indicio de que
      // ahí hubiera un formulario de valorar. Ahora, con el trabajo ya
      // terminado, la sección de valorar vive directamente aquí, con un
      // título propio e inconfundible.
      final contextoValoracion = widget.registro.estado == EstadoRegistro.terminado
          ? ContextoValoracion(
              casaId: widget.casa.id,
              elementoId: widget.elementoId,
              registroId: widget.registro.id,
              tituloTrabajo: widget.registro.titulo,
            )
          : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IosSection(
            rows: [
              IosRow(
                icon: Icons.verified_user_outlined,
                iconColor: context.colors.success,
                title: nombreProfesional,
                subtitle:
                    'Puede ver este trabajo y actualizar su estado. Toca para ver su perfil.',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PerfilProfesionalScreen(
                      profesionalUid: widget.registro.profesionalUid!,
                      nombreMostrado: nombreProfesional,
                      contextoValoracion: contextoValoracion,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (contextoValoracion != null) ...[
            const SizedBox(height: ReparaSpace.s3),
            SeccionValorarTrabajo(
              profesionalUid: widget.registro.profesionalUid!,
              nombreProfesional: nombreProfesional,
              contexto: contextoValoracion,
            ),
          ],
        ],
      );
    }

    return StreamBuilder<Invitacion?>(
      stream: InvitacionService.streamUltimaInvitacionDe(widget.registro.id),
      builder: (context, snapshot) {
        final invitacion = snapshot.data;
        if (invitacion != null &&
            invitacion.estado == EstadoInvitacion.pendiente) {
          return IosSection(
            rows: [
              IosRow(
                icon: Icons.hourglass_top_outlined,
                iconColor: context.colors.warning,
                title: textoInvitacionEnviada(invitacion.profesionalEmail),
                subtitle: 'Esperando respuesta',
                showChevron: false,
                trailing: _cancelando
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : TextButton(
                        onPressed: () => _cancelarInvitacion(invitacion.id),
                        child: const Text('Cancelar'),
                      ),
              ),
            ],
          );
        }
        return Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_ultimoCodigoGenerado != null) ...[
                  Row(
                    children: [
                      Icon(
                        Icons.qr_code_2_outlined,
                        color: context.colors.brand,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Código para compartir: $_ultimoCodigoGenerado',
                          style: Theme.of(
                            context,
                          ).textTheme.titleMedium?.copyWith(letterSpacing: 1),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.share_outlined, size: 20),
                        tooltip: 'Compartir código',
                        onPressed: () =>
                            _compartirCodigo(_ultimoCodigoGenerado!),
                      ),
                    ],
                  ),
                  Text(
                    'Esa persona no tiene todavía cuenta profesional en Repara. Cuando se registre, introduce este código para vincularse a este trabajo.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Divider(height: 1, color: context.colors.border),
                  ),
                ],
                if (invitacion != null &&
                    invitacion.estado == EstadoInvitacion.rechazada) ...[
                  Text(
                    '${invitacion.profesionalEmail} rechazó la invitación anterior.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: context.colors.errorText,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Text(
                  'Invita a tu profesional de confianza. Si ya tiene cuenta en Repara, le llega directo; si no, te doy un código para que se lo mandes tú.',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _elegirDeContactos,
                  icon: const Icon(Icons.contact_phone_outlined, size: 18),
                  label: const Text('Elegir de tus contactos'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Correo del profesional (opcional)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _telefonoCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Teléfono (opcional)',
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _enviando ? null : _invitar,
                    child: _enviando
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Invitar'),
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

/// Hoja de "elegir un contacto" al invitar a un profesional (mejora de
/// invitaciones, noviembre 2026) -- antes era una lista plana (favoritos
/// solo ordenados primero, sin buscador ni forma de llegar a Cercanos desde
/// aquí). Ahora separa Favoritos del resto (mismo criterio de IosSection
/// con cabecera ya usado en toda la app) y deja buscar por nombre o
/// especialidad, con el mismo patrón de buscador de contactos_tab.dart --
/// no un buscador nuevo. "Buscar cerca de ti" cierra esta hoja y abre
/// Cercanos tal cual ya existe (sin tocar su funcionamiento), para cuando
/// el profesional buscado no está en la libreta.
class _SelectorContactoInvitacion extends StatefulWidget {
  const _SelectorContactoInvitacion({
    required this.casaId,
    required this.contactos,
  });

  final String casaId;
  final List<Contacto> contactos;

  /// Valor especial devuelto por Navigator.pop() cuando se elige "Buscar
  /// cerca de ti" -- distinto de un Contacto real y de null (hoja cerrada
  /// sin elegir nada), para que quien llama sepa qué pantalla abrir.
  static const irACercanos = Object();

  @override
  State<_SelectorContactoInvitacion> createState() =>
      _SelectorContactoInvitacionState();
}

class _SelectorContactoInvitacionState
    extends State<_SelectorContactoInvitacion> {
  final _busquedaCtrl = TextEditingController();
  String _busqueda = '';

  @override
  void dispose() {
    _busquedaCtrl.dispose();
    super.dispose();
  }

  IosRow _filaContacto(Contacto c) => IosRow(
    icon: c.favorito ? Icons.star_rounded : Icons.person_outline,
    iconColor: c.favorito ? context.colors.warning : context.colors.brand,
    title: c.nombre,
    subtitle: c.especialidad ?? c.telefono,
    onTap: () => Navigator.pop(context, c),
  );

  @override
  Widget build(BuildContext context) {
    final filtrados = _busqueda.isEmpty
        ? widget.contactos
        : widget.contactos
              .where(
                (c) =>
                    c.nombre.toLowerCase().contains(_busqueda) ||
                    (c.especialidad?.toLowerCase().contains(_busqueda) ??
                        false),
              )
              .toList();
    final favoritos = filtrados.where((c) => c.favorito).toList()
      ..sort((a, b) => a.nombre.compareTo(b.nombre));
    final resto = filtrados.where((c) => !c.favorito).toList()
      ..sort((a, b) => a.nombre.compareTo(b.nombre));

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              ReparaSpace.s4,
              ReparaSpace.s2,
              ReparaSpace.s4,
              ReparaSpace.s4,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: ReparaSpace.s3),
                  child: Text(
                    'Elige un contacto',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                if (widget.contactos.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: ReparaSpace.s3),
                    child: TextField(
                      controller: _busquedaCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Buscar contacto',
                        prefixIcon: Icon(Icons.search, size: 20),
                        isDense: true,
                      ),
                      onChanged: (v) =>
                          setState(() => _busqueda = v.trim().toLowerCase()),
                    ),
                  ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (favoritos.isNotEmpty) ...[
                          IosSection(
                            header: 'Favoritos',
                            rows: favoritos.map(_filaContacto).toList(),
                          ),
                        ],
                        if (resto.isNotEmpty)
                          IosSection(
                            header: favoritos.isNotEmpty ? 'Todos' : null,
                            rows: resto.map(_filaContacto).toList(),
                          ),
                        if (filtrados.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: ReparaSpace.s4,
                            ),
                            child: Text(
                              widget.contactos.isEmpty
                                  ? 'Todavía no tienes ningún contacto guardado.'
                                  : 'Ningún contacto coincide con "$_busqueda".',
                              style: TextStyle(color: context.colors.inkMuted),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: ReparaSpace.s2),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(
                      context,
                      _SelectorContactoInvitacion.irACercanos,
                    ),
                    icon: const Icon(Icons.near_me_outlined, size: 18),
                    label: const Text('Buscar profesionales cerca de ti'),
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

// terminado/archivado/pendienteConfirmacion/pendientePago nunca son
// editables por esta vía directa -- "Finalizar"/"Confirmar"/"Todavía no" son
// las únicas puertas (modelo de dos pasos, auditoría de producto, octubre
// 2026); pendientePago, además, solo lo escribe la Cloud Function al
// registrar/editar/borrar un pago (CEO, octubre 2026 -- ver
// estadoTrasCambioDePago en functions/index.js), nunca a mano.
bool _estadoControlado(EstadoRegistro e) =>
    e == EstadoRegistro.terminado ||
    e == EstadoRegistro.archivado ||
    e == EstadoRegistro.pendienteConfirmacion ||
    e == EstadoRegistro.pendientePago;

const _estadosEditables = [
  EstadoRegistro.nuevo,
  EstadoRegistro.presupuestado,
  EstadoRegistro.enCurso,
];

/// «Otro documento mío» en un trabajo con profesional conectado (decisión
/// del CEO, 2026-12-22): la garantía de algo que compró el propietario o la
/// factura del material que pagó él. Se archiva en el trabajo y no cambia
/// importes; sin Presupuesto ni Justificante entre los tipos (el pago va por
/// «Añadir pago»). Avisa, sin bloquear, si una factura supera el presupuesto.
/// «evento» en un evento sin profesional conectado y «trabajo» con él
/// (CEO, 2026-12-23): el historial de un elemento mezcla averías,
/// revisiones, compras…; solo es un trabajo cuando hay un profesional.
String palabraEvento(Registro r, {bool mayuscula = false}) {
  final p = r.profesionalUid == null ? 'evento' : 'trabajo';
  return mayuscula ? '${p[0].toUpperCase()}${p.substring(1)}' : p;
}

const textoOtroDocumentoMio = 'Otro documento mío';
const textoAyudaOtroDocumentoMio =
    'Garantía o factura de algo que pagaste tú. Se archiva y no cambia importes.';
const textoNotaPapelesProfesional =
    'Los presupuestos, cambios de presupuesto y documentos del trabajo los '
    'envía tu profesional. Tú los aceptas o rechazas.';

Future<void> iniciarOtroDocumentoMio(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required Registro registro,
  TipoDocumento? tipoInicial,
}) => documentoEnTrabajoHogar(
  context,
  casaId: casaId,
  elementoId: elementoId,
  registro: registro,
  tiposPermitidos: tiposDocumentoPropietarioConProfesional,
  tipoInicial: tipoInicial,
);

/// Subir un documento a un trabajo desde Hogar. Si es una garantía con
/// «válida hasta» posterior a la del elemento, ofrece actualizarla (CEO,
/// 2026-12-23; ver garantia_documento.dart).
Future<void> documentoEnTrabajoHogar(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required Registro registro,
  List<TipoDocumento>? tiposPermitidos,
  TipoDocumento? tipoInicial,
}) async {
  final guardado = await iniciarNuevoDocumento(
    context,
    casaId: casaId,
    elementoId: elementoId,
    registroId: registro.id,
    tiposPermitidos: tiposPermitidos,
    tipoInicial: tipoInicial,
    importeDeReferencia: registro.presupuesto,
    cargarElementosDisponibles: _cargarElementosDisponibles,
    cargarProveedoresSugeridos: _cargarProveedoresSugeridos,
    cargarContactosDisponibles: _cargarContactosDisponibles,
  );
  if (guardado == null || !context.mounted) return;
  await ofrecerActualizarGarantiaElemento(
    context,
    casaId: casaId,
    elementoId: elementoId,
    registro: registro,
    documentoId: guardado.id,
    documento: guardado.documento,
  );
}

Future<List<ElementoResumen>> _cargarElementosDisponibles(String casaId) async {
  final elementos = await ElementoService.streamElementos(casaId).first;
  return elementos.map((e) => (id: e.id, nombre: e.nombre)).toList();
}

// Fase 1 de reutilización de datos (CEO, noviembre 2026): proveedores ya
// usados en documentos anteriores de esta casa, para sugerirlos al escanear
// o rellenar uno nuevo -- ver AutocompletadoTexto/sugerencias_recientes.dart.
Future<List<String>> _cargarProveedoresSugeridos(String casaId) async {
  final documentos = await DocumentoService.streamTodos(casaId).first;
  return documentos.map((d) => d.proveedor).whereType<String>().toList();
}

// Integración de Contactos en el escaneo documental (CEO, noviembre 2026):
// solo nombre/especialidad -- ver ContactoResumen en nuevo_documento_flow.dart,
// nunca teléfono/notas, que ni la IA ni la sugerencia necesitan.
Future<List<ContactoResumen>> _cargarContactosDisponibles(
  String casaId,
) async {
  final contactos = await ContactoService.streamContactos(casaId).first;
  return contactos
      .map((c) => (id: c.id, nombre: c.nombre, especialidad: c.especialidad))
      .toList();
}
