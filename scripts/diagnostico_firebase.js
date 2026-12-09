// scripts/diagnostico_firebase.js
//
// Diagnóstico de solo lectura del proyecto Firebase, lanzado desde GitHub
// Actions (workflow "Firebase ops", acción "diagnostico").
//
// IMPORTANTE: el repo es PÚBLICO, así que los logs de Actions también lo
// son. Este script NUNCA imprime correos completos, UIDs completos, nombres
// ni contenido de documentos: solo datos enmascarados y recuentos.
//
// Uso: node scripts/diagnostico_firebase.js (con GOOGLE_APPLICATION_CREDENTIALS)

const admin = require('firebase-admin');

const PROJECT_ID = process.env.FIREBASE_PROJECT || 'repara-hogar-app';
const BUCKET = process.env.FIREBASE_BUCKET || `${PROJECT_ID}.firebasestorage.app`;

admin.initializeApp({ projectId: PROJECT_ID, storageBucket: BUCKET });

const enmascararCorreo = (email) => {
  if (!email) return '(sin correo)';
  const [usuario, dominio] = email.split('@');
  return `${usuario.slice(0, 2)}***@${dominio}`;
};
const enmascararUid = (uid) => `${uid.slice(0, 6)}…`;

async function seccion(titulo, fn) {
  console.log(`\n=== ${titulo} ===`);
  try {
    await fn();
  } catch (e) {
    console.log(`ERROR: ${e.code || ''} ${e.message}`);
  }
}

(async () => {
  console.log(`Proyecto: ${PROJECT_ID}`);

  await seccion('Storage (bucket)', async () => {
    const [existe] = await admin.storage().bucket().exists();
    console.log(`Bucket ${BUCKET}: ${existe ? 'EXISTE' : 'NO EXISTE'}`);
    if (existe) {
      const [archivos] = await admin.storage().bucket().getFiles({ maxResults: 1000 });
      console.log(`Archivos (hasta 1000): ${archivos.length}`);
    }
  });

  await seccion('Firestore', async () => {
    const casas = await admin.firestore().collection('casas').count().get();
    const users = await admin.firestore().collection('users').count().get();
    console.log(`casas: ${casas.data().count} | users: ${users.data().count}`);
  });

  await seccion('Authentication (usuarios, enmascarados)', async () => {
    const { users } = await admin.auth().listUsers(1000);
    console.log(`Total usuarios: ${users.length}`);
    const sinClaims = [];
    for (const u of users) {
      const proveedores = u.providerData.map((p) => p.providerId).join(', ') || 'ninguno';
      const claims = u.customClaims || {};
      const nCasas = Array.isArray(claims.casaIds) ? claims.casaIds.length : 'SIN CLAIM';
      const nRegistros = Array.isArray(claims.registrosProId) ? claims.registrosProId.length : 'SIN CLAIM';
      const ultimoAcceso = u.metadata.lastSignInTime || 'nunca';
      console.log(
        `- ${enmascararCorreo(u.email)} (${enmascararUid(u.uid)}) | proveedores: ${proveedores} | ` +
          `casaIds: ${nCasas} | registrosProId: ${nRegistros} | deshabilitado: ${u.disabled} | último acceso: ${ultimoAcceso}`
      );
      if (nCasas === 'SIN CLAIM') sinClaims.push(u.uid);
    }

    // Comprueba si las claims coinciden con la membresía real en Firestore.
    console.log('\nCoherencia claims ↔ Firestore (casas.members):');
    for (const u of users) {
      const real = await admin.firestore().collection('casas').where('members', 'array-contains', u.uid).get();
      const enClaim = (u.customClaims && u.customClaims.casaIds) || [];
      const idsReales = real.docs.map((d) => d.id).sort();
      const coincide = JSON.stringify(idsReales) === JSON.stringify([...enClaim].sort());
      if (!coincide) {
        console.log(
          `  DESAJUSTE ${enmascararCorreo(u.email)}: es miembro de ${idsReales.length} casa(s), claim tiene ${enClaim.length}`
        );
      }
    }
    console.log(`Usuarios sin claim casaIds: ${sinClaims.length} (no podrán subir archivos a Storage)`);
  });

  console.log('\nDiagnóstico terminado.');
})();
