// packages/repara_ui/lib/documento_ficha.dart
//
// Ficha de un documento (CEO, 2026-12-10: «que en documentos la lista se
// pueda abrir para ver los documentos y los datos; ahora mismo solo es una
// lista en la que no puedes entrar»). La misma ficha en las dos apps: los
// datos (tipo, proveedor, fecha, importe, notas, garantía, quién lo subió)
// y el archivo -- todas las páginas o fotos, o el PDF.
//
// - Pro: solo lectura (sin [acciones]). Las reglas de Firestore solo dejan
//   actualizar y borrar documentos a los miembros de la casa.
// - Hogar: con [acciones] (adjuntar/sustituir archivo, editar, eliminar), que
//   pone apps/repara_hogar/lib/widgets/documento_abrir.dart.
//
// Abrir cualquier archivo pasa por [verificarAcceso] (el gate biométrico de
// repara_core/documento_gate.dart, el mismo que Hogar): una foto se amplía
// con FotoAmpliadaScreen y un PDF se abre con el visor externo protegido.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/pago.dart';
import 'package:repara_core/pago_service.dart';

import 'abrir_protegido.dart';
import 'app_error.dart';
import 'foto_ampliada_screen.dart';
import 'ios_list.dart';

const textoSubidoPorTi = 'Subido por ti';
const textoSubidoPorCliente = 'Subido por el cliente';
const textoDocumentoSinArchivo =
    'Este documento se guardó solo con datos, sin ningún archivo adjunto.';
const textoDocumentoSoloLectura =
    'Solo puedes verlo. Los documentos solo los edita o elimina el propietario de la vivienda.';

/// Una acción de la ficha (solo Hogar). [alPulsar] se llama DESPUÉS de
/// cerrar la ficha: tras editar, sustituir o eliminar, los datos que
/// enseñaba ya no valdrían.
class AccionDocumento {
  const AccionDocumento({
    required this.icono,
    required this.titulo,
    required this.alPulsar,
    this.subtitulo,
    this.destructiva = false,
  });

  final IconData icono;
  final String titulo;
  final String? subtitulo;
  final bool destructiva;
  final VoidCallback alPulsar;
}

/// true si [documento] lo subió [miUid]: en Pro, solo esos se pueden
/// eliminar (CEO, 2027-01-01); nunca los del propietario.
bool documentoSubidoPorMi(Documento documento, String? miUid) =>
    miUid != null &&
    miUid.isNotEmpty &&
    documento.createdBy != null &&
    documento.createdBy == miUid;

/// Quién subió [documento], visto por el usuario [miUid] del lado Pro:
/// «Subido por ti» o «Subido por el cliente». null si no se sabe (documento
/// antiguo sin `createdBy`, o sin sesión).
String? textoSubidoPor(Documento documento, {required String? miUid}) {
  final autor = documento.createdBy;
  if (autor == null || autor.isEmpty || miUid == null || miUid.isEmpty) {
    return null;
  }
  return autor == miUid ? textoSubidoPorTi : textoSubidoPorCliente;
}


/// Todos los archivos del documento, el principal primero.
List<String> archivosDelDocumento(Documento d) => [
  if (d.url.isNotEmpty) d.url,
  ...d.archivosAdicionales.where((u) => u.isNotEmpty),
];

/// true si la URL apunta a un PDF (por la extensión del objeto en Storage).
bool esUrlPdf(String url) {
  final ruta = Uri.tryParse(url)?.path ?? url;
  return ruta.toLowerCase().endsWith('.pdf');
}

class DocumentoFichaScreen extends StatelessWidget {
  const DocumentoFichaScreen({
    required this.documento,
    this.casaId,
    this.subidoPor,
    this.verificarAcceso,
    this.acciones = const [],
    super.key,
  });

  final Documento documento;

  /// Casa del documento. Con ella, el justificante de un pago enseña el
  /// importe, el método y el concepto del pago (se leen del propio pago:
  /// el Documento nunca guarda ese importe, o Hogar lo sumaría dos veces).
  final String? casaId;

  /// «Subido por ti», «Subido por el cliente»… (cada app sabe quién es el
  /// otro lado; ver [textoSubidoPor]). null: no se muestra.
  final String? subidoPor;

