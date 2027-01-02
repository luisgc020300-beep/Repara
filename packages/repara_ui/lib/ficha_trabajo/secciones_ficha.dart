// packages/repara_ui/lib/ficha_trabajo/secciones_ficha.dart
//
// Piezas comunes de las pantallas de cada caja de la ficha (parte B del
// diseño aprobado por el CEO, 2026-12-30): cabecera con resumen, botón
// «+ Añadir …» solo según el papel, lista de presupuestos y cambios con lo
// pendiente primero, lista de citas, y los bloques de «Información
// general» (profesional con Llamar / WhatsApp, el trabajo con la garantía
// del profesional, y fotos). Solo presentación y reglas puras: los datos
// llegan leídos desde cada app.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/registro.dart';
import 'package:url_launcher/url_launcher.dart';

import '../cita_section.dart' show EtiquetaEstadoCita;
import '../estado_registro_chip.dart';
import '../referencia_trabajo.dart';
import 'ficha_trabajo_principal.dart';

// ---------------------------------------------------------------------------
// «+ Añadir …» según el papel
// ---------------------------------------------------------------------------

/// Texto del botón de añadir de cada caja, o null si ese papel no añade
/// nada ahí. Con profesional de Repara: Hogar añade pagos, facturas y
/// documentos (presupuestos y citas solo los revisa); Pro, presupuestos,
/// citas, facturas y documentos (los pagos solo los ve). Sin profesional
/// ([sinProfesional], solo Hogar; CEO 2027-01-02) el propietario lo apunta
/// todo él: el presupuesto que le mandaron, pagos, sus citas, facturas y
/// documentos.
String? textoAnadirSeccion(
  SeccionFichaTrabajo s,
  RolEnTrabajo rol, {
  bool sinProfesional = false,
}) {
  final hogar = rol == RolEnTrabajo.propietario;
  final todo = hogar && sinProfesional;
  return switch (s) {
    SeccionFichaTrabajo.informacion => null,
    SeccionFichaTrabajo.presupuestos =>
      todo ? 'Añadir presupuesto' : (hogar ? null : 'Nuevo presupuesto'),
    SeccionFichaTrabajo.pagos => hogar ? 'Añadir pago' : null,
    SeccionFichaTrabajo.citas =>
      todo ? 'Añadir cita' : (hogar ? null : 'Nueva cita'),
    SeccionFichaTrabajo.facturas => 'Añadir factura',
    SeccionFichaTrabajo.documentos => 'Añadir documento',
  };
}

/// Qué abre un botón de añadir. El botón fijo de abajo y el botón de cada
/// caja lanzan el mismo destino con la misma función (CEO, 2026-12-31: una
/// sola manera de añadir cada cosa). [factura] es un documento con el tipo
/// ya puesto en Factura.
enum DestinoAnadir { pago, documento, foto, presupuesto, cita, factura }

/// Destino del botón de añadir de cada caja ([textoAnadirSeccion]); en
/// «Información general» es el de Fotos.
DestinoAnadir? destinoAnadirSeccion(
  SeccionFichaTrabajo s,
  RolEnTrabajo rol, {
  bool sinProfesional = false,
}) {
  final hogar = rol == RolEnTrabajo.propietario;
  final todo = hogar && sinProfesional;
  return switch (s) {
    SeccionFichaTrabajo.informacion => DestinoAnadir.foto,
    SeccionFichaTrabajo.presupuestos =>
      (todo || !hogar) ? DestinoAnadir.presupuesto : null,
    SeccionFichaTrabajo.pagos => hogar ? DestinoAnadir.pago : null,
    SeccionFichaTrabajo.citas => (todo || !hogar) ? DestinoAnadir.cita : null,
    SeccionFichaTrabajo.facturas => DestinoAnadir.factura,
    SeccionFichaTrabajo.documentos => DestinoAnadir.documento,
  };
}

/// Las fotos las añaden los dos.
const textoAnadirFoto = 'Añadir foto';

/// Pro, con presupuesto aceptado: el cambio, como hasta ahora.
const textoAnadirCambio = 'Cambio de presupuesto';

