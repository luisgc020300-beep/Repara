// functions-tests/invitaciones.test.js
//
// Invitar a un profesional y aceptar la invitación (auditoría R7, octubre
// 2026): hallazgo real de la auditoría -- ni invitarProfesional ni
// responderInvitacion comprobaban el estado del registro, así que se podía
// vincular (o aceptar) un profesional sobre un trabajo ya cerrado, dándole
// acceso de lectura permanente a un registro que ya no debería poder
// vincular a nadie nuevo. Mismo criterio que crearCambioAlcance. Contra el
// Emulator Suite real -- ver helpers.js.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { db, crearUsuario, llamar, sembrarRegistro, leerRegistro } = require('./helpers');

async function marcarComoProfesional(uid) {
  await db.collection('users').doc(uid).set({ esProfesional: true }, { merge: true });
}

test('1. se puede invitar a un profesional sobre un registro abierto (nuevo)', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  await marcarComoProfesional(pro.uid);
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo' });

  const { error, result } = await llamar('invitarProfesional', owner.idToken, {
    casaId, elementoId, registroId, emailProfesional: pro.email,
  });
  assert.equal(error, undefined);
  assert.equal(result.tipo, 'directa');
});

test('2. se bloquea invitar a un profesional sobre un registro ya terminado', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  await marcarComoProfesional(pro.uid);
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'terminado' });

  const { error } = await llamar('invitarProfesional', owner.idToken, {
    casaId, elementoId, registroId, emailProfesional: pro.email,
  });
  assert.equal(error?.status, 'FAILED_PRECONDITION');
});

test('3. aceptar una invitación válida asigna profesionalUid al registro', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  await marcarComoProfesional(pro.uid);
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo' });
  const { result } = await llamar('invitarProfesional', owner.idToken, {
    casaId, elementoId, registroId, emailProfesional: pro.email,
  });

  const { error } = await llamar('responderInvitacion', pro.idToken, {
    invitacionId: result.invitacionId, aceptar: true,
  });
  assert.equal(error, undefined);

  const registro = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(registro.profesionalUid, pro.uid);
});

// Este es el caso real que motivó la corrección: la invitación se crea con
// el registro todavía abierto, pero se cierra ANTES de que el profesional
// llegue a aceptarla.
test('4. se bloquea aceptar una invitación si el registro se cerró entre invitar y aceptar', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  await marcarComoProfesional(pro.uid);
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo' });
  const { result } = await llamar('invitarProfesional', owner.idToken, {
    casaId, elementoId, registroId, emailProfesional: pro.email,
  });

  // El registro se cierra por otra vía ajena a este test (p.ej.
  // finalizarTrabajoPropietario) -- se simula el estado resultante
  // directamente, Admin SDK, sin pasar por esa función.
  await db.collection('casas').doc(casaId).collection('elementos').doc(elementoId)
    .collection('registros').doc(registroId).update({ estado: 'terminado' });

  const { error } = await llamar('responderInvitacion', pro.idToken, {
    invitacionId: result.invitacionId, aceptar: true,
  });
  assert.equal(error?.status, 'FAILED_PRECONDITION');

  const registro = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(registro.profesionalUid, undefined, 'el registro cerrado nunca debe acabar con un profesionalUid colado');
});

test('5. rechazar una invitación siempre funciona, incluso si el registro ya se cerró', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  await marcarComoProfesional(pro.uid);
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo' });
  const { result } = await llamar('invitarProfesional', owner.idToken, {
    casaId, elementoId, registroId, emailProfesional: pro.email,
  });

  await db.collection('casas').doc(casaId).collection('elementos').doc(elementoId)
    .collection('registros').doc(registroId).update({ estado: 'terminado' });

  const { error } = await llamar('responderInvitacion', pro.idToken, {
    invitacionId: result.invitacionId, aceptar: false,
  });
  assert.equal(error, undefined, 'rechazar no escribe en el registro, así que no hay nada que bloquear');
});

