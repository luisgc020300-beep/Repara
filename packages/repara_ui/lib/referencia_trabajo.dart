// packages/repara_ui/lib/referencia_trabajo.dart
//
// Referencia corta de un trabajo, la misma en Hogar y en Pro (diseño
// Pro/Hogar homogéneo, CEO 2026-12-22): «T-» + los 4 últimos caracteres del
// id del registro, en mayúsculas -- mismo recurso que el número de recibo
// de un pago. Sale del id que ya existe: no toca datos ni servidor.
//
// No es correlativa (T-001, T-002…): eso necesitaría un contador en una
// Cloud Function y queda fuera de esta tanda (decisión del CEO del
// 2026-12-22).

/// «T-7K3F» para el registro cuyo id termina en «7k3f».
String referenciaTrabajo(String registroId) {
  final id = registroId.trim();
  if (id.isEmpty) return 'T-';
  final fin = id.length <= 4 ? id : id.substring(id.length - 4);
  return 'T-${fin.toUpperCase()}';
}
