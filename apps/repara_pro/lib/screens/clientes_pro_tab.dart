// apps/repara_pro/lib/screens/clientes_pro_tab.dart
//
// Clientes (ampliación funcional REPARA Pro, Fase 2 -- CEO, noviembre
// 2026): un "cliente" del profesional es, de hecho, una vivienda (casaId)
// con uno o más trabajos -- ya se agrupaban así en la vista "Por cliente"
// de Trabajos; aquí se convierte en su propia pestaña, con un resumen por
// cliente, y de cada fila se entra a la ficha completa
// (cliente_pro_detail_screen.dart).
//
// Decisión del CEO (noviembre 2026): esta ficha NO muestra teléfono ni
// email del propietario -- se mantiene la privacidad actual (el
// profesional solo ve el nombre de la casa y el historial/importes del
// trabajo; el contacto real sigue viviendo en WhatsApp). Cero cambios de
// reglas de Firestore por esto.
//
// Fase 1 (noviembre 2026, corrección de la auditoría funcional): esta
// lista ahora combina esos clientes DERIVADOS (de trabajos compartidos ya
// aceptados) con los clientes PRIVADOS que el propio profesional puede
// crear por iniciativa propia (ClienteProfesionalService) -- antes era
// imposible registrar un cliente sin que el propietario iniciara el
// proceso desde REPARA Hogar. Se distinguen con una insignia "Privado" vs.
// el nombre de la casa vinculada; el FAB "+" solo crea clientes privados
// (los derivados nunca se crean a mano, nacen de aceptar una invitación).
//
// Clientes | Viviendas (CEO, 2026-12-23): con muchos, clientes y casas se
// mezclaban y no se sabía qué era qué. Ahora un selector separa los
// clientes que da de alta el profesional (sin Repara Hogar) de las
// viviendas vinculadas desde Hogar, con un buscador en cada pestaña.
import 'package:flutter/material.dart';

import '../models/cliente_profesional.dart';
import '../services/cliente_profesional_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/ayuda_primer_uso.dart';
import '../widgets/boton_ajustes_pro.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/scroll_to_top_button.dart';
import 'cliente_pro_detail_screen.dart';
import 'cliente_profesional_detail_screen.dart';
import 'cliente_profesional_sheet.dart';
import 'trabajo_pro_agregado.dart';

class _ResumenCliente {
  _ResumenCliente(this.casaId, this.casaNombre);

  final String casaId;
  final String casaNombre;
  int trabajos = 0;
  int activos = 0;
  double pendienteCobro = 0;
}

class ClientesProTab extends StatefulWidget {
  const ClientesProTab({super.key});

  @override
  State<ClientesProTab> createState() => _ClientesProTabState();
}

enum _PestanaClientes { clientes, viviendas }

/// true si [c] coincide con la búsqueda (nombre, correo o teléfono).
@visibleForTesting
bool clienteCoincide(ClienteProfesional c, String busqueda) {
  final q = busqueda.trim().toLowerCase();
  if (q.isEmpty) return true;
  final digitos = q.replaceAll(RegExp(r'[^0-9]'), '');
  return c.nombre.toLowerCase().contains(q) ||
      (c.email ?? '').toLowerCase().contains(q) ||
      (digitos.isNotEmpty &&
          (c.telefono ?? '').replaceAll(RegExp(r'[^0-9]'), '').contains(digitos));
}

