// lib/push_pendiente.dart
//
// Destino de una notificación push tocada que todavía no se puede abrir
// (QA 2026-12-21, M-2). Con la app cerrada, `getInitialMessage()` se
// resolvía en main() antes de runApp: no había Navigator, el destino se
// descartaba en silencio y la app se abría en Inicio. Ahora main() solo
// GUARDA los datos de la push aquí, y el shell de cada app (CasaShellScreen
// en Hogar, ReparaProShellScreen en Pro) -- que solo existe con sesión
// iniciada, términos aceptados y casa/perfil cargados -- la abre tras su
// primer frame. Si el shell ya está montado (app en segundo plano), se abre
// en el siguiente frame igual.
//
// Sin dependencias de Firebase ni de Flutter: guarda `Map<String, dynamic>`
// (lo que trae `RemoteMessage.data`) para poder probarlo sin plugins.

/// Una sola push pendiente a la vez (la última tocada gana) y una sola
/// escucha activa (el shell montado). [consumir] la vacía, así que nunca se
/// navega dos veces al mismo destino.
class PushPendiente {
  PushPendiente._();

  static Map<String, dynamic>? _datos;
  static String? _ultimoIdGuardado;
  static void Function()? _oyente;

  /// Guarda el destino de una push tocada y avisa al shell si está montado.
  /// [id] (`RemoteMessage.messageId`) evita abrir dos veces el mismo
  /// mensaje si llega a la vez por `getInitialMessage` y `onMessageOpenedApp`.
  static void guardar(Map<String, dynamic> datos, {String? id}) {
    if (id != null && id == _ultimoIdGuardado) return;
    _ultimoIdGuardado = id;
    _datos = Map<String, dynamic>.of(datos);
    _oyente?.call();
  }

  /// Devuelve el destino pendiente (si lo hay) y lo borra.
  static Map<String, dynamic>? consumir() {
    final datos = _datos;
    _datos = null;
    return datos;
  }

  static bool get hayPendiente => _datos != null;

  /// El shell se registra al montarse; si ya había una push esperando, se
  /// le avisa en el acto.
  static void escuchar(void Function() oyente) {
    _oyente = oyente;
    if (_datos != null) oyente();
  }

  /// Solo quita la escucha si sigue siendo la de quien la registró (un
  /// shell nuevo puede haberse montado antes de que el viejo se desmonte).
  static void dejarDeEscuchar(void Function() oyente) {
    // `==` y no `identical`: dos tear-offs del mismo método del mismo
    // objeto son iguales, pero no tienen por qué ser idénticos.
    if (_oyente == oyente) _oyente = null;
  }

  /// Solo para tests.
  static void debugReiniciar() {
    _datos = null;
    _ultimoIdGuardado = null;
    _oyente = null;
  }
}
