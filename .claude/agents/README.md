# Agentes de Repara

Subagentes de Claude Code que se cargan al abrir este repo (también desde
Claude en el móvil cuando trabaja sobre el repo). Pocos y útiles a propósito:
cada agente extra añade contexto y gasto.

| Agente | Para qué |
| --- | --- |
| `repara-firebase-auditor` | Propio de Repara: reglas de Storage/Firestore, claims, subidas y mensajes de error. Antes de cada prueba con testers. |
| `flutter-reviewer` | Revisión general de código Flutter/Dart. |
| `silent-failure-hunter` | Busca errores tragados en silencio (catch vacíos, fallos que el usuario no ve). |

`flutter-reviewer` y `silent-failure-hunter` vienen de ECC
(https://github.com/affaan-m/ECC), licencia MIT, Copyright (c) 2026 Affaan
Mustafa.
