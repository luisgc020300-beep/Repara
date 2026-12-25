// apps/repara_hogar/lib/screens/registro_pro/fotos_portada_sheet.dart
//
// «Elegir fotos de portada» (CEO, 2026-12-22): el propietario elige qué
// fotos salen en la cabecera de la ficha -- una de «antes» y otra de
// «después» -- entre las suyas (fotoUrls) y las que subió el profesional al
// terminar (fotosFinalizacion). «Hacer una foto» reutiliza la subida de
// siempre (anadirFotosRegistro) y la foto nueva aparece aquí para elegirla.
// Se guarda en registro.fotosCabecera (permitido por las reglas actuales a
// cualquier miembro de la casa). Pro solo la ve.
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/aviso_en_linea.dart';

import '../registro_simple/registro_cabecera.dart' show anadirFotosRegistro;

enum _Hueco { antes, despues }

Future<void> mostrarFotosPortadaSheet(
  BuildContext context, {
  required String casaId,
  required String elementoId,
  required Registro registro,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(ReparaRadius.lg),
      ),
    ),
    builder: (_) => FotosPortadaSheet(
      casaId: casaId,
      elementoId: elementoId,
      registro: registro,
    ),
  );
}

class FotosPortadaSheet extends StatefulWidget {
  const FotosPortadaSheet({
    required this.casaId,
    required this.elementoId,
    required this.registro,
    super.key,
  });

  final String casaId;
  final String elementoId;
  final Registro registro;

  @override
  State<FotosPortadaSheet> createState() => _FotosPortadaSheetState();
}

class _FotosPortadaSheetState extends State<FotosPortadaSheet> {
  late String? _antes = widget.registro.fotosCabecera?.antes;
  late String? _despues = widget.registro.fotosCabecera?.despues;
  _Hueco _hueco = _Hueco.antes;
  bool _guardando = false;
  String? _error;

  // Fotos al día: «Hacer una foto» añade una al registro mientras la hoja
  // sigue abierta.
  late final Stream<Registro?> _registro = RegistroService.streamRegistro(
    widget.casaId,
    widget.elementoId,
    widget.registro.id,
  );

  void _elegir(String url) => setState(() {
    if (_hueco == _Hueco.antes) {
      _antes = url;
      // Lo natural después de elegir el «antes» es elegir el «después».
      _hueco = _Hueco.despues;
    } else {
      _despues = url;
    }
  });

  Future<void> _hacerFoto(Registro registro) => anadirFotosRegistro(
    context,
    casaId: widget.casaId,
    elementoId: widget.elementoId,
    registro: registro,
  );

