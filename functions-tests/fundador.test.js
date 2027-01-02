// functions-tests/fundador.test.js
//
// Fundador de Repara Hogar (CEO, 2027-01-02): verificarCompraFundador,
// plazas, idempotencia por purchaseToken y los beneficios que se aplican en
// el servidor (IA sin límite, más de una vivienda). Los tokens «test-» se
// aceptan sin llamar a Google porque esto corre en el emulador
// (FUNCTIONS_EMULATOR=true); en producción nunca. «test-refund-…» simula
// una compra reembolsada en Google Play (garantía de 14 días).
//
// Las reglas (el cliente no puede escribirse `fundador` ni el contador)
// están en firestore-tests/rules.test.js, bloque «fundador».
const { test, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const admin = require('firebase-admin');
const { db, crearUsuario, llamar, idUnico, crearCasa } = require('./helpers');
const { hashToken, revisarReembolsosFundador } = require('../functions/fundador');

const { FieldValue } = admin.firestore;

const PRODUCTO = 'fundador_hogar';
const config = db.collection('config').doc('fundador');

async function ok(nombre, usuario, datos) {
  const r = await llamar(nombre, usuario.idToken, datos);
  assert.equal(r.error, undefined, `${nombre}: ${JSON.stringify(r.error)}`);
  return r.result;
}

function comprar(usuario, purchaseToken) {
  return llamar('verificarCompraFundador', usuario.idToken, { purchaseToken, productId: PRODUCTO });
}

async function leerUsuario(uid) {
  return (await db.collection('users').doc(uid).get()).data() || {};
}

async function vendidas() {
  return (await config.get()).data()?.vendidas;
}

beforeEach(async () => {
  await config.set({ plazasTotales: 20, vendidas: 0 });
});

test('compra válida: marca users.fundador, guarda la compra y gasta una plaza', async () => {
  const u = await crearUsuario();
  const token = idUnico('test-tok');
  const r = await comprar(u, token);
  assert.equal(r.error, undefined, JSON.stringify(r.error));
  assert.equal(r.result.estado, 'ok');
  const perfil = await leerUsuario(u.uid);
  assert.ok(perfil.fundador, 'users.fundador');
  assert.ok(perfil.fundador.desde, 'fundador.desde');
  assert.match(perfil.fundador.orderId, /^TEST\./);
  assert.equal(perfil.fundador.purchaseTokenHash.length, 64, 'se guarda el hash, nunca el token');
  assert.notEqual(perfil.fundador.purchaseTokenHash, token);
  const compra = await db.collection('comprasFundador').doc(perfil.fundador.purchaseTokenHash).get();
  assert.equal(compra.data().uid, u.uid);
  assert.equal(await vendidas(), 1);
});

test('idempotente: el mismo token en la misma cuenta (restaurar) no gasta otra plaza', async () => {
  const u = await crearUsuario();
  const token = idUnico('test-tok');
  assert.equal((await ok('verificarCompraFundador', u, { purchaseToken: token, productId: PRODUCTO })).estado, 'ok');
  assert.equal((await ok('verificarCompraFundador', u, { purchaseToken: token, productId: PRODUCTO })).estado, 'ok');
  assert.equal(await vendidas(), 1);
});

test('el mismo token en otra cuenta se rechaza y no la hace Fundador', async () => {
  const a = await crearUsuario();
  const b = await crearUsuario();
  const token = idUnico('test-tok');
  await ok('verificarCompraFundador', a, { purchaseToken: token, productId: PRODUCTO });
  const r = await comprar(b, token);
  assert.equal(r.error?.status, 'ALREADY_EXISTS');
  assert.equal((await leerUsuario(b.uid)).fundador, undefined);
  assert.equal(await vendidas(), 1);
});

test('una cuenta que ya es Fundador no gasta otra plaza con una segunda compra', async () => {
  const u = await crearUsuario();
  await ok('verificarCompraFundador', u, { purchaseToken: idUnico('test-tok'), productId: PRODUCTO });
  const r = await ok('verificarCompraFundador', u, { purchaseToken: idUnico('test-tok'), productId: PRODUCTO });
  assert.equal(r.estado, 'yaFundador');
  assert.equal(await vendidas(), 1);
});

test('agotado: la plaza 20 se vende y la 21 devuelve «agotado» sin marcar Fundador', async () => {
  await config.set({ plazasTotales: 20, vendidas: 19 });
  const ultimo = await crearUsuario();
  assert.equal((await ok('verificarCompraFundador', ultimo, { purchaseToken: idUnico('test-tok'), productId: PRODUCTO })).estado, 'ok');
  assert.equal(await vendidas(), 20);

  const tarde = await crearUsuario();
  const token = idUnico('test-tok');
  const r = await ok('verificarCompraFundador', tarde, { purchaseToken: token, productId: PRODUCTO });
  assert.equal(r.estado, 'agotado');
  assert.equal((await leerUsuario(tarde.uid)).fundador, undefined);
  assert.equal(await vendidas(), 20);
  // Sin registro de compra: si más adelante se abren plazas, el mismo token
  // podría verificarse (y mientras, Google la reembolsa por no confirmada).
  const compras = await db.collection('comprasFundador').where('uid', '==', tarde.uid).get();
  assert.equal(compras.size, 0);
});

test('compras simultáneas con 1 plaza libre: solo una se la queda', async () => {
  await config.set({ plazasTotales: 20, vendidas: 19 });
  const usuarios = await Promise.all([crearUsuario(), crearUsuario(), crearUsuario()]);
  const res = await Promise.all(usuarios.map((u) => comprar(u, idUnico('test-tok'))));
  const estados = res.map((r) => r.result?.estado).sort();
  assert.deepEqual(estados, ['agotado', 'agotado', 'ok']);
  assert.equal(await vendidas(), 20);
});

test('sin config/fundador se asumen 20 plazas y se crea el contador', async () => {
  await config.delete();
  const u = await crearUsuario();
  assert.equal((await ok('verificarCompraFundador', u, { purchaseToken: idUnico('test-tok'), productId: PRODUCTO })).estado, 'ok');
  assert.deepEqual((await config.get()).data(), { plazasTotales: 20, vendidas: 1 });
});

test('rechaza otro producto, falta de token y llamadas sin sesión', async () => {
  const u = await crearUsuario();
  const otro = await llamar('verificarCompraFundador', u.idToken, { purchaseToken: idUnico('test-tok'), productId: 'otro' });
  assert.equal(otro.error?.status, 'INVALID_ARGUMENT');
  const sinToken = await llamar('verificarCompraFundador', u.idToken, { productId: PRODUCTO });
  assert.equal(sinToken.error?.status, 'INVALID_ARGUMENT');
  const anonimo = await llamar('verificarCompraFundador', null, { purchaseToken: idUnico('test-tok'), productId: PRODUCTO });
  assert.equal(anonimo.error?.status, 'UNAUTHENTICATED');
  assert.equal(await vendidas(), 0);
});

test('IA: un Fundador pasa del límite diario (se sigue contando el uso)', async () => {
  const u = await crearUsuario();
  await ok('verificarCompraFundador', u, { purchaseToken: idUnico('test-tok'), productId: PRODUCTO });
  const hoy = new Date().toISOString().slice(0, 10);
  const uso = db.collection('usoIA').doc(`${u.uid}_${hoy}`);
  await uso.set({ uid: u.uid, fecha: hoy, llamadas: 30 });
  // La clave de Anthropic del emulador es ficticia: la llamada a la IA
  // falla después, pero nunca por el límite diario.
  const r = await llamar('sugerirIntervaloMantenimiento', u.idToken, { nombre: 'Caldera' });
  assert.notEqual(r.error?.status, 'RESOURCE_EXHAUSTED');
  assert.equal((await uso.get()).data().llamadas, 31);
});

test('IA: un Fundador tiene un tope de seguridad de 300 al día, sin ofrecer Fundador', async () => {
  const u = await crearUsuario();
  await ok('verificarCompraFundador', u, { purchaseToken: idUnico('test-tok'), productId: PRODUCTO });
  const hoy = new Date().toISOString().slice(0, 10);
  const uso = db.collection('usoIA').doc(`${u.uid}_${hoy}`);
  await uso.set({ uid: u.uid, fecha: hoy, llamadas: 300 });
  const r = await llamar('sugerirIntervaloMantenimiento', u.idToken, { nombre: 'Caldera' });
  assert.equal(r.error?.status, 'RESOURCE_EXHAUSTED');
  assert.equal(r.error?.message, 'Has hecho muchos análisis hoy. Vuelve a intentarlo mañana.');
  assert.equal(r.error?.details?.motivo, 'tope_fundador');
  assert.equal((await uso.get()).data().llamadas, 300);
});

test('IA: sin Fundador el límite sigue igual y avisa con motivo limite_ia', async () => {
  const u = await crearUsuario();
  const hoy = new Date().toISOString().slice(0, 10);
  await db.collection('usoIA').doc(`${u.uid}_${hoy}`).set({ uid: u.uid, fecha: hoy, llamadas: 30 });
  const r = await llamar('sugerirIntervaloMantenimiento', u.idToken, { nombre: 'Caldera' });
  assert.equal(r.error?.status, 'RESOURCE_EXHAUSTED');
  assert.equal(r.error?.details?.motivo, 'limite_ia');
});

test('viviendas: la primera es gratis, la segunda pide Fundador y con Fundador se crea', async () => {
  const u = await crearUsuario();
  await ok('createCasa', u, { nombre: 'Mi piso' });
  const segunda = await llamar('createCasa', u.idToken, { nombre: 'Casa de la playa' });
  assert.equal(segunda.error?.status, 'FAILED_PRECONDITION');
  assert.equal(segunda.error?.details?.motivo, 'fundador_requerido');
  const propias = await db.collection('casas').where('ownerUid', '==', u.uid).get();
  assert.equal(propias.size, 1);

  await ok('verificarCompraFundador', u, { purchaseToken: idUnico('test-tok'), productId: PRODUCTO });
  await ok('createCasa', u, { nombre: 'Casa de la playa' });
  await ok('createCasa', u, { nombre: 'Casa del pueblo' });
  const despues = await db.collection('casas').where('ownerUid', '==', u.uid).get();
  assert.equal(despues.size, 3);
});

test('viviendas: estar en la casa de otro (unido con código) no cuenta como vivienda propia', async () => {
  const owner = await crearUsuario();
  const miembro = await crearUsuario();
  await crearCasa({ ownerUid: owner.uid, members: [owner.uid, miembro.uid] });
  await ok('createCasa', miembro, { nombre: 'Mi casa' });
});

test('borrar la cuenta libera la compra: otra cuenta la restaura sin gastar plaza', async () => {
  const vieja = await crearUsuario();
  const token = idUnico('test-tok');
  await ok('verificarCompraFundador', vieja, { purchaseToken: token, productId: PRODUCTO });
  assert.equal(await vendidas(), 1);
  await ok('eliminarCuenta', vieja, {});

  const nueva = await crearUsuario();
  assert.equal((await ok('verificarCompraFundador', nueva, { purchaseToken: token, productId: PRODUCTO })).estado, 'ok');
  assert.ok((await leerUsuario(nueva.uid)).fundador);
  assert.equal(await vendidas(), 1);
});

// -----------------------------------------------------------------------------
// Reembolsos (garantía de 14 días, CEO 2027-01-02): la marca se quita sola.
// -----------------------------------------------------------------------------

// Una compra ya registrada, como si se hubiera verificado antes del
// reembolso (un token «test-refund-» nunca pasa la verificación).
async function sembrarFundador(uid, token) {
  const hash = hashToken(token);
  await db.collection('comprasFundador').doc(hash).set({
    uid, productId: PRODUCTO, orderId: 'GPA.TEST-1', prueba: false, creadaEn: new Date(),
  });
  if (uid) {
    await db.collection('users').doc(uid).set(
      { fundador: { desde: new Date(), purchaseTokenHash: hash, orderId: 'GPA.TEST-1' } },
      { merge: true },
    );
  }
  return hash;
}

async function leerCompra(hash) {
  return (await db.collection('comprasFundador').doc(hash).get()).data();
}

test('reembolso detectado al restaurar (test-refund-): quita la marca, revoca la compra y libera la plaza', async () => {
  await config.set({ plazasTotales: 20, vendidas: 5 });
  const u = await crearUsuario();
  const token = idUnico('test-refund');
  const hash = await sembrarFundador(u.uid, token);
  await ok('createCasa', u, { nombre: 'Mi piso' });

  const r = await comprar(u, token);
  assert.equal(r.error?.status, 'FAILED_PRECONDITION');
  assert.equal((await leerUsuario(u.uid)).fundador, undefined);
  const compra = await leerCompra(hash);
  assert.equal(compra.revocada, true);
  assert.ok(compra.revocadaEn);
  assert.equal(compra.revocacion.origen, 'verificacion');
  assert.equal(compra.uid, u.uid, 'el registro se conserva');
  assert.equal(compra.plazaLiberada, true);
  assert.equal(await vendidas(), 4, 'se libera la plaza');
  // Otra vez: no vuelve a bajar.
  assert.equal((await comprar(u, token)).error?.status, 'FAILED_PRECONDITION');
  assert.equal(await vendidas(), 4);
  // Sin la marca, vuelven los límites de la cuenta gratuita.
  const segunda = await llamar('createCasa', u.idToken, { nombre: 'Casa de la playa' });
  assert.equal(segunda.error?.details?.motivo, 'fundador_requerido');
});

test('test-refund- sin compra registrada: se rechaza y no crea nada', async () => {
  const u = await crearUsuario();
  const token = idUnico('test-refund');
  const r = await comprar(u, token);
  assert.equal(r.error?.status, 'FAILED_PRECONDITION');
  assert.equal((await leerUsuario(u.uid)).fundador, undefined);
  assert.equal(await leerCompra(hashToken(token)), undefined);
  assert.equal(await vendidas(), 0);
});

test('tarea diaria: revoca solo las compras anuladas en Play, libera su plaza una vez y es idempotente', async () => {
  const reembolsado = await crearUsuario();
  const sigue = await crearUsuario();
  const tokenReembolsado = idUnico('test-tok');
  const tokenSigue = idUnico('test-tok');
  await ok('verificarCompraFundador', reembolsado, { purchaseToken: tokenReembolsado, productId: PRODUCTO });
  await ok('verificarCompraFundador', sigue, { purchaseToken: tokenSigue, productId: PRODUCTO });
  assert.equal(await vendidas(), 2);

  const ahoraMs = Date.UTC(2027, 0, 20);
  const pedidas = [];
  const play = {
    async anuladas(desdeMs) {
      pedidas.push(desdeMs);
      return [
        { purchaseToken: tokenReembolsado, orderId: 'GPA.X', voidedReason: 1, voidedSource: 0 },
        { purchaseToken: idUnico('de-otra-app'), orderId: 'GPA.Y' },
        { orderId: 'sin-token' },
      ];
    },
  };

  const r1 = await revisarReembolsosFundador({ db, FieldValue, play }, { ahoraMs });
  assert.deepEqual(r1, { anuladas: 3, revocadas: 1 });
  assert.deepEqual(pedidas, [ahoraMs - 29 * 24 * 60 * 60 * 1000], 'ventana de 29 días');
  assert.equal((await leerUsuario(reembolsado.uid)).fundador, undefined);
  assert.ok((await leerUsuario(sigue.uid)).fundador, 'las demás compras no se tocan');
  const compra = await leerCompra(hashToken(tokenReembolsado));
  assert.equal(compra.revocada, true);
  assert.deepEqual(compra.revocacion, { origen: 'anuladas', voidedReason: 1, voidedSource: 0 });
  assert.equal(compra.gastaPlaza, true, 'en el emulador todas gastan plaza');
  assert.equal(compra.plazaLiberada, true);
  assert.equal(await vendidas(), 1, 'se libera la plaza');

  const r2 = await revisarReembolsosFundador({ db, FieldValue, play }, { ahoraMs });
  assert.deepEqual(r2, { anuladas: 3, revocadas: 0 });
  assert.equal(await vendidas(), 1, 'la segunda pasada no la vuelve a liberar');

  // Una compra revocada no se puede restaurar aunque Google la diera por buena.
  const restaurar = await comprar(reembolsado, tokenReembolsado);
  assert.equal(restaurar.error?.status, 'FAILED_PRECONDITION');
  assert.equal((await leerUsuario(reembolsado.uid)).fundador, undefined);
});

test('tarea diaria: una compra de una cuenta borrada (uid null) solo se marca revocada', async () => {
  const token = idUnico('test-tok');
  const hash = await sembrarFundador(null, token);
  const play = { anuladas: async () => [{ purchaseToken: token }] };
  assert.deepEqual(await revisarReembolsosFundador({ db, FieldValue, play }), { anuladas: 1, revocadas: 1 });
  const compra = await leerCompra(hash);
  assert.equal(compra.revocada, true);
  assert.equal(compra.uid, null);
});

test('la marca de otra compra no se quita al revocar una compra antigua de la misma cuenta', async () => {
  const u = await crearUsuario();
  const tokenAntiguo = idUnico('test-tok');
  const hashAntiguo = await sembrarFundador(u.uid, tokenAntiguo);
  // La marca actual viene de otra compra (p. ej. reasignada).
  await db.collection('users').doc(u.uid).set({ fundador: { purchaseTokenHash: 'otro-hash' } }, { merge: true });
  const play = { anuladas: async () => [{ purchaseToken: tokenAntiguo }] };
  await revisarReembolsosFundador({ db, FieldValue, play });
  assert.equal((await leerCompra(hashAntiguo)).revocada, true);
  assert.equal((await leerUsuario(u.uid)).fundador.purchaseTokenHash, 'otro-hash');
});

test('con las 20 vendidas, un reembolso deja comprar a otra persona', async () => {
  await config.set({ plazasTotales: 20, vendidas: 20 });
  const reembolsado = await crearUsuario();
  const tokenReembolso = idUnico('test-refund');
  await sembrarFundador(reembolsado.uid, tokenReembolso);
  const otro = await crearUsuario();
  const tokenOtro = idUnico('test-tok');
  assert.equal((await ok('verificarCompraFundador', otro, { purchaseToken: tokenOtro, productId: PRODUCTO })).estado, 'agotado');

  assert.equal((await comprar(reembolsado, tokenReembolso)).error?.status, 'FAILED_PRECONDITION');
  assert.equal(await vendidas(), 19);

  assert.equal((await ok('verificarCompraFundador', otro, { purchaseToken: tokenOtro, productId: PRODUCTO })).estado, 'ok');
  assert.ok((await leerUsuario(otro.uid)).fundador);
  assert.equal(await vendidas(), 20);
});

test('una compra revocada que no gastó plaza no baja el contador', async () => {
  await config.set({ plazasTotales: 20, vendidas: 3 });
  const u = await crearUsuario();
  const token = idUnico('test-tok');
  const hash = await sembrarFundador(u.uid, token);
  await db.collection('comprasFundador').doc(hash).update({ gastaPlaza: false, prueba: true });
  await revisarReembolsosFundador({ db, FieldValue, play: { anuladas: async () => [{ purchaseToken: token }] } });
  assert.equal((await leerCompra(hash)).revocada, true);
  assert.equal(await vendidas(), 3);
});

test('liberar la plaza nunca deja el contador por debajo de 0', async () => {
  await config.set({ plazasTotales: 20, vendidas: 0 });
  const token = idUnico('test-tok');
  await sembrarFundador(null, token);
  await revisarReembolsosFundador({ db, FieldValue, play: { anuladas: async () => [{ purchaseToken: token }] } });
  assert.equal(await vendidas(), 0);
});
