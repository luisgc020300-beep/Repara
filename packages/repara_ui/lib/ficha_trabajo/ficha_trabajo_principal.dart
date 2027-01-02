// packages/repara_ui/lib/ficha_trabajo/ficha_trabajo_principal.dart
//
// Pantalla principal de un trabajo con profesional, igual en Hogar y en Pro
// (diseño de Gemini aprobado por el CEO, 2026-12-30, y revisión de
// usabilidad ideas/repara/2026-12-30-usabilidad-ficha-trabajo-profesional.md
// en el estudio). Sustituye a las pestañas Actividad · Citas · Pagos ·
// Documentos por:
// - el bloque de título bajo la foto (estado ENCIMA del título),
// - tres cifras (solo con presupuesto aceptado),
// - la tarjeta «Qué toca ahora» con UNA acción según estado y papel,
// - cajas apiladas que abren cada una su pantalla.
//
// Aquí solo hay funciones puras (probables sin Firebase) y widgets de
// presentación: los datos llegan ya leídos desde cada app, con las mismas
// consultas de siempre. Nunca se sugiere valorar desde esta pantalla.
import 'package:flutter/material.dart';
import 'package:repara_core/cambio_alcance.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/presupuesto.dart';
import 'package:repara_core/registro.dart';

import '../estado_registro_chip.dart';
import '../referencia_trabajo.dart';

// ---------------------------------------------------------------------------
// Secciones (cajas)
// ---------------------------------------------------------------------------

/// Cajas de la pantalla principal, en su orden. «Facturas» (CEO,
/// 2027-01-02) entre Citas y Documentos: las facturas del trabajo que se
/// suben como documento. Repara no emite facturas: solo las guarda.
enum SeccionFichaTrabajo {
  informacion,
  presupuestos,
  pagos,
  citas,
  facturas,
  documentos,
}

String tituloSeccionFicha(SeccionFichaTrabajo s) => switch (s) {
  SeccionFichaTrabajo.informacion => 'Información general',
  SeccionFichaTrabajo.presupuestos => 'Presupuestos',
  SeccionFichaTrabajo.pagos => 'Pagos',
  SeccionFichaTrabajo.citas => 'Citas',
  SeccionFichaTrabajo.facturas => 'Facturas',
  SeccionFichaTrabajo.documentos => 'Documentos',
};

IconData iconoSeccionFicha(SeccionFichaTrabajo s) => switch (s) {
  SeccionFichaTrabajo.informacion => Icons.info_outline,
  SeccionFichaTrabajo.presupuestos => Icons.request_quote_outlined,
  SeccionFichaTrabajo.pagos => Icons.payments_outlined,
  SeccionFichaTrabajo.citas => Icons.calendar_today_outlined,
  SeccionFichaTrabajo.facturas => Icons.receipt_long_outlined,
  SeccionFichaTrabajo.documentos => Icons.description_outlined,
};

/// Resumen de una caja: una línea (como mucho dos) y una insignia opcional.
/// [aviso] pinta la insignia en ámbar (algo pendiente de responder).
class ResumenCaja {
  const ResumenCaja(this.texto, {this.insignia, this.aviso = false});

  final String texto;
  final String? insignia;
  final bool aviso;
}

// ---------------------------------------------------------------------------
// Fechas y nombres (sin intl: abreviaturas sin punto, «Jue 8 ene»)
// ---------------------------------------------------------------------------

const _diasCortos = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
const _diasLargos = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];
const _mesesCortos = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];
const _mesesLargos = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

String _dosCifras(int n) => n.toString().padLeft(2, '0');

String _hora(DateTime f) => '${_dosCifras(f.hour)}:${_dosCifras(f.minute)}';

/// «Jue 8 ene · 10:00» (sin hora si la cita es de todo el día).
String fechaCitaCorta(Cita c) {
  final f = c.fecha;
  final base = '${_diasCortos[f.weekday - 1]} ${f.day} ${_mesesCortos[f.month - 1]}';
  return c.todoElDia ? base : '$base · ${_hora(f)}';
}

/// «el jueves 8 de enero a las 10:00» (sin hora si es de todo el día).
String fechaCitaLarga(Cita c) {
  final f = c.fecha;
  final base =
      'el ${_diasLargos[f.weekday - 1]} ${f.day} de ${_mesesLargos[f.month - 1]}';
  return c.todoElDia ? base : '$base a las ${_hora(f)}';
}

/// «03/2028».
String mesAnio(DateTime f) => '${_dosCifras(f.month)}/${f.year}';

