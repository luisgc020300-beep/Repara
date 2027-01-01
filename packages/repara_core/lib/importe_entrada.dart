// packages/repara_core/lib/importe_entrada.dart
//
// Lectura ÚNICA de los importes (y números) que ESCRIBE el usuario en Hogar
// y Pro. Pareja de `importe_formato.dart`, que es la de enseñarlos.
//
// Auditoría QA 2027-01-01 (B-03): cada campo parseaba a su manera con
// `double.tryParse(texto.replaceAll(',', '.'))`, así que «1.200» se guardaba
// como 1,20 € y «1.200,50» se perdía (o borraba el valor anterior) sin
// avisar. Regla de ahora, en formato español:
//
// - «1.200» = 1200; «1.200.000» = 1200000 (punto + tres cifras = miles).
// - «1.200,50» = 1200,5; «1200,5» = 1200,5 (la coma es el decimal).
// - «1200.5» / «12.50» = decimal solo si está claro (una única marca con
//   1–2 cifras detrás, o «0.xxx»).
// - Espacios y «€» se ignoran. Vacío → null, sin error.
// - Lo que no se entiende → mensaje de error, NUNCA un valor cambiado en
//   silencio.
//
// Dart puro: lo pueden usar pantallas, servicios y tests.

import 'importe_formato.dart';

/// Mensaje cuando el texto no se entiende como importe.
const String kErrorImporteNoSeEntiende =
    'No se entiende el importe. Escríbelo así: 1.200,50';

/// Mensaje cuando el texto no se entiende como número (cantidad, IVA...).
const String kErrorNumeroNoSeEntiende =
    'No se entiende el número. Escríbelo así: 2 o 2,5';

/// Mensaje cuando se escribe un negativo donde no cabe.
const String kErrorImporteNegativo = 'No puede ser negativo';

/// Resultado de leer lo que ha escrito el usuario.
class LecturaImporte {
  const LecturaImporte._(this.valor, this.error);

  /// El número leído; null si está vacío o si hay [error].
  final double? valor;

  /// Por qué no se ha podido leer; null si está bien (o vacío).
  final String? error;

  /// El campo está vacío (ni valor ni error).
  bool get vacio => valor == null && error == null;

  bool get valido => valor != null;
}

final RegExp _soloDigitos = RegExp(r'^\d+$');
final RegExp _conMilesPunto = RegExp(r'^\d{1,3}(\.\d{3})+$');

