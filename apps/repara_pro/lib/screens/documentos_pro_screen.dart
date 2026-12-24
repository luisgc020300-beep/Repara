// apps/repara_pro/lib/screens/documentos_pro_screen.dart
//
// Documentos de REPARA Pro (diseño Pro/Hogar homogéneo, CEO 2026-12-22,
// sección 2.5): todos los documentos de los trabajos asignados al
// profesional, con buscador, filtros (tipo, cliente, trabajo, periodo) y
// «Ver todos» para quitarlos de golpe.
//
// Sin consultas nuevas ni cambios de reglas: el profesional solo puede
// listar documentos fijando casa + elemento + registro (firestore.rules),
// así que se abre una consulta por trabajo -- la misma que ya usa la ficha
// (DocumentoService.streamDocumentos) -- y se juntan aquí. Si la de algún
// trabajo falla, se dice cuántos, sin tumbar el resto.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_gate.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/barra_filtros.dart';
import 'package:repara_ui/documento_ficha.dart';
import 'package:repara_ui/filtros_lista.dart';
import 'package:repara_ui/referencia_trabajo.dart';

import 'filtros_trabajo_pro.dart';
import 'trabajo_pro_agregado.dart';

/// Tipos del filtro y de la etiqueta de cada fila (CEO, 2026-12-24).
/// «Factura de material» es una Factura subida por el cliente: no tiene
/// tipo propio.
enum TipoDocumentoPro {
  factura,
  justificante,
  presupuesto,
  cambio,
  garantia,
  finTrabajo,
  otro,
}

String nombreTipoDocumentoPro(TipoDocumentoPro t) => switch (t) {
  TipoDocumentoPro.factura => 'Factura',
  TipoDocumentoPro.justificante => 'Justificante de pago',
  TipoDocumentoPro.presupuesto => 'Presupuesto',
  TipoDocumentoPro.cambio => 'Cambio',
  TipoDocumentoPro.garantia => 'Garantía',
  TipoDocumentoPro.finTrabajo => 'Fin de trabajo',
  TipoDocumentoPro.otro => 'Otro',
};

/// Etiqueta fija en mayúsculas de cada fila: siempre la hay, también para
/// los documentos manuales sin tipo («OTRO»).
String etiquetaTipoDocumentoPro(TipoDocumentoPro t) => switch (t) {
  TipoDocumentoPro.factura => 'FACTURA',
  TipoDocumentoPro.justificante => 'JUSTIFICANTE',
  TipoDocumentoPro.presupuesto => 'PRESUPUESTO',
  TipoDocumentoPro.cambio => 'CAMBIO',
  TipoDocumentoPro.garantia => 'GARANTÍA',
  TipoDocumentoPro.finTrabajo => 'FIN DE TRABAJO',
  TipoDocumentoPro.otro => 'OTRO',
};

/// Tipo de un documento: primero por su origen (cambio, pago,
/// presupuesto, fin de trabajo) y, si es manual, por su tipo.
TipoDocumentoPro tipoDocumentoPro(Documento d) {
  switch (d.origen) {
    case OrigenDocumento.cambio:
      return TipoDocumentoPro.cambio;
    case OrigenDocumento.pago:
      return TipoDocumentoPro.justificante;
    case OrigenDocumento.presupuesto:
      return TipoDocumentoPro.presupuesto;
    case OrigenDocumento.finTrabajo:
      return d.tipo == TipoDocumento.garantia
          ? TipoDocumentoPro.garantia
          : TipoDocumentoPro.finTrabajo;
    case OrigenDocumento.manual:
      break;
  }
  return switch (d.tipo) {
    TipoDocumento.presupuesto => TipoDocumentoPro.presupuesto,
    TipoDocumento.justificante => TipoDocumentoPro.justificante,
    TipoDocumento.factura => TipoDocumentoPro.factura,
    TipoDocumento.garantia => TipoDocumentoPro.garantia,
    _ => TipoDocumentoPro.otro,
  };
}