class _ClientesProTabState extends State<ClientesProTab> {
  final _scrollCtrl = ScrollController();
  final _buscarCtrl = TextEditingController();
  _PestanaClientes _pestana = _PestanaClientes.clientes;
  String _busqueda = '';

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _buscarCtrl.dispose();
    super.dispose();
  }

  // Ayuda contextual solo la primera vez que se pulsa este botón en este
  // dispositivo (auditoría de calidad, noviembre 2026 -- mismo mecanismo
  // que ya usa Hogar, PrimerUsoService + mostrarAyudaPrimerUso).
  Future<void> _nuevoClientePrivado() async {
    await mostrarAyudaPrimerUso(
      context,
      clave: 'nuevo_cliente_privado',
      icon: Icons.person_add_outlined,
      titulo: '¿Qué es un cliente?',
      mensaje:
          'Un cliente que anotas tú mismo, para alguien que todavía no '
          'tiene REPARA Hogar: guardas su nombre y contacto para llevar '
          'organizados sus trabajos. Las casas de quienes ya usan REPARA '
          'Hogar están en «Viviendas».',
    );
    if (!mounted) return;
    await mostrarEditorClienteProfesional(context);
  }

  void _cambiarPestana(_PestanaClientes p) => setState(() {
    _pestana = p;
    _busqueda = '';
    _buscarCtrl.clear();
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'MODO PROFESIONAL',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontSize: 11,
                color: Colors.white70,
              ),
            ),
            Text(
              'Clientes',
              style: Theme.of(context).textTheme.displayMedium?.copyWith(
                fontSize: 26,
                color: Colors.white,
              ),
            ),
          ],
        ),
        actions: const [BotonAjustesPro()],
      ),
      // En las dos pestañas, «+» crea un cliente (las viviendas nacen de
      // aceptar una invitación de REPARA Hogar, nunca a mano).
      floatingActionButton: FloatingActionButton(
        onPressed: _nuevoClientePrivado,
        tooltip: 'Nuevo cliente',
        child: const Icon(Icons.add),
      ),
      body: Stack(
        children: [
          StreamBuilder<List<ClienteProfesional>>(
            stream: ClienteProfesionalService.streamClientes(),
            builder: (context, clientesSnapshot) {
              final privados = clientesSnapshot.data ?? const [];
              return TrabajosProAgregadosBuilder(
                builder: (context, trabajos, cargando) {
                  final porCasa = <String, _ResumenCliente>{};
                  for (final t in trabajos) {
                    final resumen = porCasa.putIfAbsent(
                      t.ref.casaId,
                      () => _ResumenCliente(t.ref.casaId, t.ref.casaNombre),
                    );
                    resumen.trabajos++;
                    if (t.columna != ColumnaTableroPro.terminado &&
                        t.columna != ColumnaTableroPro.archivado) {
                      resumen.activos++;
                    }
                    resumen.pendienteCobro += t.saldoPendiente ?? 0;
                  }
                  final viviendas = porCasa.values.toList()
                    ..sort((a, b) => a.casaNombre.compareTo(b.casaNombre));
                  final clientes = [...privados]
                    ..sort((a, b) => a.nombre.compareTo(b.nombre));
                  final q = _busqueda.trim().toLowerCase();
                  final clientesVisibles = clientes
                      .where((c) => clienteCoincide(c, _busqueda))
                      .toList();
                  final viviendasVisibles = viviendas
                      .where(
                        (v) => q.isEmpty || v.casaNombre.toLowerCase().contains(q),
                      )
                      .toList();
                  final enClientes = _pestana == _PestanaClientes.clientes;

                  return ListView(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      ReparaSpace.s3,
                      16,
                      90,
                    ),
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<_PestanaClientes>(
                          key: const ValueKey('clientes-selector'),
                          showSelectedIcon: false,
                          segments: [
                            ButtonSegment(
                              value: _PestanaClientes.clientes,
                              label: Text('Clientes (${clientes.length})'),
                            ),
                            ButtonSegment(
                              value: _PestanaClientes.viviendas,
                              label: Text('Viviendas (${viviendas.length})'),
                            ),
                          ],
                          selected: {_pestana},
                          onSelectionChanged: (s) => _cambiarPestana(s.first),
                        ),
                      ),
                      const SizedBox(height: ReparaSpace.s3),
                      TextField(
                        key: const ValueKey('clientes-buscar'),
                        controller: _buscarCtrl,
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: enClientes
                              ? 'Buscar por nombre, correo o teléfono'
                              : 'Buscar vivienda',
                        ),
                        onChanged: (v) => setState(() => _busqueda = v),
                      ),
                      const SizedBox(height: ReparaSpace.s3),
                      if (enClientes)
                        ..._listaClientes(
                          context,
                          clientes: clientes,
                          visibles: clientesVisibles,
                        )
                      else
                        ..._listaViviendas(
                          context,
                          viviendas: viviendas,
                          visibles: viviendasVisibles,
                          cargando: cargando,
                        ),
                    ],
                  );
                },
              );
            },
          ),
          ScrollToTopButton(scrollController: _scrollCtrl, left: 16),
        ],
      ),
    );
  }

  List<Widget> _listaClientes(
    BuildContext context, {
    required List<ClienteProfesional> clientes,
    required List<ClienteProfesional> visibles,
  }) {
    if (clientes.isEmpty) {
      return const [
        EmptyHint(
          message:
              'Todavía no tienes clientes. Con «+» das de alta a alguien que '
              'aún no usa REPARA Hogar.',
          icon: Icons.person_outline,
        ),
      ];
    }
    if (visibles.isEmpty) {
      return const [
        EmptyHint(
          message: 'Ningún cliente con esa búsqueda.',
          icon: Icons.search_off,
        ),
      ];
    }
    return [
      IosSection(
        rows: [
          for (final c in visibles)
            IosRow(
              key: ValueKey('cliente-${c.id}'),
              icon: Icons.person_outline,
              iconColor: context.colors.brand,
              title: c.nombre,
              subtitle: c.telefono ?? c.email,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ClienteProfesionalDetailScreen(cliente: c),
                ),
              ),
            ),
        ],
      ),
    ];
  }

  List<Widget> _listaViviendas(
    BuildContext context, {
    required List<_ResumenCliente> viviendas,
    required List<_ResumenCliente> visibles,
    required bool cargando,
  }) {
    if (viviendas.isEmpty) {
      if (cargando) {
        return const [
          Padding(
            padding: EdgeInsets.all(ReparaSpace.s6),
            child: Center(child: CircularProgressIndicator()),
          ),
        ];
      }
      return const [
        EmptyHint(
          message:
              'Aquí verás las viviendas de tus clientes con REPARA Hogar, en '
              'cuanto aceptes una invitación o vinculen un trabajo contigo.',
          icon: Icons.house_outlined,
        ),
      ];
    }
    if (visibles.isEmpty) {
      return const [
        EmptyHint(
          message: 'Ninguna vivienda con esa búsqueda.',
          icon: Icons.search_off,
        ),
      ];
    }
    return [
      IosSection(
        rows: [
          for (final c in visibles)
            IosRow(
              icon: Icons.house_outlined,
              iconColor: context.colors.brand,
              title: c.casaNombre,
              subtitle:
                  '${c.trabajos} trabajo${c.trabajos == 1 ? '' : 's'} · ${c.activos} activo${c.activos == 1 ? '' : 's'}',
              trailing: c.pendienteCobro > 0
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${c.pendienteCobro.euros} €',
                          style: ReparaText.amount(context),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right,
                          color: context.colors.inkMuted,
                          size: 20,
                        ),
                      ],
                    )
                  : null,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ClienteProDetailScreen(
                    casaId: c.casaId,
                    casaNombre: c.casaNombre,
                  ),
                ),
              ),
            ),
        ],
      ),
    ];
  }
}
