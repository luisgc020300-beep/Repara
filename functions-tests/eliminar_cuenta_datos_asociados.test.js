// functions-tests/eliminar_cuenta_datos_asociados.test.js
//
// Borrado de cuenta completo (2026-12-26, política de borrado publicada el
// 2026-12-25: docs/legal/borrado-cuenta.html). eliminarCuenta debe borrar
// también lo que no vive en una vivienda: perfil profesional visible
// (profesionalesPublico), fotos de perfil en Storage, valoraciones que
// escribió el usuario (descontándolas de la media del profesional), las
// invitaciones que envió (invitaciones/invitacionesAbiertas como
// propietario; invitacionesHogar/Abiertas como profesional, en cualquier
// estado) y los contadores técnicos (usoIA, intentosCodigo). Y lo mismo si
// la cuenta se borra desde la consola (limpieza programada semanal
// limpiezaCuentasBorradas, que se prueba llamando a su función).
//
// Lo que la política conserva no se toca: lo hecho como profesional en
// viviendas ajenas y los datos de otros usuarios.
//
// Contra el Emulator Suite real -- ver helpers.js. Requiere
// REPARA_TEST_STORAGE_HOST (las fotos de perfil se suben al emulador).
const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  db, admin, crearUsuario, llamar, idUnico, sembrarRegistro,
  subirArchivoStorage, existeArchivoStorage,
} = require('./helpers');
const { limpiarDatosDeCuenta, limpiarCuentasHuerfanas } = require('../functions/limpieza_cuentas');

const BUCKET = 'repara-test.appspot.com';

async function existe(ref) {
  return (await ref.get()).exists;
}

async function sembrarDatosDeCuenta(uid, otroProUid) {
  const hoy = new Date().toISOString().slice(0, 10);
  // Sin escribir profesionales/{uid}: su trigger copia el perfil a
  // profesionalesPublico de forma asíncrona y podría volver a crearlo
  // después del borrado (eso ya lo cubre eliminar_cuenta_profesional).
  await db.collection('profesionalesPublico').doc(uid).set({
    nombreComercial: 'Reformas Ana', sumaPuntuaciones: 9, numValoraciones: 2,
  });
  await db.collection('usoIA').doc(`${uid}_${hoy}`).set({ uid, fecha: hoy, llamadas: 3 });
  await db.collection('intentosCodigo').doc(`${uid}_joinCasa_${hoy}`).set({
    uid, accion: 'joinCasa', fecha: hoy, intentos: 1,
  });
  // Valoración escrita por [uid] a otro profesional, ya sumada a su media.
  await db.collection('profesionalesPublico').doc(otroProUid).set({
    nombreComercial: 'Fontanería Pepe', sumaPuntuaciones: 9, numValoraciones: 2,
  });
  const valId = `${idUnico('registro')}_${uid}`;
  await db.collection('valoraciones').doc(valId).set({
    profesionalUid: otroProUid, propietarioUid: uid, puntuacion: 4, comentario: 'Bien',
  });
  // Invitaciones enviadas como propietario (directa ya aceptada y código
  // abierto) y como profesional (ya aceptada: contiene el email del cliente).
  const inv = await db.collection('invitaciones').add({
    propietarioUid: uid, profesionalUid: otroProUid, profesionalEmail: 'pepe@test.local', estado: 'aceptada',
  });
  const abierta = idUnico('ABRT');
  await db.collection('invitacionesAbiertas').doc(abierta).set({
    propietarioUid: uid, contactoTelefono: '600000000', estado: 'pendiente_registro',
  });
  const invHogar = await db.collection('invitacionesHogar').add({
    profesionalUid: uid, emailCliente: 'cliente@test.local', estado: 'aceptada',
  });
  return { hoy, valId, invId: inv.id, abierta, invHogarId: invHogar.id };
}

async function comprobarLimpio(uid, otroProUid, s) {
  assert.equal(await existe(db.collection('profesionalesPublico').doc(uid)), false, 'perfil visible');
  assert.equal(await existe(db.collection('usoIA').doc(`${uid}_${s.hoy}`)), false, 'usoIA');
  assert.equal(await existe(db.collection('intentosCodigo').doc(`${uid}_joinCasa_${s.hoy}`)), false, 'intentosCodigo');
  assert.equal(await existe(db.collection('valoraciones').doc(s.valId)), false, 'valoración escrita');
  assert.equal(await existe(db.collection('invitaciones').doc(s.invId)), false, 'invitación enviada');
  assert.equal(await existe(db.collection('invitacionesAbiertas').doc(s.abierta)), false, 'código abierto enviado');
  assert.equal(await existe(db.collection('invitacionesHogar').doc(s.invHogarId)), false, 'invitación Hogar enviada');
  // La media del profesional valorado descuenta la valoración borrada.
  const otro = (await db.collection('profesionalesPublico').doc(otroProUid).get()).data();
  assert.equal(otro.sumaPuntuaciones, 5);
  assert.equal(otro.numValoraciones, 1);
}

