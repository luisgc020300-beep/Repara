// firestore-tests/citas_propias.test.js
//
// Citas propias del propietario (CEO, 2027-01-02): en un trabajo sin
// profesional de Repara, el propietario apunta él mismo la cita que le
// dieron por WhatsApp. Viven en casas/{cid}/citas: solo los miembros de la
// casa las leen y gestionan, nunca un profesional ni otra casa, y nadie
// puede cambiar su autor ni el trabajo al que pertenecen.
//
// Ejecutar: npm run test:emulator (desde esta carpeta).
const test = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const {
  doc, getDoc, setDoc, updateDoc, deleteDoc, collection, getDocs, query, where, serverTimestamp, Timestamp, deleteField,
} = require('firebase/firestore');

const { describe, it, before, after, beforeEach } = test;

let testEnv;

const OWNER_A = 'owner-a';
const MIEMBRO_A2 = 'miembro-a2';
const OWNER_B = 'owner-b';
const PRO = 'profesional-x';

const CASA_A = 'casa-a';
const CASA_B = 'casa-b';
const ELEMENTO_A1 = 'elemento-a1';
const REGISTRO_A1 = 'registro-a1'; // sin profesional
const REGISTRO_A2 = 'registro-a2'; // con PRO asignado
const ELEMENTO_B1 = 'elemento-b1';
const REGISTRO_B1 = 'registro-b1';

function as(uid) {
  return testEnv.authenticatedContext(uid).firestore();
}

function citaNueva(uid, extra = {}) {
  return {
    titulo: 'El fontanero viene a revisar',
    fecha: Timestamp.fromDate(new Date('2027-01-08T10:00:00Z')),
    todoElDia: false,
    casaId: CASA_A,
    elementoId: ELEMENTO_A1,
    registroId: REGISTRO_A1,
    registroTitulo: 'Fuga en el baño',
    completada: false,
    propia: true,
    creadaPor: uid,
    createdAt: serverTimestamp(),
    ...extra,
  };
}

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: 'repara-reglas-citas-propias',
    firestore: {
      rules: fs.readFileSync(path.resolve(__dirname, '..', 'firestore.rules'), 'utf8'),
      host: '127.0.0.1',
      port: Number(process.env.REPARA_TEST_FIRESTORE_PORT || 8080),
    },
  });
});

after(async () => {
  await testEnv.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'casas', CASA_A), { nombre: 'Casa A', ownerUid: OWNER_A, members: [OWNER_A, MIEMBRO_A2] });
    await setDoc(doc(db, 'casas', CASA_B), { nombre: 'Casa B', ownerUid: OWNER_B, members: [OWNER_B] });
    await setDoc(doc(db, `casas/${CASA_A}/elementos`, ELEMENTO_A1), { nombre: 'Baño' });
    await setDoc(doc(db, `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), {
      titulo: 'Fuga en el baño', estado: 'enCurso', esConProfesional: false,
    });
    await setDoc(doc(db, `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A2), {
      titulo: 'Caldera', estado: 'enCurso', esConProfesional: true, profesionalUid: PRO,
    });
    await setDoc(doc(db, `casas/${CASA_B}/elementos`, ELEMENTO_B1), { nombre: 'Cocina' });
    await setDoc(doc(db, `casas/${CASA_B}/elementos/${ELEMENTO_B1}/registros`, REGISTRO_B1), {
      titulo: 'Grifo', estado: 'enCurso',
    });
    // Una cita propia ya apuntada por OWNER_A en la casa A.
    await setDoc(doc(db, `casas/${CASA_A}/citas`, 'cita-1'), {
      ...citaNueva(OWNER_A),
      createdAt: Timestamp.now(),
    });
  });
});