/// Lo que va debajo de la etiqueta: el proveedor o el concepto, sin
/// repetir el tipo (que ya dice la etiqueta). null si no hay nada que
/// añadir.
String? conceptoDocumentoPro(Documento d) {
  final proveedor = d.proveedor?.trim() ?? '';
  if (proveedor.isNotEmpty) return proveedor;
  final detalle = detalleDeOrigenDocumento(d);
  if (detalle.isNotEmpty) return detalle;
  final descripcion = d.descripcionTrabajo?.trim() ?? '';
  if (d.origen == OrigenDocumento.manual && descripcion.isNotEmpty) {
    return descripcion;
  }
  if (!esNombreArchivoTecnico(d.nombreArchivo)) {
    final nombre = d.nombreArchivo.trim();
    final punto = nombre.lastIndexOf('.');
    return punto > 0 ? nombre.substring(0, punto) : nombre;
  }
  return null;
}

/// Fecha con la que se filtra por periodo: la del documento y, si no
/// tiene, la de subida.
DateTime? fechaFiltroDocumento(Documento d) => d.fecha ?? d.createdAt;

class DocumentoConTrabajo {
  const DocumentoConTrabajo({required this.documento, required this.trabajo});

  final Documento documento;
  final TrabajoProAgregado trabajo;
}

/// Filtros de la pantalla, puros para poder probarlos sin widgets.
@immutable
class FiltrosDocumentosPro {
  const FiltrosDocumentosPro({
    this.busqueda = '',
    this.tipo,
    this.cliente,
    this.trabajoId,
    this.periodo = PeriodoFiltro.todo,
  });

  final String busqueda;
  final TipoDocumentoPro? tipo;
  final String? cliente;
  final String? trabajoId;
  final PeriodoFiltro periodo;

  bool get vacios =>
      busqueda.trim().isEmpty &&
      tipo == null &&
      cliente == null &&
      trabajoId == null &&
      periodo.esTodo;

  /// [nombres]: registroId → nombre del cliente (filtro por personas, ver
  /// filtros_trabajo_pro.dart).
  bool acepta(
    DocumentoConTrabajo x, {
    DateTime? ahora,
    Map<String, String> nombres = const {},
  }) {
    final d = x.documento;
    final t = x.trabajo;
    if (tipo != null && tipoDocumentoPro(d) != tipo) return false;
    if (!clienteAceptaPro(cliente, t, nombres)) return false;
    if (trabajoId != null && t.ref.registroId != trabajoId) return false;
    if (!periodo.esTodo) {
      final f = fechaFiltroDocumento(d);
      if (f == null || !periodo.contiene(f, ahora: ahora)) return false;
    }
    final q = busqueda.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [
      tituloVisibleDocumento(d),
      d.proveedor ?? '',
      d.numeroReferencia ?? '',
      d.descripcionTrabajo ?? '',
      referenciaTrabajo(t.ref.registroId),
      t.ref.registroTitulo,
      t.ref.casaNombre,
    ].any((s) => s.toLowerCase().contains(q));
  }
}

class DocumentosProScreen extends StatefulWidget {
  const DocumentosProScreen({super.key});

  @override
  State<DocumentosProScreen> createState() => _DocumentosProScreenState();
}

class _DocumentosProScreenState extends State<DocumentosProScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Documentos')),
      body: NombresClienteProBuilder(
        builder: (context, nombres) => TrabajosProAgregadosBuilder(
          builder: (context, todos, cargando) {
            if (cargando) {
              return const Center(child: CircularProgressIndicator());
            }
            return _ListaDocumentos(
              trabajos: todos.where((t) => t.registro != null).toList(),
              nombres: nombres,
            );
          },
        ),
      ),
    );
  }
}

class _ListaDocumentos extends StatefulWidget {
  const _ListaDocumentos({required this.trabajos, required this.nombres});

  final List<TrabajoProAgregado> trabajos;
  final Map<String, String> nombres;

  @override
  State<_ListaDocumentos> createState() => _ListaDocumentosState();
}

