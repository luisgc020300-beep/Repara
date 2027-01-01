// firestore-tests/matriz_dinero.test.js
//
// Matriz QA «dinero» (2027-01-01): lo que las reglas deben negar por escritura
// directa y no cubría rules.test.js. OJO: el script «test» de package.json
// enumera los ficheros; hay que añadir este para que lo ejecute la CI.
const test = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, setDoc, updateDoc, deleteDoc, getDocs, collection } = require('firebase/firestore');

const { describe, it, before, after, beforeEach } = test;

const OWNER = 'm-owner';
const PRO = 'm-pro';
const OTRO_PRO = 'm-otro-pro';
const EXTRANO = 'm-extrano';
const REG = 'casas/m-casa/elementos/m-el/registros/m-reg';

let env;
before(async () => {
  env = await initializeTestEnvironment({
    // Proyecto propio: clearFirestore no pisa a rules.test.js si van a la vez.
    projectId: 'repara-reglas-matriz',
    firestore: {
      rules: fs.readFileSync(path.resolve(__dirname, '..', 'firestore.rules'), 'utf8'),
      host: '127.0.0.1',
      port: Number(process.env.REPARA_TEST_FIRESTORE_PORT || 8080),
    },
  });
});
after(async () => { await env.cleanup(); });
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'casas/m-casa'), { ownerUid: OWNER, members: [OWNER] });
    await setDoc(doc(db, 'casas/m-casa/elementos/m-el'), { nombre: 'E' });
    await setDoc(doc(db, REG), { estado: 'enCurso', esConProfesional: true, profesionalUid: PRO, presupuesto: 100, presupuestoAceptadoId: 'p1' });
    await setDoc(doc(db, `${REG}/presupuestos/p1`), { estado: 'aceptado', total: 100, creadoPorUid: PRO });
    await setDoc(doc(db, `${REG}/cambiosAlcance/c1`), { estado: 'pendiente', importeAdicional: 50, creadoPorUid: PRO });
    await setDoc(doc(db, `${REG}/pagos/g1`), { importe: 10, createdBy: OWNER });
    await setDoc(doc(db, `${REG}/historial/h1`), { entidad: 'pago' });
  });
});

const como = (uid) => env.authenticatedContext(uid).firestore();

describe('dinero: ni el propietario ni el profesional tocan los importes a mano', () => {
  it('DENY: aprobar o borrar un cambio, borrar un presupuesto o el historial', async () => {
    for (const uid of [OWNER, PRO]) {
      const db = como(uid);
      await assertFails(updateDoc(doc(db, `${REG}/cambiosAlcance/c1`), { estado: 'aprobado' }));
      await assertFails(deleteDoc(doc(db, `${REG}/cambiosAlcance/c1`)));
      await assertFails(deleteDoc(doc(db, `${REG}/presupuestos/p1`)));
      await assertFails(updateDoc(doc(db, `${REG}/presupuestos/p1`), { total: 1 }));
      await assertFails(deleteDoc(doc(db, `${REG}/historial/h1`)));
    }
  });
  it('DENY: el profesional no edita ni borra pagos, ni toca presupuesto, coste o presupuestoAceptadoId', async () => {
    const db = como(PRO);
    await assertFails(updateDoc(doc(db, `${REG}/pagos/g1`), { importe: 1000 }));
    await assertFails(deleteDoc(doc(db, `${REG}/pagos/g1`)));
    await assertFails(updateDoc(doc(db, REG), { presupuesto: 9999 }));
    await assertFails(updateDoc(doc(db, REG), { coste: 9999 }));
    await assertFails(updateDoc(doc(db, REG), { presupuestoAceptadoId: 'otro' }));
  });
  it('DENY: otro profesional y un extraño no listan pagos, presupuestos ni cambios', async () => {
    for (const uid of [OTRO_PRO, EXTRANO]) {
      for (const c of ['pagos', 'presupuestos', 'cambiosAlcance']) {
        await assertFails(getDocs(collection(como(uid), `${REG}/${c}`)));
      }
    }
  });
  it('ALLOW: el propietario y el profesional asignado listan los tres', async () => {
    for (const uid of [OWNER, PRO]) {
      for (const c of ['pagos', 'presupuestos', 'cambiosAlcance']) {
        await assertSucceeds(getDocs(collection(como(uid), `${REG}/${c}`)));
      }
    }
  });
});
