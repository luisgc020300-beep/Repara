// functions-tests/documentos_trigger.test.js
//
// onDocumentoCreado (noviembre 2026): añadir un documento/foto ligado a un
// registro con profesional vinculado debe avisar al lado que NO lo subió y
// dejar un evento de historial -- antes era una escritura silenciosa, sin
// rastro ni aviso para nadie. Un documento sin registroId/elementoId (suelto
// de la casa) o sobre un registro sin profesional no genera nada, porque no
// hay "otro lado" a quien avisar.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { db, crearUsuario, sembrarRegistro, leerHistorial, leerNotificaciones, esperarA } = require('./helpers');

test('1. el profesional sube un documento -- avisa a los miembros de la casa', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo', profesionalUid: pro.uid });

  await db.collection('casas').doc(casaId).collection('documentos').add({
    url: 'https://x/factura.pdf', nombreArchivo: 'factura.pdf', tipo: 'factura',
    elementoId, registroId, estadoIA: 'manual', creadoPorIA: false, createdBy: pro.uid,
  });

  const notis = await esperarA(async () => {
    const n = await leerNotificaciones(owner.uid);
    return n.some((x) => x.tipo === 'documento_anadido_cliente') ? n : null;
  });
  assert.ok(notis.some((n) => n.tipo === 'documento_anadido_cliente'));
  const historial = await leerHistorial(casaId, elementoId, registroId);
  assert.ok(historial.some((h) => h.entidad === 'documento' && h.actorUid === pro.uid));
});

test('2. el propietario sube un documento -- avisa al profesional vinculado', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo', profesionalUid: pro.uid });

  await db.collection('casas').doc(casaId).collection('documentos').add({
    url: 'https://x/garantia.pdf', nombreArchivo: 'garantia.pdf', tipo: 'garantia',
    elementoId, registroId, estadoIA: 'manual', creadoPorIA: false, createdBy: owner.uid,
  });

  const notis = await esperarA(async () => {
    const n = await leerNotificaciones(pro.uid);
    return n.some((x) => x.tipo === 'documento_anadido_profesional') ? n : null;
  });
  assert.ok(notis.some((n) => n.tipo === 'documento_anadido_profesional'));
});

test('3. un documento sobre un registro SIN profesional no genera ningún aviso', async () => {
  const owner = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo' });

  await db.collection('casas').doc(casaId).collection('documentos').add({
    url: 'https://x/nota.pdf', nombreArchivo: 'nota.pdf', tipo: 'otro',
    elementoId, registroId, estadoIA: 'manual', creadoPorIA: false, createdBy: owner.uid,
  });

  await new Promise((r) => setTimeout(r, 3000));
  const historial = await leerHistorial(casaId, elementoId, registroId);
  assert.equal(historial.some((h) => h.entidad === 'documento'), false);
});

test('4. un documento suelto de la casa (sin registroId) no genera ningún aviso', async () => {
  const owner = await crearUsuario();
  const { casaId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'nuevo' });

  const ref = await db.collection('casas').doc(casaId).collection('documentos').add({
    url: 'https://x/manual.pdf', nombreArchivo: 'manual.pdf', tipo: 'manual',
    estadoIA: 'manual', creadoPorIA: false, createdBy: owner.uid,
  });

  await new Promise((r) => setTimeout(r, 3000));
  const notis = await leerNotificaciones(owner.uid);
  assert.equal(notis.some((n) => n.tipo?.startsWith('documento_anadido')), false);
  assert.ok(ref.id);
});

// Un solo aviso por acción (CEO, 2026-12-10): el adjunto de un cambio,
// presupuesto, fin de trabajo o pago no vuelve a avisar (la acción ya
// avisó), pero el historial sí lo recoge. `origen` lo escribe el cliente:
// si no cuadra con la acción real, avisa como siempre.
const { FieldValue } = require('firebase-admin/firestore');

function refRegistro(casaId, elementoId, registroId) {
  return db.collection('casas').doc(casaId).collection('elementos').doc(elementoId).collection('registros').doc(registroId);
}

async function esperarHistorialDocumento(casaId, elementoId, registroId, n = 1) {
  return esperarA(async () => {
    const h = await leerHistorial(casaId, elementoId, registroId);
    return h.filter((x) => x.entidad === 'documento').length >= n ? h : null;
  });
}

