// functions-tests/matriz_dinero_comun.js
//
// Escenarios compartidos por matriz_dinero_*.test.js (auditoría QA «dinero»,
// 2027-01-01). No es un test (no acaba en .test.js).
const assert = require('node:assert/strict');
const { db, crearUsuario, llamar, sembrarRegistro, idUnico } = require('./helpers');

// Trabajo vinculado: propietario, segundo miembro, profesional asignado,
// otro profesional no asignado y un extraño.
async function escenario({ estado = 'nuevo', presupuesto = null, conProfesional = true, extra = {} } = {}) {
  const [owner, miembro, pro, otroPro, extrano] = await Promise.all(
    [crearUsuario(), crearUsuario(), crearUsuario(), crearUsuario(), crearUsuario()]);
  const ids = await sembrarRegistro({
    ownerUid: owner.uid, estado, presupuesto, profesionalUid: conProfesional ? pro.uid : null,
  });
  await db.collection('casas').doc(ids.casaId).set({ members: [owner.uid, miembro.uid] }, { merge: true });
  await regRef(ids).set({ esConProfesional: conProfesional, ...extra }, { merge: true });
  return { owner, miembro, pro, otroPro, extrano, ids };
}

function regRef({ casaId, elementoId, registroId }) {
  return db.collection('casas').doc(casaId).collection('elementos').doc(elementoId).collection('registros').doc(registroId);
}

const LINEA = (precio, extra = {}) => ({ descripcion: 'Trabajo', cantidad: 1, precioUnitario: precio, ivaPorcentaje: 0, ...extra });

// Crea (y por defecto envía) un presupuesto; devuelve su id.
async function presupuesto(ids, usuario, precio, { enviar = true } = {}) {
  const c = await llamar('crearPresupuesto', usuario.idToken, { ...ids, lineas: [LINEA(precio)] });
  assert.equal(c.error, undefined, JSON.stringify(c.error));
  const presupuestoId = c.result.presupuestoId;
  if (enviar) {
    const e = await llamar('enviarPresupuesto', usuario.idToken, { ...ids, presupuestoId });
    assert.equal(e.error, undefined, JSON.stringify(e.error));
  }
  return presupuestoId;
}

async function cambio(ids, pro, importeAdicional, titulo = 'Extra') {
  const r = await llamar('crearCambioAlcance', pro.idToken, { ...ids, titulo, importeAdicional, clientRequestId: idUnico('cambio') });
  assert.equal(r.error, undefined, JSON.stringify(r.error));
  return r.result.cambioAlcanceId;
}

function pagar(ids, usuario, importe, extra = {}) {
  return llamar('registrarPago', usuario.idToken, { ...ids, importe, fecha: Date.now(), ...extra });
}

async function leerDoc(ids, coleccion, id) {
  return (await regRef(ids).collection(coleccion).doc(id).get()).data();
}

module.exports = { escenario, regRef, LINEA, presupuesto, cambio, pagar, leerDoc };