/// Botón «+ Añadir …» de una pantalla de caja.
class BotonAnadirSeccion extends StatelessWidget {
  const BotonAnadirSeccion({
    required this.texto,
    required this.onPressed,
    super.key,
  });

  final String texto;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      key: ValueKey('anadir-$texto'),
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s3),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ReparaRadius.sm),
        ),
      ),
      child: ContenidoBotonConIcono(icono: Icons.add, texto: texto),
    );
  }
}

/// Cabecera de una pantalla de caja: «Pagos (3.000,00 €)» y, debajo, los
/// botones de añadir que correspondan al papel.
class CabeceraSeccionFicha extends StatelessWidget {
  const CabeceraSeccionFicha({
    required this.titulo,
    this.resumen,
    this.acciones = const [],
    super.key,
  });

  final String titulo;

  /// Va entre paréntesis tras el título: «3.000,00 €», «2».
  final String? resumen;
  final List<Widget> acciones;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            text: titulo,
            children: [
              if (resumen != null)
                TextSpan(
                  text: ' ($resumen)',
                  style: textTheme.titleMedium?.copyWith(
                    color: context.colors.inkMuted,
                  ),
                ),
            ],
          ),
          key: const ValueKey('cabecera-seccion-ficha'),
          style: textTheme.headlineSmall,
        ),
        for (final a in acciones) ...[
          const SizedBox(height: ReparaSpace.s3),
          a,
        ],
        const SizedBox(height: ReparaSpace.s4),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Presupuestos y cambios juntos
// ---------------------------------------------------------------------------

/// Un presupuesto o un cambio en la lista de la caja Presupuestos.
class ElementoPresupuestos {
  const ElementoPresupuestos.presupuesto(Presupuesto this.presupuesto)
    : cambio = null;
  const ElementoPresupuestos.cambio(CambioAlcance this.cambio)
    : presupuesto = null;

  final Presupuesto? presupuesto;
  final CambioAlcance? cambio;

  bool get pendiente =>
      presupuesto?.estado == EstadoPresupuesto.enviado ||
      cambio?.estado == EstadoCambioAlcance.pendiente;
}

/// Presupuestos y cambios juntos, lo pendiente primero; después los
/// presupuestos (del más reciente) y los cambios (del más reciente).
List<ElementoPresupuestos> ordenarPresupuestosYCambios(
  List<Presupuesto> presupuestos,
  List<CambioAlcance> cambios, {
  RolEnTrabajo rol = RolEnTrabajo.propietario,
}) {
  final todos = [
    for (final p in presupuestos)
      // El propietario nunca ve borradores del profesional.
      if (rol == RolEnTrabajo.profesional ||
          p.estado != EstadoPresupuesto.borrador)
        ElementoPresupuestos.presupuesto(p),
    for (final c in cambios) ElementoPresupuestos.cambio(c),
  ];
  return [
    ...todos.where((e) => e.pendiente),
    ...todos.where((e) => !e.pendiente),
  ];
}

String _estadoPresupuesto(EstadoPresupuesto e, RolEnTrabajo rol) =>
    switch (e) {
      EstadoPresupuesto.borrador => 'Borrador sin enviar',
      EstadoPresupuesto.enviado =>
        rol == RolEnTrabajo.propietario ? 'Por revisar' : 'Esperando respuesta',
      EstadoPresupuesto.aceptado => 'Aceptado',
      EstadoPresupuesto.rechazado => 'No aceptado',
      EstadoPresupuesto.cancelado => 'Cancelado',
    };

String _estadoCambio(EstadoCambioAlcance e, RolEnTrabajo rol) => switch (e) {
  EstadoCambioAlcance.pendiente =>
    rol == RolEnTrabajo.propietario ? 'Por revisar' : 'Esperando respuesta',
  EstadoCambioAlcance.aprobado => 'Aceptado',
  EstadoCambioAlcance.rechazado => 'No aceptado',
  EstadoCambioAlcance.cancelado => 'Cancelado',
};