// =============================================================================
// Apropiación de trabajos (corrección de seguridad, noviembre 2026)
//
// Antes: (a) firestore.rules dejaba al profesional invitado escribir "estado"
// en su invitación con cualquier valor, (b) responderInvitacion solo miraba
// que la invitación estuviera 'pendiente' y sobrescribía profesionalUid sin
// mirar si el registro ya tenía otro profesional, y (c) invitarProfesional
// no comprobaba si el registro ya estaba asignado. Resultado: un profesional
// con una invitación cancelada podía devolverla a 'pendiente', aceptarla y
// quedarse con el trabajo de otro. (a) se prueba en firestore-tests; aquí se
// prueba que el servidor, por sí solo, ya no permite la sustitución aunque
// una invitación vieja vuelva a estar 'pendiente' por cualquier vía.
// =============================================================================

function invitacionRef(id) {
  return db.collection('invitaciones').doc(id);
}

async function leerRegistrosProRefs(uid) {
  const snap = await db.collection('users').doc(uid).get();
  return (snap.exists ? snap.data().registrosProRefs : null) || [];
}

test('6. (flujo legítimo) el propietario cancela una invitación pendiente y ya no se puede aceptar', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  await marcarComoProfesional(pro.uid);
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo' });
  const { result } = await llamar('invitarProfesional', owner.idToken, {
    casaId, elementoId, registroId, emailProfesional: pro.email,
  });

  const cancelar = await llamar('cancelarInvitacion', owner.idToken, { invitacionId: result.invitacionId });
  assert.equal(cancelar.error, undefined);
  assert.equal((await invitacionRef(result.invitacionId).get()).data().estado, 'cancelada');

  const aceptar = await llamar('responderInvitacion', pro.idToken, { invitacionId: result.invitacionId, aceptar: true });
  assert.equal(aceptar.error?.status, 'FAILED_PRECONDITION');

  const registro = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(registro.profesionalUid, undefined, 'una invitación cancelada nunca asigna el trabajo');
});

test('7. (ataque) un profesional con una invitación cancelada no puede quitarle el trabajo al que ya lo aceptó', async () => {
  const owner = await crearUsuario();
  const atacante = await crearUsuario();
  const legitimo = await crearUsuario();
  await marcarComoProfesional(atacante.uid);
  await marcarComoProfesional(legitimo.uid);
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo' });

  // El propietario invita al atacante, cambia de idea y cancela.
  const invAtacante = (await llamar('invitarProfesional', owner.idToken, {
    casaId, elementoId, registroId, emailProfesional: atacante.email,
  })).result.invitacionId;
  assert.equal((await llamar('cancelarInvitacion', owner.idToken, { invitacionId: invAtacante })).error, undefined);

  // Invita al profesional legítimo, que acepta.
  const invLegitimo = (await llamar('invitarProfesional', owner.idToken, {
    casaId, elementoId, registroId, emailProfesional: legitimo.email,
  })).result.invitacionId;
  assert.equal((await llamar('responderInvitacion', legitimo.idToken, { invitacionId: invLegitimo, aceptar: true })).error, undefined);

  // La invitación vieja del atacante vuelve a 'pendiente'. Hoy las reglas ya
  // no lo permiten (ver firestore-tests), así que se fuerza con Admin SDK:
  // el servidor debe resistir aunque eso llegara a ocurrir por otra vía.
  await invitacionRef(invAtacante).update({ estado: 'pendiente' });

  const { error } = await llamar('responderInvitacion', atacante.idToken, { invitacionId: invAtacante, aceptar: true });
  assert.equal(error?.status, 'FAILED_PRECONDITION');

  const registro = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(registro.profesionalUid, legitimo.uid, 'el profesional ya asignado nunca debe ser sustituido');
  assert.equal((await invitacionRef(invAtacante).get()).data().estado, 'pendiente', 'la aceptación fallida no escribe nada');
  const refsAtacante = await leerRegistrosProRefs(atacante.uid);
  assert.equal(refsAtacante.some((r) => r.registroId === registroId), false, 'el atacante no recibe el trabajo en su panel');
});