test('eliminarCuenta borra perfil visible, fotos, valoraciones, invitaciones y contadores', async () => {
  const user = await crearUsuario();
  const otroPro = await crearUsuario();
  const s = await sembrarDatosDeCuenta(user.uid, otroPro.uid);
  await subirArchivoStorage(`users/${user.uid}/avatar/foto.jpg`);
  await subirArchivoStorage(`profesionales/${user.uid}/foto`);
  // Una foto de otro usuario no se toca.
  await subirArchivoStorage(`users/${otroPro.uid}/avatar/foto.jpg`);

  const { error } = await llamar('eliminarCuenta', user.idToken, {});
  assert.equal(error, undefined, JSON.stringify(error));

  await comprobarLimpio(user.uid, otroPro.uid, s);
  assert.equal(await existeArchivoStorage(`users/${user.uid}/avatar/foto.jpg`), false, 'avatar');
  assert.equal(await existeArchivoStorage(`profesionales/${user.uid}/foto`), false, 'foto profesional');
  assert.equal(await existeArchivoStorage(`users/${otroPro.uid}/avatar/foto.jpg`), true, 'foto de otro usuario');
});

test('se conserva lo hecho como profesional en la vivienda de otro', async () => {
  const pro = await crearUsuario();
  const propietario = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({
    ownerUid: propietario.uid, estado: 'terminado', profesionalUid: pro.uid, presupuesto: 300,
  });
  // Valoración que el propietario escribió al profesional: es del
  // propietario, no del profesional que se borra.
  const valId = `${registroId}_${propietario.uid}`;
  await db.collection('valoraciones').doc(valId).set({
    profesionalUid: pro.uid, propietarioUid: propietario.uid, puntuacion: 5,
  });

  const { error } = await llamar('eliminarCuenta', pro.idToken, {});
  assert.equal(error, undefined, JSON.stringify(error));

  const reg = db.collection('casas').doc(casaId).collection('elementos').doc(elementoId)
    .collection('registros').doc(registroId);
  assert.equal(await existe(reg), true, 'el trabajo en la vivienda ajena se conserva');
  assert.equal((await reg.get()).data().profesionalUid, pro.uid);
  assert.equal(await existe(db.collection('valoraciones').doc(valId)), true, 'valoración escrita por otro');
});

// Limpieza programada semanal (limpiezaCuentasBorradas): sustituye al
// trigger v1 de Auth, que Gen1 no podía desplegar con nodejs24
// (2026-12-26). Se prueba llamando directamente a su función.
function depsLimpieza() {
  return {
    db,
    auth: admin.auth(),
    bucket: admin.storage().bucket(BUCKET),
    FieldValue: admin.firestore.FieldValue,
  };
}

test('cuenta borrada desde la consola: la limpieza programada hace la misma limpieza', async () => {
  const user = await crearUsuario();
  const otroPro = await crearUsuario();
  const vivo = await crearUsuario();
  const s = await sembrarDatosDeCuenta(user.uid, otroPro.uid);
  await subirArchivoStorage(`users/${user.uid}/avatar/foto.jpg`);
  // Datos de una cuenta que sigue existiendo: no se tocan.
  const hoy = new Date().toISOString().slice(0, 10);
  await db.collection('usoIA').doc(`${vivo.uid}_${hoy}`).set({ uid: vivo.uid, fecha: hoy, llamadas: 1 });
  await db.collection('profesionalesPublico').doc(vivo.uid).set({ nombreComercial: 'Sigue aquí' });

  await admin.auth().deleteUser(user.uid);
  // Límite alto: puede haber otras cuentas huérfanas de otros tests.
  const { limpiados } = await limpiarCuentasHuerfanas(depsLimpieza(), { maxCuentas: 5000 });

  assert.ok(limpiados.includes(user.uid), 'la cuenta borrada se limpia');
  assert.ok(!limpiados.includes(vivo.uid), 'una cuenta que existe no se limpia');
  await comprobarLimpio(user.uid, otroPro.uid, s);
  assert.equal(await existeArchivoStorage(`users/${user.uid}/avatar/foto.jpg`), false, 'avatar');
  assert.equal(await existe(db.collection('usoIA').doc(`${vivo.uid}_${hoy}`)), true);
  assert.equal(await existe(db.collection('profesionalesPublico').doc(vivo.uid)), true);
});

test('repetir la limpieza no descuenta dos veces la misma valoración', async () => {
  const user = await crearUsuario();
  const otroPro = await crearUsuario();
  const s = await sembrarDatosDeCuenta(user.uid, otroPro.uid);

  const { error } = await llamar('eliminarCuenta', user.idToken, {});
  assert.equal(error, undefined, JSON.stringify(error));
  // La limpieza programada vuelve a pasar por la misma cuenta (ya no
  // existe en Auth): no debe cambiar nada.
  await limpiarCuentasHuerfanas(depsLimpieza());
  await limpiarDatosDeCuenta(depsLimpieza(), user.uid);

  await comprobarLimpio(user.uid, otroPro.uid, s);
});

test('la limpieza programada respeta el límite por ejecución', async () => {
  const a = await crearUsuario();
  const b = await crearUsuario();
  await db.collection('profesionalesPublico').doc(a.uid).set({ nombreComercial: 'A' });
  await db.collection('profesionalesPublico').doc(b.uid).set({ nombreComercial: 'B' });
  await admin.auth().deleteUser(a.uid);
  await admin.auth().deleteUser(b.uid);

  // Puede haber huérfanos de otros tests: con límite 1 solo se limpia uno.
  const { limpiados } = await limpiarCuentasHuerfanas(depsLimpieza(), { maxCuentas: 1 });
  assert.equal(limpiados.length, 1);
  // Las siguientes ejecuciones terminan el trabajo.
  for (let i = 0; i < 20; i++) {
    const r = await limpiarCuentasHuerfanas(depsLimpieza());
    if (r.limpiados.length === 0) break;
  }
  assert.equal(await existe(db.collection('profesionalesPublico').doc(a.uid)), false);
  assert.equal(await existe(db.collection('profesionalesPublico').doc(b.uid)), false);
});
