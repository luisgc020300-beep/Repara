// functions/fundador.js
//
// «Fundador de Repara Hogar» (CEO, 2027-01-02; modelo de cobro decidido el
// 2026-12-01): compra única de 19 € con Google Play Billing, solo en Hogar,
// 20 plazas. Incluye para siempre: exportar el dossier PDF completo, más de
// una vivienda e IA sin límite diario.
//
// Aquí vive la lógica del servidor, con las dependencias inyectadas (db,
// FieldValue, HttpsError y el cliente de Google Play) para poder probarla
// contra los emuladores (functions-tests/fundador.test.js). La Cloud
// Function verificarCompraFundador (index.js) solo la envuelve.
//
// Flujo:
// 1. La app compra `fundador_hogar` (producto no consumible) en Play y nos
//    manda el purchaseToken.
// 2. Aquí se verifica con la Google Play Developer API (androidpublisher v3,
//    purchases.products.get) con la cuenta de servicio de Functions.
// 3. En una transacción sobre config/fundador {plazasTotales, vendidas}:
//    si quedan plazas, se marca users/{uid}.fundador y se guarda la compra
//    en comprasFundador/{sha256(token)} (idempotencia: un token vale para
//    una sola cuenta).
// 4. Solo DESPUÉS de tener la plaza se confirma la compra en Play
//    (purchases.products.acknowledge). Si no quedan plazas NO se confirma:
//    Google reembolsa solo las compras sin confirmar a los 3 días.

const crypto = require('crypto');

const PRODUCTO_FUNDADOR = 'fundador_hogar';
const PAQUETE_HOGAR = 'com.riskrunner.repara.repara_hogar';
const PLAZAS_POR_DEFECTO = 20;
const SCOPE_ANDROIDPUBLISHER = 'https://www.googleapis.com/auth/androidpublisher';

function hashToken(purchaseToken) {
  return crypto.createHash('sha256').update(purchaseToken).digest('hex');
}

function esEmulador() {
  return process.env.FUNCTIONS_EMULATOR === 'true';
}

/**
 * Modo de pruebas: un token que empieza por «test-» se acepta sin llamar a
 * Google, SOLO en el emulador. En producción un token así se manda a Google
 * como cualquier otro (y Google lo rechaza).
 */
function esTokenDePrueba(purchaseToken) {
  return esEmulador() && purchaseToken.startsWith('test-');
}

// -----------------------------------------------------------------------------
// Cliente mínimo de la Google Play Developer API. Sin dependencias nuevas:
// el token de acceso sale del servidor de metadatos de Cloud Functions (la
// cuenta de servicio por defecto de Functions), pidiendo el scope
// androidpublisher. Esa cuenta tiene que estar invitada en Play Console >
// Usuarios y permisos (ver docs/FUNDADOR.md).
// -----------------------------------------------------------------------------
async function tokenDeAcceso() {
  const url = 'http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token'
      + `?scopes=${encodeURIComponent(SCOPE_ANDROIDPUBLISHER)}`;
  const res = await fetch(url, { headers: { 'Metadata-Flavor': 'Google' } });
  if (!res.ok) throw new Error(`metadata token: HTTP ${res.status}`);
  const body = await res.json();
  return body.access_token;
}

function urlCompra(productId, purchaseToken) {
  return 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/'
      + `${PAQUETE_HOGAR}/purchases/products/${encodeURIComponent(productId)}`
      + `/tokens/${encodeURIComponent(purchaseToken)}`;
}

const clientePlay = {
  // ProductPurchase: purchaseState (0 comprada, 1 cancelada, 2 pendiente),
  // acknowledgementState (0 sin confirmar, 1 confirmada), orderId...
  // Devuelve null si Google no conoce el token (400/404).
  async obtener(productId, purchaseToken) {
    const res = await fetch(urlCompra(productId, purchaseToken), {
      headers: { authorization: `Bearer ${await tokenDeAcceso()}` },
    });
    if (res.status === 400 || res.status === 404 || res.status === 410) return null;
    if (!res.ok) throw new Error(`purchases.products.get: HTTP ${res.status}`);
    return res.json();
  },
  async confirmar(productId, purchaseToken) {
    const res = await fetch(`${urlCompra(productId, purchaseToken)}:acknowledge`, {
      method: 'POST',
      headers: { authorization: `Bearer ${await tokenDeAcceso()}`, 'content-type': 'application/json' },
      body: '{}',
    });
    if (!res.ok) throw new Error(`purchases.products.acknowledge: HTTP ${res.status}`);
  },
};

// Compra simulada para los tokens «test-» del emulador: siempre comprada y
// sin confirmar; confirmar no hace nada.
const clientePrueba = {
  async obtener(productId, purchaseToken) {
    return {
      purchaseState: 0,
      acknowledgementState: 0,
      orderId: `TEST.${hashToken(purchaseToken).slice(0, 12)}`,
      purchaseType: 0,
    };
  },
  async confirmar() {},
};

// -----------------------------------------------------------------------------
// Verificación
// -----------------------------------------------------------------------------

