// lib/screens/documentos_casa_screen.dart
//
// "La sección de documentos" (sección 2 del spec) a nivel de casa completa
// -- incluye los guardados como borrador y los que no están ligados a
// ningún elemento o registro concreto, para que nunca queden invisibles.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';

import '../models/casa.dart';
import '../models/elemento.dart';
import 'package:repara_core/design_tokens.dart';
import '../services/contacto_service.dart';
import '../services/elemento_service.dart';
import '../widgets/documento_abrir.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';
import 'menu_anadir.dart' show crearHabitacionNueva, habitacionesParaDocumento;

class DocumentosCasaScreen extends StatelessWidget {
  const DocumentosCasaScreen({required this.casa, super.key});

  final Casa casa;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('CASA', style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 11, color: Colors.white70)),
            Text('Documentos', style: Theme.of(context).textTheme.displayMedium?.copyWith(fontSize: 26, color: Colors.white)),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => iniciarNuevoDocumento(
          context,
          casaId: casa.id,
          cargarElementosDisponibles: _cargarElementosDisponibles,
          crearElementoNuevo: _crearElementoNuevo,
          habitacionesDisponibles: habitacionesParaDocumento,
          crearHabitacion: crearHabitacionNueva,
          cargarProveedoresSugeridos: _cargarProveedoresSugeridos,
          cargarContactosDisponibles: _cargarContactosDisponibles,
        ),
        icon: const Icon(Icons.document_scanner_outlined),
        label: const Text('Escanear documento'),
      ),
      body: StreamBuilder<List<Documento>>(
        stream: DocumentoService.streamTodos(casa.id),
        builder: (context, snapshot) {
          final documentos = snapshot.data ?? [];
          if (documentos.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(color: context.colors.brandTint, shape: BoxShape.circle),
                      child: Icon(Icons.folder_open_outlined, size: 32, color: context.colors.brand),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Todavía no has guardado ningún documento.\nFotografía una factura, garantía o presupuesto para empezar.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.inkMuted),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, ReparaSpace.s4, 16, 90),
            children: [
              IosSection(
                rows: documentos.map((d) {
                  final borrador = d.estadoIA == EstadoIA.pendiente;
                  return IosRow(
                    icon: _iconoTipo(d.tipo),
                    iconColor: context.colors.brand,
                    title: tituloVisibleDocumento(d),
                    subtitle: d.fecha != null ? DateFormat('d MMM yyyy', 'es_ES').format(d.fecha!) : null,
                    showChevron: false,
                    trailing: borrador || d.importe != null
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (borrador)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(color: context.colors.sand.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(ReparaRadius.pill)),
                                  child: Text('BORRADOR', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: context.colors.ink)),
                                ),
                              if (borrador && d.importe != null) const SizedBox(height: 4),
                              if (d.importe != null) Text('${d.importe!.euros} €', style: ReparaText.amount(context)),
                            ],
                          )
                        : null,
                    onTap: () => mostrarAccionesDocumento(context, casaId: casa.id, documento: d),
                  );
                }).toList(),
              ),
            ],
          );
        },
      ),
    );
  }
}

IconData _iconoTipo(TipoDocumento t) => switch (t) {
      TipoDocumento.factura => Icons.receipt_long_outlined,
      TipoDocumento.presupuesto => Icons.request_quote_outlined,
      TipoDocumento.garantia => Icons.shield_outlined,
      TipoDocumento.manual => Icons.menu_book_outlined,
      TipoDocumento.contrato => Icons.description_outlined,
      TipoDocumento.justificante => Icons.payments_outlined,
      TipoDocumento.otro => Icons.insert_drive_file_outlined,
    };

Future<List<ElementoResumen>> _cargarElementosDisponibles(
  String casaId,
) async {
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

Future<String> _crearElementoNuevo(
  String casaId,
  ElementoNuevoBorrador borrador,
) {
  return ElementoService.crear(
    casaId,
    Elemento(
      id: '',
      nombre: borrador.nombre,
      habitacionId: borrador.habitacionId,
      coste: borrador.coste,
      fechaInstalacion: borrador.fechaInstalacion,
      garantiaHasta: borrador.garantiaHasta,
      profesionalNombre: borrador.profesionalNombre,
    ),
  );
}
