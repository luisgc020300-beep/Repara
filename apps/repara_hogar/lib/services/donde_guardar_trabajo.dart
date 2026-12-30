// lib/services/donde_guardar_trabajo.dart
//
// «¿Dónde lo guardo?» (CEO, 2026-12-30): al recibir un trabajo con el código
// de un profesional, la app propone ya la respuesta para que casi siempre
// baste un toque. Todo local y determinista, sin IA: se buscan las palabras
// del título (y de la descripción) en los nombres de los elementos que ya
// tiene la casa; si ninguno encaja, se propone crear uno con la palabra del
// objeto («fregadero» → «Fregadero») en la habitación que le corresponde
// según un pequeño diccionario, si esa habitación existe. Es solo una
// propuesta: el propietario confirma o elige otra cosa.
import '../models/elemento.dart';
import '../models/habitacion.dart';
import '../screens/elemento_para_solicitud.dart' show sugerirNombreElemento;

/// Minúsculas, sin tildes ni diéresis, y todo lo que no sea letra o número
/// convertido en espacio.
String normalizarParaComparar(String texto) {
  const conTilde = 'áàäâéèëêíìïîóòöôúùüûñç';
  const sinTilde = 'aaaaeeeeiiiioooouuuunc';
  final buffer = StringBuffer();
  for (final rune in texto.toLowerCase().runes) {
    final c = String.fromCharCode(rune);
    final i = conTilde.indexOf(c);
    if (i >= 0) {
      buffer.write(sinTilde[i]);
    } else if (RegExp(r'[a-z0-9]').hasMatch(c)) {
      buffer.write(c);
    } else {
      buffer.write(' ');
    }
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

// Palabras que no identifican un objeto: artículos, preposiciones y las
// acciones típicas de un trabajo («reparación», «cambio»...).
const _vacias = {
  'el', 'la', 'los', 'las', 'un', 'una', 'unos', 'unas', 'de', 'del', 'al',
  'en', 'con', 'sin', 'por', 'para', 'y', 'o', 'a', 'mi', 'su', 'que',
  'reparacion', 'reparar', 'arreglo', 'arreglar', 'revision', 'revisar',
  'instalacion', 'instalar', 'mantenimiento', 'cambio', 'cambiar',
  'sustitucion', 'sustituir', 'averia', 'limpieza', 'limpiar', 'montaje',
  'montar', 'poner', 'nuevo', 'nueva', 'nuevos', 'nuevas', 'trabajo',
  'presupuesto', 'fuga', 'rotura', 'roto', 'rota', 'casa', 'piso',
};

/// Singular aproximado para comparar («grifos» = «grifo», «radiadores» =
/// «radiador»). No pretende ser gramática: basta con que los dos lados se
/// reduzcan igual.
String _raiz(String palabra) {
  if (palabra.length > 5 && palabra.endsWith('es')) {
    return palabra.substring(0, palabra.length - 2);
  }
  if (palabra.length > 3 && palabra.endsWith('s')) {
    return palabra.substring(0, palabra.length - 1);
  }
  return palabra;
}

/// Palabras que pueden identificar un objeto, ya normalizadas y en
/// singular aproximado.
Set<String> palabrasSignificativas(String texto) => {
  for (final p in normalizarParaComparar(texto).split(' '))
    if (p.length >= 3 && !_vacias.contains(p)) _raiz(p),
};

/// Objetos frecuentes: cómo se llama el elemento y en qué habitaciones suele
/// estar (en orden de preferencia; se comparan con el nombre normalizado de
/// las habitaciones de la casa).
const Map<String, ({String nombre, List<String> habitaciones})>
_objetosConocidos = {
  'fregadero': (nombre: 'Fregadero', habitaciones: ['cocina']),
  'horno': (nombre: 'Horno', habitaciones: ['cocina']),
  'vitroceramica': (nombre: 'Vitrocerámica', habitaciones: ['cocina']),
  'vitro': (nombre: 'Vitrocerámica', habitaciones: ['cocina']),
  'campana': (nombre: 'Campana', habitaciones: ['cocina']),
  'lavavajilla': (nombre: 'Lavavajillas', habitaciones: ['cocina']),
  'frigorifico': (nombre: 'Frigorífico', habitaciones: ['cocina']),
  'nevera': (nombre: 'Nevera', habitaciones: ['cocina']),
  'ducha': (nombre: 'Ducha', habitaciones: ['bano', 'aseo']),
  'banera': (nombre: 'Bañera', habitaciones: ['bano', 'aseo']),
  'inodoro': (nombre: 'Inodoro', habitaciones: ['bano', 'aseo']),
  'cisterna': (nombre: 'Cisterna', habitaciones: ['bano', 'aseo']),
  'lavabo': (nombre: 'Lavabo', habitaciones: ['bano', 'aseo']),
  'mampara': (nombre: 'Mampara', habitaciones: ['bano', 'aseo']),
  'lavadora': (
    nombre: 'Lavadora',
    habitaciones: ['lavadero', 'cocina', 'bano'],
  ),
  'secadora': (
    nombre: 'Secadora',
    habitaciones: ['lavadero', 'cocina', 'bano'],
  ),
  'termo': (nombre: 'Termo', habitaciones: ['bano', 'cocina', 'lavadero']),
  'caldera': (nombre: 'Caldera', habitaciones: ['cocina', 'lavadero']),
  'tele': (nombre: 'Tele', habitaciones: ['salon', 'comedor']),
  'television': (nombre: 'Televisión', habitaciones: ['salon', 'comedor']),
  'televisor': (nombre: 'Televisor', habitaciones: ['salon', 'comedor']),
  'sofa': (nombre: 'Sofá', habitaciones: ['salon', 'comedor']),
  'toldo': (nombre: 'Toldo', habitaciones: ['terraza', 'balcon', 'patio']),
  'pergola': (nombre: 'Pérgola', habitaciones: ['terraza', 'jardin', 'patio']),
  'riego': (nombre: 'Riego', habitaciones: ['jardin', 'patio']),
  'piscina': (nombre: 'Piscina', habitaciones: ['jardin', 'patio']),
};

({String nombre, List<String> habitaciones})? _objetoEn(String texto) {
  final palabras = normalizarParaComparar(texto).split(' ');
  for (final p in palabras) {
    final o = _objetosConocidos[p] ?? _objetosConocidos[_raiz(p)];
    if (o != null) return o;
  }
  return null;
}

/// El elemento de la casa que mejor encaja con el trabajo, o null si
/// ninguno comparte una palabra significativa. Las palabras del título
/// pesan el doble que las de la descripción; a igualdad, gana el primero
/// de la lista (streamElementos los da del más reciente al más antiguo).
Elemento? elementoQueEncaja(
  String titulo,
  String? descripcion,
  List<Elemento> elementos,
) {
  final delTitulo = palabrasSignificativas(titulo);
  final deLaDescripcion = palabrasSignificativas(descripcion ?? '');
  Elemento? mejor;
  var mejorPuntos = 0;
  for (final e in elementos) {
    var puntos = 0;
    for (final p in palabrasSignificativas(e.nombre)) {
      if (delTitulo.contains(p)) puntos += 2;
      if (deLaDescripcion.contains(p)) puntos += 1;
    }
    if (puntos > mejorPuntos) {
      mejor = e;
      mejorPuntos = puntos;
    }
  }
  return mejor;
}

/// La habitación de la casa donde suele estar el objeto del trabajo
/// («fregadero» → «Cocina»), solo si existe una con ese nombre.
Habitacion? habitacionProbable(
  String titulo,
  String? descripcion,
  List<Habitacion> habitaciones,
) {
  final objeto = _objetoEn(titulo) ?? _objetoEn(descripcion ?? '');
  if (objeto == null) return null;
  for (final clave in objeto.habitaciones) {
    for (final h in habitaciones) {
      final nombre = normalizarParaComparar(h.nombre).split(' ');
      if (nombre.contains(clave) || nombre.map(_raiz).contains(clave)) {
        return h;
      }
    }
  }
  return null;
}

/// Nombre propuesto para el elemento nuevo: el objeto reconocido
/// («Reparación fuga del fregadero» → «Fregadero») o, si no hay ninguno,
/// el título sin la acción del principio (ver [sugerirNombreElemento]).
String nombreElementoPropuesto(String titulo, String? descripcion) {
  final objeto = _objetoEn(titulo) ?? _objetoEn(descripcion ?? '');
  return objeto?.nombre ?? sugerirNombreElemento(titulo);
}

/// La respuesta ya propuesta a «¿Dónde lo guardo?».
sealed class PropuestaDondeGuardar {
  const PropuestaDondeGuardar();
}

/// Guardar el trabajo en un elemento que ya existe.
class PropuestaElementoExistente extends PropuestaDondeGuardar {
  const PropuestaElementoExistente(this.elemento, this.habitacion);

  final Elemento elemento;

  /// Su habitación, o null si está en «Sin habitación».
  final Habitacion? habitacion;
}

/// Crear un elemento nuevo (nombre editable) en [habitacion], que es solo
/// la sugerencia inicial del selector (null = ninguna adivinada).
class PropuestaElementoNuevo extends PropuestaDondeGuardar {
  const PropuestaElementoNuevo(this.nombre, this.habitacion);

  final String nombre;
  final Habitacion? habitacion;
}

PropuestaDondeGuardar proponerDondeGuardar({
  required String titulo,
  String? descripcion,
  required List<Elemento> elementos,
  required List<Habitacion> habitaciones,
}) {
  final existente = elementoQueEncaja(titulo, descripcion, elementos);
  if (existente != null) {
    final habitacion = habitaciones
        .where((h) => h.id == existente.habitacionId)
        .firstOrNull;
    return PropuestaElementoExistente(existente, habitacion);
  }
  return PropuestaElementoNuevo(
    nombreElementoPropuesto(titulo, descripcion),
    habitacionProbable(titulo, descripcion, habitaciones),
  );
}