  Future<void> _guardar() async {
    setState(() {
      _guardando = true;
      _error = null;
    });
    final f = FotosCabecera(antes: _antes, despues: _despues);
    try {
      await RegistroService.guardarFotosCabecera(
        widget.casaId,
        widget.elementoId,
        widget.registro.id,
        f.vacia ? null : f,
      );
      if (mounted) Navigator.pop(context);
    } catch (e, st) {
      AppError.registrar(e, st);
      if (mounted) {
        setState(() => _error = 'No se ha guardado la portada. Inténtalo de nuevo.');
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Registro?>(
      stream: _registro,
      initialData: widget.registro,
      builder: (context, snap) {
        final registro = snap.data ?? widget.registro;
        final tuyas = registro.fotos;
        final delProfesional = registro.fotosFinalizacion;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.9,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(ReparaSpace.s5),
              children: [
                Text(
                  'Fotos de portada',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: ReparaSpace.s1),
                Text(
                  'Elige una foto de antes y otra de después. En la ficha se '
                  'pasa de una a otra deslizando.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: context.colors.ink,
                  ),
                ),
                const SizedBox(height: ReparaSpace.s4),
                Row(
                  children: [
                    Expanded(
                      child: _HuecoPortada(
                        key: const ValueKey('portada-hueco-antes'),
                        etiqueta: 'Antes',
                        url: _antes,
                        activo: _hueco == _Hueco.antes,
                        onTap: () => setState(() => _hueco = _Hueco.antes),
                        onQuitar: () => setState(() => _antes = null),
                      ),
                    ),
                    const SizedBox(width: ReparaSpace.s3),
                    Expanded(
                      child: _HuecoPortada(
                        key: const ValueKey('portada-hueco-despues'),
                        etiqueta: 'Después',
                        url: _despues,
                        activo: _hueco == _Hueco.despues,
                        onTap: () => setState(() => _hueco = _Hueco.despues),
                        onQuitar: () => setState(() => _despues = null),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: ReparaSpace.s4),
                _Rejilla(
                  titulo: 'Tus fotos',
                  urls: tuyas,
                  seleccionadas: [?_antes, ?_despues],
                  onElegir: _elegir,
                  vacio: 'Todavía no has añadido fotos a este trabajo.',
                ),
                if (delProfesional.isNotEmpty) ...[
                  const SizedBox(height: ReparaSpace.s3),
                  _Rejilla(
                    titulo: 'Del profesional, al terminar',
                    urls: delProfesional,
                    seleccionadas: [?_antes, ?_despues],
                    onElegir: _elegir,
                  ),
                ],
                const SizedBox(height: ReparaSpace.s3),
                OutlinedButton.icon(
                  key: const ValueKey('portada-hacer-foto'),
                  onPressed: () => _hacerFoto(registro),
                  icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                  label: const Text('Hacer o subir una foto'),
                ),
                if (_error != null) ...[
                  const SizedBox(height: ReparaSpace.s3),
                  AvisoEnLinea(mensaje: _error!),
                ],
                const SizedBox(height: ReparaSpace.s3),
                FilledButton(
                  key: const ValueKey('portada-guardar'),
                  onPressed: _guardando ? null : _guardar,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  child: const Text('Guardar portada'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Widget _miniatura(BuildContext context, String url, {double? alto}) =>
    Image.network(
      url,
      height: alto,
      width: double.infinity,
      fit: BoxFit.cover,
      // Sin red (o en tests) un hueco gris, nunca un error en pantalla.
      errorBuilder: (context, error, stack) => Container(
        height: alto,
        color: context.colors.surfaceMuted,
        child: Icon(Icons.image_outlined, color: context.colors.inkMuted),
      ),
    );

class _HuecoPortada extends StatelessWidget {
  const _HuecoPortada({
    required this.etiqueta,
    required this.url,
    required this.activo,
    required this.onTap,
    required this.onQuitar,
    super.key,
  });

  final String etiqueta;
  final String? url;
  final bool activo;
  final VoidCallback onTap;
  final VoidCallback onQuitar;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: activo,
      label: url == null ? '$etiqueta: sin foto' : '$etiqueta: foto elegida',
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ReparaRadius.md),
          side: BorderSide(color: activo ? c.brand : c.border, width: activo ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 96,
                child: url == null
                    ? Center(
                        child: Icon(
                          Icons.add_photo_alternate_outlined,
                          color: c.inkMuted,
                        ),
                      )
                    : _miniatura(context, url!, alto: 96),
              ),
              Padding(
                padding: const EdgeInsets.only(left: ReparaSpace.s3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        etiqueta,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: c.ink,
                        ),
                      ),
                    ),
                    if (url != null)
                      TextButton(onPressed: onQuitar, child: const Text('Quitar')),
                    if (url == null) const SizedBox(height: 40),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Rejilla extends StatelessWidget {
  const _Rejilla({
    required this.titulo,
    required this.urls,
    required this.seleccionadas,
    required this.onElegir,
    this.vacio,
  });

  final String titulo;
  final List<String> urls;
  final List<String> seleccionadas;
  final ValueChanged<String> onElegir;
  final String? vacio;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(titulo, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: ReparaSpace.s2),
        if (urls.isEmpty && vacio != null)
          EmptyHint(message: vacio!, icon: Icons.photo_outlined)
        else
          Wrap(
            spacing: ReparaSpace.s2,
            runSpacing: ReparaSpace.s2,
            children: [
              for (final u in urls)
                GestureDetector(
                  key: ValueKey('portada-foto-$u'),
                  onTap: () => onElegir(u),
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(ReparaRadius.xs),
                      border: Border.all(
                        color: seleccionadas.contains(u)
                            ? context.colors.brand
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _miniatura(context, u),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
