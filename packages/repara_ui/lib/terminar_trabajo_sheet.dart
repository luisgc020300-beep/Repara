// packages/repara_ui/lib/terminar_trabajo_sheet.dart
//
// Hoja «Terminar trabajo» de Pro (CEO, 2026-12-10). Sustituye al diálogo
// «Marcar como finalizado»: el profesional declara la garantía que da, la
// próxima revisión que recomienda y, si quiere, hasta 3 fotos del trabajo
// terminado (sin IA), que se guardan también como Documento del evento
// «Fin de trabajo» (CEO, 2026-12-10). Si no toca nada: sin garantía y sin revisión. Lo
// único que se pre-selecciona es lo que la IA leyó de su presupuesto o
// cambio aceptado, siempre con la etiqueta «Leído de tu presupuesto,
// revísalo»; nada se guarda hasta pulsar «Confirmar y finalizar».
//
// La hoja solo recoge los datos: el guardado (subir fotos + Cloud Function
// finalizarTrabajoPro) lo hace [onConfirmar], que el test sustituye. Los
// errores se muestran dentro de la hoja (un SnackBar saldría detrás).
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/finalizacion_pro.dart';

import 'app_error.dart';
import 'aviso_en_linea.dart';

/// Máximo de fotos del trabajo terminado (igual que el servidor).
const maxFotosTerminarTrabajo = 3;

/// Textos de la hoja (los tests los buscan tal cual).
const textoTituloTerminarTrabajo = 'Terminar trabajo';
const textoGarantiaDeclarada =
    'La garantía la declaras tú como profesional; Repara no la emite.';
const textoLeidoDelPresupuesto = 'Leído de tu presupuesto, revísalo';
const textoConfirmarFinalizar = 'Confirmar y finalizar';
// CEO, 2026-12-10: todo adjunto del evento acaba también en Documentos.
const textoFotosFinEnDocumentos = 'Se guardarán también en Documentos del trabajo.';

typedef ElegirFotoTerminarTrabajo =
    Future<File?> Function(BuildContext context);

/// Seam de solo test: sin él, un test de widget no puede abrir la cámara.
class TerminarTrabajoSheetDebug {
  TerminarTrabajoSheetDebug._();

  @visibleForTesting
  static ElegirFotoTerminarTrabajo? debugElegirFoto;
}

/// Abre la hoja. Devuelve true solo si [onConfirmar] terminó bien.
Future<bool> mostrarTerminarTrabajoSheet(
  BuildContext context, {
  required String tituloTrabajo,
  required Future<void> Function(DatosTerminarTrabajo datos) onConfirmar,
  SugerenciaFinalizacion? sugerencia,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(ReparaRadius.lg)),
    ),
    builder: (_) => TerminarTrabajoSheet(
      tituloTrabajo: tituloTrabajo,
      sugerencia: sugerencia,
      onConfirmar: onConfirmar,
    ),
  );
  return ok ?? false;
}

class TerminarTrabajoSheet extends StatefulWidget {
  const TerminarTrabajoSheet({
    required this.tituloTrabajo,
    required this.onConfirmar,
    this.sugerencia,
    this.hoy,
    super.key,
  });

  final String tituloTrabajo;
  final SugerenciaFinalizacion? sugerencia;
  final Future<void> Function(DatosTerminarTrabajo datos) onConfirmar;

  /// Solo para tests (fecha fija).
  final DateTime? hoy;

  @override
  State<TerminarTrabajoSheet> createState() => _TerminarTrabajoSheetState();
}

/// Selección de meses con botones rápidos + «Otra (meses)».
class _SelectorMeses {
  _SelectorMeses({required this.rapidos, int? inicial}) {
    final v = inicial ?? 0;
    if (rapidos.contains(v)) {
      meses = v;
    } else {
      otra = true;
      otraCtrl.text = '$v';
    }
  }

  final List<int> rapidos;
  int meses = 0;
  bool otra = false;
  final otraCtrl = TextEditingController();

  /// Meses elegidos, o null si «Otra» tiene un valor inválido.
  int? get valor {
    if (!otra) return meses;
    final n = int.tryParse(otraCtrl.text.trim());
    if (n == null || n < 1 || n > mesesMaximosFinalizacion) return null;
    return n;
  }
}

class _TerminarTrabajoSheetState extends State<TerminarTrabajoSheet> {
  late final _SelectorMeses _garantia = _SelectorMeses(
    rapidos: mesesRapidosGarantia,
    inicial: widget.sugerencia?.garantiaMeses,
  );
  late final _SelectorMeses _revision = _SelectorMeses(
    rapidos: mesesRapidosRevision,
    inicial: widget.sugerencia?.revisionMeses,
  );
  late final _alcanceCtrl = TextEditingController(text: widget.tituloTrabajo);
  late DateTime _desde = _soloDia(widget.hoy ?? DateTime.now());
  final List<File> _fotos = [];