/// Nombre del profesional tal como lo ve el propietario: el del registro
/// o, si no, los de su lista de profesionales. null si no hay ninguno.
String? nombreProfesionalFicha(Registro r) {
  final directo = r.profesionalNombre?.trim();
  if (directo != null && directo.isNotEmpty) return directo;
  final lista = r.listaProfesionales
      .map((p) => p.nombre.trim())
      .where((n) => n.isNotEmpty)
      .toList();
  return lista.isEmpty ? null : lista.join(', ');
}

T? _primero<T>(Iterable<T> lista, bool Function(T) test) {
  for (final e in lista) {
    if (test(e)) return e;
  }
  return null;
}

bool _trabajoCerrado(EstadoRegistro e) =>
    e == EstadoRegistro.pendienteConfirmacion ||
    e == EstadoRegistro.pendientePago ||
    e == EstadoRegistro.terminado ||
    e == EstadoRegistro.archivado;

/// Presupuesto enviado y sin responder (la lista llega del más reciente al
/// más antiguo, PresupuestoService).
Presupuesto? presupuestoPorResponder(List<Presupuesto> presupuestos) =>
    _primero(presupuestos, (p) => p.estado == EstadoPresupuesto.enviado);

CambioAlcance? cambioPorResponder(List<CambioAlcance> cambios) =>
    _primero(cambios, (c) => c.estado == EstadoCambioAlcance.pendiente);

DateTime _inicioDelDia(DateTime f) => DateTime(f.year, f.month, f.day);

/// Citas que siguen en pie: ni completadas ni rechazadas, de hoy en
/// adelante, por fecha.
List<Cita> citasPendientes(List<Cita> citas, DateTime ahora) {
  final hoy = _inicioDelDia(ahora);
  return citas
      .where(
        (c) =>
            !c.completada &&
            c.estado != EstadoCita.rechazada &&
            !c.fecha.isBefore(hoy),
      )
      .toList()
    ..sort((a, b) => a.fecha.compareTo(b.fecha));
}

double _quedaPorPagar(double? presupuesto, double pagado) {
  if (presupuesto == null) return 0;
  final queda = presupuesto - pagado;
  return queda > 0.004 ? queda : 0;
}

// ---------------------------------------------------------------------------
// «Qué toca ahora»
// ---------------------------------------------------------------------------

/// La única acción de la tarjeta. Cada app decide qué abre:
/// - [revisarPresupuesto]: Hogar, la pantalla Presupuestos (la hoja de
///   revisar llega en la parte B).
/// - [verCita]: Hogar, la pantalla Citas.
/// - [apuntarPago]: Hogar, el flujo de añadir pago de siempre.
/// - [crearPresupuesto]: Pro, el editor de presupuesto.
/// - [anadirFactura]: Hogar sin profesional, subir la factura.
enum AccionQueToca {
  revisarPresupuesto,
  verCita,
  apuntarPago,
  crearPresupuesto,
  anadirFactura,
}

String etiquetaAccionQueToca(AccionQueToca a) => switch (a) {
  AccionQueToca.revisarPresupuesto => 'Revisar',
  AccionQueToca.verCita => 'Ver cita',
  AccionQueToca.apuntarPago => 'Apuntar pago',
  AccionQueToca.crearPresupuesto => 'Crear presupuesto',
  AccionQueToca.anadirFactura => 'Añadir factura',
};

const textoTodoAlDia = 'Todo al día';
const textoEtiquetaQueToca = 'Qué toca ahora';

class QueTocaAhora {
  const QueTocaAhora(this.texto, {this.accion});

  static const alDia = QueTocaAhora(textoTodoAlDia);

  final String texto;

  /// null: sin botón (Pro esperando al cliente, o «Todo al día»).
  final AccionQueToca? accion;

  bool get esAlDia => texto == textoTodoAlDia && accion == null;
}

String _importeConSigno(double v) =>
    v < 0 ? '-${(-v).euros} €' : '+${v.euros} €';