  /// Vacío: solo lectura (Pro). Con acciones: Hogar.
  final List<AccionDocumento> acciones;

  /// Gate antes de abrir un archivo (biometría en la app real).
  final VerificarAccesoDocumento? verificarAcceso;

  /// Lectura del pago del que es justificante, o null si no aplica.
  Future<Pago?> Function()? _pagoDeOrigen() {
    final d = documento;
    final casa = casaId;
    final pagoId = d.origenId;
    final elementoId = d.elementoId;
    final registroId = d.registroId;
    if (d.origen != OrigenDocumento.pago ||
        casa == null ||
        pagoId == null ||
        pagoId.isEmpty ||
        elementoId == null ||
        registroId == null) {
      return null;
    }
    return () => PagoService.obtenerPago(casa, elementoId, registroId, pagoId);
  }

  Future<void> _abrir(BuildContext context, String url) async {
    if (esUrlPdf(url)) {
      await abrirArchivoProtegido(context, url, verificarAcceso: verificarAcceso);
      return;
    }
    if (verificarAcceso != null && !await verificarAcceso!(context)) return;
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => FotoAmpliadaScreen(url: url)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = documento;
    final textTheme = Theme.of(context).textTheme;
    final fecha = d.fecha == null
        ? null
        : DateFormat('d MMM yyyy', 'es_ES').format(d.fecha!);
    final vence = d.fechaVencimiento == null
        ? null
        : DateFormat('d MMM yyyy', 'es_ES').format(d.fechaVencimiento!);
    final garantia = [
      if ((d.garantiaTexto?.trim() ?? '').isNotEmpty) d.garantiaTexto!.trim(),
      if (vence != null) 'Hasta el $vence',
    ].join(' · ');
    final subidoPor = this.subidoPor;
    final normales = acciones.where((a) => !a.destructiva).toList();
    final destructivas = acciones.where((a) => a.destructiva).toList();
    Widget fila(AccionDocumento a) => IosRow(
      key: ValueKey('documento-accion-${a.titulo}'),
      icon: a.icono,
      iconColor: a.destructiva ? context.colors.errorText : context.colors.brand,
      title: a.titulo,
      titleColor: a.destructiva ? context.colors.errorText : null,
      subtitle: a.subtitulo,
      showChevron: false,
      onTap: () {
        Navigator.of(context).pop();
        a.alPulsar();
      },
    );
    final archivos = archivosDelDocumento(d);

    // Datos cortos en «etiqueta  valor» (IosValueRow, como el resto de
    // fichas); los textos largos, con la etiqueta encima.
    final datos = <({String etiqueta, String valor, bool largo})>[
      (etiqueta: 'Tipo', valor: nombreTipoDocumento(d.tipo), largo: false),
      if ((d.proveedor?.trim() ?? '').isNotEmpty)
        (etiqueta: 'Proveedor', valor: d.proveedor!.trim(), largo: false),
      if (fecha != null) (etiqueta: 'Fecha', valor: fecha, largo: false),
      if (d.importe != null)
        (etiqueta: 'Importe', valor: '${d.importe!.euros} €', largo: false),
      if ((d.numeroReferencia?.trim() ?? '').isNotEmpty)
        (etiqueta: 'Nº de referencia', valor: d.numeroReferencia!.trim(), largo: false),
      if (subidoPor != null) (etiqueta: 'Subido por', valor: subidoPor, largo: false),
      if ((d.descripcionTrabajo?.trim() ?? '').isNotEmpty)
        (etiqueta: 'Descripción', valor: d.descripcionTrabajo!.trim(), largo: true),
      if ((d.observaciones?.trim() ?? '').isNotEmpty)
        (etiqueta: 'Notas', valor: d.observaciones!.trim(), largo: true),
      if (garantia.isNotEmpty) (etiqueta: 'Garantía', valor: garantia, largo: true),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(nombreTipoDocumento(d.tipo))),
      body: ListView(
        padding: const EdgeInsets.all(ReparaSpace.s4),
        children: [
          Semantics(
            header: true,
            child: Text(
              tituloVisibleDocumento(d),
              style: textTheme.displaySmall,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (subidoPor != null) ...[
            const SizedBox(height: ReparaSpace.s1),
            Text(subidoPor, style: textTheme.bodySmall),
          ],
          const SizedBox(height: ReparaSpace.s5),
          IosSection(
            header: 'Datos',
            rows: [
              for (final dato in datos)
                dato.largo
                    ? _FilaDato(etiqueta: dato.etiqueta, valor: dato.valor)
                    : MergeSemantics(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: IosValueRow(label: dato.etiqueta, value: dato.valor),
                        ),
                      ),
            ],
          ),
          if (_pagoDeOrigen() case final leer?)
            _DatosDelPago(key: const ValueKey('documento-datos-pago'), leer: leer),
          IosSection(
            header: archivos.length > 1 ? 'Archivos' : 'Archivo',
            rows: [
              if (archivos.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(ReparaSpace.s3),
                  child: Text(
                    textoDocumentoSinArchivo,
                    style: textTheme.bodySmall,
                  ),
                )
              else
                for (var i = 0; i < archivos.length; i++)
                  _FilaArchivo(
                    key: ValueKey('documento-archivo-$i'),
                    titulo: archivos.length == 1
                        ? (esUrlPdf(archivos[i]) ? 'Ver PDF' : 'Ver foto')
                        : '${esUrlPdf(archivos[i]) ? 'PDF' : 'Foto'} ${i + 1} de ${archivos.length}',
                    esPdf: esUrlPdf(archivos[i]),
                    onTap: () => _abrir(context, archivos[i]),
                  ),
            ],
          ),
          if (acciones.isEmpty)
            Text(textoDocumentoSoloLectura, style: textTheme.bodySmall)
          else ...[
            IosSection(rows: [for (final a in normales) fila(a)]),
            IosSection(rows: [for (final a in destructivas) fila(a)]),
          ],
        ],
      ),
    );
  }
}