  // La etiqueta de la IA se quita en cuanto el profesional toca ese bloque.
  late bool _garantiaDeIA = widget.sugerencia?.garantiaMeses != null;
  late bool _revisionDeIA = widget.sugerencia?.revisionMeses != null;

  bool _guardando = false;
  bool _mostrarErrores = false;
  String? _errorAccion;

  static DateTime _soloDia(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void dispose() {
    _garantia.otraCtrl.dispose();
    _revision.otraCtrl.dispose();
    _alcanceCtrl.dispose();
    super.dispose();
  }

  Future<void> _elegirDesde() async {
    final hoy = _soloDia(widget.hoy ?? DateTime.now());
    final elegida = await showDatePicker(
      context: context,
      initialDate: _desde,
      firstDate: DateTime(hoy.year - 2, hoy.month, hoy.day),
      lastDate: hoy.add(const Duration(days: 31)),
    );
    if (elegida != null && mounted) setState(() => _desde = _soloDia(elegida));
  }

  Future<void> _anadirFoto() async {
    final elegir = TerminarTrabajoSheetDebug.debugElegirFoto ?? _elegirFotoCamaraOGaleria;
    final foto = await elegir(context);
    if (foto == null || !mounted) return;
    setState(() {
      if (_fotos.length < maxFotosTerminarTrabajo) _fotos.add(foto);
    });
  }

  Future<void> _confirmar() async {
    final garantia = _garantia.valor;
    final revision = _revision.valor;
    if (garantia == null || revision == null) {
      setState(() => _mostrarErrores = true);
      return;
    }
    setState(() {
      _guardando = true;
      _errorAccion = null;
    });
    final alcance = _alcanceCtrl.text.trim();
    try {
      await widget.onConfirmar(
        DatosTerminarTrabajo(
          garantiaMeses: garantia,
          revisionMeses: revision,
          desde: _desde,
          garantiaAlcance: garantia > 0 && alcance.isNotEmpty ? alcance : null,
          fotos: List.unmodifiable(_fotos),
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e, st) {
      AppError.registrar(e, st);
      if (mounted) {
        final delServidor = e is FirebaseFunctionsException ? e.message?.trim() : null;
        setState(() {
          _guardando = false;
          _errorAccion = (delServidor != null && delServidor.isNotEmpty)
              ? delServidor
              : 'No se pudo finalizar el trabajo. Inténtalo de nuevo.';
        });
      }
    }
  }

  Widget _chips(
    _SelectorMeses sel, {
    required String Function(int) etiqueta,
    required String prefijoKey,
    required VoidCallback alTocar,
  }) {
    return Wrap(
      spacing: ReparaSpace.s2,
      runSpacing: ReparaSpace.s2,
      children: [
        for (final m in sel.rapidos)
          ChoiceChip(
            key: ValueKey('$prefijoKey-$m'),
            label: Text(etiqueta(m)),
            selected: !sel.otra && sel.meses == m,
            onSelected: _guardando
                ? null
                : (_) => setState(() {
                    sel.otra = false;
                    sel.meses = m;
                    alTocar();
                  }),
          ),
        ChoiceChip(
          key: ValueKey('$prefijoKey-otra'),
          label: const Text('Otra (meses)'),
          selected: sel.otra,
          onSelected: _guardando
              ? null
              : (_) => setState(() {
                  sel.otra = true;
                  alTocar();
                }),
        ),
      ],
    );
  }

  Widget _campoOtra(_SelectorMeses sel, {required String prefijoKey, required VoidCallback alTocar}) {
    if (!sel.otra) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: ReparaSpace.s3),
      child: TextField(
        key: ValueKey('$prefijoKey-otra-campo'),
        controller: sel.otraCtrl,
        enabled: !_guardando,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: 'Meses',
          errorText: _mostrarErrores && sel.valor == null
              ? 'Escribe un número de meses entre 1 y $mesesMaximosFinalizacion.'
              : null,
        ),
        onChanged: (_) => setState(alTocar),
      ),
    );
  }