class _ListaDocumentosState extends State<_ListaDocumentos> {
  final Map<String, StreamSubscription<List<Documento>>> _subs = {};
  final Map<String, List<Documento>> _porTrabajo = {};
  final Set<String> _conError = {};
  final _buscarCtrl = TextEditingController();
  FiltrosDocumentosPro _filtros = const FiltrosDocumentosPro();
  FiltrosAvanzados _avanzados = FiltrosAvanzados.vacio;

  @override
  void initState() {
    super.initState();
    _sincronizar();
  }

  @override
  void didUpdateWidget(covariant _ListaDocumentos oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sincronizar();
  }

  void _sincronizar() {
    final ids = widget.trabajos.map((t) => t.ref.registroId).toSet();
    for (final id in _subs.keys.toList()) {
      if (!ids.contains(id)) {
        _subs.remove(id)?.cancel();
        _porTrabajo.remove(id);
        _conError.remove(id);
      }
    }
    for (final t in widget.trabajos) {
      final id = t.ref.registroId;
      _subs.putIfAbsent(
        id,
        () => DocumentoService.streamDocumentos(
          t.ref.casaId,
          elementoId: t.ref.elementoId,
          registroId: id,
        ).listen(
          (lista) {
            if (!mounted) return;
            setState(() {
              _porTrabajo[id] = lista;
              _conError.remove(id);
            });
          },
          onError: (Object _) {
            if (!mounted) return;
            setState(() => _conError.add(id));
          },
        ),
      );
    }
  }

  @override
  void dispose() {
    for (final s in _subs.values) {
      s.cancel();
    }
    _buscarCtrl.dispose();
    super.dispose();
  }

  void _verTodos() {
    _buscarCtrl.clear();
    setState(() {
      _filtros = const FiltrosDocumentosPro();
      _avanzados = FiltrosAvanzados.vacio;
    });
  }

  FiltrosDocumentosPro _con({
    String? busqueda,
    Object? tipo = _sinCambio,
    Object? cliente = _sinCambio,
    Object? trabajoId = _sinCambio,
    PeriodoFiltro? periodo,
  }) => FiltrosDocumentosPro(
    busqueda: busqueda ?? _filtros.busqueda,
    tipo: identical(tipo, _sinCambio) ? _filtros.tipo : tipo as TipoDocumentoPro?,
    cliente: identical(cliente, _sinCambio) ? _filtros.cliente : cliente as String?,
    trabajoId: identical(trabajoId, _sinCambio)
        ? _filtros.trabajoId
        : trabajoId as String?,
    periodo: periodo ?? _filtros.periodo,
  );

