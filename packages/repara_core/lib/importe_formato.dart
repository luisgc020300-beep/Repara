// packages/repara_core/lib/importe_formato.dart
//
// Formato único de los importes en euros que se ENSEÑAN al usuario (pantallas
// de Hogar y Pro, avisos y PDF). Dart puro, sin intl ni Flutter: coma
// decimal, punto de miles y símbolo con espacio delante -- «1.250,50 €».
//
// Regla vigente (CEO, noviembre 2026, ver `ReparaImporteX.euros` en
// design_tokens.dart): SIEMPRE dos decimales -- «1.250,00 €», «0,50 €» --
// para que pagos, presupuestos y facturas se lean igual y nunca se redondee
// un importe que sí tiene céntimos.
//
// Solo para visualizar: los campos de edición siguen con su propio formato de
// entrada (sin miles), que es lo que luego se vuelve a parsear.

/// Cifra en euros sin el símbolo: «1.250,50», «-45,20», «0,00». Para los
/// sitios que ponen el «€» a su manera (entre paréntesis, con «+», etc.).
String cifraEuros(num v) {
  if (!v.isFinite) return v.toString();
  final centimos = _aCentimos(v);
  final negativo = centimos < 0;
  final absoluto = centimos.abs();
  final entero = (absoluto ~/ 100).toString();
  final decimales = (absoluto % 100).toString().padLeft(2, '0');
  final conMiles = StringBuffer();
  for (var i = 0; i < entero.length; i++) {
    if (i > 0 && (entero.length - i) % 3 == 0) conMiles.write('.');
    conMiles.write(entero[i]);
  }
  return '${negativo ? '-' : ''}$conMiles,$decimales';
}

/// Importe listo para enseñar: «1.250,50 €», «1.250,00 €», «0,50 €»,
/// «-45,20 €».
String formatoEuros(num v) => '${cifraEuros(v)} €';

/// Redondeo a céntimos «como lo haría una persona» (mitad hacia arriba, lejos
/// del cero). `v * 100` arrastra el error binario de la coma flotante
/// (1.005 * 100 = 100.49999999999999), así que antes de redondear se fija el
/// producto a 6 decimales: así 1,005 sale 1,01 y no 1,00.
int _aCentimos(num v) =>
    double.parse((v * 100).toStringAsFixed(6)).round();