/// Lo que toca ahora en un trabajo con profesional, según [rol]. Prioridad:
/// presupuesto o cambio por responder > cita por confirmar > pago. Nunca
/// sugiere valorar (las valoraciones son secundarias, CLAUDE.md).
QueTocaAhora calcularQueTocaAhora({
  required RolEnTrabajo rol,
  required Registro registro,
  required List<Presupuesto> presupuestos,
  required List<CambioAlcance> cambios,
  required List<Cita> citas,
  required double pagado,
  DateTime? ahora,
}) {
  // Con el trabajo cerrado el servidor rechaza cualquier respuesta a un
  // presupuesto o cambio: no se pide (QA 2027-01-01, B-02).
  final abierto = admiteCambiosDeDinero(registro.estado);
  final enviado = abierto ? presupuestoPorResponder(presupuestos) : null;
  final cambio = abierto ? cambioPorResponder(cambios) : null;
  final queda = _quedaPorPagar(registro.presupuesto, pagado);

  if (rol == RolEnTrabajo.propietario) {
    final nombre = nombreProfesionalFicha(registro) ?? 'Tu profesional';
    if (enviado != null) {
      return QueTocaAhora(
        '$nombre te ha mandado un presupuesto de ${enviado.total.euros} €',
        accion: AccionQueToca.revisarPresupuesto,
      );
    }
    if (cambio != null) {
      final importe = cambio.importeAdicional;
      final cuanto = (importe == null || importe == 0)
          ? ''
          : ' de ${_importeConSigno(importe)}';
      return QueTocaAhora(
        '$nombre te ha mandado un cambio de presupuesto$cuanto',
        accion: AccionQueToca.revisarPresupuesto,
      );
    }
    final propuesta = _primero(
      citasPendientes(citas, ahora ?? DateTime.now()),
      (c) => c.estado == EstadoCita.pendienteConfirmacion,
    );
    if (propuesta != null) {
      return QueTocaAhora(
        'Tienes una cita propuesta ${fechaCitaLarga(propuesta)}',
        accion: AccionQueToca.verCita,
      );
    }
    if (queda > 0) {
      return QueTocaAhora(
        'Quedan ${queda.euros} € por pagar',
        accion: AccionQueToca.apuntarPago,
      );
    }
    return QueTocaAhora.alDia;
  }

  // Profesional: Pro no apunta pagos, así que el cobro va sin botón.
  if (enviado != null) {
    return const QueTocaAhora('Esperando que el cliente acepte el presupuesto');
  }
  if (cambio != null) {
    return const QueTocaAhora(
      'Esperando que el cliente acepte el cambio de presupuesto',
    );
  }
  if (registro.presupuesto == null && !_trabajoCerrado(registro.estado)) {
    return const QueTocaAhora(
      'Manda el presupuesto',
      accion: AccionQueToca.crearPresupuesto,
    );
  }
  if (queda > 0) return QueTocaAhora('Cobro pendiente de ${queda.euros} €');
  return QueTocaAhora.alDia;
}

/// Días por delante en los que una cita propia sale en «Qué toca ahora».
const diasCitaProximaQueToca = 7;

const textoAnadirFacturaQueToca =
    'Añade la factura para tener la garantía a mano';

/// Lo que toca ahora en un trabajo SIN profesional de Repara (evento simple
/// o profesional que no usa la app; CEO, 2027-01-02). El propietario lo
/// apunta todo él. Prioridad: pago pendiente > su próxima cita en los
/// próximos días > terminado con coste y sin factura. Nunca sugiere valorar.
/// [citas]: sus citas propias. [facturas]: documentos de la caja Facturas.
QueTocaAhora calcularQueTocaAhoraSinProfesional({
  required Registro registro,
  required List<Cita> citas,
  required double pagado,
  required List<Documento> facturas,
  DateTime? ahora,
}) {
  final momento = ahora ?? DateTime.now();
  final referencia = montoDebidoRegistro(registro);
  final queda = _quedaPorPagar(referencia, pagado);
  if (queda > 0) {
    return QueTocaAhora(
      'Quedan ${queda.euros} € por pagar',
      accion: AccionQueToca.apuntarPago,
    );
  }
  final limite = _inicioDelDia(
    momento,
  ).add(const Duration(days: diasCitaProximaQueToca + 1));
  final proxima = _primero(
    citasPendientes(citas, momento),
    (c) => c.fecha.isBefore(limite),
  );
  if (proxima != null) {
    return QueTocaAhora(
      'Tienes una cita ${fechaCitaLarga(proxima)}',
      accion: AccionQueToca.verCita,
    );
  }
  final terminado =
      registro.estado == EstadoRegistro.terminado ||
      registro.estado == EstadoRegistro.archivado;
  if (terminado && (referencia ?? 0) > 0 && facturas.isEmpty) {
    return const QueTocaAhora(
      textoAnadirFacturaQueToca,
      accion: AccionQueToca.anadirFactura,
    );
  }
  return QueTocaAhora.alDia;
}

// ---------------------------------------------------------------------------
// Documentos: Facturas, Presupuestos y el resto
// ---------------------------------------------------------------------------

