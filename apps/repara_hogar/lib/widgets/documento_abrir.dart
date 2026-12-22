// lib/widgets/documento_abrir.dart
//
// Abrir el archivo real de un documento (CEO, noviembre 2026: "no lee
// documentos ni deja entrar a ellos") -- compartido entre la ficha de
// elemento, la pestaña Documentos de un registro y el listado de Documentos
// de la casa (Ajustes), que antes tenían cada una su propio trozo de lógica
// (o, en el caso de las dos primeras, ninguna -- las filas no tenían onTap).
// El gate biométrico es el mismo para los tres sitios: abrir el archivo en sí
// es el contenido sensible (sección 6 de la misión de seguridad local).
//
// [mostrarAccionesDocumento] (CEO, noviembre 2026: "cada documento debería
// poder ser editable y eliminable -- por si subo uno donde no era o me
// equivoco en algo") sustituye el onTap directo a abrirDocumento() en los
// tres sitios de arriba por un menú corto -- mismo patrón que
// mostrarAccionesContacto() en contacto_acciones.dart. Antes, borrar un
// documento solo existía (sin ningún indicio visual) como gesto de mantener
// pulsado en el listado de la casa; editar no existía en ningún sitio.
//
// Ficha compartida (CEO, 2026-12-10): tocar un documento abre ya la misma
// ficha que Pro (packages/repara_ui/lib/documento_ficha.dart), con todas
// sus páginas y, solo aquí, las acciones de editar, adjuntar/sustituir y
// eliminar. Sustituye al menú corto anterior.
//
// "Adjuntar PDF o foto" / "Sustituir archivo" (CEO, noviembre 2026): un
// presupuesto o factura rellenado a mano puede recibir su archivo después,
// en el mismo documento -- antes, subir el PDF creaba un documento nuevo
// duplicado en vez de completar el que ya existía.
import 'package:flutter/material.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento_service.dart';

import '../screens/editar_documento_sheet.dart';
import 'package:repara_core/documento_gate.dart';
import 'package:repara_ui/abrir_protegido.dart';
import 'package:repara_ui/app_dialog.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/documento_ficha.dart';
import 'package:repara_ui/nuevo_documento_flow.dart'
    show elegirYSubirArchivosAdjuntos, facturaSuperaPresupuesto;

/// Abre la ficha del documento (la misma que Pro, con todas sus páginas) con
/// las acciones del propietario: adjuntar/sustituir archivo, editar y
/// eliminar (CEO, 2026-12-10: Hogar usa la misma ficha que Pro). Abrir
/// cualquier archivo pasa por el gate biométrico, como antes.
Future<void> mostrarAccionesDocumento(
  BuildContext context, {
  required String casaId,
  required Documento documento,
  String? profesionalUid,
}) {
  final tieneArchivo = documento.url.isNotEmpty;
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => DocumentoFichaScreen(
        documento: documento,
        casaId: casaId,
        subidoPor: textoSubidoPorEnHogar(
          documento,
          miUid: DocumentoService.uidActual,
          profesionalUid: profesionalUid,
        ),
        verificarAcceso: verificarAccesoDocumento,
        // Cada acción se ejecuta con el contexto de la lista, ya cerrada la
        // ficha (ver AccionDocumento). Lo que sube el profesional no se
        // edita ni se borra desde Hogar (decisión del CEO, 2026-12-22).
        acciones: esDocumentoDelProfesional(documento, profesionalUid)
            ? const []
            : [
          AccionDocumento(
            icono: tieneArchivo ? Icons.sync_outlined : Icons.attach_file,
            titulo: tieneArchivo ? 'Sustituir archivo' : 'Adjuntar PDF o foto',
            subtitulo: tieneArchivo
                ? null
                : 'Los datos que ya rellenaste no cambian',
            alPulsar: () => _adjuntarArchivo(
              context,
              casaId: casaId,
              documento: documento,
            ),
          ),
          AccionDocumento(
            icono: Icons.edit_outlined,
            titulo: 'Editar datos',
            alPulsar: () => mostrarEditarDocumentoSheet(
              context,
              casaId: casaId,
              documento: documento,
            ),
          ),
          AccionDocumento(
            icono: Icons.delete_outline,
            titulo: 'Eliminar documento',
            destructiva: true,
            alPulsar: () => _eliminarDocumento(
              context,
              casaId: casaId,
              documento: documento,
            ),
          ),
        ],
      ),
    ),
  );
}