  @override
  Widget build(BuildContext context) {
    final trabajos = widget.trabajos;
    final porId = {for (final t in trabajos) t.ref.registroId: t};
    final todos = <DocumentoConTrabajo>[
      for (final e in _porTrabajo.entries)
        if (porId[e.key] != null)
          for (final d in e.value)
            DocumentoConTrabajo(documento: d, trabajo: porId[e.key]!),
    ]..sort((a, b) {
        final fa = fechaFiltroDocumento(a.documento);
        final fb = fechaFiltroDocumento(b.documento);
        if (fa == null && fb == null) return 0;
        if (fa == null) return -1;
        if (fb == null) return 1;
        return fb.compareTo(fa);
      });
    final visibles = todos
        .where(
          (x) =>
              _filtros.acepta(x, nombres: widget.nombres) &&
              _avanzados.aceptaImporte(x.documento.importe) &&
              _avanzados.aceptaFecha(fechaFiltroDocumento(x.documento)),
        )
        .toList();
    final cargandoAlguno =
        trabajos.any((t) => !_porTrabajo.containsKey(t.ref.registroId) &&
            !_conError.contains(t.ref.registroId));
    final coincidencias = trabajos.where(
      (t) => t.ref.registroId == _filtros.trabajoId,
    );
    final trabajoElegido = coincidencias.isEmpty ? null : coincidencias.first;
    // Solo si hay algo que pintar: sin documentos no hace falta saber quién
    // es el usuario.
    final miUid = visibles.isEmpty ? null : DocumentoService.uidActual;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, ReparaSpace.s3, 16, 32),
      children: [
        TextField(
          key: const ValueKey('documentos-buscar'),
          controller: _buscarCtrl,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Buscar',
          ),
          onChanged: (v) => setState(() => _filtros = _con(busqueda: v)),
        ),
        const SizedBox(height: ReparaSpace.s2),
        BarraFiltros(
          hayFiltros: !_filtros.vacios || !_avanzados.vacios,
          onLimpiar: _verTodos,
          textoLimpiar: 'Ver todos',
          claveLimpiar: const ValueKey('documentos-ver-todos'),
          avanzados: const ConfigFiltrosAvanzados(
            conImporte: true,
            conFechas: true,
            etiquetaFechas: 'Fecha del documento',
          ),
          valorAvanzados: _avanzados,
          onAvanzados: (f) => setState(() => _avanzados = f),
          filtros: [
            BotonFiltro(
              key: const ValueKey('documentos-filtro-tipo'),
              icono: Icons.sell_outlined,
              etiqueta: 'Tipo',
              valor: _filtros.tipo == null
                  ? null
                  : nombreTipoDocumentoPro(_filtros.tipo!),
              onTap: () async {
                final o = await elegirOpcionFiltro<TipoDocumentoPro>(
                  context,
                  titulo: 'Tipo',
                  actual: _filtros.tipo,
                  opciones: [
                    const OpcionFiltro<TipoDocumentoPro>(null, 'Todos los tipos'),
                    for (final t in TipoDocumentoPro.values)
                      OpcionFiltro(t, nombreTipoDocumentoPro(t)),
                  ],
                );
                if (o != null) setState(() => _filtros = _con(tipo: o.valor));
              },
            ),
            BotonFiltro(
              key: const ValueKey('documentos-filtro-cliente'),
              icono: Icons.person_outline,
              etiqueta: 'Cliente',
              valor: etiquetaClientePro(
                _filtros.cliente,
                trabajos,
                widget.nombres,
              ),
              onTap: () async {
                final o = await elegirOpcionFiltro<String>(
                  context,
                  titulo: 'Cliente',
                  opciones: opcionesClientePro(
                    trabajos,
                    nombres: widget.nombres,
                  ),
                  actual: _filtros.cliente,
                );
                if (o == null) return;
                setState(
                  () => _filtros = _con(
                    cliente: o.valor,
                    trabajoId: trabajoTrasElegirClientePro(
                      cliente: o.valor,
                      trabajoId: _filtros.trabajoId,
                      trabajos: trabajos,
                      nombres: widget.nombres,
                    ),
                  ),
                );
              },
            ),
            BotonFiltro(
              key: const ValueKey('documentos-filtro-trabajo'),
              icono: Icons.handyman_outlined,
              etiqueta: 'Trabajo',
              valor: trabajoElegido == null
                  ? null
                  : etiquetaTrabajoPro(trabajoElegido),
              onTap: () async {
                final o = await elegirOpcionFiltro<String>(
                  context,
                  titulo: 'Trabajo',
                  opciones: opcionesTrabajoPro(
                    trabajos,
                    cliente: _filtros.cliente,
                    nombres: widget.nombres,
                  ),
                  actual: _filtros.trabajoId,
                  textoBuscar: 'Buscar por referencia o título',
                );
                if (o == null) return;
                setState(
                  () => _filtros = _con(
                    trabajoId: o.valor,
                    cliente: clienteTrasElegirTrabajoPro(
                      cliente: _filtros.cliente,
                      trabajoId: o.valor,
                      trabajos: trabajos,
                      nombres: widget.nombres,
                    ),
                  ),
                );
              },
            ),
            BotonFiltro(
              key: const ValueKey('documentos-filtro-periodo'),
              icono: Icons.calendar_month_outlined,
              etiqueta: 'Periodo',
              valor: _filtros.periodo.esTodo ? null : _filtros.periodo.etiqueta,
              onTap: () async {
                final p = await elegirPeriodo(context, actual: _filtros.periodo);
                if (p != null) setState(() => _filtros = _con(periodo: p));
              },
            ),
          ],
        ),
        const SizedBox(height: ReparaSpace.s2),
        if (_conError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: ReparaSpace.s2),
            child: Text(
              _conError.length == 1
                  ? 'No se han podido cargar los documentos de 1 trabajo.'
                  : 'No se han podido cargar los documentos de ${_conError.length} trabajos.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.ink,
              ),
            ),
          ),
        if (todos.isEmpty && cargandoAlguno)
          const Padding(
            padding: EdgeInsets.all(ReparaSpace.s6),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (todos.isEmpty)
          const EmptyHint(
            message: 'Aquí verás los documentos de tus trabajos.',
            icon: Icons.folder_outlined,
          )
        else if (visibles.isEmpty)
          Row(
            children: [
              const Expanded(
                child: EmptyHint(
                  message: 'Nada con estos filtros.',
                  icon: Icons.filter_alt_off_outlined,
                ),
              ),
              TextButton(onPressed: _verTodos, child: const Text('Ver todos')),
            ],
          )
        else ...[
          Text(
            visibles.length == 1 ? '1 documento' : '${visibles.length} documentos',
            key: const ValueKey('documentos-cuenta'),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: context.colors.ink,
            ),
          ),
          const SizedBox(height: ReparaSpace.s2),
          for (final x in visibles)
            _fila(context, x, textoSubidoPor(x.documento, miUid: miUid)),
        ],
      ],
    );
  }

  Widget _fila(BuildContext context, DocumentoConTrabajo x, String? subidoPor) {
    final d = x.documento;
    final t = x.trabajo;
    return _FilaDocumento(
      key: ValueKey('documentos-doc-${d.id}'),
      documento: d,
      trabajo: t,
      subidoPor: subidoPor,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DocumentoFichaScreen(
            documento: d,
            casaId: t.ref.casaId,
            subidoPor: subidoPor,
            verificarAcceso: verificarAccesoDocumento,
          ),
        ),
      ),
    );
  }
}