describe('citas propias -- el propietario las crea, edita y borra', () => {
  it('ALLOW: un miembro crea una cita propia en un trabajo de su casa', async () => {
    await assertSucceeds(setDoc(doc(as(OWNER_A), `casas/${CASA_A}/citas`, 'nueva'), citaNueva(OWNER_A)));
  });

  it('ALLOW: otro miembro de la misma casa también puede apuntarla', async () => {
    await assertSucceeds(setDoc(doc(as(MIEMBRO_A2), `casas/${CASA_A}/citas`, 'nueva'), citaNueva(MIEMBRO_A2)));
  });

  it('ALLOW: un miembro lee las citas propias de su casa (consulta por trabajo)', async () => {
    await assertSucceeds(getDocs(query(collection(as(OWNER_A), `casas/${CASA_A}/citas`), where('registroId', '==', REGISTRO_A1))));
    await assertSucceeds(getDoc(doc(as(MIEMBRO_A2), `casas/${CASA_A}/citas`, 'cita-1')));
  });

  it('ALLOW: un miembro cambia fecha, hora y nota', async () => {
    await assertSucceeds(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/citas`, 'cita-1'), {
      fecha: Timestamp.fromDate(new Date('2027-01-09T17:30:00Z')),
      titulo: 'Cambia a la tarde',
      todoElDia: false,
    }));
  });

  it('ALLOW: un miembro borra una cita propia', async () => {
    await assertSucceeds(deleteDoc(doc(as(MIEMBRO_A2), `casas/${CASA_A}/citas`, 'cita-1')));
  });

  it('ALLOW: quitar la descripción al editar', async () => {
    await assertSucceeds(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/citas`, 'cita-1'), { descripcion: deleteField() }));
  });
});

describe('citas propias -- lo que nunca se permite', () => {
  it('DENY: crearla a nombre de otro (creadaPor ajeno)', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), `casas/${CASA_A}/citas`, 'nueva'), citaNueva(MIEMBRO_A2)));
  });

  it('DENY: crearla sin marca propia o marcada como compartida', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), `casas/${CASA_A}/citas`, 'a'), citaNueva(OWNER_A, { propia: false })));
    await assertFails(setDoc(doc(as(OWNER_A), `casas/${CASA_A}/citas`, 'b'), citaNueva(OWNER_A, { compartida: true })));
    await assertFails(setDoc(doc(as(OWNER_A), `casas/${CASA_A}/citas`, 'c'), citaNueva(OWNER_A, { estado: 'confirmada' })));
  });

  it('DENY: crearla en un trabajo que no existe en esa casa', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), `casas/${CASA_A}/citas`, 'nueva'),
      citaNueva(OWNER_A, { elementoId: ELEMENTO_B1, registroId: REGISTRO_B1 })));
  });

  it('DENY: casaId distinto de la casa de la ruta', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), `casas/${CASA_A}/citas`, 'nueva'), citaNueva(OWNER_A, { casaId: CASA_B })));
  });

  it('DENY: escribirse el recordatorio como ya enviado', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), `casas/${CASA_A}/citas`, 'nueva'),
      citaNueva(OWNER_A, { recordatorioEnviadoPara: 123 })));
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/citas`, 'cita-1'), { recordatorioEnviadoPara: 123 }));
  });

  it('DENY: cambiar el autor o moverla a otro trabajo', async () => {
    await assertFails(updateDoc(doc(as(MIEMBRO_A2), `casas/${CASA_A}/citas`, 'cita-1'), { creadaPor: MIEMBRO_A2 }));
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/citas`, 'cita-1'), { registroId: REGISTRO_A2 }));
  });

  it('DENY: un usuario de otra casa no las lee, ni crea ni borra', async () => {
    await assertFails(getDoc(doc(as(OWNER_B), `casas/${CASA_A}/citas`, 'cita-1')));
    await assertFails(getDocs(collection(as(OWNER_B), `casas/${CASA_A}/citas`)));
    await assertFails(setDoc(doc(as(OWNER_B), `casas/${CASA_A}/citas`, 'nueva'), citaNueva(OWNER_B)));
    await assertFails(deleteDoc(doc(as(OWNER_B), `casas/${CASA_A}/citas`, 'cita-1')));
  });

  it('DENY: un profesional (ni siquiera el asignado a otro trabajo de la casa) no ve las citas de la casa', async () => {
    await assertFails(getDoc(doc(as(PRO), `casas/${CASA_A}/citas`, 'cita-1')));
    await assertFails(getDocs(query(collection(as(PRO), `casas/${CASA_A}/citas`), where('registroId', '==', REGISTRO_A2))));
    await assertFails(updateDoc(doc(as(PRO), `casas/${CASA_A}/citas`, 'cita-1'), { titulo: 'x' }));
  });

  it('DENY: sin sesión no se lee nada', async () => {
    const anon = testEnv.unauthenticatedContext().firestore();
    await assertFails(getDoc(doc(anon, `casas/${CASA_A}/citas`, 'cita-1')));
  });
});
