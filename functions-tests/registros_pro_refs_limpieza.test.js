// functions-tests/registros_pro_refs_limpieza.test.js
//
// Trabajos fantasma en Pro (prueba del CEO, 2026-12-09): la lista
// "Trabajos" de Pro se construye desde users/{uid}.registrosProRefs, y
// esas refs nunca se quitaban cuando el registro (o su elemento, o su casa)
// se borraba. onRegistroProBorradoQuitaRef las limpia al borrar el registro
// y sincronizarClaims poda las huérfanas que ya existían antes del trigger.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { db, crearUsuario, sembrarRegistro, llamar, esperarA } = require('./helpers');

function refDe({ casaId, elementoId, registroId }) {
  return {
    casaId, elementoId, registroId,
    elementoNombre: 'Elemento de prueba', registroTitulo: 'Registro de prueba',
    casaNombre: 'Casa de prueba', fotoUrl: null,
  };
}

async function leerRefs(uid) {
  const snap = await db.collection('users').doc(uid).get();
  return (snap.exists ? snap.data().registrosProRefs : null) || [];
}

function registroDoc({ casaId, elementoId, registroId }) {
  return db.collection('casas').doc(casaId).collection('elementos').doc(elementoId).collection('registros').doc(registroId);
}

test('1. borrar un registro con profesional quita su ref y deja las demás', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const borrado = await sembrarRegistro({ ownerUid: owner.uid, profesionalUid: pro.uid });
  const vivo = await sembrarRegistro({ ownerUid: owner.uid, profesionalUid: pro.uid });
  await db.collection('users').doc(pro.uid).set({ registrosProRefs: [refDe(borrado), refDe(vivo)] });

  await db.recursiveDelete(registroDoc(borrado));

  const refs = await esperarA(async () => {
    const r = await leerRefs(pro.uid);
    return r.some((x) => x.registroId === borrado.registroId) ? null : r;
  });
  assert.deepEqual(refs.map((r) => r.registroId), [vivo.registroId]);
});

test('2. borrar la casa entera (recursiveDelete) quita la ref del profesional', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const reg = await sembrarRegistro({ ownerUid: owner.uid, profesionalUid: pro.uid });
  await db.collection('users').doc(pro.uid).set({ registrosProRefs: [refDe(reg)] });

  await db.recursiveDelete(db.collection('casas').doc(reg.casaId));

  const refs = await esperarA(async () => {
    const r = await leerRefs(pro.uid);
    return r.length === 0 ? r : null;
  });
  assert.equal(refs.length, 0);
});

test('3. un cambio en el registro que mantiene al profesional no toca sus refs', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const reg = await sembrarRegistro({ ownerUid: owner.uid, profesionalUid: pro.uid });
  await db.collection('users').doc(pro.uid).set({ registrosProRefs: [refDe(reg)] });

  await registroDoc(reg).update({ estado: 'enCurso' });

  await new Promise((r) => setTimeout(r, 3000));
  const refs = await leerRefs(pro.uid);
  assert.deepEqual(refs.map((r) => r.registroId), [reg.registroId]);
});

test('4. sincronizarClaims poda una ref huérfana que ya existía antes del trigger', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const vivo = await sembrarRegistro({ ownerUid: owner.uid, profesionalUid: pro.uid });
  const huerfana = { casaId: 'casa-borrada', elementoId: 'elemento-borrado', registroId: 'registro-borrado' };
  await db.collection('users').doc(pro.uid).set({ registrosProRefs: [refDe(huerfana), refDe(vivo)] });

  const { error } = await llamar('sincronizarClaims', pro.idToken, {});
  assert.equal(error, undefined);

  const refs = await leerRefs(pro.uid);
  assert.deepEqual(refs.map((r) => r.registroId), [vivo.registroId]);
});