/// Fila de Documentos (CEO, 2026-12-24): etiqueta fija del tipo e importe
/// a la derecha; debajo, el proveedor o concepto; abajo, en pequeño,
/// «T-xxxx · casa · fecha» y quién lo subió.
class _FilaDocumento extends StatelessWidget {
  const _FilaDocumento({
    required this.documento,
    required this.trabajo,
    required this.subidoPor,
    required this.onTap,
    super.key,
  });

  final Documento documento;
  final TrabajoProAgregado trabajo;
  final String? subidoPor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = documento;
    final t = trabajo;
    final fecha = fechaFiltroDocumento(d);
    final concepto = conceptoDocumentoPro(d);
    final pie = [
      referenciaTrabajo(t.ref.registroId),
      if (t.ref.casaNombre.isNotEmpty) t.ref.casaNombre,
      if (fecha != null) fechaCortaEs(fecha),
    ].join(' · ');
    final pequeno = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: c.inkMuted);
    return Card(
      margin: const EdgeInsets.only(bottom: ReparaSpace.s2),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(ReparaSpace.s3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: c.brandTint,
                        borderRadius: BorderRadius.circular(ReparaRadius.pill),
                      ),
                      child: Text(
                        etiquetaTipoDocumentoPro(tipoDocumentoPro(d)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.ink,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    ),
                  ),
                  if (d.importe != null) ...[
                    const SizedBox(width: ReparaSpace.s2),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          '${d.importe!.euros} €',
                          maxLines: 1,
                          style: ReparaText.amount(context),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (concepto != null) ...[
                const SizedBox(height: ReparaSpace.s1),
                Text(
                  concepto,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ],
              const SizedBox(height: ReparaSpace.s1),
              Text(pie, style: pequeno),
              if (subidoPor != null) Text(subidoPor!, style: pequeno),
            ],
          ),
        ),
      ),
    );
  }
}

const _sinCambio = Object();
