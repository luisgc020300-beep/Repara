// lib/screens/acerca_screen.dart
//
// "Acerca de REPARA" (rediseño Ajustes, noviembre 2026): identidad de la
// app + los textos legales, que antes vivían como sección "Legal" suelta
// directamente en Ajustes. Desde diciembre 2026 se leen dentro de la app
// (DocumentoLegalScreen), no en una web externa.
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/app_error.dart';
import 'package:repara_ui/ios_list.dart';
import 'package:repara_ui/legal/documento_legal_screen.dart';

// Contacto de soporte (noviembre 2026) -- buzón dedicado, igual en las dos
// apps y el monolito: un único punto de contacto para todo REPARA.
const _emailSoporte = 'ayudaycontactorepara@gmail.com';

class AcercaScreen extends StatefulWidget {
  const AcercaScreen({super.key});

  @override
  State<AcercaScreen> createState() => _AcercaScreenState();
}

class _AcercaScreenState extends State<AcercaScreen> {
  Future<void> _contactarSoporte() async {
    final uri = Uri(
      scheme: 'mailto',
      path: _emailSoporte,
      query: 'subject=${Uri.encodeComponent('Soporte REPARA')}',
    );
    try {
      final abierto = await launchUrl(uri);
      if (!abierto && mounted) AppError.show(context, 'No se pudo abrir el correo.');
    } catch (e, st) {
      await FirebaseCrashlytics.instance.recordError(e, st);
      if (mounted) AppError.show(context, 'No se pudo abrir el correo.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Acerca de REPARA')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          IosSection(
            rows: [
              IosRow(
                icon: Icons.home_repair_service_outlined,
                iconColor: context.colors.brand,
                title: 'REPARA',
                subtitle: 'La memoria digital de tu vivienda',
                showChevron: false,
              ),
            ],
          ),
          IosSection(
            header: 'Ayuda',
            rows: [
              IosRow(
                icon: Icons.email_outlined,
                iconColor: context.colors.brand,
                title: 'Contacto de soporte',
                subtitle: _emailSoporte,
                onTap: _contactarSoporte,
              ),
            ],
          ),
          IosSection(
            header: 'Legal',
            rows: [
              IosRow(
                icon: Icons.privacy_tip_outlined,
                iconColor: context.colors.brand,
                title: 'Política de privacidad',
                onTap: () => DocumentoLegalScreen.abrir(
                  context,
                  DocumentoLegal.privacidad,
                ),
              ),
              IosRow(
                icon: Icons.description_outlined,
                iconColor: context.colors.brand,
                title: 'Términos de uso',
                onTap: () => DocumentoLegalScreen.abrir(
                  context,
                  DocumentoLegal.terminos,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
