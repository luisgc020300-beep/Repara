// packages/repara_core/lib/codigo_invitacion.dart
//
// Limpieza de los códigos que se escriben a mano (código de casa, código de
// invitación a un trabajo en las dos direcciones). Revisión de Pro del
// 2026-12-04: el código llega casi siempre pegado desde WhatsApp, y
// `TextCapitalization.characters` solo pone mayúsculas al teclear, no al
// pegar -- "ab12cd", " AB12CD " o "AB-12 CD" acababan en "Ese código no
// existe" y gastaban un intento del límite diario. Los códigos los generan
// las Cloud Functions solo con letras mayúsculas y números
// (JOIN_CODE_CHARS / CODIGO_INVITACION_CHARS en functions/index.js), así
// que cualquier otro carácter sobra y se puede quitar sin riesgo.

/// Devuelve [bruto] en mayúsculas y sin nada que no sea una letra A-Z o un
/// número (espacios, guiones, puntos, comillas, saltos de línea...).
String normalizarCodigo(String bruto) =>
    bruto.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