test('8. (ataque) un código abierto generado antes de la asignación no sirve para quedarse el trabajo después', async () => {
  const owner = await crearUsuario();
  const atacante = await crearUsuario();
  const legitimo = await crearUsuario();
  await marcarComoProfesional(legitimo.uid);
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo' });

  // Código abierto (sin cuenta asociada al teléfono) generado mientras el
  // trabajo aún no tenía profesional.
  const { result: abierta } = await llamar('invitarProfesional', owner.idToken, {
    casaId, elementoId, registroId, telefonoProfesional: '600000000',
  });
  assert.equal(abierta.tipo, 'abierta');

  // Mientras tanto, otro profesional queda asignado.
  const invLegitimo = (await llamar('invitarProfesional', owner.idToken, {
    casaId, elementoId, registroId, emailProfesional: legitimo.email,
  })).result.invitacionId;
  assert.equal((await llamar('responderInvitacion', legitimo.idToken, { invitacionId: invLegitimo, aceptar: true })).error, undefined);

  // El atacante canjea el código viejo y trata de aceptar.
  const canje = await llamar('canjearCodigoInvitacion', atacante.idToken, { codigo: abierta.codigo });
  assert.equal(canje.error, undefined);
  const pendientes = await db.collection('invitaciones')
    .where('profesionalUid', '==', atacante.uid).where('registroId', '==', registroId).get();
  assert.equal(pendientes.size, 1);

  const { error } = await llamar('responderInvitacion', atacante.idToken, { invitacionId: pendientes.docs[0].id, aceptar: true });
  assert.equal(error?.status, 'FAILED_PRECONDITION');
  assert.equal((await leerRegistro(casaId, elementoId, registroId)).profesionalUid, legitimo.uid);
});

test('9. dos profesionales con invitación al mismo trabajo aceptan a la vez: solo uno queda asignado', async () => {
  const owner = await crearUsuario();
  const proA = await crearUsuario();
  const proB = await crearUsuario();
  await marcarComoProfesional(proA.uid);
  await marcarComoProfesional(proB.uid);
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo' });

  // Dos invitaciones vivas a la vez (p.ej. dos miembros de la casa, que no
  // ven la invitación del otro) -- invitarProfesional no lo impide mientras
  // el registro todavía no tiene profesional; el bloqueo real está en aceptar.
  const invA = (await llamar('invitarProfesional', owner.idToken, { casaId, elementoId, registroId, emailProfesional: proA.email })).result.invitacionId;
  const invB = (await llamar('invitarProfesional', owner.idToken, { casaId, elementoId, registroId, emailProfesional: proB.email })).result.invitacionId;

  const [resA, resB] = await Promise.all([
    llamar('responderInvitacion', proA.idToken, { invitacionId: invA, aceptar: true }),
    llamar('responderInvitacion', proB.idToken, { invitacionId: invB, aceptar: true }),
  ]);

  const exitos = [resA, resB].filter((r) => r.error === undefined);
  const fallos = [resA, resB].filter((r) => r.error !== undefined);
  assert.equal(exitos.length, 1, `exactamente una aceptación debe ganar (A: ${JSON.stringify(resA.error)}, B: ${JSON.stringify(resB.error)})`);
  assert.equal(fallos[0].error.status, 'FAILED_PRECONDITION');

  const ganador = resA.error === undefined ? proA : proB;
  const perdedor = ganador === proA ? proB : proA;
  const invPerdedor = ganador === proA ? invB : invA;

  const registro = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(registro.profesionalUid, ganador.uid);
  assert.equal((await invitacionRef(invPerdedor).get()).data().estado, 'pendiente', 'la aceptación perdedora no deja rastro');
  const refsPerdedor = await leerRegistrosProRefs(perdedor.uid);
  assert.equal(refsPerdedor.some((r) => r.registroId === registroId), false);
});

test('10. no se puede invitar a otro profesional sobre un trabajo ya asignado (por email, por teléfono ni por uid)', async () => {
  const owner = await crearUsuario();
  const asignado = await crearUsuario();
  const otro = await crearUsuario();
  await marcarComoProfesional(otro.uid);
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo', profesionalUid: asignado.uid });

  const porEmail = await llamar('invitarProfesional', owner.idToken, { casaId, elementoId, registroId, emailProfesional: otro.email });
  assert.equal(porEmail.error?.status, 'FAILED_PRECONDITION');
  const porTelefono = await llamar('invitarProfesional', owner.idToken, { casaId, elementoId, registroId, telefonoProfesional: '611111111' });
  assert.equal(porTelefono.error?.status, 'FAILED_PRECONDITION', 'tampoco debe generarse un código abierto');
  const porUid = await llamar('invitarProfesional', owner.idToken, { casaId, elementoId, registroId, profesionalUidDirecto: otro.uid });
  assert.equal(porUid.error?.status, 'FAILED_PRECONDITION');

  const invitaciones = await db.collection('invitaciones').where('registroId', '==', registroId).get();
  assert.equal(invitaciones.size, 0, 'no se crea ninguna invitación');
  const abiertas = await db.collection('invitacionesAbiertas').where('registroId', '==', registroId).get();
  assert.equal(abiertas.size, 0, 'ni ningún código abierto');
  assert.equal((await leerRegistro(casaId, elementoId, registroId)).profesionalUid, asignado.uid);
});

