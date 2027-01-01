// firestore-tests/matriz_relacion.test.js
//
// Auditoría QA 2027-01-01, parte B: quién puede qué en Firestore (documentos,
// fotos, citas, vivienda) desde la relación Pro-Hogar.
// Proyecto propio para no pisarse con rules.test.js si corren a la vez.
//
// npm run test:emulator solo ejecuta rules.test.js y storage.test.js. Este:
//   firebase emulators:exec --project repara-test --only firestore \
//     "node --test matriz_relacion.test.js" --config ../firebase.json
const test = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, updateDoc, deleteDoc } = require('firebase/firestore');

const { describe, it, before, after, beforeEach } = test;

const DUENO = 'dueno', MIEMBRO = 'miembro', PRO = 'pro', OTRO = 'otro-pro', EXTRANO = 'extrano';
const CASA = 'casa', EL = 'el', REG = 'reg';
const RUTA_REG = `casas/${CASA}/elementos/${EL}/registros/${REG}`;

let env;
const como = (uid) => env.authenticatedContext(uid).firestore();

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'repara-matriz-b',
    firestore: {
      rules: fs.readFileSync(path.resolve(__dirname, '..', 'firestore.rules'), 'utf8'),
      host: '127.0.0.1',
      port: Number(process.env.REPARA_TEST_FIRESTORE_PORT || 8080),
    },
  });
});
after(async () => env.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'casas', CASA), { nombre: 'C', ownerUid: DUENO, members: [DUENO, MIEMBRO] });
    await setDoc(doc(db, `casas/${CASA}/elementos/${EL}`), { nombre: 'E' });
    await setDoc(doc(db, RUTA_REG), { titulo: 'T', estado: 'enCurso', esConProfesional: true, profesionalUid: PRO });
    for (const [id, autor] of [['d-dueno', DUENO], ['d-pro', PRO]]) {
      await setDoc(doc(db, `casas/${CASA}/documentos/${id}`), { createdBy: autor, elementoId: EL, registroId: REG });
    }
    await setDoc(doc(db, `casas/${CASA}/documentos/d-general`), { createdBy: DUENO });
  });
});

describe('documentos: lectura por actor', () => {
  for (const uid of [DUENO, MIEMBRO, PRO]) {
    for (const d of ['d-dueno', 'd-pro']) {
      it(`ALLOW ${uid} lee ${d}`, async () => assertSucceeds(getDoc(doc(como(uid), `casas/${CASA}/documentos/${d}`))));
    }
  }
  for (const uid of [OTRO, EXTRANO]) {
    for (const d of ['d-dueno', 'd-pro', 'd-general']) {
      it(`DENY ${uid} lee ${d}`, async () => assertFails(getDoc(doc(como(uid), `casas/${CASA}/documentos/${d}`))));
    }
  }
  it('DENY Pro lee un documento general de la vivienda', async () => assertFails(getDoc(doc(como(PRO), `casas/${CASA}/documentos/d-general`))));
});

describe('documentos: editar y borrar', () => {
  for (const uid of [PRO, OTRO, EXTRANO]) {
    it(`DENY ${uid} edita o borra un documento (también el suyo)`, async () => {
      await assertFails(updateDoc(doc(como(uid), `casas/${CASA}/documentos/d-pro`), { importe: 1 }));
      await assertFails(deleteDoc(doc(como(uid), `casas/${CASA}/documentos/d-pro`)));
    });
  }
  it('DENY Pro mueve su documento fuera del trabajo', async () => assertFails(
    updateDoc(doc(como(PRO), `casas/${CASA}/documentos/d-pro`), { registroId: null })));
  it('ALLOW miembro borra un documento del dueño', async () => assertSucceeds(
    deleteDoc(doc(como(MIEMBRO), `casas/${CASA}/documentos/d-dueno`))));
});

describe('el profesional fuera de su trabajo', () => {
  it('DENY leer casa, elemento, habitaciones y contactos', async () => {
    for (const r of [`casas/${CASA}`, `casas/${CASA}/elementos/${EL}`, `casas/${CASA}/habitaciones/h`, `casas/${CASA}/contactos/c`]) {
      await assertFails(getDoc(doc(como(PRO), r)));
    }
  });
  for (const [campo, valor] of [['fotoUrls', ['x']], ['fotosCabecera', { urls: ['x'] }], ['titulo', 'x'], ['fecha', new Date()], ['tipo', 'nota']]) {
    it(`DENY Pro escribe «${campo}» en el trabajo`, async () => assertFails(updateDoc(doc(como(PRO), RUTA_REG), { [campo]: valor })));
  }
  it('DENY otro profesional lee los trabajos privados y clientes de un profesional', async () => {
    await assertFails(getDoc(doc(como(OTRO), `profesionales/${PRO}/trabajosPro/t`)));
    await assertFails(getDoc(doc(como(DUENO), `profesionales/${PRO}/clientesPro/c`)));
  });
});

describe('citas: nadie más que su profesional las escribe', () => {
  for (const uid of [DUENO, MIEMBRO, OTRO, EXTRANO]) {
    it(`DENY ${uid} crea o borra una cita en la agenda de Pro`, async () => {
      await assertFails(setDoc(doc(como(uid), `profesionales/${PRO}/citas/c`), { titulo: 'x' }));
      await assertFails(deleteDoc(doc(como(uid), `profesionales/${PRO}/citas/c`)));
    });
  }
});

describe('valoraciones', () => {
  // FALLO conocido: X5 (auditoría Firebase 2027-01-01)
  it('ALLOW el dueño consulta su valoración aunque todavía no exista (streamMiValoracion)', async () => {
    await assertSucceeds(getDoc(doc(como(DUENO), `valoraciones/${REG}_${DUENO}`)));
  });
});

describe('campos que deben ser del servidor', () => {
  // FALLO conocido: X7 (auditoría Firebase 2027-01-01)
  for (const [campo, valor] of [['esConProfesional', false], ['garantiaDeclaradaPor', { uid: PRO, nombre: 'x' }]]) {
    it(`DENY un miembro escribe «${campo}»`, async () => assertFails(updateDoc(doc(como(DUENO), RUTA_REG), { [campo]: valor })));
  }
});