/// Va a la caja Facturas: documento de tipo factura que no es el
/// justificante de un pago (esos siguen en Pagos).
bool esFacturaFicha(Documento d) =>
    d.tipo == TipoDocumento.factura && d.origen != OrigenDocumento.pago;

/// Es un presupuesto en documento (subido a mano o el adjunto de un
/// presupuesto formal): va con los presupuestos, no en Documentos.
bool esPresupuestoDocumentoFicha(Documento d) =>
    d.tipo == TipoDocumento.presupuesto ||
    d.origen == OrigenDocumento.presupuesto;

/// Presupuestos en documento que se listan en la caja Presupuestos: los
/// adjuntos de un presupuesto formal ya se ven dentro de su tarjeta.
List<Documento> presupuestosDocumentoFicha(List<Documento> documentos) =>
    documentos
        .where(
          (d) =>
              esPresupuestoDocumentoFicha(d) &&
              d.origen != OrigenDocumento.presupuesto,
        )
        .toList();

List<Documento> facturasFicha(List<Documento> documentos) =>
    documentos.where(esFacturaFicha).toList();

/// Lo que queda para la caja Documentos: sin facturas ni presupuestos, que
/// ya tienen su caja (nunca el mismo documento en dos sitios).
List<Documento> documentosRestoFicha(List<Documento> documentos) => documentos
    .where((d) => !esFacturaFicha(d) && !esPresupuestoDocumentoFicha(d))
    .toList();

double _sumaImportes(List<Documento> documentos) =>
    documentos.fold<double>(0, (a, d) => a + (d.importe ?? 0));

/// «2 facturas · 540,00 €» (sin importe si ninguna lo tiene) o «Sin
/// facturas todavía».
ResumenCaja resumenFacturas(List<Documento> facturas) {
  if (facturas.isEmpty) return const ResumenCaja('Sin facturas todavía');
  final cuantas = _plural(facturas.length, 'factura', 'facturas');
  final total = _sumaImportes(facturas);
  return ResumenCaja(total > 0 ? '$cuantas · ${total.euros} €' : cuantas);
}

/// Caja Presupuestos sin profesional: los que el propietario subió en
/// documento. «1 presupuesto · 320,00 €» o «Sin presupuestos todavía».
ResumenCaja resumenPresupuestosDocumento(List<Documento> presupuestos) {
  if (presupuestos.isEmpty) return const ResumenCaja('Sin presupuestos todavía');
  final cuantos = _plural(presupuestos.length, 'presupuesto', 'presupuestos');
  final total = _sumaImportes(presupuestos);
  return ResumenCaja(total > 0 ? '$cuantos · ${total.euros} €' : cuantos);
}

// ---------------------------------------------------------------------------
// Cifras
// ---------------------------------------------------------------------------

/// Línea única mientras no hay presupuesto aceptado.
String lineaSinPresupuestoAceptado(double? presupuestoPorAceptar) =>
    presupuestoPorAceptar != null
    ? 'Presupuesto ${presupuestoPorAceptar.euros} € · pendiente de aceptar'
    : 'Sin presupuesto todavía';

// ---------------------------------------------------------------------------
// Resúmenes de las cajas
// ---------------------------------------------------------------------------