test('5. adjunto de un cambio real del profesional: historial sí, aviso de documento no', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'enCurso', profesionalUid: pro.uid });
  await refRegistro(casaId, elementoId, registroId).collection('cambiosAlcance').doc('c1').set({
    titulo: 'Válvula', estado: 'pendiente', creadoPorUid: pro.uid, createdAt: FieldValue.serverTimestamp(),
  });

  const docs = db.collection('casas').doc(casaId).collection('documentos');
  for (const n of [1, 2]) {
    await docs.add({
      url: `https://x/foto${n}.jpg`, nombreArchivo: `foto${n}.jpg`, tipo: 'otro', descripcionTrabajo: 'Cambio: Válvula',
      elementoId, registroId, estadoIA: 'confirmado', creadoPorIA: false, createdBy: pro.uid,
      origen: 'cambio', origenId: 'c1',
    });
  }

  await esperarHistorialDocumento(casaId, elementoId, registroId, 2);
  await new Promise((r) => setTimeout(r, 1500));
  const notis = await leerNotificaciones(owner.uid);
  assert.equal(notis.some((n) => n.tipo === 'documento_anadido_cliente'), false);
});

test('6. origen inventado (el cambio no existe o es de otro): avisa como siempre', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'enCurso', profesionalUid: pro.uid });
  await refRegistro(casaId, elementoId, registroId).collection('cambiosAlcance').doc('ajeno').set({
    titulo: 'Otro', estado: 'pendiente', creadoPorUid: owner.uid, createdAt: FieldValue.serverTimestamp(),
  });

  const docs = db.collection('casas').doc(casaId).collection('documentos');
  await docs.add({
    url: 'https://x/a.pdf', nombreArchivo: 'a.pdf', tipo: 'otro',
    elementoId, registroId, estadoIA: 'manual', creadoPorIA: false, createdBy: pro.uid,
    origen: 'cambio', origenId: 'no-existe',
  });
  await docs.add({
    url: 'https://x/b.pdf', nombreArchivo: 'b.pdf', tipo: 'otro',
    elementoId, registroId, estadoIA: 'manual', creadoPorIA: false, createdBy: pro.uid,
    origen: 'cambio', origenId: 'ajeno',
  });

  const notis = await esperarA(async () => {
    const n = (await leerNotificaciones(owner.uid)).filter((x) => x.tipo === 'documento_anadido_cliente');
    return n.length >= 2 ? n : null;
  });
  assert.equal(notis.length, 2);
});

test('7. fotos de «Terminar trabajo»: sin aviso de documento si son las del registro', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'pendienteConfirmacion', profesionalUid: pro.uid });
  await refRegistro(casaId, elementoId, registroId).update({ fotosFinalizacion: ['https://x/fin_1.jpg'] });

  await db.collection('casas').doc(casaId).collection('documentos').add({
    url: 'https://x/fin_1.jpg', nombreArchivo: 'fin_1.jpg', tipo: 'otro', descripcionTrabajo: 'Fin de trabajo',
    elementoId, registroId, estadoIA: 'confirmado', creadoPorIA: false, createdBy: pro.uid, origen: 'finTrabajo',
  });

  await esperarHistorialDocumento(casaId, elementoId, registroId);
  await new Promise((r) => setTimeout(r, 1500));
  const notis = await leerNotificaciones(owner.uid);
  assert.equal(notis.some((n) => n.tipo === 'documento_anadido_cliente'), false);
});

test('8. justificante de un pago del propietario: sin aviso de documento al profesional', async () => {
  const owner = await crearUsuario();
  const pro = await crearUsuario();
  const { casaId, elementoId, registroId } = await sembrarRegistro({ ownerUid: owner.uid, estado: 'enCurso', profesionalUid: pro.uid });
  await refRegistro(casaId, elementoId, registroId).collection('pagos').doc('pg1').set({
    importe: 50, comprobante: 'https://x/recibo.jpg', createdBy: owner.uid, createdAt: FieldValue.serverTimestamp(),
  });

  await db.collection('casas').doc(casaId).collection('documentos').add({
    url: 'https://x/recibo.jpg', nombreArchivo: 'recibo.jpg', tipo: 'justificante', descripcionTrabajo: 'Pago: Señal',
    elementoId, registroId, estadoIA: 'confirmado', creadoPorIA: false, createdBy: owner.uid,
    origen: 'pago', origenId: 'pg1',
  });

  await esperarHistorialDocumento(casaId, elementoId, registroId);
  await new Promise((r) => setTimeout(r, 1500));
  const notis = await leerNotificaciones(pro.uid);
  assert.equal(notis.some((n) => n.tipo === 'documento_anadido_profesional'), false);
  // El aviso propio del pago (onPagoCreado) sí llega.
  assert.ok(await esperarA(async () => (await leerNotificaciones(pro.uid)).some((n) => n.tipo === 'pago_registrado')));
});
