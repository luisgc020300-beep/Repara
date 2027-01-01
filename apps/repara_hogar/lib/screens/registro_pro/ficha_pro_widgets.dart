// apps/repara_hogar/lib/screens/registro_pro/ficha_pro_widgets.dart
//
// Las piezas de la ficha de un trabajo viven ahora en repara_ui
// (ficha_trabajo/ficha_trabajo_widgets.dart), compartidas con Pro (ficha
// común, CEO 2026-12-22). Aquí solo queda la cabecera con lo propio de
// Hogar: la casa y la foto de la vivienda de Inicio.
import 'package:flutter/material.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_ui/ficha_trabajo/ficha_trabajo_widgets.dart';

import '../../models/casa.dart';
import '../home_tab.dart' show fondoCabeceraSegunTema;

export 'package:repara_ui/ficha_trabajo/ficha_trabajo_widgets.dart';

/// Cabecera de la ficha en Hogar: nombre de la vivienda y su foto de Inicio
/// (día/noche según el tema, [fondoCabeceraSegunTema]).
class CabeceraTrabajoPro extends StatelessWidget {
  const CabeceraTrabajoPro({
    required this.casa,
    required this.registro,
    required this.menu,
    this.onElegirPortada,
    this.soloFoto = false,
    super.key,
  });

  final Casa casa;
  final Registro registro;
  final Widget menu;
  final VoidCallback? onElegirPortada;

  /// Pantalla principal nueva (CEO, 2026-12-30): solo la foto, más baja;
  /// título y estado van debajo (BloqueTituloFicha).
  final bool soloFoto;

  static const double alturaExpandida = CabeceraTrabajo.alturaExpandida;

  @override
  Widget build(BuildContext context) => CabeceraTrabajo(
    registro: registro,
    titular: casa.nombre,
    menu: menu,
    fondoAsset: fondoCabeceraSegunTema(context),
    onElegirPortada: onElegirPortada,
    soloFoto: soloFoto,
    altura: soloFoto
        ? CabeceraTrabajo.alturaSoloFoto
        : CabeceraTrabajo.alturaExpandida,
  );
}
