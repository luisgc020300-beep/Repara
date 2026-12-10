// lib/widgets/garantia_profesional.dart
//
// Lo que el profesional declaró al terminar un trabajo en Pro (CEO,
// 2026-12-10), visto desde Hogar: garantía con su fecha de fin y «Declarada
// por …», próxima revisión recomendada, fotos del final y un botón para
// contactar con él (teléfono o WhatsApp del contacto que el propietario ya
// tiene guardado en su casa; nunca un chat dentro de Repara). Repara no
// emite la garantía: solo deja constancia de quién la dio.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/finalizacion_pro.dart' show textoMeses;
import 'package:repara_core/registro.dart';
import 'package:repara_ui/foto_ampliada_screen.dart';
import 'package:repara_ui/ios_list.dart';

import '../models/contacto.dart';
import '../screens/contacto_acciones.dart' show filasInteraccionTelefono;
import '../services/contacto_service.dart';

String _fecha(DateTime d) => DateFormat('d MMMM yyyy', 'es_ES').format(d);

/// «Declarada por Fontanería Pérez» / «Recomendada por …», en pequeño.
class LineaDeclaradaPor extends StatelessWidget {
  const LineaDeclaradaPor({required this.texto, super.key});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.verified_user_outlined, size: 14, color: context.colors.inkMuted),
        const SizedBox(width: ReparaSpace.s1),
        Flexible(
          child: Text(
            texto,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: context.colors.inkMuted),
          ),
        ),
      ],
    );
  }
}

/// El contacto de la libreta de ESTA casa que corresponde al profesional
/// que declaró (CEO, 2026-12-10, decisión 4): solo el vinculado de verdad a
/// su cuenta (`profesionalUidVinculado`, que escribe responderInvitacion),
/// nunca por parecido de nombre, y solo si tiene teléfono. Null si el
/// propietario no lo tiene guardado.
Contacto? contactoDelProfesional(List<Contacto> contactos, DeclaracionProfesional declaracion) {
  final uid = declaracion.uid;
  if (uid == null || uid.isEmpty) return null;
  for (final c in contactos) {
    if (c.profesionalUidVinculado == uid && c.telefono.trim().isNotEmpty) return c;
  }
  return null;
}

/// «Contactar con <profesional>»: abre Llamar / WhatsApp (los mismos que en
/// Contactos) con el teléfono que el propietario ya tiene guardado de él en
/// los contactos de la casa. Nunca usa el teléfono de la ficha privada del
/// profesional: si no lo tiene guardado, no se pinta (la línea «Recomendada
/// por …» ya dice quién es).
class BotonContactarProfesional extends StatefulWidget {
  const BotonContactarProfesional({required this.casaId, required this.declaracion, super.key});

  final String casaId;
  final DeclaracionProfesional declaracion;

  @override
  State<BotonContactarProfesional> createState() => _BotonContactarProfesionalState();
}

class _BotonContactarProfesionalState extends State<BotonContactarProfesional> {
  late Stream<List<Contacto>> _contactos = ContactoService.streamContactos(widget.casaId);

  @override
  void didUpdateWidget(BotonContactarProfesional old) {
    super.didUpdateWidget(old);
    if (old.casaId != widget.casaId) _contactos = ContactoService.streamContactos(widget.casaId);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Contacto>>(
      stream: _contactos,
      builder: (context, snap) {
        final contacto = contactoDelProfesional(snap.data ?? const [], widget.declaracion);
        if (contacto == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton.icon(
            key: const ValueKey('contactar-profesional'),
            icon: const Icon(Icons.call_outlined, size: 16),
            label: Text('Contactar con ${widget.declaracion.nombre}', overflow: TextOverflow.ellipsis),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              builder: (ctx) => SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(ReparaSpace.s4, ReparaSpace.s4, ReparaSpace.s4, ReparaSpace.s4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(contacto.nombre, style: Theme.of(ctx).textTheme.titleMedium),
                      Text(contacto.telefono, style: Theme.of(ctx).textTheme.bodySmall),
                      const SizedBox(height: ReparaSpace.s3),
                      IosSection(
                        rows: filasInteraccionTelefono(
                          context: context,
                          nombre: contacto.nombre,
                          telefono: contacto.telefono,
                          antesDeCadaAccion: () => Navigator.pop(ctx),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Bloque «Al terminar» del detalle de un trabajo: garantía declarada,
/// próxima revisión recomendada y fotos del final. Nada si el profesional
/// no declaró nada (trabajos antiguos o «Sin garantía» + «Ninguna» sin fotos).
class SeccionFinTrabajo extends StatelessWidget {
  const SeccionFinTrabajo({required this.registro, super.key});

  final Registro registro;

  static bool tieneContenido(Registro r) =>
      r.tieneGarantiaDeclarada ||
      ((r.revisionMeses ?? 0) > 0 && r.proximaRevision != null) ||
      r.fotosFinalizacion.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    if (!tieneContenido(registro)) return const SizedBox.shrink();
    final declaracion = registro.garantiaDeclaradaPor;
    final textTheme = Theme.of(context).textTheme;
    final hayRevision = (registro.revisionMeses ?? 0) > 0 && registro.proximaRevision != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Al terminar', style: textTheme.headlineSmall),
        const SizedBox(height: ReparaSpace.s2),
        IosSection(
          rows: [
            if (registro.tieneGarantiaDeclarada)
              IosValueRow(
                key: const ValueKey('fin-garantia'),
                label: 'Garantía hasta',
                value: _fecha(registro.garantiaHasta!),
              ),
            if (registro.tieneGarantiaDeclarada)
              IosValueRow(
                label: 'Garantía',
                value: [
                  textoMeses(registro.garantiaMeses!),
                  if ((registro.garantiaAlcance ?? '').isNotEmpty) registro.garantiaAlcance!,
                ].join(' · '),
              ),
            if (hayRevision)
              IosValueRow(
                key: const ValueKey('fin-revision'),
                label: 'Próxima revisión',
                value: _fecha(registro.proximaRevision!),
              ),
          ],
        ),
        if (declaracion != null && (registro.tieneGarantiaDeclarada || hayRevision)) ...[
          const SizedBox(height: ReparaSpace.s2),
          LineaDeclaradaPor(
            texto: registro.tieneGarantiaDeclarada
                ? 'Declarada por ${declaracion.nombre}'
                : 'Recomendada por ${declaracion.nombre}',
          ),
        ],
        if (registro.fotosFinalizacion.isNotEmpty) ...[
          const SizedBox(height: ReparaSpace.s3),
          Text('Fotos del trabajo terminado', style: textTheme.titleSmall),
          const SizedBox(height: ReparaSpace.s2),
          Wrap(
            spacing: ReparaSpace.s2,
            runSpacing: ReparaSpace.s2,
            children: [
              for (final url in registro.fotosFinalizacion)
                InkWell(
                  key: ValueKey('fin-foto-$url'),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => FotoAmpliadaScreen(url: url)),
                  ),
                  child: Container(
                    width: 80,
                    height: 80,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(ReparaRadius.sm),
                      border: Border.all(color: context.colors.border),
                    ),
                    child: CachedNetworkImage(
                      imageUrl: url,
                      fit: BoxFit.cover,
                      memCacheWidth: 240,
                      placeholder: (_, _) => const SizedBox.shrink(),
                      errorWidget: (_, _, _) => const Icon(Icons.broken_image_outlined),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
