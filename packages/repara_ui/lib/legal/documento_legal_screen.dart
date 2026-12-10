// packages/repara_ui/lib/legal/documento_legal_screen.dart
//
// Términos de uso y Política de privacidad como texto nativo dentro de la
// app (CEO, diciembre 2026: antes abrían una web externa). Compartida por
// Hogar, Pro y el monolito: desde «Acerca de» y desde la casilla de
// aceptación del registro (casilla_aceptacion_legal.dart).
import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';

import 'markdown_simple.dart';
import 'textos_legales.dart';

enum DocumentoLegal {
  terminos('Términos de uso', textoTerminosMd),
  privacidad('Política de privacidad', textoPrivacidadMd);

  const DocumentoLegal(this.titulo, this.markdown);

  final String titulo;
  final String markdown;
}

class DocumentoLegalScreen extends StatelessWidget {
  const DocumentoLegalScreen({required this.documento, super.key});

  final DocumentoLegal documento;

  /// Abre el documento a pantalla completa encima de la ruta actual.
  static Future<void> abrir(BuildContext context, DocumentoLegal documento) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DocumentoLegalScreen(documento: documento),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(documento.titulo)),
      body: SafeArea(
        top: false,
        // Se puede seleccionar y copiar (p. ej. el email de contacto).
        child: SelectionArea(
          child: Scrollbar(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                ReparaSpace.s4,
                ReparaSpace.s2,
                ReparaSpace.s4,
                ReparaSpace.s8,
              ),
              child: Center(
                child: ConstrainedBox(
                  // Líneas de lectura cómoda en tablet/web.
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: MarkdownSimple(documento.markdown),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