/// Lista de la caja Presupuestos: una fila por presupuesto o cambio, lo
/// pendiente primero y resaltado. Tocar una fila llama a [onTap].
class ListaPresupuestosFicha extends StatelessWidget {
  const ListaPresupuestosFicha({
    required this.elementos,
    required this.rol,
    required this.onTap,
    this.textoVacio = 'Sin presupuestos todavía.',
    super.key,
  });

  final List<ElementoPresupuestos> elementos;
  final RolEnTrabajo rol;
  final ValueChanged<ElementoPresupuestos> onTap;

  /// Lo que se dice sin ninguno; null: nada (sin profesional, la lista de
  /// presupuestos en documento ya lo dice).
  final String? textoVacio;

  @override
  Widget build(BuildContext context) {
    if (elementos.isEmpty) {
      final vacio = textoVacio;
      if (vacio == null) return const SizedBox.shrink();
      return Text(vacio, style: Theme.of(context).textTheme.bodySmall);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final e in elementos) ...[
          _FilaFicha(
            key: ValueKey(
              e.presupuesto != null
                  ? 'fila-presupuesto-${e.presupuesto!.id}'
                  : 'fila-cambio-${e.cambio!.id}',
            ),
            icono: e.presupuesto != null
                ? Icons.request_quote_outlined
                : Icons.difference_outlined,
            titulo: e.presupuesto != null
                ? 'Presupuesto ${e.presupuesto!.numero}'
                      '${e.presupuesto!.version > 1 ? ' (versión ${e.presupuesto!.version})' : ''}'
                : 'Cambio: ${e.cambio!.titulo}',
            subtitulo: e.presupuesto != null
                ? _estadoPresupuesto(e.presupuesto!.estado, rol)
                : _estadoCambio(e.cambio!.estado, rol),
            importe: e.presupuesto != null
                ? '${e.presupuesto!.total.euros} €'
                : (e.cambio!.importeAdicional == null
                      ? null
                      : _conSigno(e.cambio!.importeAdicional!)),
            resaltada: e.pendiente,
            onTap: () => onTap(e),
          ),
          const SizedBox(height: ReparaSpace.s2),
        ],
      ],
    );
  }
}

String _conSigno(double v) => v < 0 ? '-${(-v).euros} €' : '+${v.euros} €';

/// Fila de lista de una caja: icono, título, subtítulo, importe y chevron;
/// [resaltada] la pinta en ámbar (pendiente de responder).
class _FilaFicha extends StatelessWidget {
  const _FilaFicha({
    required this.icono,
    required this.titulo,
    this.onTap,
    this.subtitulo,
    this.importe,
    this.trailing,
    this.resaltada = false,
    super.key,
  });

  final IconData icono;
  final String titulo;
  final String? subtitulo;
  final String? importe;
  final Widget? trailing;
  final bool resaltada;

  /// null: la fila no se toca y no lleva chevron.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: resaltada
          ? context.colors.warning.withValues(alpha: 0.10)
          : context.colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: resaltada
              ? context.colors.warning.withValues(alpha: 0.5)
              : context.colors.border,
          width: resaltada ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            ReparaSpace.s4,
            ReparaSpace.s3,
            ReparaSpace.s2,
            ReparaSpace.s3,
          ),
          child: Row(
            children: [
              Icon(
                icono,
                color: resaltada
                    ? context.colors.warningText
                    : context.colors.brand,
              ),
              const SizedBox(width: ReparaSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: textTheme.titleMedium),
                    if (subtitulo != null)
                      Text(
                        subtitulo!,
                        style: textTheme.bodySmall?.copyWith(
                          color: resaltada ? context.colors.warningText : null,
                          fontWeight: resaltada ? FontWeight.w700 : null,
                        ),
                      ),
                    if (trailing != null) ...[
                      const SizedBox(height: ReparaSpace.s1),
                      trailing!,
                    ],
                  ],
                ),
              ),
              if (importe != null) ...[
                const SizedBox(width: ReparaSpace.s2),
                // Flexible: con letra grande el importe encoge (nunca se
                // corta) en vez de empujar la fila fuera de la pantalla.
                Flexible(
                  child: ReparaText.amountFit(
                    importe!,
                    style: ReparaText.amount(context).copyWith(fontSize: 15),
                    alignment: Alignment.centerRight,
                  ),
                ),
              ],
              if (onTap != null)
                Icon(Icons.chevron_right, color: context.colors.inkMuted)
              else
                const SizedBox(width: ReparaSpace.s2),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Citas
