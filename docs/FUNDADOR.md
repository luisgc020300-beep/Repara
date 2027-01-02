# Fundador de Repara Hogar

Compra única (19 €) con Google Play Billing, solo en **Repara Hogar para
Android**, 20 plazas. Incluye, sin más pagos mientras exista Repara Hogar:
dossier PDF completo, más de una vivienda e IA sin el límite diario (uso
razonable, Términos §7). Decidido por el CEO el 2026-12-01 (modelo de cobro)
y arrancado el 2027-01-02. **Garantía de 14 días** (CEO, 2027-01-02) en lugar
de la casilla de renuncia al desistimiento.

## Piezas

| Pieza | Dónde |
|---|---|
| Pantalla «Hazte Fundador» | `apps/repara_hogar/lib/screens/hazte_fundador_screen.dart` |
| Compra con Play (paquete `in_app_purchase`) | `apps/repara_hogar/lib/services/compra_fundador.dart` |
| Lectura de la marca y las plazas | `apps/repara_hogar/lib/services/fundador_service.dart` |
| Verificación en el servidor | `functions/fundador.js` (callable `verificarCompraFundador`) |
| Reembolsos (quitar la marca) | `functions/fundador.js` + `index.js`: tarea diaria `revisarReembolsosFundador` (05:30 Madrid) |
| Textos legales | `docs/legal/terminos.md` §7 y `privacidad.md` (se regeneran con `node scripts/generar_textos_legales.js`); publicados: `docs/legal/terminos.html` y `privacidad.html` |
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
  prueba, gastaPlaza, creadaEn}` y, si se reembolsa, `{revocada: true,
  revocadaEn, revocacion: {origen, voidedReason, voidedSource},
  plazaLiberada}`. El token nunca se
  guarda en claro. Un token vale para una sola cuenta. Al borrar la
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
- Reembolsos y contracargos posteriores: la marca se quita sola (ver
  «Garantía de 14 días: cómo reembolsar»).

## Garantía de 14 días: cómo reembolsar

La pantalla y los Términos (§7.5) prometen: «si no te convence, te devolvemos
los 19 €» escribiendo a ayudaycontactorepara@gmail.com en los 14 días
siguientes a la compra, sin pedir explicaciones.

1. Llega el email. Busca el pedido en **Play Console > Repara Hogar >
   Monetizar > Pedidos** (o «Gestión de pedidos») por el email de Google del
   comprador o por el número de pedido (`GPA.…`, lo tienes también en
   Firestore: `users/{uid}.fundador.orderId`). Comprueba que la compra tiene
   14 días o menos.
2. Abre el pedido y pulsa **Reembolsar**. Elige reembolso **completo** y
   **marca «Revocar» (quitar el derecho / revoke)**: así Google también quita
   la compra del móvil y «Restaurar compra» deja de encontrarla.
3. La marca `fundador` se quita sola:
   - cada día a las 05:30 (Madrid) `revisarReembolsosFundador` lee de Google
     las compras anuladas de los últimos 29 días y revoca las de Fundador
     (una sola llamada para todas);
   - y al momento si la persona pulsa «Restaurar compra» antes.
   Si corre prisa, no edites Firestore a mano: espera a la tarea del día
   siguiente o ejecútala desde Google Cloud > Cloud Scheduler > «Forzar
   ejecución».
4. Contesta al email confirmando el reembolso (Google tarda unos días en
   devolver el dinero según el medio de pago).

Notas:

- Al revocar, la plaza **se libera** (CEO, 2027-01-02): `config/fundador.vendidas`
  baja 1, una sola vez por compra (`plazaLiberada`) y nunca por debajo de 0.
  Las compras de prueba que no gastaron plaza (`gastaPlaza: false`) no la
  liberan.
- La tarea usa la **Voided Purchases API**, que necesita el permiso «Ver
  información financiera» de la cuenta de servicio (paso 3 de abajo).
- Lo mismo vale para reembolsos que haga Google por su cuenta y para
  contracargos: aparecen como compras anuladas y se revocan igual.
- Comprobar que funcionó: en Firestore, `users/{uid}` ya no tiene `fundador`
  y `comprasFundador/{hash}` tiene `revocada: true`.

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
6. Antes de vender: rellenar **NIF y domicilio** en `docs/legal/terminos.md`
   (marcadores `[PENDIENTE: …]`), regenerar los textos
   (`node scripts/generar_textos_legales.js`) y `docs/legal/terminos.html`, y
   publicar la web. La Política de privacidad y los Términos con la compra
   Fundador ya están redactados (versión 2027-01-02; al subir la app, todos
   los usuarios verán la pantalla para aceptarlos de nuevo).

## Probar

- Emulador: un `purchaseToken` que empieza por `test-` se acepta sin llamar
  a Google **solo** en el emulador (`FUNCTIONS_EMULATOR=true`).
  `test-refund-…` simula una compra reembolsada (Google devuelve
  purchaseState 1): si ya estaba registrada, se revoca. En producción un
  token así va a Google y se rechaza. La tarea diaria se prueba llamando a
  `revisarReembolsosFundador` con un cliente de Play falso
  (`functions-tests/fundador.test.js`).
- Real: instalar Hogar desde la pista de prueba de Play (no sideload: Play
  Billing no funciona con APKs instalados a mano) con una cuenta de
  licencia, comprar, y comprobar en Firestore `users/{uid}.fundador`.