/**
 * Devuelve { estado } con estado:
 * - 'ok': eres Fundador (compra nueva o la misma compra restaurada).
 * - 'agotado': no quedan plazas; la compra NO se confirma (Google la
 *   reembolsa sola a los 3 días).
 * - 'yaFundador': esta cuenta ya era Fundador con otra compra; esta segunda
 *   NO se confirma (se reembolsa sola).
 * - 'pendiente': el pago aún no se ha completado en Play (p. ej. efectivo).
 * Lanza HttpsError si la compra no es válida o es de otra cuenta.
 */
async function verificarCompraFundador({ db, FieldValue, HttpsError, play = clientePlay }, uid, data) {
  const purchaseToken = typeof data?.purchaseToken === 'string' ? data.purchaseToken.trim() : '';
  const productId = typeof data?.productId === 'string' ? data.productId.trim() : '';
  if (!purchaseToken || purchaseToken.length > 2000) {
    throw new HttpsError('invalid-argument', 'Falta la compra a verificar.');
  }
  if (productId !== PRODUCTO_FUNDADOR) {
    throw new HttpsError('invalid-argument', 'Producto no válido.');
  }

  const cliente = esTokenDePrueba(purchaseToken) ? clientePrueba : play;

  let compra;
  try {
    compra = await cliente.obtener(productId, purchaseToken);
  } catch (e) {
    console.error('verificarCompraFundador: no se pudo consultar Google Play', e);
    throw new HttpsError('unavailable', 'No se pudo comprobar la compra con Google Play. Inténtalo de nuevo.');
  }
  if (!compra) throw new HttpsError('not-found', 'Google Play no reconoce esta compra.');
  if (compra.purchaseState === 2) return { estado: 'pendiente' };
  if (compra.purchaseState !== 0) {
    throw new HttpsError('failed-precondition', 'Esta compra está cancelada o reembolsada.');
  }

  const tokenHash = hashToken(purchaseToken);
  const compraRef = db.collection('comprasFundador').doc(tokenHash);
  const userRef = db.collection('users').doc(uid);
  const configRef = db.collection('config').doc('fundador');

  const estado = await db.runTransaction(async (tx) => {
    const [compraSnap, userSnap, configSnap] = await Promise.all([
      tx.get(compraRef), tx.get(userRef), tx.get(configRef),
    ]);
    const marcaFundador = {
      fundador: {
        desde: FieldValue.serverTimestamp(),
        purchaseTokenHash: tokenHash,
        orderId: compra.orderId || null,
      },
    };

    if (compraSnap.exists) {
      const duenoUid = compraSnap.data().uid;
      if (duenoUid && duenoUid !== uid) {
        throw new HttpsError('already-exists', 'Esta compra ya está asociada a otra cuenta de Repara.');
      }
      // La misma compra otra vez (restaurar, reintento tras un fallo de red)
      // o una compra liberada al borrar su cuenta: se (re)asigna sin gastar
      // otra plaza.
      if (!duenoUid) tx.update(compraRef, { uid, reasignadaEn: FieldValue.serverTimestamp() });
      if (!userSnap.exists || !userSnap.data().fundador) tx.set(userRef, marcaFundador, { merge: true });
      return 'ok';
    }

    if (userSnap.exists && userSnap.data().fundador) return 'yaFundador';

    const config = configSnap.exists ? configSnap.data() : {};
    const plazasTotales = Number.isInteger(config.plazasTotales) ? config.plazasTotales : PLAZAS_POR_DEFECTO;
    const vendidas = Number.isInteger(config.vendidas) ? config.vendidas : 0;
    if (vendidas >= plazasTotales) return 'agotado';

    // Las compras de prueba de Play (cuentas de licencia de Play Console,
    // purchaseType 0) no gastan plaza en producción: así el CEO puede
    // probar la compra real sin comerse las 20 plazas. En el emulador sí
    // cuentan, para poder probar el «agotado».
    const gastaPlaza = esEmulador() || compra.purchaseType !== 0;
    if (gastaPlaza) tx.set(configRef, { plazasTotales, vendidas: vendidas + 1 }, { merge: true });
    tx.set(compraRef, {
      uid,
      productId,
      orderId: compra.orderId || null,
      prueba: compra.purchaseType === 0,
      creadaEn: FieldValue.serverTimestamp(),
    });
    tx.set(userRef, marcaFundador, { merge: true });
    return 'ok';
  });

  if (estado !== 'ok') return { estado };

  // Confirmar en Play solo con la plaza ya asignada. Si falla, la app lo
  // reintenta al completar la compra (completePurchase también confirma) y
  // al restaurar; la plaza ya es suya.
  if (compra.acknowledgementState !== 1) {
    try {
      await cliente.confirmar(productId, purchaseToken);
    } catch (e) {
      console.error('verificarCompraFundador: no se pudo confirmar la compra en Play', e);
    }
  }
  return { estado: 'ok' };
}

/** true si users/{uid} tiene la marca de Fundador (la escribe solo el servidor). */
async function esFundador(db, uid, tx) {
  const ref = db.collection('users').doc(uid);
  const snap = tx ? await tx.get(ref) : await ref.get();
  return snap.exists && !!snap.data().fundador;
}

module.exports = {
  PRODUCTO_FUNDADOR,
  PAQUETE_HOGAR,
  PLAZAS_POR_DEFECTO,
  hashToken,
  esFundador,
  verificarCompraFundador,
};