// ---------------------------------------------------------------------------

/// Citas del trabajo: las que esperan respuesta primero, después por fecha.
List<Cita> ordenarCitasFicha(List<Cita> citas) {
  final porFecha = [...citas]..sort((a, b) => a.fecha.compareTo(b.fecha));
  bool espera(Cita c) =>
      !c.completada && c.estado == EstadoCita.pendienteConfirmacion;
  return [...porFecha.where(espera), ...porFecha.where((c) => !espera(c))];
}

/// Lista de citas. Solo se tocan las que tienen algo que hacer
/// ([esTocable]); las demás (confirmadas, pasadas…) van sin chevron: no
/// hay un detalle que repita lo mismo (CEO, 2026-12-31).
class ListaCitasFicha extends StatelessWidget {
  const ListaCitasFicha({
    required this.citas,
    required this.onTap,
    required this.esTocable,
    this.rol,
    super.key,
  });

  /// Ya ordenadas ([ordenarCitasFicha]). Las propias del propietario
  /// ([Cita.propia]) van sin etiqueta de estado: nadie tiene que
  /// confirmarlas.
  final List<Cita> citas;

  /// Quién mira, para el texto del estado (null: propietario).
  final RolEnTrabajo? rol;
  final ValueChanged<Cita> onTap;
  final bool Function(Cita) esTocable;

