// packages/repara_ui/lib/guia_uso_widgets.dart
//
// Piezas de las guías de uso de Hogar y Pro (CEO, 2026-12-23: «quiero que
// estén completas y con el mismo estilo»). Cada sección es una tarjeta
// plegable con icono y título; dentro, párrafos cortos, apartados, puntos y
// notas. Al final, preguntas frecuentes también plegables. Solo tokens del
// sistema de diseño.
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';

/// Pantalla de guía: título, introducción, secciones y preguntas.
class GuiaUsoVista extends StatelessWidget {
  const GuiaUsoVista({
    required this.titulo,
    required this.intro,
    required this.secciones,
    this.preguntas = const [],
    super.key,
  });

  final String titulo;
  final String intro;
  final List<GuiaSeccion> secciones;
  final List<GuiaPregunta> preguntas;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Guía de uso')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(titulo, style: Theme.of(context).textTheme.displaySmall),
          const SizedBox(height: ReparaSpace.s2),
          Text(
            intro,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: context.colors.ink),
          ),
          const SizedBox(height: ReparaSpace.s2),
          Text(
            'Toca cada apartado para abrirlo.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: context.colors.inkMuted),
          ),
          const SizedBox(height: ReparaSpace.s4),
          ...secciones,
          if (preguntas.isNotEmpty) ...[
            const SizedBox(height: ReparaSpace.s4),
            Text(
              'Preguntas frecuentes',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: ReparaSpace.s2),
            ...preguntas,
          ],
        ],
      ),
    );
  }
}

/// Apartado plegable de la guía.
class GuiaSeccion extends StatelessWidget {
  const GuiaSeccion({
    required this.icono,
    required this.titulo,
    required this.bloques,
    this.abierta = false,
    super.key,
  });

  final IconData icono;
  final String titulo;
  final List<Widget> bloques;

  /// Abierta al entrar (solo la primera, para no abrumar).
  final bool abierta;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: ReparaSpace.s2),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: abierta,
          leading: Icon(icono, color: context.colors.brand),
          title: Text(titulo, style: Theme.of(context).textTheme.titleMedium),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: bloques,
        ),
      ),
    );
  }
}

/// Párrafo de texto normal.
class GuiaParrafo extends StatelessWidget {
  const GuiaParrafo(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: ReparaSpace.s3),
      child: Text(
        texto,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: context.colors.ink),
      ),
    );
  }
}

/// Apartado con título pequeño y texto.
class GuiaApartado extends StatelessWidget {
  const GuiaApartado({required this.titulo, required this.texto, super.key});

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: ReparaSpace.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            texto,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: context.colors.ink),
          ),
        ],
      ),
    );
  }
}

/// Punto de una lista.
class GuiaPunto extends StatelessWidget {
  const GuiaPunto(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: ReparaSpace.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Icon(Icons.circle, size: 5, color: context.colors.ink),
          ),
          const SizedBox(width: ReparaSpace.s2),
          Expanded(
            child: Text(
              texto,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: context.colors.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// Nota destacada (un consejo o una aclaración).
class GuiaNota extends StatelessWidget {
  const GuiaNota(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: ReparaSpace.s3),
      padding: const EdgeInsets.all(ReparaSpace.s3),
      decoration: BoxDecoration(
        color: context.colors.brandTint,
        borderRadius: BorderRadius.circular(ReparaRadius.md),
      ),
      child: Text(
        texto,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: context.colors.ink),
      ),
    );
  }
}

/// Pregunta frecuente plegable.
class GuiaPregunta extends StatelessWidget {
  const GuiaPregunta({
    required this.pregunta,
    required this.respuesta,
    super.key,
  });

  final String pregunta;
  final String respuesta;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: ReparaSpace.s2),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          title: Text(pregunta, style: Theme.of(context).textTheme.titleSmall),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              respuesta,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: context.colors.ink),
            ),
          ],
        ),
      ),
    );
  }
}