  Widget _etiquetaIA(String key) => Padding(
    padding: const EdgeInsets.only(top: ReparaSpace.s2),
    child: Row(
      key: ValueKey(key),
      children: [
        Icon(Icons.auto_awesome_outlined, size: 14, color: context.colors.brand),
        const SizedBox(width: ReparaSpace.s1),
        Flexible(
          child: Text(
            textoLeidoDelPresupuesto,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.brand),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final hayGarantia = _garantia.otra || _garantia.meses > 0;
    return Padding(
      padding: EdgeInsets.only(
        left: ReparaSpace.s5,
        right: ReparaSpace.s5,
        top: ReparaSpace.s5,
        bottom: ReparaSpace.s5 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(textoTituloTerminarTrabajo, style: textTheme.displaySmall),
            const SizedBox(height: ReparaSpace.s1),
            Text(
              'Se le pedirá al propietario que confirme que está terminado.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: ReparaSpace.s5),
            Text('Garantía', style: textTheme.titleMedium),
            const SizedBox(height: ReparaSpace.s2),
            _chips(
              _garantia,
              prefijoKey: 'garantia',
              etiqueta: (m) => m == 0 ? 'Sin garantía' : textoMeses(m),
              alTocar: () => _garantiaDeIA = false,
            ),
            _campoOtra(_garantia, prefijoKey: 'garantia', alTocar: () => _garantiaDeIA = false),
            if (_garantiaDeIA) _etiquetaIA('garantia-ia'),
            if (hayGarantia) ...[
              const SizedBox(height: ReparaSpace.s3),
              TextField(
                key: const ValueKey('garantia-alcance'),
                controller: _alcanceCtrl,
                enabled: !_guardando,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Sobre qué'),
              ),
              InkWell(
                key: const ValueKey('garantia-desde'),
                onTap: _guardando ? null : _elegirDesde,
                child: InputDecorator(
                  decoration: const InputDecoration(labelText: 'Desde'),
                  child: Text(DateFormat('d MMM yyyy', 'es_ES').format(_desde)),
                ),
              ),
            ],
            const SizedBox(height: ReparaSpace.s2),
            Text(textoGarantiaDeclarada, style: textTheme.bodySmall),
            const SizedBox(height: ReparaSpace.s5),
            Text('Próxima revisión recomendada', style: textTheme.titleMedium),
            const SizedBox(height: ReparaSpace.s2),
            _chips(
              _revision,
              prefijoKey: 'revision',
              etiqueta: (m) => m == 0 ? 'Ninguna' : '$m meses',
              alTocar: () => _revisionDeIA = false,
            ),
            _campoOtra(_revision, prefijoKey: 'revision', alTocar: () => _revisionDeIA = false),
            if (_revisionDeIA) _etiquetaIA('revision-ia'),
            const SizedBox(height: ReparaSpace.s5),
            Text('Fotos del trabajo terminado', style: textTheme.titleMedium),
            const SizedBox(height: ReparaSpace.s1),
            Text(
              'Opcional, hasta $maxFotosTerminarTrabajo. $textoFotosFinEnDocumentos',
              key: const ValueKey('terminar-fotos-ayuda'),
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: ReparaSpace.s2),
            _Fotos(
              fotos: _fotos,
              habilitado: !_guardando,
              onAnadir: _fotos.length < maxFotosTerminarTrabajo ? _anadirFoto : null,
              onQuitar: (i) => setState(() => _fotos.removeAt(i)),
            ),
            if (_errorAccion != null) ...[
              const SizedBox(height: ReparaSpace.s4),
              AvisoEnLinea(mensaje: _errorAccion!),
            ],
            const SizedBox(height: ReparaSpace.s5),
            FilledButton(
              key: const ValueKey('terminar-confirmar'),
              onPressed: _guardando ? null : _confirmar,
              child: _guardando
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text(textoConfirmarFinalizar),
            ),
            const SizedBox(height: ReparaSpace.s2),
            TextButton(
              onPressed: _guardando ? null : () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fotos extends StatelessWidget {
  const _Fotos({
    required this.fotos,
    required this.habilitado,
    required this.onAnadir,
    required this.onQuitar,
  });

  final List<File> fotos;
  final bool habilitado;
  final VoidCallback? onAnadir;
  final void Function(int) onQuitar;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: ReparaSpace.s2,
      runSpacing: ReparaSpace.s2,
      children: [
        for (var i = 0; i < fotos.length; i++)
          Stack(
            children: [
              Container(
                width: 80,
                height: 80,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(ReparaRadius.sm),
                  border: Border.all(color: context.colors.border),
                ),
                child: Image.file(
                  fotos[i],
                  fit: BoxFit.cover,
                  cacheWidth: 240,
                  errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
                ),
              ),
              Positioned(
                top: 2,
                right: 2,
                child: InkWell(
                  // Insignia sobre una foto arbitraria: contraste fijo (mismo
                  // criterio que cambio_alcance_section.dart).
                  onTap: habilitado ? () => onQuitar(i) : null,
                  child: const CircleAvatar(
                    radius: 10,
                    backgroundColor: Colors.black54,
                    child: Icon(Icons.close, size: 12, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        if (onAnadir != null)
          SizedBox(
            width: 80,
            height: 80,
            child: OutlinedButton(
              key: const ValueKey('terminar-anadir-foto'),
              onPressed: habilitado ? onAnadir : null,
              style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
              child: const Icon(Icons.add_a_photo_outlined),
            ),
          ),
      ],
    );
  }
}

/// Cámara o galería (solo imágenes; nada de PDF ni de IA aquí).
Future<File?> _elegirFotoCamaraOGaleria(BuildContext context) async {
  final origen = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Hacer una foto'),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Elegir de la galería'),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
        ],
      ),
    ),
  );
  if (origen == null) return null;
  final imagen = await ImagePicker().pickImage(source: origen, imageQuality: 85, maxWidth: 2000);
  return imagen == null ? null : File(imagen.path);
}