  @override
  Widget build(BuildContext context) {
    if (citas.isEmpty) {
      return Text(
        'Sin citas todavía.',
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in citas) ...[
          _FilaFicha(
            key: ValueKey('fila-cita-${c.id}'),
            icono: Icons.event_outlined,
            titulo: fechaCitaCorta(c),
            subtitulo: c.titulo.trim().isEmpty ? null : c.titulo,
            trailing: c.propia
                ? null
                : EtiquetaEstadoCita(
                    estado: c.estado,
                    compacta: true,
                    rol: rol,
                  ),
            resaltada:
                !c.completada && c.estado == EstadoCita.pendienteConfirmacion,
            onTap: esTocable(c) ? () => onTap(c) : null,
          ),
          const SizedBox(height: ReparaSpace.s2),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Nombres de los documentos
// ---------------------------------------------------------------------------

/// Título de un documento en la ficha (CEO, 2026-12-31: que siempre diga
/// qué es): la etiqueta de su origen si la tiene («Justificante de pago ·
/// 3.000,00 €», «Cambio · Válvula», «Presupuesto», «Fin de trabajo»); si
/// no, «<Tipo> · <fecha corta>» («Factura · 23 dic», «Otro documento · 23
/// dic»). Nunca el proveedor ni un nombre de archivo (van debajo).
String tituloDocumentoFicha(Documento d) {
  if (d.origen == OrigenDocumento.pago) {
    final importe = d.importe;
    return importe == null
        ? 'Justificante de pago'
        : 'Justificante de pago · ${importe.euros} €';
  }
  final deOrigen = tituloDeOrigenDocumento(d);
  if (deOrigen != null) return deOrigen;
  final tipo = d.tipo == TipoDocumento.otro
      ? 'Otro documento'
      : nombreTipoDocumento(d.tipo);
  final fecha = d.fecha ?? d.createdAt;
  return fecha == null ? tipo : '$tipo · ${fechaDiaMes(fecha)}';
}

/// Lo que va debajo, en pequeño: el proveedor (o el nombre del archivo si
/// lo escribió una persona) solo si añade algo al título, y quién lo subió
/// ([autor]: «Subido por ti», «Del profesional»…). null si no hay nada.
String? subtituloDocumentoFicha(Documento d, {String? autor}) {
  final titulo = tituloDocumentoFicha(d);
  final proveedor = d.proveedor?.trim() ?? '';
  final archivo = d.nombreArchivo.trim();
  final quien = proveedor.isNotEmpty
      ? proveedor
      : (archivo.isNotEmpty && !esNombreArchivoTecnico(archivo)
            ? archivo
            : '');
  final partes = [
    if (quien.isNotEmpty && !titulo.contains(quien)) quien,
    if (autor != null && autor.isNotEmpty) autor,
  ];
  return partes.isEmpty ? null : partes.join(' · ');
}

// ---------------------------------------------------------------------------
// Información general
// ---------------------------------------------------------------------------

/// Título de cada bloque de «Información general».
class TituloBloqueFicha extends StatelessWidget {
  const TituloBloqueFicha(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(
        top: ReparaSpace.s5,
        bottom: ReparaSpace.s2,
      ),
      child: Text(texto, style: Theme.of(context).textTheme.headlineSmall),
    );
  }
}

/// El propietario puede valorar solo un trabajo real ya TERMINADO con un
/// profesional conectado (CLAUDE.md: valoraciones secundarias y solo sobre
/// trabajos hechos dentro de Repara). Nunca en curso ni desde Pro.
bool puedeValorarTrabajo(Registro r, RolEnTrabajo rol) =>
    rol == RolEnTrabajo.propietario &&
    r.profesionalUid != null &&
    r.estado == EstadoRegistro.terminado;

/// «★★★★☆».
String estrellasValoracion(int puntuacion) {
  final n = puntuacion < 0 ? 0 : (puntuacion > 5 ? 5 : puntuacion);
  return '${'★' * n}${'☆' * (5 - n)}';
}

Uri uriLlamar(String telefono) =>
    Uri(scheme: 'tel', path: telefono.replaceAll(RegExp(r'\s'), ''));

/// El mismo enlace de WhatsApp que el resto de la app (contacto_acciones).
Uri uriWhatsApp(String telefono) =>
    Uri.parse('https://wa.me/${telefono.replaceAll(RegExp(r'[^0-9]'), '')}');

/// «Llamar» y «WhatsApp» con el teléfono que ya se tiene guardado. Uno al
/// lado del otro si caben; con poco ancho o letra grande, uno debajo del
/// otro (a 320 pt y ×1,3 «WhatsApp» no cabía al lado y desbordaba).
class BotonesLlamarWhatsApp extends StatelessWidget {
  const BotonesLlamarWhatsApp({required this.telefono, super.key});

  final String telefono;

  /// Ancho mínimo (a escala ×1) para ponerlos uno al lado del otro.
  static const double anchoLadoALado = 300;

  @override
  Widget build(BuildContext context) {
    final llamar = OutlinedButton(
      key: const ValueKey('ficha-llamar'),
      onPressed: () => launchUrl(uriLlamar(telefono)),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      child: const ContenidoBotonConIcono(
        icono: Icons.call_outlined,
        texto: 'Llamar',
      ),
    );
    final whatsapp = OutlinedButton(
      key: const ValueKey('ficha-whatsapp'),
      onPressed: () => launchUrl(
        uriWhatsApp(telefono),
        mode: LaunchMode.externalApplication,
      ),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      child: const ContenidoBotonConIcono(
        icono: Icons.chat_outlined,
        texto: 'WhatsApp',
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final escala = MediaQuery.textScalerOf(context).scale(1);
        final ladoALado = constraints.maxWidth / escala >= anchoLadoALado;
        if (!ladoALado) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              llamar,
              const SizedBox(height: ReparaSpace.s2),
              whatsapp,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: llamar),
            const SizedBox(width: ReparaSpace.s3),
            Expanded(child: whatsapp),
          ],
        );
      },
    );
  }
}

/// Icono + texto para el hijo de un botón, con el texto flexible: si no
/// cabe en una línea pasa a dos (entre palabras), nunca desborda.
class ContenidoBotonConIcono extends StatelessWidget {
  const ContenidoBotonConIcono({
    required this.icono,
    required this.texto,
    super.key,
  });

  final IconData icono;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icono, size: 18),
        const SizedBox(width: ReparaSpace.s2),
        Flexible(child: Text(texto, textAlign: TextAlign.center)),
      ],
    );
  }
}

