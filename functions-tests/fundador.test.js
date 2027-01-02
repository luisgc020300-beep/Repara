// functions-tests/fundador.test.js
//
// Fundador de Repara Hogar (CEO, 2027-01-02): verificarCompraFundador,
// plazas, idempotencia por purchaseToken y los beneficios que se aplican en
// el servidor (IA sin límite, más de una vivienda). Los tokens «test-» se
// aceptan sin llamar a Google porque esto corre en el emulador
// (FUNCTIONS_EMULATOR=true); en producción nunca.
//
// Las reglas (el cliente no puede escribirse `fundador` ni el contador)
// están en firestore-tests/rules.test.js, bloque «fundador».
const { test, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const { db, crearUsuario, llamar, idUnico, crearCasa } = require('./helpers');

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
