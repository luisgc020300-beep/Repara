// packages/repara_ui/lib/legal/markdown_simple.dart
//
// Renderizador mínimo de Markdown para los textos legales (feat/legal-nativo,
// diciembre 2026). Sin flutter_markdown a propósito: los textos de
// docs/legal/ solo usan este subconjunto y no compensa una dependencia nueva.
//
// Soporta: `# título`, `## sección`, párrafos (líneas seguidas se unen),
// listas con `- ` y `**negrita**` dentro de cualquier bloque. Cualquier
// otra cosa se muestra tal cual, como texto de párrafo.
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';

enum TipoBloqueMd { titulo, seccion, parrafo, elementoLista }

/// Trozo de texto dentro de un bloque, en negrita o no.
@immutable
class TrozoMd {
  const TrozoMd(this.texto, {this.negrita = false});

  final String texto;
  final bool negrita;

  @override
  bool operator ==(Object other) =>
      other is TrozoMd && other.texto == texto && other.negrita == negrita;

  @override
  int get hashCode => Object.hash(texto, negrita);

  @override
  String toString() => negrita ? '**$texto**' : texto;
}

@immutable
class BloqueMd {
  const BloqueMd(this.tipo, this.trozos);

  final TipoBloqueMd tipo;
  final List<TrozoMd> trozos;

  /// Texto plano del bloque, sin marcas.
  String get texto => trozos.map((t) => t.texto).join();

  @override
  String toString() => '$tipo(${trozos.join()})';
}

/// Divide `**negrita**` en trozos. Si los `**` no están emparejados, el
/// último se deja como texto literal.
List<TrozoMd> parsearNegritas(String linea) {
  final partes = linea.split('**');
  final trozos = <TrozoMd>[];
  final emparejados = partes.length.isOdd;
  for (var i = 0; i < partes.length; i++) {
    var texto = partes[i];
    var negrita = i.isOdd;
    if (!emparejados && i == partes.length - 1 && i.isOdd) {
      // `**` sin cierre: se devuelve la marca al texto.
      texto = '**$texto';
      negrita = false;
    }
    if (texto.isEmpty) continue;
    if (trozos.isNotEmpty && trozos.last.negrita == negrita) {
      final anterior = trozos.removeLast();
      trozos.add(TrozoMd(anterior.texto + texto, negrita: negrita));
    } else {
      trozos.add(TrozoMd(texto, negrita: negrita));
    }
  }
  return trozos;
}

/// Convierte el Markdown en bloques. Las líneas en blanco separan párrafos;
/// las líneas seguidas de un mismo párrafo (o de un elemento de lista) se
/// unen con un espacio.
List<BloqueMd> parsearMarkdownSimple(String md) {
  final bloques = <BloqueMd>[];
  TipoBloqueMd? tipoAbierto;
  final buffer = <String>[];

  void cerrar() {
    if (tipoAbierto != null && buffer.isNotEmpty) {
      bloques.add(BloqueMd(tipoAbierto!, parsearNegritas(buffer.join(' '))));
    }
    tipoAbierto = null;
    buffer.clear();
  }

  for (final bruta in md.replaceAll('\r\n', '\n').split('\n')) {
    final linea = bruta.trim();
    if (linea.isEmpty) {
      cerrar();
    } else if (linea.startsWith('## ')) {
      cerrar();
      bloques.add(
        BloqueMd(TipoBloqueMd.seccion, parsearNegritas(linea.substring(3).trim())),
      );
    } else if (linea.startsWith('# ')) {
      cerrar();
      bloques.add(
        BloqueMd(TipoBloqueMd.titulo, parsearNegritas(linea.substring(2).trim())),
      );
    } else if (linea.startsWith('- ')) {
      cerrar();
      tipoAbierto = TipoBloqueMd.elementoLista;
      buffer.add(linea.substring(2).trim());
    } else {
      // Continuación del bloque abierto (párrafo o elemento de lista
      // partido en varias líneas) o párrafo nuevo.
      tipoAbierto ??= TipoBloqueMd.parrafo;
      buffer.add(linea);
    }
  }
  cerrar();
  return bloques;
}

/// Pinta los bloques de [markdown] con los estilos del tema (escalan con el
/// tamaño de texto del sistema y siguen el modo claro/oscuro).
class MarkdownSimple extends StatelessWidget {
  const MarkdownSimple(this.markdown, {super.key});

  final String markdown;

  @override
  Widget build(BuildContext context) {
    final bloques = parsearMarkdownSimple(markdown);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < bloques.length; i++)
          _BloqueWidget(
            bloque: bloques[i],
            // Menos aire entre elementos de una misma lista.
            pegadoAlAnterior: i > 0 &&
                bloques[i].tipo == TipoBloqueMd.elementoLista &&
                bloques[i - 1].tipo == TipoBloqueMd.elementoLista,
          ),
      ],
    );
  }
}

class _BloqueWidget extends StatelessWidget {
  const _BloqueWidget({required this.bloque, required this.pegadoAlAnterior});

  final BloqueMd bloque;
  final bool pegadoAlAnterior;

  TextSpan _spans(TextStyle? base) => TextSpan(
    style: base,
    children: [
      for (final t in bloque.trozos)
        TextSpan(
          text: t.texto,
          style: t.negrita ? const TextStyle(fontWeight: FontWeight.w700) : null,
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context).textTheme;
    final cuerpo = tema.bodyLarge?.copyWith(
      color: context.colors.ink,
      height: 1.45,
    );
    return switch (bloque.tipo) {
      TipoBloqueMd.titulo => Padding(
        padding: const EdgeInsets.only(bottom: ReparaSpace.s3),
        child: Semantics(
          header: true,
          child: Text.rich(_spans(tema.displaySmall)),
        ),
      ),
      TipoBloqueMd.seccion => Padding(
        padding: const EdgeInsets.only(
          top: ReparaSpace.s6,
          bottom: ReparaSpace.s2,
        ),
        child: Semantics(
          header: true,
          child: Text.rich(_spans(tema.headlineSmall)),
        ),
      ),
      TipoBloqueMd.parrafo => Padding(
        padding: const EdgeInsets.only(top: ReparaSpace.s3),
        child: Text.rich(_spans(cuerpo)),
      ),
      TipoBloqueMd.elementoLista => Padding(
        padding: EdgeInsets.only(
          top: pegadoAlAnterior ? ReparaSpace.s1 : ReparaSpace.s3,
          left: ReparaSpace.s2,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(child: Text('•  ', style: cuerpo)),
            Expanded(child: Text.rich(_spans(cuerpo))),
          ],
        ),
      ),
    };
  }
}