/// «2 años» / «1 año» / «18 meses».
String duracionGarantia(int meses) {
  if (meses % 12 == 0) {
    final anios = meses ~/ 12;
    return anios == 1 ? '1 año' : '$anios años';
  }
  return meses == 1 ? '1 mes' : '$meses meses';
}

String _fechaDMA(DateTime f) =>
    '${f.day.toString().padLeft(2, '0')}/${f.month.toString().padLeft(2, '0')}/${f.year}';

/// «Garantía del profesional: 2 años · hasta 15/03/2028», o null si el
/// profesional no declaró garantía.
String? textoGarantiaProfesional(Registro r) {
  if (!r.tieneGarantiaDeclarada) return null;
  return 'Garantía del profesional: ${duracionGarantia(r.garantiaMeses!)}'
      ' · hasta ${_fechaDMA(r.garantiaHasta!)}';
}

/// Aviso si a la garantía le quedan menos de 3 meses (o ya terminó).
String? avisoGarantiaProfesional(Registro r, DateTime ahora) {
  if (!r.tieneGarantiaDeclarada) return null;
  final hasta = r.garantiaHasta!;
  if (hasta.isBefore(ahora)) return 'La garantía ya ha terminado.';
  final limite = DateTime(ahora.year, ahora.month + 3, ahora.day);
  if (hasta.isBefore(limite)) return 'Quedan menos de 3 meses de garantía.';
  return null;
}

/// Bloque destacado con la garantía del profesional. Nada si no la hay.
class BloqueGarantiaProfesional extends StatelessWidget {
  const BloqueGarantiaProfesional({
    required this.registro,
    this.ahora,
    super.key,
  });

  final Registro registro;
  final DateTime? ahora;

