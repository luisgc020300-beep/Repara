// apps/repara_hogar/lib/screens/hazte_fundador_screen.dart
//
// «Hazte Fundador» (CEO, 2027-01-02): compra única de Fundador de Repara
// Hogar con Google Play, 20 plazas. Solo se llega desde 4 sitios: el dossier
// PDF completo, crear una segunda vivienda, el límite diario de IA y la
// fila «Fundador» de Ajustes. En iOS solo informa: no hay App Store.
//
// El precio sale siempre de Google Play (nunca escrito en el código). Antes
// de pagar hay que marcar la casilla de entrega inmediata y pérdida del
// derecho de desistimiento (contenido digital, Términos §7).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_ui/legal/documento_legal_screen.dart';
import 'package:repara_ui/limite_ia.dart';

import '../services/compra_fundador.dart';
import '../services/fundador_service.dart';

/// Desde dónde se abre la pantalla (solo cambia la frase de arriba).
enum OrigenFundador { dossierPdf, segundaVivienda, limiteIA, ajustes }

const textoFundadorTitulo = 'Fundador de Repara Hogar';
const textoFundadorSubtitulo = 'Un pago único. Tuyo para siempre.';
const textoFundadorBeneficioPdf = 'Exporta el dossier PDF completo de tu vivienda';
const textoFundadorBeneficioPdfDetalle =
    'El resumen en pantalla y «Compartir resumen» siguen siendo gratis.';
const textoFundadorBeneficioViviendas = 'Más de una vivienda';
const textoFundadorBeneficioViviendasDetalle =
    'La casa de la playa, la del pueblo o el piso que alquilas.';
const textoFundadorBeneficioIA = 'IA sin límite diario';
const textoFundadorBeneficioIADetalle =
    'Escanea facturas y garantías y pide sugerencias sin tope.';
const textoFundadorPrecioFijo = 'Precio fijo para siempre.';
const textoFundadorCasilla =
    'Quiero que Fundador se active al momento y acepto que, al ser '
    'contenido digital que se entrega de inmediato, pierdo el derecho de '
    'desistimiento de 14 días.';
const textoFundadorErrorCasilla = 'Marca la casilla para continuar.';
const textoFundadorLegal =
    'Compra única, no es una suscripción: no se renueva ni se vuelve a '
    'cobrar. El pago lo gestiona Google Play.';
const textoFundadorRestaurar = 'Restaurar compra';
const textoFundadorSoloAndroid = 'Disponible en Android';
const textoFundadorSoloAndroidDetalle =
    'Por ahora Fundador solo se puede comprar desde la app de Android. Si ya '
    'lo compraste allí con esta cuenta, aquí también lo tienes.';
const textoFundadorYaEres =
    'Ya eres Fundador. Gracias por apoyar Repara desde el principio.';
const textoFundadorCargandoPrecio = 'Cargando precio…';
const textoFundadorProductoNoDisponible =
    'Fundador no está disponible ahora mismo en Google Play. Inténtalo más tarde.';

String textoFundadorPlazas(PlazasFundador p) =>
    'Solo ${p.total} plazas · quedan ${p.quedan}';

String textoFundadorComprar(String precio) => 'Comprar por $precio';

String? _fraseOrigen(OrigenFundador? origen) => switch (origen) {
  OrigenFundador.dossierPdf => 'El dossier PDF completo es para Fundadores.',
  OrigenFundador.segundaVivienda =>
    'Para tener más de una vivienda, hazte Fundador.',
  OrigenFundador.limiteIA =>
    'Has llegado al límite diario de IA. Con Fundador no hay límite.',
  OrigenFundador.ajustes || null => null,
};

/// Abre «Hazte Fundador» encima de la ruta actual.
Future<void> abrirHazteFundador(BuildContext context, {OrigenFundador? origen}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => HazteFundadorScreen(origen: origen)),
  );
}

class HazteFundadorScreen extends StatefulWidget {
  const HazteFundadorScreen({
    this.origen,
    this.compra,
    this.esFundador,
    this.plazas,
    this.seVende,
    super.key,
  });

  final OrigenFundador? origen;

  /// Inyectables para tests; por defecto, Google Play y Firestore reales.
  final CompraFundador? compra;
  final Stream<bool>? esFundador;
  final Stream<PlazasFundador>? plazas;
  final bool? seVende;

