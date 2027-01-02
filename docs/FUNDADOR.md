# Fundador de Repara Hogar

Compra única (19 €) con Google Play Billing, solo en **Repara Hogar para
Android**, 20 plazas. Incluye para siempre: dossier PDF completo, más de una
vivienda e IA sin límite diario. Decidido por el CEO el 2026-12-01 (modelo de
cobro) y arrancado el 2027-01-02.

## Piezas

| Pieza | Dónde |
|---|---|
| Pantalla «Hazte Fundador» | `apps/repara_hogar/lib/screens/hazte_fundador_screen.dart` |
| Compra con Play (paquete `in_app_purchase`) | `apps/repara_hogar/lib/services/compra_fundador.dart` |
| Lectura de la marca y las plazas | `apps/repara_hogar/lib/services/fundador_service.dart` |
| Verificación en el servidor | `functions/fundador.js` (callable `verificarCompraFundador`) |
| Beneficios en el servidor | `functions/index.js`: `verificarYRegistrarUsoIA` (IA) y `createCasa` (viviendas) |
| Reglas | `firestore.rules`: `users/{uid}.fundador`, `config/fundador`, `comprasFundador` |
| Tests | `functions-tests/fundador.test.js`, `firestore-tests/rules.test.js` (bloque «fundador»), `apps/repara_hogar/test/screens/hazte_fundador_screen_test.dart` |

Datos:

- `config/fundador` = `{plazasTotales: 20, vendidas: N}`. Si no existe, el
  servidor asume 20 y lo crea con la primera venta. Para cambiar las plazas,
  editar `plazasTotales` en la consola.
- `users/{uid}.fundador` = `{desde, purchaseTokenHash, orderId}`. Solo lo
  escribe el servidor.
- `comprasFundador/{sha256(purchaseToken)}` = `{uid, productId, orderId,
  prueba, creadaEn}`. Un token vale para una sola cuenta. Al borrar la
  cuenta se conserva (obligación fiscal) con `uid: null`; si la persona
  vuelve con otra cuenta y pulsa «Restaurar compra», se le reasigna sin
  gastar otra plaza.

Entradas a la pantalla (solo estas 4): «Generar dossier PDF» en el
expediente, «Crear otra casa» / «Añadir vivienda» con una vivienda propia
ya creada, el aviso de límite diario de IA y la fila «Fundador» de Ajustes.

## Plazas agotadas y reembolsos

- Antes de abrir Google Play la app vuelve a leer `config/fundador`: sin
  plazas no deja comprar.
- Si se agotan justo mientras alguien paga, el servidor responde `agotado`
  y **no confirma (acknowledge) la compra**. Google Play reembolsa
  automáticamente las compras no confirmadas a los 3 días. La app se lo
  explica al usuario. Lo mismo si una cuenta que ya es Fundador compra otra
  vez (`yaFundador`).
- Las compras de prueba de las cuentas de licencia (purchaseType 0) **no
  gastan plaza** en producción.
- Pendiente (no hecho): reembolsos manuales o contracargos posteriores no
  quitan la marca. Con 20 plazas se revisa a mano en Play Console; si hace
  falta, Voided Purchases API más adelante.

## Lo que tiene que hacer el CEO (una vez)

1. **Play Console > Repara Hogar > Monetizar > Productos > Productos
   integrados en la aplicación**: crear el producto con ID exacto
   `fundador_hogar`, nombre «Fundador de Repara Hogar», precio 19 € (IVA
   incluido; Play calcula el resto de países), y **activarlo**. Requiere el
   perfil de pagos de Play configurado y haber subido un AAB con la
   dependencia de Billing (esta rama) a cualquier pista.
2. **Google Cloud (proyecto `repara-hogar-app`) > APIs y servicios**:
   habilitar **Google Play Android Developer API**.
3. **Cuenta de servicio de Functions**: las Functions de 2.ª generación usan
   la cuenta de Compute por defecto,
   `<número-de-proyecto>-compute@developer.gserviceaccount.com` (se ve en
   Google Cloud > IAM). En **Play Console > Usuarios y permisos > Invitar
   usuarios** añadir ese correo con acceso a la app Repara Hogar y los
   permisos «Ver información financiera» y «Gestionar pedidos y
   suscripciones». Los permisos pueden tardar hasta 24-36 h en propagarse.
4. **Play Console > Configuración > Pruebas de licencias**: añadir los
   Gmail de prueba (el del CEO incluido). Con ellos se compra sin cobro real
   y no se gasta plaza.
5. Desplegar reglas y functions (con su OK, por el workflow «Firebase ops»).
6. Antes de vender: actualizar la **Política de privacidad** (hoy dice «Repara
   no tiene compras dentro de la app»).

## Probar

- Emulador: un `purchaseToken` que empieza por `test-` se acepta sin llamar
  a Google **solo** en el emulador (`FUNCTIONS_EMULATOR=true`). En
  producción un token así va a Google y se rechaza.
- Real: instalar Hogar desde la pista de prueba de Play (no sideload: Play
  Billing no funciona con APKs instalados a mano) con una cuenta de
  licencia, comprar, y comprobar en Firestore `users/{uid}.fundador`.