  @override
  Widget build(BuildContext context) {
    final texto = textoGarantiaProfesional(registro);
    if (texto == null) return const SizedBox.shrink();
    final aviso = avisoGarantiaProfesional(registro, ahora ?? DateTime.now());
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey('ficha-garantia-profesional'),
      padding: const EdgeInsets.all(ReparaSpace.s4),
      decoration: BoxDecoration(
        color: context.colors.success.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(ReparaRadius.md),
        border: Border.all(
          color: context.colors.success.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.verified_user_outlined, color: context.colors.success),
          const SizedBox(width: ReparaSpace.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(texto, style: textTheme.titleMedium),
                if (registro.garantiaAlcance?.trim().isNotEmpty == true)
                  Text(
                    registro.garantiaAlcance!.trim(),
                    style: textTheme.bodySmall,
                  ),
                if (aviso != null) ...[
                  const SizedBox(height: ReparaSpace.s1),
                  Text(
                    aviso,
                    key: const ValueKey('ficha-garantia-aviso'),
                    style: textTheme.bodySmall?.copyWith(
                      color: context.colors.warningText,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Bloque «El trabajo»: descripción, elemento · habitación (tocable si hay
/// [onTapElemento]), referencia, fecha de inicio, estado y garantía.
class BloqueElTrabajo extends StatelessWidget {
  const BloqueElTrabajo({
    required this.registro,
    this.habitacion,
    this.onTapElemento,
    this.ahora,
    super.key,
  });

  final Registro registro;
  final String? habitacion;
  final VoidCallback? onTapElemento;
  final DateTime? ahora;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final lugar = [
      registro.elementoNombre.trim(),
      habitacion?.trim() ?? '',
    ].where((s) => s.isNotEmpty).join(' · ');
    final descripcion = registro.descripcion?.trim();
    Widget dato(String etiqueta, String valor, {Key? key}) => Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: ReparaSpace.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(etiqueta, style: textTheme.bodySmall),
          ),
          Expanded(child: Text(valor, style: textTheme.bodyLarge)),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (descripcion != null && descripcion.isNotEmpty) ...[
          Text(
            descripcion,
            key: const ValueKey('ficha-descripcion'),
            style: textTheme.bodyLarge,
          ),
          const SizedBox(height: ReparaSpace.s3),
        ],
        if (lugar.isNotEmpty)
          onTapElemento == null
              ? dato('Elemento', lugar)
              : InkWell(
                  key: const ValueKey('ficha-ir-elemento'),
                  onTap: onTapElemento,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: ReparaSpace.s2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 110,
                          child: Text('Elemento', style: textTheme.bodySmall),
                        ),
                        Expanded(
                          child: Text(
                            lugar,
                            style: textTheme.bodyLarge?.copyWith(
                              color: context.colors.brand,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 20,
                          color: context.colors.inkMuted,
                        ),
                      ],
                    ),
                  ),
                ),
        dato('Referencia', referenciaTrabajo(registro.id)),
        dato(
          'Inicio',
          '${registro.fecha.day.toString().padLeft(2, '0')}/'
              '${registro.fecha.month.toString().padLeft(2, '0')}/'
              '${registro.fecha.year}',
        ),
        dato(
          'Estado',
          nombreEstadoRegistro(estadoRegistroMostrado(registro)),
          key: const ValueKey('ficha-estado'),
        ),
        if (registro.tieneGarantiaDeclarada) ...[
          const SizedBox(height: ReparaSpace.s2),
          BloqueGarantiaProfesional(registro: registro, ahora: ahora),
        ],
      ],
    );
  }
}

/// Bloque «Fotos»: antes y después (si se eligieron) y la galería, con
/// «+ Añadir foto».
class BloqueFotosFicha extends StatelessWidget {
  const BloqueFotosFicha({
    required this.fotos,
    required this.onAbrir,
    required this.onAnadir,
    this.antes,
    this.despues,
    this.onElegirPortada,
    super.key,
  });

  final List<String> fotos;
  final ValueChanged<int> onAbrir;
  final VoidCallback onAnadir;
  final String? antes;
  final String? despues;

  /// Solo Hogar: elegir las fotos de antes y después.
  final VoidCallback? onElegirPortada;

  /// Seam de solo test: pinta la foto sin red.
  @visibleForTesting
  static Widget Function(String url)? debugImagen;

  Widget _foto(BuildContext context, String url) =>
      debugImagen?.call(url) ??
      CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.cover,
        memCacheWidth: 400,
        placeholder: (context, url) =>
            ColoredBox(color: context.colors.surfaceMuted),
        errorWidget: (context, url, error) =>
            ColoredBox(color: context.colors.surfaceMuted),
      );

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    Widget miniatura(String url, {String? etiqueta, VoidCallback? onTap}) =>
        GestureDetector(
          onTap: onTap,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(ReparaRadius.sm),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _foto(context, url),
                if (etiqueta != null)
                  Positioned(
                    left: 6,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: context.colors.surface,
                        borderRadius: BorderRadius.circular(ReparaRadius.pill),
                      ),
                      child: Text(
                        etiqueta,
                        style: textTheme.labelSmall?.copyWith(
                          color: context.colors.ink,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
    final portada = [
      if (antes != null) (url: antes!, etiqueta: 'Antes'),
      if (despues != null) (url: despues!, etiqueta: 'Después'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (portada.isNotEmpty) ...[
          Row(
            children: [
              for (var i = 0; i < portada.length; i++) ...[
                if (i > 0) const SizedBox(width: ReparaSpace.s2),
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: miniatura(
                      portada[i].url,
                      etiqueta: portada[i].etiqueta,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: ReparaSpace.s3),
        ],
        if (fotos.isEmpty)
          Text('Sin fotos todavía.', style: textTheme.bodySmall)
        else
          GridView.count(
            key: const ValueKey('ficha-fotos-galeria'),
            crossAxisCount: 3,
            mainAxisSpacing: ReparaSpace.s2,
            crossAxisSpacing: ReparaSpace.s2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (var i = 0; i < fotos.length; i++)
                miniatura(fotos[i], onTap: () => onAbrir(i)),
            ],
          ),
        const SizedBox(height: ReparaSpace.s3),
        BotonAnadirSeccion(texto: textoAnadirFoto, onPressed: onAnadir),
        if (onElegirPortada != null)
          TextButton(
            onPressed: onElegirPortada,
            child: const Text('Elegir fotos de antes y después'),
          ),
      ],
    );
  }
}
