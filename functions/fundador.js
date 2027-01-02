// functions/fundador.js
//
// «Fundador de Repara Hogar» (CEO, 2027-01-02; modelo de cobro decidido el
// 2026-12-01): compra única de 19 € con Google Play Billing, solo en Hogar,
// 20 plazas. Incluye, sin más pagos mientras exista Repara Hogar: exportar
// el dossier PDF completo, más de una vivienda e IA sin el límite diario
// (uso razonable, Términos §7).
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
//
// Reembolsos (garantía de 14 días, CEO 2027-01-02; también reembolsos de
// Google y contracargos): la marca se quita sola, sin callable de admin.
// - Al verificar (comprar o «Restaurar compra»), si Google devuelve la
//   compra cancelada o reembolsada (purchaseState 1) y ya estaba
//   registrada, se revoca.
// - Cada día, revisarReembolsosFundador lee la Voided Purchases API (una
//   sola llamada para todas las compras anuladas de los últimos 29 días) y
//   revoca las que estén en comprasFundador. Se cruza por el hash del token,
//   así que seguimos sin guardar el token en claro.

const crypto = require('crypto');

const PRODUCTO_FUNDADOR = 'fundador_hogar';
const PAQUETE_HOGAR = 'com.riskrunner.repara.repara_hogar';
const PLAZAS_POR_DEFECTO = 20;
const SCOPE_ANDROIDPUBLISHER = 'https://www.googleapis.com/auth/androidpublisher';
// La Voided Purchases API no admite un startTime de más de 30 días atrás.
const VENTANA_ANULADAS_MS = 29 * 24 * 60 * 60 * 1000;

function hashToken(purchaseToken) {
  return crypto.createHash('sha256').update(purchaseToken).digest('hex');
}

function esEmulador() {
  return process.env.FUNCTIONS_EMULATOR === 'true';
}

/**
 * Modo de pruebas: un token que empieza por «test-» se acepta sin llamar a
 * Google, SOLO en el emulador. En producción un token así se manda a Google
 * como cualquier otro (y Google lo rechaza). «test-refund-…» simula una
 * compra reembolsada (purchaseState 1).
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
  // Compras de productos integrados anuladas (reembolso, contracargo o
  // cancelación) desde startTimeMs: [{purchaseToken, orderId,
  // voidedTimeMillis, voidedSource, voidedReason}]. Requiere el permiso «Ver
  // información financiera» de la cuenta de servicio en Play Console.
  async anuladas(startTimeMs) {
    const anuladas = [];
    let pagina = null;
    do {
      const url = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/'
          + `${PAQUETE_HOGAR}/purchases/voidedpurchases?type=0&maxResults=1000`
          + `&startTime=${Math.floor(startTimeMs)}`
          + (pagina ? `&token=${encodeURIComponent(pagina)}` : '');
      const res = await fetch(url, { headers: { authorization: `Bearer ${await tokenDeAcceso()}` } });
      if (!res.ok) throw new Error(`purchases.voidedpurchases.list: HTTP ${res.status}`);
      const body = await res.json();
      anuladas.push(...(body.voidedPurchases || []));
      pagina = body.tokenPagination?.nextPageToken || null;
    } while (pagina);
    return anuladas;
  },
};

// Compra simulada para los tokens «test-» del emulador: comprada y sin
// confirmar («test-refund-…»: reembolsada); confirmar no hace nada.
const clientePrueba = {
  async obtener(productId, purchaseToken) {
    return {
      purchaseState: purchaseToken.startsWith('test-refund-') ? 1 : 0,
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
  const tokenHash = hashToken(purchaseToken);
  if (compra.purchaseState !== 0) {
    // Reembolsada o cancelada: si ya la teníamos registrada, se revoca.
    await revocarCompraFundador({ db, FieldValue }, tokenHash, { origen: 'verificacion' });
    throw new HttpsError('failed-precondition', 'Esta compra está cancelada o reembolsada.');
  }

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
      if (compraSnap.data().revocada) {
        throw new HttpsError('failed-precondition', 'Esta compra está cancelada o reembolsada.');
      }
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
      gastaPlaza,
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

// -----------------------------------------------------------------------------
// Reembolsos
// -----------------------------------------------------------------------------

/**
 * Revoca la compra comprasFundador/{tokenHash} si existe y no estaba ya
 * revocada: la marca como revocada, quita users/{uid}.fundador si esa
 * marca viene de esta compra y libera su plaza (CEO, 2027-01-02):
 * config/fundador.vendidas baja 1, nunca de 0, y solo una vez por compra
 * (plazaLiberada). Las compras que no gastaron plaza no la liberan.
 * Devuelve true si ha revocado algo ahora.
 */
async function revocarCompraFundador({ db, FieldValue }, tokenHash, detalle = {}) {
  const compraRef = db.collection('comprasFundador').doc(tokenHash);
  return db.runTransaction(async (tx) => {
    const compraSnap = await tx.get(compraRef);
    if (!compraSnap.exists || compraSnap.data().revocada) return false;
    const datos = compraSnap.data();
    const uid = datos.uid;
    const userRef = uid ? db.collection('users').doc(uid) : null;
    const userSnap = userRef ? await tx.get(userRef) : null;
    // Compras anteriores a gastaPlaza: gastaron plaza salvo las de prueba.
    const gastoPlaza = typeof datos.gastaPlaza === 'boolean' ? datos.gastaPlaza : !datos.prueba;
    const liberar = gastoPlaza && !datos.plazaLiberada;
    const configRef = db.collection('config').doc('fundador');
    const configSnap = liberar ? await tx.get(configRef) : null;
    if (liberar) {
      const vendidas = configSnap.exists && Number.isInteger(configSnap.data().vendidas)
        ? configSnap.data().vendidas : 0;
      tx.set(configRef, { vendidas: Math.max(0, vendidas - 1) }, { merge: true });
    }
    tx.update(compraRef, {
      ...(liberar ? { plazaLiberada: true } : {}),
      revocada: true,
      revocadaEn: FieldValue.serverTimestamp(),
      revocacion: {
        origen: detalle.origen || null,
        voidedReason: detalle.voidedReason ?? null,
        voidedSource: detalle.voidedSource ?? null,
      },
    });
    if (userSnap?.exists && userSnap.data().fundador?.purchaseTokenHash === tokenHash) {
      tx.update(userRef, { fundador: FieldValue.delete() });
    }
    return true;
  });
}

/**
 * Tarea diaria: pide a Google las compras anuladas de los últimos 29 días y
 * revoca las que sean de Fundador. Idempotente (las ya revocadas no se
 * tocan). Devuelve { anuladas, revocadas }.
 */
async function revisarReembolsosFundador({ db, FieldValue, play = clientePlay }, { ahoraMs = Date.now() } = {}) {
  const anuladas = await play.anuladas(ahoraMs - VENTANA_ANULADAS_MS);
  let revocadas = 0;
  for (const a of anuladas) {
    if (typeof a?.purchaseToken !== 'string' || !a.purchaseToken) continue;
    const revocada = await revocarCompraFundador({ db, FieldValue }, hashToken(a.purchaseToken), {
      origen: 'anuladas',
      voidedReason: a.voidedReason,
      voidedSource: a.voidedSource,
    });
    if (revocada) revocadas += 1;
  }
  return { anuladas: anuladas.length, revocadas };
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
  revocarCompraFundador,
  revisarReembolsosFundador,
};
