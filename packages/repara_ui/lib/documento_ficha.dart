// packages/repara_ui/lib/documento_ficha.dart
//
// Ficha de un documento del evento, solo lectura (CEO, 2026-12-10: «que en
// documentos la lista se pueda abrir para ver los documentos y los datos;
// ahora mismo solo es una lista en la que no puedes entrar»). La usa Pro:
// el profesional ve los datos (tipo, proveedor, fecha, importe, notas,
// garantía, quién lo subió) y abre el archivo -- todas las páginas o fotos,
// o el PDF --, pero nunca edita ni borra (las reglas de Firestore solo dejan
// actualizar y borrar documentos a los miembros de la casa). Hogar sigue
// con su propio menú de acciones (apps/repara_hogar/lib/widgets/
// documento_abrir.dart), que sí edita y borra.
//
// Abrir cualquier archivo pasa por [verificarAcceso] (el gate biométrico de
// repara_core/documento_gate.dart, el mismo que Hogar): una foto se amplía
// con FotoAmpliadaScreen y un PDF se abre con el visor externo protegido.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';

import 'abrir_protegido.dart';
import 'foto_ampliada_screen.dart';
import 'ios_list.dart';

const textoSubidoPorTi = 'Subido por ti';
const textoSubidoPorCliente = 'Subido por el cliente';
const textoDocumentoSinArchivo =
    'Este documento se guardó solo con datos, sin ningún archivo adjunto.';
const textoDocumentoSoloLectura =
    'Solo puedes verlo. Los documentos solo los edita o elimina el propietario de la vivienda.';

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

/// Título de un documento en listas y en su ficha.
String tituloDocumento(Documento d) {
  final proveedor = d.proveedor?.trim() ?? '';
  if (proveedor.isNotEmpty) return proveedor;
  if (d.nombreArchivo.trim().isNotEmpty) return d.nombreArchivo;
  return nombreTipoDocumento(d.tipo);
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
    required this.miUid,
    this.verificarAcceso,
    super.key,
  });

  final Documento documento;

  /// Uid de quien mira, para «Subido por ti / por el cliente».
  final String? miUid;

  /// Gate antes de abrir un archivo (biometría en la app real).
  final VerificarAccesoDocumento? verificarAcceso;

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
    final subidoPor = textoSubidoPor(d, miUid: miUid);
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
              tituloDocumento(d),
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
          Text(textoDocumentoSoloLectura, style: textTheme.bodySmall),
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