/// «Fontanería López · Grifo · Cocina». Con el trabajo terminado y garantía
/// declarada por el profesional: «Fontanería López · Garantía hasta 03/2028».
/// En Pro ([profesional] null: es él mismo) solo elemento y habitación.
ResumenCaja resumenInformacionGeneral({
  required Registro registro,
  String? profesional,
  String? habitacion,
}) {
  String? limpio(String? s) {
    final t = s?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  final pro = limpio(profesional);
  if (_trabajoCerrado(registro.estado) &&
      registro.tieneGarantiaDeclarada &&
      registro.garantiaHasta != null) {
    final garantia = 'Garantía hasta ${mesAnio(registro.garantiaHasta!)}';
    return ResumenCaja(pro == null ? garantia : '$pro · $garantia');
  }
  final partes = [
    ?pro,
    ?limpio(registro.elementoNombre),
    ?limpio(habitacion),
  ];
  return ResumenCaja(
    partes.isEmpty ? nombreTipoRegistro(registro.tipo) : partes.join(' · '),
  );
}

String _plural(int n, String singular, String plural) =>
    '$n ${n == 1 ? singular : plural}';

/// «Aceptado: 320,00 € · 1 cambio pendiente», con la insignia «1 pendiente»
/// si hay presupuesto o cambio por responder.
ResumenCaja resumenPresupuestos({
  required RolEnTrabajo rol,
  required Registro registro,
  required List<Presupuesto> presupuestos,
  required List<CambioAlcance> cambios,
}) {
  final cambiosPendientes = cambios
      .where((c) => c.estado == EstadoCambioAlcance.pendiente)
      .length;
  final presupuestosPendientes = presupuestos
      .where((p) => p.estado == EstadoPresupuesto.enviado)
      .length;
  final pendientes = cambiosPendientes + presupuestosPendientes;
  final insignia = pendientes == 0
      ? null
      : _plural(pendientes, 'pendiente', 'pendientes');

  final String texto;
  final aceptado = registro.presupuesto;
  final enviado = presupuestoPorResponder(presupuestos);
  if (aceptado != null) {
    texto = cambiosPendientes == 0
        ? 'Aceptado: ${aceptado.euros} €'
        : 'Aceptado: ${aceptado.euros} € · '
              '${_plural(cambiosPendientes, 'cambio pendiente', 'cambios pendientes')}';
  } else if (enviado != null) {
    texto = rol == RolEnTrabajo.propietario
        ? 'Presupuesto de ${enviado.total.euros} € por revisar'
        : 'Enviado: ${enviado.total.euros} € · esperando respuesta';
  } else if (rol == RolEnTrabajo.profesional &&
      presupuestos.any((p) => p.estado == EstadoPresupuesto.borrador)) {
    texto = 'Borrador sin enviar';
  } else if (presupuestos.isNotEmpty &&
      presupuestos.first.estado == EstadoPresupuesto.rechazado) {
    texto = 'Presupuesto no aceptado';
  } else {
    texto = 'Sin presupuesto todavía';
  }
  return ResumenCaja(texto, insignia: insignia, aviso: pendientes > 0);
}

/// «Has pagado 150,00 € · Te quedan 255,00 €» (Pro: «Cobrado … ·
/// Pendiente …»), con la insignia «Pagado» («Cobrado» en Pro) al cubrirlo.
ResumenCaja resumenPagos({
  required RolEnTrabajo rol,
  required double? presupuesto,
  required double pagado,
}) {
  final hogar = rol == RolEnTrabajo.propietario;
  if (presupuesto != null) {
    final queda = _quedaPorPagar(presupuesto, pagado);
    final completo = presupuesto > 0 && queda == 0;
    return ResumenCaja(
      hogar
          ? 'Has pagado ${pagado.euros} € · Te quedan ${queda.euros} €'
          : 'Cobrado ${pagado.euros} € · Pendiente ${queda.euros} €',
      insignia: completo ? (hogar ? 'Pagado' : 'Cobrado') : null,
    );
  }
  if (pagado > 0) {
    return ResumenCaja(
      hogar ? 'Has pagado ${pagado.euros} €' : 'Cobrado ${pagado.euros} €',
    );
  }
  return const ResumenCaja('Sin pagos todavía');
}

/// Próxima cita «Jue 8 ene · 10:00» o «Sin citas pendientes»; insignia
/// «Por confirmar» si alguna espera respuesta del propietario.
ResumenCaja resumenCitas(List<Cita> citas, {DateTime? ahora}) {
  final pendientes = citasPendientes(citas, ahora ?? DateTime.now());
  if (pendientes.isEmpty) return const ResumenCaja('Sin citas pendientes');
  final porConfirmar = pendientes.any(
    (c) => c.estado == EstadoCita.pendienteConfirmacion,
  );
  return ResumenCaja(
    fechaCitaCorta(pendientes.first),
    insignia: porConfirmar ? 'Por confirmar' : null,
    aviso: porConfirmar,
  );
}

ResumenCaja resumenDocumentos(int cantidad) => ResumenCaja(
  cantidad == 0
      ? 'Sin documentos todavía'
      : _plural(cantidad, 'documento', 'documentos'),
);

// ---------------------------------------------------------------------------
// Widgets
// ---------------------------------------------------------------------------

/// Bloque bajo la foto: estado (encima, para no estrechar el título),
/// título, «Profesional: …», elemento · habitación y referencia T-xxxx.
class BloqueTituloFicha extends StatelessWidget {
  const BloqueTituloFicha({
    required this.registro,
    this.profesional,
    this.habitacion,
    super.key,
  });

  final Registro registro;

  /// null en Pro (el profesional es quien mira).
  final String? profesional;
  final String? habitacion;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final lugar = [
      registro.elementoNombre.trim(),
      habitacion?.trim() ?? '',
    ].where((s) => s.isNotEmpty).join(' · ');
    final f = registro.fecha;
    final fecha = '${f.day} ${_mesesCortos[f.month - 1]} ${f.year}';
    return Column(
      key: const ValueKey('ficha-bloque-titulo'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        EstadoRegistroChip(estado: estadoRegistroMostrado(registro)),
        const SizedBox(height: ReparaSpace.s2),
        Text(
          registro.titulo,
          key: const ValueKey('ficha-pro-titulo'),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: textTheme.displaySmall,
        ),
        if (profesional != null && profesional!.trim().isNotEmpty) ...[
          const SizedBox(height: ReparaSpace.s1),
          Text.rich(
            TextSpan(
              text: 'Profesional: ',
              children: [
                TextSpan(
                  text: profesional!.trim(),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            key: const ValueKey('ficha-profesional'),
            style: textTheme.bodyLarge?.copyWith(color: context.colors.ink),
          ),
        ],
        if (lugar.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            lugar,
            key: const ValueKey('ficha-lugar'),
            style: textTheme.bodyLarge?.copyWith(color: context.colors.inkMuted),
          ),
        ],
        const SizedBox(height: 2),
        Text(
          '${referenciaTrabajo(registro.id)} · $fecha',
          key: const ValueKey('ficha-cabecera-fecha'),
          style: textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// Cifras de la ficha con presupuesto aceptado: la tarjeta de siempre
/// (CEO, 2026-12-31: «como antes»), [ResumenEconomicoPro]. Sin presupuesto
/// aceptado, una sola línea («Presupuesto X € · pendiente de aceptar» o
/// «Sin presupuesto todavía»). Mismas etiquetas en Hogar y Pro, como antes.
class CifrasFichaTrabajo extends StatelessWidget {
  const CifrasFichaTrabajo({
    required this.rol,
    required this.presupuesto,
    required this.pagado,
    this.presupuestoPorAceptar,
    this.etiquetaTotal = 'Presupuesto',
    super.key,
  });

  final RolEnTrabajo rol;

  /// «Presupuesto» con profesional; «Coste» en un evento sin él (el coste
  /// que apuntó el propietario).
  final String etiquetaTotal;

  /// Presupuesto aceptado (registro.presupuesto); null si aún no hay.
  final double? presupuesto;
  final double pagado;

  /// Importe del presupuesto enviado y sin responder, si lo hay.
  final double? presupuestoPorAceptar;

  @override
  Widget build(BuildContext context) {
    final total = presupuesto;
    if (total != null) {
      return ResumenEconomicoPro(
        presupuesto: total,
        pagado: pagado,
        etiquetaTotal: etiquetaTotal,
      );
    }
    return Container(
      key: const ValueKey('ficha-cifras-linea'),
      padding: const EdgeInsets.symmetric(
        horizontal: ReparaSpace.s4,
        vertical: ReparaSpace.s3,
      ),
      decoration: BoxDecoration(
        color: context.colors.surfaceMuted,
        borderRadius: BorderRadius.circular(ReparaRadius.md),
      ),
      child: Text(
        lineaSinPresupuestoAceptado(presupuestoPorAceptar),
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          color: context.colors.ink,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Presupuesto / Pagado / Pendiente en una tarjeta de tres columnas con
/// icono, etiqueta e importe, y la barra de lo pagado debajo (la de antes
/// del rediseño del 2026-12-30). Mismas cuentas que la antigua
/// _TarjetaEconomica: saldo = presupuesto - pagado (nunca negativo),
/// «Completado» cuando lo pagado cubre el total y barra mientras no.
class ResumenEconomicoPro extends StatelessWidget {
  const ResumenEconomicoPro({
    required this.presupuesto,
    required this.pagado,
    this.etiquetaTotal = 'Presupuesto',
    super.key,
  });

  final double presupuesto;
  final double pagado;

  /// «Presupuesto» o «Coste» (evento sin profesional).
  final String etiquetaTotal;

  @override
  Widget build(BuildContext context) {
    final saldo = (presupuesto - pagado).clamp(0, double.infinity).toDouble();
    final completo = pagado >= presupuesto;
    final porcentaje = presupuesto <= 0
        ? 0.0
        : (pagado / presupuesto).clamp(0, 1).toDouble();
    final textTheme = Theme.of(context).textTheme;

    TextStyle importe({Color? color}) => ReparaText.amount(
      context,
    ).copyWith(fontSize: 16, fontWeight: FontWeight.w700, color: color);

    Widget columna({
      required IconData icono,
      required Color colorIcono,
      required String etiqueta,
      required Widget valor,
    }) => Expanded(
      child: Column(
        children: [
          Icon(icono, size: 20, color: colorIcono),
          const SizedBox(height: ReparaSpace.s1),
          // Encoge en vez de cortar «Presupuesto» a mitad de palabra con
          // letra grande en pantallas estrechas.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              etiqueta,
              maxLines: 1,
              softWrap: false,
              style: textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 2),
          valor,
        ],
      ),
    );

    Widget divisor() =>
        Container(width: 1, height: 44, color: context.colors.border);

    return Container(
      key: const ValueKey('ficha-pro-resumen-economico'),
      padding: const EdgeInsets.fromLTRB(
        ReparaSpace.s2,
        ReparaSpace.s3,
        ReparaSpace.s2,
        ReparaSpace.s3,
      ),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(ReparaRadius.md),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              columna(
                icono: Icons.receipt_long_outlined,
                colorIcono: context.colors.brand,
                etiqueta: etiquetaTotal,
                valor: ReparaText.amountFit(
                  '${presupuesto.euros} €',
                  style: importe(),
                  alignment: Alignment.center,
                ),
              ),
              divisor(),
              columna(
                icono: Icons.check_circle_outline,
                colorIcono: context.colors.success,
                etiqueta: 'Pagado',
                valor: ReparaText.amountFit(
                  '${pagado.euros} €',
                  style: importe(color: context.colors.successText),
                  alignment: Alignment.center,
                ),
              ),
              divisor(),
              completo
                  ? columna(
                      icono: Icons.task_alt,
                      colorIcono: context.colors.success,
                      etiqueta: 'Estado',
                      valor: ReparaText.amountFit(
                        'Completado',
                        style: importe(color: context.colors.successText),
                        alignment: Alignment.center,
                      ),
                    )
                  : columna(
                      icono: Icons.hourglass_empty_outlined,
                      colorIcono: context.colors.inkMuted,
                      etiqueta: 'Pendiente',
                      valor: ReparaText.amountFit(
                        '${saldo.euros} €',
                        style: importe(),
                        alignment: Alignment.center,
                      ),
                    ),
            ],
          ),
          if (!completo) ...[
            const SizedBox(height: ReparaSpace.s3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: ReparaSpace.s2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(ReparaRadius.pill),
                child: LinearProgressIndicator(
                  value: porcentaje,
                  minHeight: 4,
                  backgroundColor: context.colors.surfaceSunken,
                  color: context.colors.success,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// «23 dic».
String fechaDiaMes(DateTime f) => '${f.day} ${_mesesCortos[f.month - 1]}';

/// Tarjeta «Qué toca ahora»: el texto y, si lo hay, un único botón. «Todo
/// al día» va en pequeño y discreto.
class TarjetaQueTocaAhora extends StatelessWidget {
  const TarjetaQueTocaAhora({
    required this.queToca,
    required this.onAccion,
    super.key,
  });

  final QueTocaAhora queToca;
  final ValueChanged<AccionQueToca> onAccion;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final decoracion = BoxDecoration(
      color: context.colors.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: context.colors.border),
    );
    if (queToca.esAlDia) {
      return Container(
        key: const ValueKey('ficha-que-toca'),
        padding: const EdgeInsets.symmetric(
          horizontal: ReparaSpace.s4,
          vertical: ReparaSpace.s3,
        ),
        decoration: decoracion,
        child: Row(
          children: [
            Expanded(
              child: Text(
                textoEtiquetaQueToca,
                style: textTheme.bodySmall,
              ),
            ),
            const SizedBox(width: ReparaSpace.s2),
            Flexible(
              child: Text(
                textoTodoAlDia,
                textAlign: TextAlign.end,
                style: textTheme.bodySmall?.copyWith(
                  color: context.colors.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final accion = queToca.accion;
    return Container(
      key: const ValueKey('ficha-que-toca'),
      padding: const EdgeInsets.all(ReparaSpace.s4),
      decoration: decoracion,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            textoEtiquetaQueToca.toUpperCase(),
            style: textTheme.labelSmall?.copyWith(
              color: context.colors.inkMuted,
            ),
          ),
          const SizedBox(height: ReparaSpace.s1),
          Text(
            queToca.texto,
            key: const ValueKey('ficha-que-toca-texto'),
            style: textTheme.titleMedium?.copyWith(fontSize: 16),
          ),
          if (accion != null) ...[
            const SizedBox(height: ReparaSpace.s3),
            FilledButton(
              key: const ValueKey('ficha-que-toca-accion'),
              onPressed: () => onAccion(accion),
              style: FilledButton.styleFrom(
                backgroundColor: context.colors.brandStrong,
                foregroundColor: context.colors.brandOn,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(ReparaRadius.sm),
                ),
              ),
              child: Text(
                etiquetaAccionQueToca(accion),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Caja de la pantalla principal (como las habitaciones de la pestaña
/// Casa): tarjeta blanca de radio 16, icono de línea, título, resumen,
/// insignia opcional y chevron. Abre su pantalla al tocarla.
class CajaFichaTrabajo extends StatelessWidget {
  const CajaFichaTrabajo({
    required this.seccion,
    required this.resumen,
    required this.onTap,
    super.key,
  });

  final SeccionFichaTrabajo seccion;
  final ResumenCaja resumen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final insignia = resumen.insignia;
    return Material(
      key: ValueKey('ficha-caja-${seccion.name}'),
      color: context.colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: context.colors.border),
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
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: context.colors.surfaceMuted,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  iconoSeccionFicha(seccion),
                  size: 20,
                  color: context.colors.ink,
                ),
              ),
              const SizedBox(width: ReparaSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Wrap: si no caben título e insignia, la insignia baja
                    // a otra línea en vez de partir el título.
                    Wrap(
                      spacing: ReparaSpace.s2,
                      runSpacing: ReparaSpace.s1,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          tituloSeccionFicha(seccion),
                          style: textTheme.titleMedium,
                        ),
                        if (insignia != null)
                          _InsigniaCaja(texto: insignia, aviso: resumen.aviso),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      resumen.texto,
                      key: ValueKey('ficha-caja-${seccion.name}-resumen'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodyLarge?.copyWith(
                        color: context.colors.inkMuted,
                        fontSize: 13.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: context.colors.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _InsigniaCaja extends StatelessWidget {
  const _InsigniaCaja({required this.texto, required this.aviso});

  final String texto;
  final bool aviso;

  @override
  Widget build(BuildContext context) {
    final fg = aviso ? context.colors.warningText : context.colors.successText;
    final bg = aviso
        ? context.colors.warning.withValues(alpha: 0.16)
        : context.colors.success.withValues(alpha: 0.12);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(ReparaRadius.pill),
      ),
      child: Text(
        texto,
        style: TextStyle(
          fontFamily: ReparaText.fontFamily,
          color: fg,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Las seis cajas apiladas, en el orden de [SeccionFichaTrabajo].
class CajasFichaTrabajo extends StatelessWidget {
  const CajasFichaTrabajo({
    required this.resumenes,
    required this.onAbrir,
    super.key,
  });

  final Map<SeccionFichaTrabajo, ResumenCaja> resumenes;
  final ValueChanged<SeccionFichaTrabajo> onAbrir;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in SeccionFichaTrabajo.values) ...[
          if (s.index > 0) const SizedBox(height: ReparaSpace.s3),
          CajaFichaTrabajo(
            seccion: s,
            resumen: resumenes[s] ?? const ResumenCaja(''),
            onTap: () => onAbrir(s),
          ),
        ],
      ],
    );
  }
}

/// Pantalla de una caja: AppBar con el nombre de la caja, sin la foto de
/// la cabecera, y el contenido de [builder] con el registro siempre al día
/// ([registroStream], empezando por [registroInicial]).
class PantallaSeccionFicha extends StatelessWidget {
  const PantallaSeccionFicha({
    required this.seccion,
    required this.registroInicial,
    required this.registroStream,
    required this.builder,
    super.key,
  });

  final SeccionFichaTrabajo seccion;
  final Registro registroInicial;
  final Stream<Registro?> registroStream;
  final Widget Function(BuildContext context, Registro registro) builder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(title: Text(tituloSeccionFicha(seccion))),
      body: StreamBuilder<Registro?>(
        stream: registroStream,
        initialData: registroInicial,
        builder: (context, snap) {
          final registro = snap.data ?? registroInicial;
          return SingleChildScrollView(
            key: ValueKey('ficha-seccion-${seccion.name}'),
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              ReparaSpace.s5,
              ReparaSpace.s4,
              ReparaSpace.s5,
              ReparaSpace.s6,
            ),
            child: SafeArea(top: false, child: builder(context, registro)),
          );
        },
      ),
    );
  }
}

/// Abre la pantalla de [seccion] encima de la ficha.
Future<void> abrirSeccionFicha(
  BuildContext context, {
  required SeccionFichaTrabajo seccion,
  required Registro registro,
  required Stream<Registro?> registroStream,
  required Widget Function(BuildContext context, Registro registro) builder,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => PantallaSeccionFicha(
        seccion: seccion,
        registroInicial: registro,
        registroStream: registroStream,
        builder: builder,
      ),
    ),
  );
}