/// «Subido por ti» / «Del profesional» / «Subido en casa» desde Hogar.
String? textoSubidoPorEnHogar(
  Documento documento, {
  required String? miUid,
  String? profesionalUid,
}) {
  final autor = documento.createdBy;
  if (autor == null || autor.isEmpty) return null;
  if (miUid != null && autor == miUid) return textoSubidoPorTi;
  if (profesionalUid != null && autor == profesionalUid) {
    return textoDelProfesional;
  }
  // Otro miembro de la casa (diseño 2026-12-22, sección 2.7).
  return textoSubidoEnCasa;
}

const textoDelProfesional = 'Del profesional';
const textoSubidoEnCasa = 'Subido en casa';

/// true si el documento lo subió el profesional del trabajo: en Hogar no se
/// edita ni se borra (solo interfaz; las reglas aún lo permitirían).
bool esDocumentoDelProfesional(Documento documento, String? profesionalUid) =>
    profesionalUid != null &&
    documento.createdBy != null &&
    documento.createdBy == profesionalUid;

/// Subtítulo de un documento en la lista de un trabajo de Hogar: su
/// autoría y, si es una factura que supera el presupuesto, el aviso suave.
/// null si no hay nada que decir.
String? subtituloDocumentoEnHogar(
  Documento documento, {
  required String? miUid,
  String? profesionalUid,
  double? presupuesto,
}) {
  final autor = textoSubidoPorEnHogar(
    documento,
    miUid: miUid,
    profesionalUid: profesionalUid,
  );
  final lineas = [
    if (autor != null) autor,
    if (facturaSuperaPresupuesto(
      tipo: documento.tipo,
      importe: documento.importe,
      referencia: presupuesto,
    ))
      '¿Es de otro gasto? Supera el presupuesto (${presupuesto!.euros} €)',
  ];
  return lineas.isEmpty ? null : lineas.join('\n');
}

/// Sube un PDF/foto y lo enlaza a ESTE documento -- nunca crea uno nuevo.
/// Solo cambia el archivo (url y páginas adicionales); importe, proveedor,
/// fecha y el resto de datos rellenados a mano se quedan como estaban.
Future<void> _adjuntarArchivo(
  BuildContext context, {
  required String casaId,
  required Documento documento,
}) async {
  if (documento.url.isNotEmpty) {
    final seguir = await AppDialog.confirmText(
      context,
      title: '¿Sustituir el archivo?',
      message:
          'El archivo actual se cambiará por el nuevo. Los datos del '
          'documento (importe, fecha, proveedor…) no cambian.',
      confirmLabel: 'Sustituir',
    );
    if (!seguir || !context.mounted) return;
  }
  final urls = await elegirYSubirArchivosAdjuntos(
    context,
    casaId: casaId,
    elementoId: documento.elementoId,
    registroId: documento.registroId,
  );
  if (urls == null || urls.isEmpty || !context.mounted) return;
  try {
    await DocumentoService.actualizar(casaId, documento.id, {
      'url': urls.first,
      'archivosAdicionales': urls.skip(1).toList(),
    });
    if (context.mounted) {
      AppError.showSuccess(
        context,
        documento.url.isEmpty ? 'Archivo adjuntado.' : 'Archivo sustituido.',
      );
    }
  } catch (e, st) {
    if (context.mounted) {
      AppError.show(
        context,
        'No se pudo adjuntar el archivo al documento.',
        error: e,
        stackTrace: st,
      );
    }
  }
}

Future<void> _eliminarDocumento(
  BuildContext context, {
  required String casaId,
  required Documento documento,
}) async {
  final confirmar = await AppDialog.confirmText(
    context,
    title: '¿Eliminar este documento?',
    message:
        'Se borrará de forma permanente. No afecta al elemento ni al registro de origen.',
    confirmLabel: 'Eliminar',
  );
  if (!confirmar || !context.mounted) return;
  try {
    await DocumentoService.eliminar(casaId, documento.id);
  } catch (e, st) {
    if (context.mounted) {
      AppError.show(
        context,
        'No se pudo eliminar el documento.',
        error: e,
        stackTrace: st,
      );
    }
  }
}

Future<void> abrirDocumento(BuildContext context, Documento documento) async {
  // Un documento rellenado a mano (Presupuestos/Facturas-Notas sin escanear
  // nada, CEO noviembre 2026) nunca tiene archivo -- url vacía es la señal,
  // no un fallo de subida. Nada que abrir, así que ni siquiera se pide el
  // gate biométrico.
  if (documento.url.isEmpty) {
    AppError.show(
      context,
      'Este documento se guardó solo con datos, sin ningún archivo adjunto.',
    );
    return;
  }
  await abrirArchivoProtegido(
    context,
    documento.url,
    verificarAcceso: verificarAccesoDocumento,
  );
}