/// Etiqueta + valor, leídos juntos por el lector de pantalla.
class _FilaDato extends StatelessWidget {
  const _FilaDato({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                etiqueta,
                style: textTheme.labelSmall?.copyWith(
                  color: context.colors.inkMuted,
                ),
              ),
              const SizedBox(height: 2),
              Text(valor, style: textTheme.bodyLarge),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fila tocable para abrir un archivo (≥ 48 px de alto, ver IosRow).
class _FilaArchivo extends StatelessWidget {
  const _FilaArchivo({
    required this.titulo,
    required this.esPdf,
    required this.onTap,
    super.key,
  });

  final String titulo;
  final bool esPdf;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: IosRow(
        icon: esPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined,
        iconColor: context.colors.brand,
        title: titulo,
        onTap: onTap,
      ),
    );
  }
}

/// Importe, método y concepto del pago del que es justificante (CEO,
/// 2026-12-11: «es un pelín raro que en un justificante de pago no ponga el
/// dinero»). Si el pago ya no existe o no se puede leer, no se muestra nada
/// (el fallo de lectura queda registrado, sin aviso al usuario).
class _DatosDelPago extends StatefulWidget {
  const _DatosDelPago({required this.leer, super.key});

  final Future<Pago?> Function() leer;

  @override
  State<_DatosDelPago> createState() => _DatosDelPagoState();
}

class _DatosDelPagoState extends State<_DatosDelPago> {
  late final Future<Pago?> _pago = _leer();

  Future<Pago?> _leer() async {
    try {
      return await widget.leer();
    } catch (e, st) {
      AppError.registrar(e, st);
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Pago?>(
      future: _pago,
      builder: (context, snapshot) {
        final pago = snapshot.data;
        if (pago == null) return const SizedBox.shrink();
        final concepto = pago.concepto?.trim() ?? '';
        final filas = <(String, String)>[
          ('Importe del pago', '${pago.importe.euros} €'),
          if (pago.metodo != null) ('Método', nombreMetodoPago(pago.metodo!)),
          if (concepto.isNotEmpty) ('Concepto', concepto),
        ];
        return IosSection(
          header: 'Pago',
          rows: [
            for (final (etiqueta, valor) in filas)
              MergeSemantics(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: IosValueRow(label: etiqueta, value: valor),
                ),
              ),
          ],
        );
      },
    );
  }
}