// Cancelar y aceptar a la vez: sin transacción en cancelarInvitacion, cancelar
// podía leer 'pendiente', dejar que la aceptación confirmara (registro
// asignado), y después escribir 'cancelada' encima -- las dos llamadas
// devolvían ok y quedaba una invitación "cancelada" con el trabajo asignado.
// Se repite varias veces porque el orden real de la carrera no es
// controlable desde fuera; el invariante debe cumplirse en todas.
test('11. cancelar y aceptar a la vez nunca deja un estado inconsistente', async () => {
  for (let i = 0; i < 6; i++) {
    const owner = await crearUsuario();
    const pro = await crearUsuario();
    await marcarComoProfesional(pro.uid);
    const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo' });
    const invId = (await llamar('invitarProfesional', owner.idToken, { casaId, elementoId, registroId, emailProfesional: pro.email })).result.invitacionId;

    const [resCancelar, resAceptar] = await Promise.all([
      llamar('cancelarInvitacion', owner.idToken, { invitacionId: invId }),
      llamar('responderInvitacion', pro.idToken, { invitacionId: invId, aceptar: true }),
    ]);

    const estado = (await invitacionRef(invId).get()).data().estado;
    const asignado = (await leerRegistro(casaId, elementoId, registroId)).profesionalUid;
    const okCancelar = resCancelar.error === undefined;
    const okAceptar = resAceptar.error === undefined;

    assert.equal(okCancelar !== okAceptar, true, `iteración ${i}: exactamente una de las dos debe ganar (cancelar: ${JSON.stringify(resCancelar.error)}, aceptar: ${JSON.stringify(resAceptar.error)})`);
    if (okAceptar) {
      assert.equal(estado, 'aceptada', `iteración ${i}`);
      assert.equal(asignado, pro.uid, `iteración ${i}`);
      assert.equal(resCancelar.error.status, 'FAILED_PRECONDITION', `iteración ${i}`);
    } else {
      assert.equal(estado, 'cancelada', `iteración ${i}`);
      assert.equal(asignado, undefined, `iteración ${i}: una invitación cancelada nunca deja el trabajo asignado`);
      assert.equal(resAceptar.error.status, 'FAILED_PRECONDITION', `iteración ${i}`);
    }
  }
});

// CEO, 2027-01-02: la ficha de un evento simple también ofrece invitar al
// profesional que lo hizo. Al aceptar, pasa a ser un trabajo con
// profesional (y ya no se puede borrar como un evento simple).
test('12. aceptar una invitación sobre un evento simple lo convierte en trabajo con profesional', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  await marcarComoProfesional(pro.uid);
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'enCurso' });
  await db.collection('casas').doc(casaId).collection('elementos').doc(elementoId)
    .collection('registros').doc(registroId).update({ esConProfesional: false });
  const { result } = await llamar('invitarProfesional', owner.idToken, {
    casaId, elementoId, registroId, emailProfesional: pro.email,
  });
  const { error } = await llamar('responderInvitacion', pro.idToken, {
    invitacionId: result.invitacionId, aceptar: true,
  });
  assert.equal(error, undefined);

  const registro = await leerRegistro(casaId, elementoId, registroId);
  assert.equal(registro.profesionalUid, pro.uid);
  assert.equal(registro.esConProfesional, true);
  const borrar = await llamar('eliminarRegistro', owner.idToken, { casaId, elementoId, registroId });
  assert.equal(borrar.error?.status, 'FAILED_PRECONDITION');
});