  @override
  State<HazteFundadorScreen> createState() => _HazteFundadorScreenState();
}

class _HazteFundadorScreenState extends State<HazteFundadorScreen> {
  late final CompraFundador _compra =
      widget.compra ?? CompraFundador.instancia;
  late final Stream<bool> _esFundador =
      widget.esFundador ?? FundadorService.streamEsFundador();
  late final Stream<PlazasFundador> _plazas =
      widget.plazas ?? FundadorService.streamPlazas();
  late final bool _seVende = widget.seVende ?? fundadorSeVendeAqui;

  bool _aceptado = false;
  bool _errorCasilla = false;

  @override
  void initState() {
    super.initState();
    // La instancia es compartida: no arrastrar el aviso de la vez anterior.
    _compra.limpiarMensaje();
    _compra.addListener(_alCambiarCompra);
    if (_seVende) unawaited(_compra.iniciar());
  }

  @override
  void dispose() {
    _compra.removeListener(_alCambiarCompra);
    super.dispose();
  }

  void _alCambiarCompra() {
    if (mounted) setState(() {});
  }

  Future<void> _comprar() async {
    if (!_aceptado) {
      setState(() => _errorCasilla = true);
      return;
    }
    await _compra.comprar();
  }

  @override
  Widget build(BuildContext context) {
    final frase = _fraseOrigen(widget.origen);
    return Scaffold(
      appBar: AppBar(title: const Text('Hazte Fundador')),
      body: StreamBuilder<bool>(
        stream: _esFundador,
        builder: (context, snapFundador) {
          final yaEs = snapFundador.data ?? false;
          return StreamBuilder<PlazasFundador>(
            stream: _plazas,
            builder: (context, snapPlazas) {
              final plazas = snapPlazas.data;
              return ListView(
                padding: const EdgeInsets.fromLTRB(
                  ReparaSpace.s5,
                  ReparaSpace.s4,
                  ReparaSpace.s5,
                  ReparaSpace.s8,
                ),
                children: [
                  _cabecera(context),
                  if (frase != null) ...[
                    const SizedBox(height: ReparaSpace.s4),
                    Text(
                      frase,
                      key: const Key('fundadorFraseOrigen'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                  const SizedBox(height: ReparaSpace.s5),
                  _beneficio(
                    context,
                    Icons.picture_as_pdf_outlined,
                    textoFundadorBeneficioPdf,
                    textoFundadorBeneficioPdfDetalle,
                  ),
                  _beneficio(
                    context,
                    Icons.add_home_outlined,
                    textoFundadorBeneficioViviendas,
                    textoFundadorBeneficioViviendasDetalle,
                  ),
                  _beneficio(
                    context,
                    Icons.auto_awesome_outlined,
                    textoFundadorBeneficioIA,
                    textoFundadorBeneficioIADetalle,
                  ),
                  const SizedBox(height: ReparaSpace.s2),
                  Text(
                    textoFundadorPrecioFijo,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (plazas != null) ...[
                    const SizedBox(height: ReparaSpace.s2),
                    Text(
                      plazas.agotadas
                          ? textoFundadorAgotado
                          : textoFundadorPlazas(plazas),
                      key: const Key('fundadorPlazas'),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: context.colors.brand,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: ReparaSpace.s5),
                  ..._zonaCompra(context, yaEs: yaEs, plazas: plazas),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _cabecera(BuildContext context) => Row(
    children: [
      Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: context.colors.brandTint,
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.workspace_premium_outlined,
          color: context.colors.brandStrong,
          size: 28,
        ),
      ),
      const SizedBox(width: ReparaSpace.s3),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              textoFundadorTitulo,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 2),
            Text(
              textoFundadorSubtitulo,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: context.colors.inkMuted),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _beneficio(
    BuildContext context,
    IconData icono,
    String titulo,
    String detalle,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: ReparaSpace.s4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icono, color: context.colors.brand, size: 22),
        const SizedBox(width: ReparaSpace.s3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titulo,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                detalle,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: context.colors.inkMuted),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  List<Widget> _zonaCompra(
    BuildContext context, {
    required bool yaEs,
    required PlazasFundador? plazas,
  }) {
    final mensaje = _compra.mensaje;
    final aviso = mensaje == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: ReparaSpace.s4),
            child: Text(
              mensaje,
              key: const Key('fundadorMensaje'),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: _compra.estado == EstadoFundador.exito
                    ? context.colors.successText
                    : context.colors.ink,
              ),
            ),
          );

    if (yaEs) {
      return [
        if (aviso != null) aviso,
        Text(
          textoFundadorYaEres,
          key: const Key('fundadorYaEres'),
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: context.colors.successText,
          ),
        ),
      ];
    }

    if (!_seVende) {
      return [
        Text(
          textoFundadorSoloAndroid,
          key: const Key('fundadorSoloAndroid'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: ReparaSpace.s1),
        Text(
          textoFundadorSoloAndroidDetalle,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ];
    }

    final producto = _compra.producto;
    final agotadas = plazas?.agotadas ?? false;
    final ocupada = _compra.ocupada;
    final Widget botonComprar;
    if (_compra.tiendaDisponible == false) {
      botonComprar = const Text(textoFundadorTiendaNoDisponible);
    } else if (_compra.tiendaDisponible == true && producto == null) {
      botonComprar = const Text(textoFundadorProductoNoDisponible);
    } else {
      botonComprar = SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: const Key('fundadorComprar'),
          onPressed: producto == null || agotadas || ocupada ? null : _comprar,
          child: ocupada
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(
                  producto == null
                      ? textoFundadorCargandoPrecio
                      : textoFundadorComprar(producto.precio),
                ),
        ),
      );
    }

    return [
      if (aviso != null) aviso,
      if (!agotadas) ...[
        _casilla(context),
        if (_errorCasilla && !_aceptado)
          Padding(
            padding: const EdgeInsets.only(left: 48, bottom: ReparaSpace.s2),
            child: Text(
              textoFundadorErrorCasilla,
              key: const Key('fundadorErrorCasilla'),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: context.colors.errorText),
            ),
          ),
        const SizedBox(height: ReparaSpace.s2),
        botonComprar,
      ],
      const SizedBox(height: ReparaSpace.s2),
      Center(
        child: TextButton(
          key: const Key('fundadorRestaurar'),
          onPressed: ocupada ? null : _compra.restaurar,
          child: const Text(textoFundadorRestaurar),
        ),
      ),
      const SizedBox(height: ReparaSpace.s3),
      Text(textoFundadorLegal, style: Theme.of(context).textTheme.bodySmall),
      Wrap(
        children: [
          TextButton(
            onPressed: () =>
                DocumentoLegalScreen.abrir(context, DocumentoLegal.terminos),
            child: const Text('Términos de uso'),
          ),
          TextButton(
            onPressed: () =>
                DocumentoLegalScreen.abrir(context, DocumentoLegal.privacidad),
            child: const Text('Política de privacidad'),
          ),
        ],
      ),
    ];
  }

  Widget _casilla(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Checkbox(
        key: const Key('fundadorCasilla'),
        value: _aceptado,
        onChanged: (v) => setState(() {
          _aceptado = v ?? false;
          if (_aceptado) _errorCasilla = false;
        }),
      ),
      Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() {
            _aceptado = !_aceptado;
            if (_aceptado) _errorCasilla = false;
          }),
          child: Padding(
            padding: const EdgeInsets.only(top: ReparaSpace.s3),
            child: Text(
              textoFundadorCasilla,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ),
      ),
    ],
  );
}

/// Límite diario de IA en Hogar: el aviso de siempre con la acción «Hazte
/// Fundador» (IA sin límite). Se llama una vez desde main.dart; Pro nunca lo
/// configura (ver repara_ui/limite_ia.dart).
void configurarOfertaFundadorLimiteIA() {
  LimiteIA.alAlcanzar = (context, mensaje) {
    // El navegador se captura ya: al pulsar la acción, la pantalla que
    // mostró el aviso puede haberse cerrado.
    final navigator = Navigator.of(context, rootNavigator: true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(mensaje),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: 'Hazte Fundador',
          onPressed: () => navigator.push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  const HazteFundadorScreen(origen: OrigenFundador.limiteIA),
            ),
          ),
        ),
      ),
    );
  };
}
