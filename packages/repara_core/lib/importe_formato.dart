// packages/repara_core/lib/importe_formato.dart
//
// Formato único de los números que se ENSEÑAN al usuario en Hogar y Pro
// (pantallas, textos para compartir y PDF): formato español siempre --
// punto para los miles y coma para los decimales, «1.234,56 €» (prueba del
// padre del CEO, diciembre 2026: unos sitios salían «1234.56 €», otros
// «1235 €» y otros «1.234,56»).
//
// Importes: SIEMPRE dos decimales (regla del CEO de noviembre 2026, ver
// `ReparaImporteX.euros` en design_tokens.dart, que ahora delega aquí), para
// que pagos, presupuestos y facturas se lean igual y nunca se redondee un
// importe que sí tiene céntimos.
//
// Dart puro, sin intl ni Flutter: lo pueden usar pantallas, PDF y tests.
// Solo para visualizar: los campos de edición siguen con su formato de
// entrada (sin miles), que es lo que luego se vuelve a parsear.

/// Cifra en euros sin el símbolo: «1.234,56», «-45,20», «0,00». Para los
/// sitios que ponen el «€» a su manera (entre paréntesis, con «+», etc.).
String cifraEuros(num v) {
  if (!v.isFinite) return v.toString();
  final centimos = _aCentimos(v);
  final negativo = centimos < 0;
  final absoluto = centimos.abs();
  final decimales = (absoluto % 100).toString().padLeft(2, '0');
  return '${negativo ? '-' : ''}${_conMiles(absoluto ~/ 100)},$decimales';
}

/// Importe listo para enseñar: «1.234,56 €», «1.250,00 €», «0,50 €».
String formatoEuros(num v) => '${cifraEuros(v)} €';

/// Número cualquiera (no importe) en formato español: miles con punto,
/// coma decimal y, como mucho, [decimales] decimales sin ceros de sobra --
/// «1.500», «2,5», «4,8». Para distancias, cantidades, valoraciones...
String numeroEs(num v, {int decimales = 2}) {
  if (!v.isFinite) return v.toString();
  final fijo = v.abs().toStringAsFixed(decimales);
  final partes = fijo.split('.');
  var decimal = partes.length > 1 ? partes[1] : '';
  while (decimal.endsWith('0')) {
    decimal = decimal.substring(0, decimal.length - 1);
  }
  final entero = _conMiles(int.parse(partes[0]));
  final negativo = v < 0 && (int.parse(partes[0]) != 0 || decimal.isNotEmpty);
  return '${negativo ? '-' : ''}$entero${decimal.isEmpty ? '' : ',$decimal'}';
}

String _conMiles(int entero) {
  final texto = entero.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < texto.length; i++) {
    if (i > 0 && (texto.length - i) % 3 == 0) buffer.write('.');
    buffer.write(texto[i]);
  }
  return buffer.toString();
}

/// Redondeo a céntimos «como lo haría una persona» (mitad lejos del cero).
/// `v * 100` arrastra el error binario de la coma flotante
/// (1.005 * 100 = 100.49999999999999), así que antes de redondear se fija el
/// producto a 6 decimales: así 1,005 sale 1,01 y no 1,00.
int _aCentimos(num v) => double.parse((v * 100).toStringAsFixed(6)).round();
