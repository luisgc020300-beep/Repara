// firestore-tests/matriz_relacion_storage.test.js
//
// Auditoría QA 2027-01-01, parte B: archivos (Storage) por actor.
// npm run test:emulator no lo incluye. Ejecutar:
//   firebase emulators:exec --project repara-test --only storage \
//     "node --test matriz_relacion_storage.test.js" --config ../firebase.json
const test = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');

const { describe, it, before, after, beforeEach } = test;

let env;
const ARCHIVO = 'casas/casa/documentos/porRegistro/el/reg/comprobante.pdf';
const como = (uid, claims = {}) => env.authenticatedContext(uid, claims).storage();
const dueno = () => como('dueno', { casaIds: ['casa'] });
const pro = () => como('pro', { registrosProId: ['reg'] });
const otro = () => como('otro', { registrosProId: ['reg-otro'] });

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'repara-matriz-b',
    storage: {
      rules: fs.readFileSync(path.resolve(__dirname, '..', 'storage.rules'), 'utf8'),
      host: '127.0.0.1',
      port: Number(process.env.REPARA_TEST_STORAGE_PORT || 9199),
    },
  });
});
after(async () => env.cleanup());
beforeEach(async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await ctx.storage().ref(ARCHIVO).putString('del dueño', 'raw');
  });
});

describe('archivo del trabajo subido por el dueño', () => {
  it('ALLOW dueño y Pro del trabajo lo leen', async () => {
    await assertSucceeds(dueno().ref(ARCHIVO).getDownloadURL());
    await assertSucceeds(pro().ref(ARCHIVO).getDownloadURL());
  });
  it('DENY otro profesional y un extraño: leer, escribir, borrar', async () => {
    for (const s of [otro(), como('extrano')]) {
      await assertFails(s.ref(ARCHIVO).getDownloadURL());
      await assertFails(s.ref(ARCHIVO).putString('x', 'raw'));
      await assertFails(s.ref(ARCHIVO).delete());
    }
  });
  // FALLO conocido: X3 (auditoría Firebase 2027-01-01)
  it('DENY Pro sobrescribe un archivo del dueño', async () => assertFails(pro().ref(ARCHIVO).putString('x', 'raw')));
  // FALLO conocido: X3
  it('DENY Pro borra un archivo del dueño', async () => assertFails(pro().ref(ARCHIVO).delete()));
  // FALLO conocido: MB-16
  it('DENY el permiso de un trabajo no abre la misma carpeta en otra vivienda', async () => assertFails(
    pro().ref('casas/otra-casa/documentos/porRegistro/el/reg/x.pdf').putString('x', 'raw')));
});

describe('tipo de archivo', () => {
  // FALLO conocido: MB-17
  it('DENY subir HTML como foto pública de perfil profesional', async () => assertFails(
    pro().ref('profesionales/pro/foto').putString('<script></script>', 'raw', { contentType: 'text/html' })));
});
