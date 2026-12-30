// lib/screens/menu_anadir.dart
//
// Menú compartido del botón "+" (sección 9 del spec): añadir un elemento a
// mano o escanear un documento con IA. Usado desde Inicio e Historial.
// Hoja de acción estilo iOS: tirador arriba, opciones agrupadas, "Cancelar"
// aparte -- mismo patrón que el resto de la app (CEO, octubre 2026).
import 'package:flutter/material.dart';

import '../models/casa.dart';
import '../models/elemento.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento_service.dart';
import '../services/contacto_service.dart';
import '../services/elemento_service.dart';
import '../services/habitacion_service.dart';
import 'package:repara_ui/ayuda_primer_uso.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';
import 'codigo_profesional_flow.dart';
import 'nuevo_elemento_screen.dart';

Future<void> mostrarMenuAnadir(BuildContext context, {required Casa casa}) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(ReparaSpace.s4, ReparaSpace.s2, ReparaSpace.s4, ReparaSpace.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: ReparaSpace.s4),
              decoration: BoxDecoration(color: ctx.colors.inkMuted.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(2)),
            ),
            IosSection(
              rows: [
                IosRow(
                  icon: Icons.document_scanner_outlined,
                  iconColor: ctx.colors.brand,
                  // Desde aquí se escanea para crear el elemento (CEO,
                  // 2026-12-30): lo que sirve es su factura, ticket o
                  // garantía; se elige la habitación en la revisión.
                  title: textoEscanearParaCrearElemento,
                  subtitle: 'La IA rellena los datos por ti',
                  onTap: () {
                    Navigator.pop(ctx);
                    iniciarNuevoDocumento(
                      context,
                      casaId: casa.id,
                      cargarElementosDisponibles: _cargarElementosDisponibles,
                      crearElementoNuevo: _crearElementoNuevo,
                      habitacionesDisponibles: habitacionesParaDocumento,
                      crearHabitacion: crearHabitacionNueva,
                      paraCrearElemento: true,
                      cargarProveedoresSugeridos: _cargarProveedoresSugeridos,
                      cargarContactosDisponibles: _cargarContactosDisponibles,
                    );
                  },
                ),
                IosRow(
                  icon: Icons.add_circle_outline,
                  iconColor: ctx.colors.brand,
                  title: 'Añadir elemento a mano',
                  onTap: () async {
                    Navigator.pop(ctx);
                    await mostrarAyudaPrimerUso(
                      context,
                      clave: 'nuevo_elemento',
                      icon: Icons.inventory_2_outlined,
                      titulo: '¿Qué es un elemento?',
                      mensaje:
                          'Un elemento es cualquier cosa de tu casa que quieras llevar controlada: '
                          'una caldera, un electrodoméstico, un mueble, una instalación... '
                          'Aquí guardas sus datos (marca, garantía, mantenimiento) y, con el tiempo, '
                          'todo su historial de averías, reparaciones y gastos.',
                    );
                    if (!context.mounted) return;
                    Navigator.push(context, MaterialPageRoute(builder: (_) => NuevoElementoScreen(casa: casa)));
                  },
                ),
                // Código que manda un profesional (CEO, 2026-12-23): queda
                // en Inicio y el elemento se elige al aceptarlo.
                IosRow(
                  key: const ValueKey('menu-anadir-trabajo-con-codigo'),
                  icon: Icons.vpn_key_outlined,
                  iconColor: ctx.colors.brand,
                  title: 'Trabajo con código de un profesional',
                  subtitle: 'El que te ha mandado por WhatsApp',
                  onTap: () {
                    Navigator.pop(ctx);
                    anadirTrabajoConCodigo(context, casa: casa);
                  },
                ),
              ],
            ),
            IosSection(
              rows: [
                IosRow(
                  icon: Icons.close,
                  iconColor: ctx.colors.inkMuted,
                  title: 'Cancelar',
                  showChevron: false,
                  onTap: () => Navigator.pop(ctx),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// Habitaciones de la casa para el elemento nuevo del flujo de documento
/// (StreamHabitacionesDisponibles, nuevo_documento_flow.dart).
Stream<List<HabitacionResumen>> habitacionesParaDocumento(String casaId) =>
    HabitacionService.streamHabitaciones(casaId).map(
      (lista) => [for (final h in lista) (id: h.id, nombre: h.nombre)],
    );

/// Crea una habitación con el mismo orden que «Añadir habitación» de la
/// pestaña Casa (al final de la lista) y devuelve su id
/// (CrearHabitacion, nueva_habitacion_dialog.dart).
Future<String> crearHabitacionNueva(String casaId, String nombre) async {
  final actuales = await HabitacionService.streamHabitaciones(casaId).first;
  return HabitacionService.crear(casaId, nombre, orden: actuales.length);
}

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