/// Lee un número escrito en formato español (ver cabecera).
///
/// [maxDecimales]: 2 para dinero; más para cantidades o porcentajes.
/// [mensajeError]: el texto de error si no se entiende.
LecturaImporte leerNumeroEs(
  String? texto, {
  bool permitirNegativo = false,
  int maxDecimales = 2,
  String mensajeError = kErrorImporteNoSeEntiende,
}) {
  var limpio = (texto ?? '')
      .replaceAll('€', '')
      .replaceAll(RegExp(r'[\s\u00A0\u202F]'), '');
  if (limpio.isEmpty) return const LecturaImporte._(null, null);

  var negativo = false;
  if (limpio.startsWith('-') || limpio.startsWith('+')) {
    negativo = limpio.startsWith('-');
    limpio = limpio.substring(1);
  }
  LecturaImporte error([String? m]) => LecturaImporte._(null, m ?? mensajeError);
  if (limpio.isEmpty || !RegExp(r'^[\d.,]+$').hasMatch(limpio)) {
    return error();
  }

  String entero;
  String decimal = '';
  final comas = ','.allMatches(limpio).length;
  if (comas > 1) return error();
  if (comas == 1) {
    final i = limpio.indexOf(',');
    entero = limpio.substring(0, i);
    decimal = limpio.substring(i + 1);
    if (!_soloDigitos.hasMatch(decimal)) return error();
    if (entero.isEmpty) {
      entero = '0';
    } else if (entero.contains('.')) {
      if (!_conMilesPunto.hasMatch(entero)) return error();
      entero = entero.replaceAll('.', '');
    } else if (!_soloDigitos.hasMatch(entero)) {
      return error();
    }
  } else if (limpio.contains('.')) {
    final puntos = '.'.allMatches(limpio).length;
    final i = limpio.indexOf('.');
    final antes = limpio.substring(0, i);
    final despues = limpio.substring(i + 1);
    if (_conMilesPunto.hasMatch(limpio) && antes != '0') {
      // «1.200», «1.200.000»: miles.
      entero = limpio.replaceAll('.', '');
    } else if (puntos == 1 &&
        _soloDigitos.hasMatch(despues) &&
        (antes.isEmpty || _soloDigitos.hasMatch(antes)) &&
        (despues.length <= 2 || antes == '0' || antes.isEmpty)) {
      // «1200.5», «12.50», «0.125»: decimal claro.
      entero = antes.isEmpty ? '0' : antes;
      decimal = despues;
    } else {
      return error();
    }
  } else {
    entero = limpio;
  }

  if (decimal.length > maxDecimales) {
    return error(
      maxDecimales == 2
          ? 'Como mucho dos decimales (los céntimos)'
          : mensajeError,
    );
  }
  final valor = double.tryParse(decimal.isEmpty ? entero : '$entero.$decimal');
  if (valor == null || !valor.isFinite) return error();
  if (negativo && valor != 0 && !permitirNegativo) {
    return error(kErrorImporteNegativo);
  }
  return LecturaImporte._(negativo && valor != 0 ? -valor : valor, null);
}

/// Importe en euros escrito por el usuario. Ver [leerNumeroEs].
LecturaImporte leerImporte(String? texto, {bool permitirNegativo = false}) =>
    leerNumeroEs(texto, permitirNegativo: permitirNegativo);

/// Atajo: el importe o null (vacío o no se entiende). Úsalo solo donde ya
/// se ha validado el campo con [validarImporte].
double? importeDe(String? texto, {bool permitirNegativo = false}) =>
    leerImporte(texto, permitirNegativo: permitirNegativo).valor;

/// Validador para `TextFormField`: null si vale (o si está vacío y no es
/// [obligatorio]).
String? validarImporte(
  String? texto, {
  bool obligatorio = false,
  bool permitirNegativo = false,
  String mensajeVacio = 'Escribe el importe',
}) {
  final l = leerImporte(texto, permitirNegativo: permitirNegativo);
  if (l.vacio) return obligatorio ? mensajeVacio : null;
  return l.error;
}

/// Porcentaje («21», «10 %», «10,5%»). El «%» se ignora.
LecturaImporte leerPorcentaje(String? texto) => leerNumeroEs(
  (texto ?? '').replaceAll('%', ''),
  maxDecimales: 2,
  mensajeError: 'No se entiende el porcentaje. Escríbelo así: 21 o 10',
);

/// Cantidad de una línea («2», «1,5», «1.000»).
LecturaImporte leerCantidad(String? texto) => leerNumeroEs(
  texto,
  maxDecimales: 3,
  mensajeError: kErrorNumeroNoSeEntiende,
);

/// Texto de confirmación bajo un campo de importe: «Se guardará: 1.200,50 €».
/// null si está vacío o no se entiende (el error lo da el validador).
String? textoSeGuardara(String? texto, {bool permitirNegativo = false}) {
  final v = importeDe(texto, permitirNegativo: permitirNegativo);
  return v == null ? null : 'Se guardará: ${formatoEuros(v)}';
}

/// Importe para rellenar un campo de edición: «1200,5» → «1200,50»,
/// «1200» → «1200». Sin miles y con coma, para que se vuelva a leer igual.
String importeParaEditar(num v) {
  if (v == v.roundToDouble()) return v.round().toString();
  return v.toStringAsFixed(2).replaceAll('.', ',');
}
