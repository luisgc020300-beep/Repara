// firestore-tests/rules.test.js
//
// Tests de seguridad de firestore.rules contra el Firebase Emulator Suite
// (auditoría de seguridad, octubre 2026). Cubre explícitamente los
// escenarios de ataque pedidos: usuario A contra vivienda de B, profesional
// contra registro/vivienda ajenos, manipulación de profesionalUid/ownerUid/
// estado/presupuesto, y aislamiento de invitaciones/pagos/documentos.
//
// Octubre 2026 -- reestructurado para la fusión Elemento/Trabajo/Evento en
// Elemento→Registro: lo que antes era casas/{cid}/trabajos/{tid} es ahora
// casas/{cid}/elementos/{eid}/registros/{rid}.
//
// Ejecutar: npm run test:emulator (desde esta carpeta) -- arranca el
// emulador de Firestore, corre los tests y lo para solo. Nunca toca el
// proyecto real: initializeTestEnvironment apunta siempre al emulador
// local (127.0.0.1:8080), nunca a repara-hogar-app.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, getDoc, setDoc, updateDoc, deleteDoc, collection, addDoc, query, where, orderBy, limit, getDocs, serverTimestamp } = require('firebase/firestore');

const { describe, it, before, after, beforeEach } = test;

let testEnv;

// IDs reutilizados en todo el fichero -- dos casas distintas (A y B), con
// un propietario cada una, un profesional asignado a un registro de la
// casa A, y un usuario externo sin relación con ninguna de las dos.
const OWNER_A = 'owner-a';
const OWNER_B = 'owner-b';
const MIEMBRO_A2 = 'miembro-a2'; // segundo miembro de la casa A, no la creó
const PRO = 'profesional-x';
const PRO_AJENO = 'profesional-y';
const EXTRANO = 'usuario-externo';

const CASA_A = 'casa-a';
const CASA_B = 'casa-b';
const ELEMENTO_A1 = 'elemento-a1';
const ELEMENTO_B1 = 'elemento-b1';
const REGISTRO_A1 = 'registro-a1'; // asignado a PRO
const REGISTRO_A2 = 'registro-a2'; // sin profesional asignado, solo de OWNER_A
const REGISTRO_B1 = 'registro-b1'; // de la casa B, sin relación con PRO
const ELEMENTO_ARCHIVADO = 'elemento-archivado'; // archivado (auditoría R5)

before(async () => {
  testEnv = await initializeTestEnvironment({
    projectId: 'repara-reglas-test',
    firestore: {
      rules: fs.readFileSync(path.resolve(__dirname, '..', 'firestore.rules'), 'utf8'),
      host: '127.0.0.1',
      // Overridable (auditoría R5, octubre 2026) -- mismo motivo que
      // functions-tests/helpers.js: un proceso del emulador que no termina
      // limpio deja el puerto por defecto ocupado para el siguiente intento.
      port: Number(process.env.REPARA_TEST_FIRESTORE_PORT || 8080),
    },
  });
});

after(async () => {
  await testEnv.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  // Datos base sembrados saltándose las reglas (como lo haría una Cloud
  // Function con Admin SDK) -- los tests comprueban las reglas, no cómo se
  // crean los datos de partida.
  await testEnv.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'casas', CASA_A), {
      nombre: 'Casa A', ownerUid: OWNER_A, members: [OWNER_A, MIEMBRO_A2], memberProfiles: {}, joinCode: 'AAAAAA',
    });
    await setDoc(doc(db, 'casas', CASA_B), {
      nombre: 'Casa B', ownerUid: OWNER_B, members: [OWNER_B], memberProfiles: {}, joinCode: 'BBBBBB',
    });
    await setDoc(doc(db, `casas/${CASA_A}/elementos`, ELEMENTO_A1), { nombre: 'Elemento A1' });
    await setDoc(doc(db, `casas/${CASA_B}/elementos`, ELEMENTO_B1), { nombre: 'Elemento B1' });
    await setDoc(doc(db, `casas/${CASA_A}/elementos`, ELEMENTO_ARCHIVADO), {
      nombre: 'Elemento archivado', archivado: true, archivadoAt: new Date(), archivadoPorUid: OWNER_A,
    });
    await setDoc(doc(db, `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), {
      casaId: CASA_A, titulo: 'Registro A1', tipo: 'averia', esConProfesional: true, estado: 'nuevo', profesionalUid: PRO, presupuesto: 100,
    });
    await setDoc(doc(db, `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A2), {
      casaId: CASA_A, titulo: 'Registro A2', tipo: 'averia', esConProfesional: false, estado: 'nuevo', profesionalUid: null,
    });
    await setDoc(doc(db, `casas/${CASA_B}/elementos/${ELEMENTO_B1}/registros`, REGISTRO_B1), {
      casaId: CASA_B, titulo: 'Registro B1', tipo: 'averia', esConProfesional: false, estado: 'nuevo', profesionalUid: null,
    });
    await setDoc(doc(db, `casas/${CASA_A}/documentos`, 'doc-a1'), { elementoId: ELEMENTO_A1, registroId: REGISTRO_A1, nombreArchivo: 'factura.pdf' });
    await setDoc(doc(db, `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/presupuestos`, 'pres-a1'), { estado: 'enviado', creadoPorUid: PRO, total: 100 });
    await setDoc(doc(db, `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/pagos`, 'pago-a1'), { importe: 50, fecha: new Date(), createdBy: OWNER_A });
    await setDoc(doc(db, `casas/${CASA_A}/resumen`, 'pendientes'), { registros: [], actualizadoEn: new Date() });
    await setDoc(doc(db, 'notificaciones', 'notif-owner-a'), { uid: OWNER_A, tipo: 'presupuesto_enviado', titulo: 't', cuerpo: 'c', leida: false });
    await setDoc(doc(db, 'users', OWNER_A), { activeCasaId: CASA_A, casaIds: [CASA_A] });
    await setDoc(doc(db, 'profesionales', PRO), { nombreComercial: 'Fontanería X' });
    await setDoc(doc(db, 'invitaciones', 'inv-a1'), {
      propietarioUid: OWNER_A, profesionalUid: PRO, casaId: CASA_A, elementoId: ELEMENTO_A1, elementoNombre: 'Elemento A1',
      registroId: REGISTRO_A1, registroTitulo: 'Registro A1', casaNombre: 'Casa A', profesionalEmail: 'pro@x.com', estado: 'pendiente',
    });
    // Fase 2 (noviembre 2026) -- dirección inversa: el profesional invita,
    // el propietario responde.
    await setDoc(doc(db, 'invitacionesHogar', 'inv-hogar-1'), {
      propietarioUid: OWNER_A, profesionalUid: PRO, titulo: 'Trabajo privado', estado: 'pendiente',
    });
  });
});

function as(uid) {
  return uid ? testEnv.authenticatedContext(uid).firestore() : testEnv.unauthenticatedContext().firestore();
}

describe('casas -- aislamiento entre viviendas', () => {
  it('ALLOW: el propietario lee su propia casa', async () => {
    await assertSucceeds(getDoc(doc(as(OWNER_A), 'casas', CASA_A)));
  });

  it('DENY: usuario A no puede leer la vivienda de usuario B', async () => {
    await assertFails(getDoc(doc(as(OWNER_A), 'casas', CASA_B)));
  });

  it('DENY: un extraño sin ninguna relación no puede leer ninguna casa', async () => {
    await assertFails(getDoc(doc(as(EXTRANO), 'casas', CASA_A)));
  });

  it('DENY: un profesional asignado a un registro NO obtiene acceso a la vivienda completa', async () => {
    await assertFails(getDoc(doc(as(PRO), 'casas', CASA_A)));
  });

  it('DENY: un usuario no autenticado no puede leer ninguna casa', async () => {
    await assertFails(getDoc(doc(as(null), 'casas', CASA_A)));
  });

  it('DENY: un miembro no puede escribirse a sí mismo en members de otra casa (solo "nombre" es editable)', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), 'casas', CASA_A), { members: [OWNER_A, EXTRANO] }));
  });

  it('DENY: un miembro no puede cambiar ownerUid', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), 'casas', CASA_A), { ownerUid: EXTRANO }));
  });

  it('ALLOW: un miembro sí puede renombrar su casa', async () => {
    await assertSucceeds(updateDoc(doc(as(OWNER_A), 'casas', CASA_A), { nombre: 'Casa A renombrada' }));
  });

  it('DENY: nadie puede crear una casa directamente (solo createCasa, Cloud Function)', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), 'casas', 'casa-nueva'), { nombre: 'x', members: [OWNER_A] }));
  });
});

describe('registros -- acceso del propietario y del profesional asignado', () => {
  it('ALLOW: el propietario lee los registros de su elemento', async () => {
    await assertSucceeds(getDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1)));
  });

  it('ALLOW: el profesional asignado lee SU registro', async () => {
    await assertSucceeds(getDoc(doc(as(PRO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1)));
  });

  it('DENY: el profesional NO puede leer otro registro del MISMO elemento al que no está asignado', async () => {
    await assertFails(getDoc(doc(as(PRO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A2)));
  });

  it('DENY: el profesional no puede leer un registro de OTRA casa manipulando el id', async () => {
    await assertFails(getDoc(doc(as(PRO), `casas/${CASA_B}/elementos/${ELEMENTO_B1}/registros`, REGISTRO_B1)));
  });

  it('DENY: un usuario externo no puede leer ningún registro de la casa A', async () => {
    await assertFails(getDoc(doc(as(EXTRANO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1)));
  });

  it('DENY: un usuario (incluso miembro) no puede escribir profesionalUid directamente', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A2), { profesionalUid: PRO_AJENO }));
  });

  it('DENY: el propio profesional no puede reasignarse otro registro escribiendo profesionalUid', async () => {
    await assertFails(updateDoc(doc(as(PRO_AJENO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A2), { profesionalUid: PRO_AJENO }));
  });

  it('DENY: un miembro no puede marcar un registro como "terminado" con una escritura directa', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A2), { estado: 'terminado' }));
  });

  it('DENY: el profesional tampoco puede marcar su propio registro como "terminado" directamente', async () => {
    await assertFails(updateDoc(doc(as(PRO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { estado: 'terminado' }));
  });

  it('DENY: el profesional no puede escribir "presupuesto" directamente en el registro', async () => {
    await assertFails(updateDoc(doc(as(PRO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { presupuesto: 999999 }));
  });

  // Segunda auditoría de integridad económica (octubre 2026) -- DATA-3: el
  // miembro de la casa SÍ podía escribir "presupuesto" directo (el
  // profesional no, por el hasOnly(['estado']) de su rama, pero el
  // propietario/miembro no tenía esa restricción). Es el campo que usan
  // registrarPago/actualizarPago como techo económico -- si un miembro
  // puede inflarlo a mano, el límite deja de significar nada.
  it('DENY: un miembro (el propietario) tampoco puede escribir "presupuesto" directamente', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { presupuesto: 999999 }));
  });

  // DATA-3: "presupuestoAceptadoId" es la señal real (inmune a que se
  // resetee "estado" a mano) de que ya hay un presupuesto aceptado -- si
  // un miembro pudiera tocarlo, podría tanto borrarla (reabriendo el hueco)
  // como falsificarla.
  it('DENY: un miembro no puede escribir "presupuestoAceptadoId" directamente', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { presupuestoAceptadoId: 'pres-falso' }));
  });

  // "estado" SIGUE siendo editable a mano a propósito (ver
  // _estadosEditables en registro_detail_screen.dart/
  // registro_pro_detail_screen.dart -- un picker real para marcar
  // progreso), incluso para sacar un registro de 'presupuestado'. La
  // protección de DATA-3 no vive aquí: vive en que "presupuesto"/
  // "presupuestoAceptadoId" sean intocables (ver los dos tests de arriba)
  // y en que responderPresupuesto compruebe "presupuestoAceptadoId", no
  // "estado" (ver functions-tests/presupuestos.test.js, test 8, que
  // reproduce el escenario completo de la auditoría: aceptar A, resetear
  // estado a mano, intentar aceptar B).
  it('ALLOW: el propietario SÍ puede sacar un registro de "presupuestado" a mano (picker legítimo)', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { estado: 'presupuestado' }, { merge: true });
    });
    await assertSucceeds(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { estado: 'nuevo' }));
  });

  it('ALLOW: el profesional SÍ puede mover su registro a un estado no terminal (p.ej. "enCurso")', async () => {
    await assertSucceeds(updateDoc(doc(as(PRO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { estado: 'enCurso' }));
  });

  it('DENY: un profesional ajeno (sin asignar) no puede tocar el registro de otro profesional', async () => {
    await assertFails(updateDoc(doc(as(PRO_AJENO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { estado: 'enCurso' }));
  });

  // Modelo de dos pasos (auditoría de producto, octubre 2026): el profesional
  // no puede fingir que el propietario ya confirmó, y el propietario no
  // puede "deshacer" una confirmación pendiente sin pasar por
  // rechazarFinalizacionProfesional (que es quien avisa al profesional).
  it('DENY: el profesional no puede escribir "pendienteConfirmacion" directamente', async () => {
    await assertFails(updateDoc(doc(as(PRO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { estado: 'pendienteConfirmacion' }));
  });

  it('DENY: el propietario tampoco puede escribir "pendienteConfirmacion" directamente', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { estado: 'pendienteConfirmacion' }));
  });

  it('DENY: el propietario no puede sacar un registro de "pendienteConfirmacion" con una escritura directa', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { estado: 'pendienteConfirmacion' }, { merge: true });
    });
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { estado: 'enCurso' }));
  });

  it('DENY: el propietario no puede escribir "estadoPrevioAPendiente" directamente', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A1), { estadoPrevioAPendiente: 'enCurso' }));
  });

  // Eliminación directa DESHABILITADA (auditoría R8, octubre 2026, H3):
  // borrar este documento nunca limpiaba su propia foto en Storage ni los
  // documentos (ni sus archivos) que lo referencian por registroId -- el
  // menú de Flutter que la usaba ya no la llama (ver
  // registro_detail_screen.dart), pero esta regla es lo que de verdad
  // impide que una llamada directa del cliente (saltándose la UI) siga
  // pudiendo borrar el documento igual que antes.
  it('DENY: nadie puede borrar un registro directamente, ni siquiera el propietario', async () => {
    await assertFails(deleteDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`, REGISTRO_A2)));
  });

  // Auditoría de seguridad, octubre 2026: profesionalUid solo estaba
  // protegido en `update`, nunca en `create` -- un miembro podía crear el
  // registro YA con ese campo puesto, saltándose por completo el apretón
  // de manos de invitar/aceptar. (El bloqueo de "estado controlado" en
  // create que esta misma auditoría añadió se revirtió después -- ver el
  // test más abajo -- por romper la creación legítima de compras/notas
  // simples sin profesional.)
  it('ALLOW: un miembro crea un registro normal, sin profesionalUid ni estado controlado', async () => {
    await assertSucceeds(addDoc(collection(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`), { titulo: 'Nuevo', tipo: 'averia', esConProfesional: false, estado: 'nuevo' }));
  });

  it('DENY: un miembro no puede crear un registro con profesionalUid ya puesto', async () => {
    await assertFails(addDoc(collection(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`), { titulo: 'Colado', tipo: 'averia', esConProfesional: true, estado: 'nuevo', profesionalUid: PRO_AJENO }));
  });

  // Corregido (octubre 2026): una compra o nota simple sin profesional
  // (nuevo_elemento_screen.dart) crea su registro fundacional directamente
  // como "terminado" -- no hay profesional ni flujo de finalización que
  // saltarse, el registro nace y muere en el mismo estado. Bloquear esto
  // en "create" rompía esa alta legítima sin cerrar ningún hueco real: la
  // combinación peligrosa (estado cerrado + profesionalUid) ya está
  // cubierta por el test de arriba, que bloquea profesionalUid en create
  // sin importar el estado.
  it('ALLOW: un miembro crea un registro sin profesional ya "terminado" (compra/nota simple)', async () => {
    await assertSucceeds(addDoc(collection(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`), { titulo: 'Freidora nueva', tipo: 'compra', esConProfesional: false, estado: 'terminado' }));
  });

  // DATA-3 (segunda auditoría, octubre 2026): mismo criterio que
  // profesionalUid -- sin esto, un miembro podría crear el registro ya con
  // un "presupuesto"/"presupuestoAceptadoId" inventados, sin que ninguna
  // Cloud Function los haya puesto nunca.
  it('DENY: un miembro no puede crear un registro con "presupuesto" ya puesto', async () => {
    await assertFails(addDoc(collection(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`), { titulo: 'Colado', tipo: 'averia', esConProfesional: false, estado: 'nuevo', presupuesto: 500 }));
  });

  it('DENY: un miembro no puede crear un registro con "presupuestoAceptadoId" ya puesto', async () => {
    await assertFails(addDoc(collection(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros`), { titulo: 'Colado', tipo: 'averia', esConProfesional: false, estado: 'nuevo', presupuestoAceptadoId: 'pres-falso' }));
  });

  // Auditoría R5 (octubre 2026): "un elemento archivado no debe iniciar
  // trabajo nuevo sin restaurarse primero" -- comprobado aquí en servidor,
  // no solo en la UI de Flutter.
  it('DENY: no se puede crear ningún registro nuevo bajo un elemento archivado', async () => {
    await assertFails(addDoc(collection(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_ARCHIVADO}/registros`), { titulo: 'Intento sobre archivado', tipo: 'averia', esConProfesional: false, estado: 'terminado' }));
  });
});

describe('resumen -- banner de "pendientes" en Inicio (mantenido por Cloud Function)', () => {
  // Reemplaza la consulta collectionGroup('registros') descartada tras
  // validarla contra el emulador (ver firestore.rules) -- un único
  // documento de solo lectura, mantenido por onRegistroEstadoCambiado.
  it('ALLOW: un miembro lee el resumen de pendientes de su casa', async () => {
    await assertSucceeds(getDoc(doc(as(OWNER_A), `casas/${CASA_A}/resumen`, 'pendientes')));
  });

  it('DENY: un usuario externo no puede leer el resumen de pendientes de una casa ajena', async () => {
    await assertFails(getDoc(doc(as(EXTRANO), `casas/${CASA_A}/resumen`, 'pendientes')));
  });

  it('DENY: nadie escribe el resumen directamente, ni el propietario (solo la Cloud Function)', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), `casas/${CASA_A}/resumen`, 'pendientes'), { registros: [] }));
  });
});

describe('presupuestos y cambios de alcance -- siempre de solo lectura para el cliente', () => {
  it('ALLOW: el propietario lee los presupuestos de su registro', async () => {
    await assertSucceeds(getDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/presupuestos`, 'pres-a1')));
  });

  it('ALLOW: el profesional asignado lee los presupuestos de SU registro', async () => {
    await assertSucceeds(getDoc(doc(as(PRO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/presupuestos`, 'pres-a1')));
  });

  it('DENY: un profesional ajeno no puede leer presupuestos de un registro que no es suyo', async () => {
    await assertFails(getDoc(doc(as(PRO_AJENO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/presupuestos`, 'pres-a1')));
  });

  it('DENY: nadie puede escribir un presupuesto directamente, ni el propietario', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/presupuestos`, 'falso'), { total: 1 }));
  });

  it('DENY: el profesional no puede auto-aprobarse un presupuesto con una escritura directa', async () => {
    await assertFails(updateDoc(doc(as(PRO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/presupuestos`, 'pres-a1'), { estado: 'aceptado' }));
  });

  it('DENY: nadie puede escribir un cambio de alcance directamente', async () => {
    await assertFails(addDoc(collection(as(PRO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/cambiosAlcance`), { titulo: 'x', estado: 'pendiente' }));
  });
});

describe('historial -- append-only, mismo criterio de lectura que presupuestos/cambiosAlcance', () => {
  it('ALLOW: el propietario lee el historial de su registro', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/historial`, 'h1'), {
        actorUid: PRO, entidad: 'presupuesto', entidadId: 'pres-a1', accion: 'creado',
      });
    });
    await assertSucceeds(getDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/historial`, 'h1')));
  });

  it('ALLOW: el profesional asignado lee el historial de SU registro', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/historial`, 'h1'), { accion: 'creado' });
    });
    await assertSucceeds(getDoc(doc(as(PRO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/historial`, 'h1')));
  });

  it('DENY: un profesional ajeno no puede leer el historial de un registro que no es suyo', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/historial`, 'h1'), { accion: 'creado' });
    });
    await assertFails(getDoc(doc(as(PRO_AJENO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/historial`, 'h1')));
  });

  it('DENY: nadie puede escribir en el historial directamente, ni el propietario', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/historial`, 'falso'), { accion: 'manipulado' }));
  });

  it('DENY: un usuario externo no puede leer el historial de una casa ajena', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/historial`, 'h1'), { accion: 'creado' });
    });
    await assertFails(getDoc(doc(as(EXTRANO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/historial`, 'h1')));
  });
});

describe('citas compartidas -- lectura añadida para el propietario del trabajo, nunca escritura (noviembre 2026)', () => {
  it('ALLOW: el propietario del trabajo lee una cita compartida=true que enlaza su registro', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `profesionales/${PRO}/citas`, 'cita-1'), {
        titulo: 'Visita', fecha: new Date(), compartida: true,
        casaId: CASA_A, elementoId: ELEMENTO_A1, registroId: REGISTRO_A1,
      });
    });
    await assertSucceeds(getDoc(doc(as(OWNER_A), `profesionales/${PRO}/citas`, 'cita-1')));
  });

  it('ALLOW: otro miembro de la misma casa también la lee (no solo quien la creó)', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `profesionales/${PRO}/citas`, 'cita-1'), {
        titulo: 'Visita', fecha: new Date(), compartida: true,
        casaId: CASA_A, elementoId: ELEMENTO_A1, registroId: REGISTRO_A1,
      });
    });
    await assertSucceeds(getDoc(doc(as(MIEMBRO_A2), `profesionales/${PRO}/citas`, 'cita-1')));
  });

  it('DENY: el propietario NO lee una cita del mismo profesional que no está compartida', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `profesionales/${PRO}/citas`, 'cita-privada'), {
        titulo: 'Nota personal', fecha: new Date(), compartida: false,
        casaId: CASA_A, elementoId: ELEMENTO_A1, registroId: REGISTRO_A1,
      });
    });
    await assertFails(getDoc(doc(as(OWNER_A), `profesionales/${PRO}/citas`, 'cita-privada')));
  });

  it('DENY: un usuario externo (ni miembro de esa casa) no lee una cita compartida ajena', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `profesionales/${PRO}/citas`, 'cita-1'), {
        titulo: 'Visita', fecha: new Date(), compartida: true,
        casaId: CASA_A, elementoId: ELEMENTO_A1, registroId: REGISTRO_A1,
      });
    });
    await assertFails(getDoc(doc(as(OWNER_B), `profesionales/${PRO}/citas`, 'cita-1')));
  });

  it('DENY: el propietario no puede escribir ni editar la cita, ni siquiera para compartirla él mismo', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `profesionales/${PRO}/citas`, 'cita-privada'), {
        titulo: 'Nota personal', fecha: new Date(), compartida: false,
        casaId: CASA_A, elementoId: ELEMENTO_A1, registroId: REGISTRO_A1,
      });
    });
    await assertFails(updateDoc(doc(as(OWNER_A), `profesionales/${PRO}/citas`, 'cita-privada'), { compartida: true }));
  });

  it('ALLOW: el propio profesional sigue leyendo y escribiendo su agenda sin restricción', async () => {
    await assertSucceeds(setDoc(doc(as(PRO), `profesionales/${PRO}/citas`, 'cita-propia'), {
      titulo: 'Tarea', fecha: new Date(), compartida: false,
    }));
  });
});

describe('pagos -- create/update/delete solo vía Cloud Function', () => {
  // DATA-1 (auditoría de integridad económica, octubre 2026): create/update
  // pasaron de ser escritura directa del cliente a exigir Cloud Function
  // (registrarPago/actualizarPago), que valida el total acumulado contra el
  // presupuesto dentro de una transacción -- algo que estas reglas, al
  // evaluarse documento a documento, no pueden comprobar. delete se unió al
  // mismo criterio en la auditoría R8 (octubre 2026, hallazgo H4): borrar un
  // pago podía dejar un saldo pendiente en un elemento ya archivado, algo
  // que tampoco se puede comprobar documento a documento (exige leer el
  // presupuesto del registro, sumar el resto de pagos y el estado archivado
  // del elemento). Las tres son ahora `if false` sin excepción, pase lo que
  // pase en los datos; la lógica de "importe válido"/"quien creó puede
  // editar o borrar"/"el elemento está archivado" vive en las propias
  // Cloud Functions (ver functions-tests/payments.test.js para esos casos).
  it('DENY: ni siquiera el propietario puede crear un pago directo desde el cliente', async () => {
    await assertFails(addDoc(collection(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/pagos`), { importe: 10, fecha: new Date() }));
  });

  it('ALLOW: el profesional asignado lee los pagos de SU registro', async () => {
    await assertSucceeds(getDoc(doc(as(PRO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/pagos`, 'pago-a1')));
  });

  it('DENY: el profesional no puede crear pagos', async () => {
    await assertFails(addDoc(collection(as(PRO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/pagos`), { importe: 10, fecha: new Date() }));
  });

  it('DENY: un profesional ajeno no puede leer pagos de un registro que no es suyo', async () => {
    await assertFails(getDoc(doc(as(PRO_AJENO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/pagos`, 'pago-a1')));
  });

  it('DENY: un usuario externo no puede escribir pagos en una casa ajena', async () => {
    await assertFails(addDoc(collection(as(EXTRANO), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/pagos`), { importe: 10, fecha: new Date() }));
  });

  it('DENY: ni siquiera quien creó el pago puede editarlo directo desde el cliente', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/pagos`, 'pago-a1'), { concepto: 'Primera parte' }));
  });

  it('DENY: otro miembro de la misma casa tampoco puede borrar un pago que no creó él', async () => {
    await assertFails(deleteDoc(doc(as(MIEMBRO_A2), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/pagos`, 'pago-a1')));
  });

  // Auditoría R8 (octubre 2026, H4): antes de esto, quien creó el pago SÍ
  // podía borrarlo directamente -- ya no, ni siquiera él, porque decidir si
  // es seguro borrarlo (¿el elemento está archivado? ¿sigue cubriendo el
  // presupuesto sin este pago?) exige una Cloud Function (eliminarPago).
  it('DENY: ni siquiera quien creó el pago puede borrarlo directo desde el cliente', async () => {
    await assertFails(deleteDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos/${ELEMENTO_A1}/registros/${REGISTRO_A1}/pagos`, 'pago-a1')));
  });
});

describe('documentos -- acceso acotado al registro concreto del profesional', () => {
  it('ALLOW: el propietario lee los documentos de su casa', async () => {
    await assertSucceeds(getDoc(doc(as(OWNER_A), `casas/${CASA_A}/documentos`, 'doc-a1')));
  });

  it('ALLOW: el profesional asignado lee un documento ligado a SU registro', async () => {
    await assertSucceeds(getDoc(doc(as(PRO), `casas/${CASA_A}/documentos`, 'doc-a1')));
  });

  it('DENY: un profesional ajeno no puede leer un documento ligado a un registro que no es suyo', async () => {
    await assertFails(getDoc(doc(as(PRO_AJENO), `casas/${CASA_A}/documentos`, 'doc-a1')));
  });

  it('DENY: un usuario externo no puede leer documentos de una casa ajena', async () => {
    await assertFails(getDoc(doc(as(EXTRANO), `casas/${CASA_A}/documentos`, 'doc-a1')));
  });

  it('DENY: el profesional no puede modificar/borrar un documento, solo crear/leer', async () => {
    await assertFails(deleteDoc(doc(as(PRO), `casas/${CASA_A}/documentos`, 'doc-a1')));
  });

  // "Subido por el profesional / por el cliente" (diciembre 2026) se pinta
  // a partir de createdBy -- tiene que ser siempre quien lo creó.
  it('ALLOW: el profesional asignado crea un documento en SU registro firmado por él', async () => {
    await assertSucceeds(setDoc(doc(as(PRO), `casas/${CASA_A}/documentos`, 'doc-pro-ok'), {
      elementoId: ELEMENTO_A1, registroId: REGISTRO_A1, nombreArchivo: 'presupuesto.pdf', createdBy: PRO,
    }));
  });

  it('DENY: el profesional no puede atribuirle un documento al propietario (createdBy ajeno)', async () => {
    await assertFails(setDoc(doc(as(PRO), `casas/${CASA_A}/documentos`, 'doc-pro-falso'), {
      elementoId: ELEMENTO_A1, registroId: REGISTRO_A1, nombreArchivo: 'presupuesto.pdf', createdBy: OWNER_A,
    }));
  });

  it('DENY: el propietario no puede atribuirle un documento al profesional (createdBy ajeno)', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), `casas/${CASA_A}/documentos`, 'doc-owner-falso'), {
      elementoId: ELEMENTO_A1, registroId: REGISTRO_A1, nombreArchivo: 'factura.pdf', createdBy: PRO,
    }));
  });

  it('DENY: el propietario no puede cambiar el createdBy de un documento existente', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/documentos`, 'doc-a1'), { createdBy: PRO }));
  });

  // Bug real (diciembre 2026): la comprobación de duplicados al guardar un
  // documento consultaba TODA la casa y en Pro fallaba el guardado entero.
  it('DENY: el profesional no puede consultar todos los documentos de la casa', async () => {
    await assertFails(getDocs(query(collection(as(PRO), `casas/${CASA_A}/documentos`), where('proveedor', '==', 'Metalis'))));
  });

  it('ALLOW: el profesional consulta los documentos de SU registro (duplicados y listado de Pro)', async () => {
    await assertSucceeds(getDocs(query(collection(as(PRO), `casas/${CASA_A}/documentos`), where('elementoId', '==', ELEMENTO_A1), where('registroId', '==', REGISTRO_A1), where('proveedor', '==', 'Metalis'))));
    await assertSucceeds(getDocs(query(collection(as(PRO), `casas/${CASA_A}/documentos`), where('elementoId', '==', ELEMENTO_A1), where('registroId', '==', REGISTRO_A1))));
  });

  it('ALLOW: el propietario sigue pudiendo corregir los datos de un documento', async () => {
    await assertSucceeds(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/documentos`, 'doc-a1'), { proveedor: 'Metalis' }));
  });
});

describe('users -- cada usuario solo ve/edita su propio perfil', () => {
  it('ALLOW: el dueño lee su propio documento de usuario', async () => {
    await assertSucceeds(getDoc(doc(as(OWNER_A), 'users', OWNER_A)));
  });

  it('DENY: otro usuario no puede leer el documento de usuario ajeno (activeCasaId/casaIds)', async () => {
    await assertFails(getDoc(doc(as(EXTRANO), 'users', OWNER_A)));
  });

  it('DENY: otro usuario no puede escribir en el documento de usuario ajeno', async () => {
    await assertFails(updateDoc(doc(as(EXTRANO), 'users', OWNER_A), { activeCasaId: CASA_B }));
  });

  // CORRECCIÓN DE SEGURIDAD (P0, noviembre 2026): casaIds/registrosProRefs
  // alimentan los custom claims (sincronizarClaimsUid) que storage.rules usa
  // como única fuente de verdad de membresía -- ver el comentario junto a
  // estas reglas en firestore.rules. Antes de la corrección, el dueño podía
  // escribirse a mano un casaId ajeno aquí y, llamando a sincronizarClaims,
  // obtener acceso real a los documentos/fotos de esa casa en Storage.
  it('DENY (seguridad): el propio dueño no puede colarse un casaId ajeno a mano', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), 'users', OWNER_A), { casaIds: [CASA_A, CASA_B] }));
  });

  it('DENY (seguridad): el propio dueño no puede colarse un registroId ajeno a mano', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), 'users', OWNER_A), {
      registrosProRefs: [{ casaId: CASA_B, elementoId: ELEMENTO_B1, registroId: REGISTRO_B1 }],
    }));
  });

  it('ALLOW: el dueño sigue pudiendo editar otros campos legítimos de su perfil', async () => {
    await assertSucceeds(updateDoc(doc(as(OWNER_A), 'users', OWNER_A), { displayName: 'Ana García' }));
  });

  it('ALLOW: el alta inicial del perfil (casaIds vacío, sin registrosProRefs) sigue funcionando', async () => {
    await assertSucceeds(setDoc(doc(as(EXTRANO), 'users', EXTRANO), {
      displayName: 'usuario-externo', activeCasaId: null, casaIds: [], createdAt: new Date(),
    }));
  });

  it('DENY (seguridad): no se puede crear el perfil propio ya con un casaId ajeno dentro', async () => {
    await assertFails(setDoc(doc(as(EXTRANO), 'users', EXTRANO), {
      displayName: 'usuario-externo', activeCasaId: CASA_A, casaIds: [CASA_A], createdAt: new Date(),
    }));
  });

  it('DENY (seguridad): no se puede crear el perfil propio ya con registrosProRefs dentro', async () => {
    await assertFails(setDoc(doc(as(EXTRANO), 'users', EXTRANO), {
      displayName: 'usuario-externo', activeCasaId: null, casaIds: [], registrosProRefs: [], createdAt: new Date(),
    }));
  });
});

// Fundador de Repara Hogar (2027-01-02): la marca users/{uid}.fundador, el
// contador config/fundador y el registro comprasFundador solo los escribe
// verificarCompraFundador (Admin SDK).
describe('fundador -- solo lo escribe el servidor', () => {
  const marca = { desde: new Date(), purchaseTokenHash: 'x', orderId: 'GPA.1' };

  it('DENY: el dueño no puede marcarse Fundador en su perfil', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), 'users', OWNER_A), { fundador: marca }));
  });

  it('DENY: no se puede crear el perfil propio ya como Fundador', async () => {
    await assertFails(setDoc(doc(as(EXTRANO), 'users', EXTRANO), {
      displayName: 'x', activeCasaId: null, casaIds: [], fundador: marca,
    }));
  });

  it('DENY: un Fundador no puede quitarse ni cambiar la marca a mano', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), 'users', OWNER_A), { fundador: marca });
    });
    await assertFails(updateDoc(doc(as(OWNER_A), 'users', OWNER_A), { fundador: { ...marca, orderId: 'otro' } }));
    await assertSucceeds(updateDoc(doc(as(OWNER_A), 'users', OWNER_A), { displayName: 'Ana' }));
  });

  it('ALLOW: cualquier usuario con sesión lee las plazas; DENY sin sesión', async () => {
    await assertSucceeds(getDoc(doc(as(EXTRANO), 'config', 'fundador')));
    await assertFails(getDoc(doc(as(null), 'config', 'fundador')));
  });

  it('DENY: nadie escribe el contador de plazas ni lee otros config', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), 'config', 'fundador'), { plazasTotales: 20, vendidas: 0 }));
    await assertFails(updateDoc(doc(as(OWNER_A), 'config', 'fundador'), { vendidas: 0 }));
    await assertFails(getDoc(doc(as(OWNER_A), 'config', 'otro')));
  });

  it('DENY: nadie lee ni escribe comprasFundador', async () => {
    await assertFails(getDoc(doc(as(OWNER_A), 'comprasFundador', 'abc')));
    await assertFails(setDoc(doc(as(OWNER_A), 'comprasFundador', 'abc'), { uid: OWNER_A }));
  });
});

// Aceptación de Términos/Privacidad (feat/legal-nativo, diciembre 2026):
// el propio usuario la guarda en users/{uid} (merge), con la fecha del
// servidor y los cuatro campos bien formados.
describe('users -- aceptación de Términos y Privacidad', () => {
  const aceptacion = (app = 'hogar') => ({
    terminosVersion: '2026-12-10',
    privacidadVersion: '2026-12-10',
    terminosAceptadosEn: serverTimestamp(),
    app,
  });

  it('ALLOW: cuenta nueva (sin documento) guarda su aceptación', async () => {
    await assertSucceeds(setDoc(doc(as(EXTRANO), 'users', EXTRANO), aceptacion('pro'), { merge: true }));
  });

  it('ALLOW: cuenta existente guarda su aceptación sin tocar el resto', async () => {
    await assertSucceeds(setDoc(doc(as(OWNER_A), 'users', OWNER_A), aceptacion('hogar'), { merge: true }));
  });

  it('ALLOW: volver a aceptar (versión nueva) con fecha del servidor', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'users', OWNER_A), {
        terminosVersion: '2026-01-01', privacidadVersion: '2026-01-01', terminosAceptadosEn: new Date(0), app: 'hogar',
      }, { merge: true });
    });
    await assertSucceeds(setDoc(doc(as(OWNER_A), 'users', OWNER_A), aceptacion('pro'), { merge: true }));
  });

  it('ALLOW: con la aceptación ya guardada, editar otros campos no exige reenviarla', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'users', OWNER_A), {
        terminosVersion: '2026-12-10', privacidadVersion: '2026-12-10', terminosAceptadosEn: new Date(), app: 'hogar',
      }, { merge: true });
    });
    await assertSucceeds(updateDoc(doc(as(OWNER_A), 'users', OWNER_A), { displayName: 'Ana García' }));
  });

  it('DENY: fecha de aceptación elegida por el cliente (no request.time)', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), 'users', OWNER_A), {
      ...aceptacion(), terminosAceptadosEn: new Date('2020-01-01'),
    }, { merge: true }));
    await assertFails(setDoc(doc(as(EXTRANO), 'users', EXTRANO), {
      ...aceptacion(), terminosAceptadosEn: new Date('2020-01-01'),
    }));
  });

  it('DENY: app distinta de hogar/pro', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), 'users', OWNER_A), aceptacion('otra'), { merge: true }));
  });

  it('DENY: versión que no es texto o falta una de las dos', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), 'users', OWNER_A), { ...aceptacion(), terminosVersion: 20261210 }, { merge: true }));
    const { privacidadVersion, ...sinPrivacidad } = aceptacion();
    await assertFails(setDoc(doc(as(EXTRANO), 'users', EXTRANO), sinPrivacidad));
  });

  it('DENY: cambiar solo la versión sin nueva fecha del servidor', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'users', OWNER_A), {
        terminosVersion: '2026-01-01', privacidadVersion: '2026-01-01', terminosAceptadosEn: new Date(0), app: 'hogar',
      }, { merge: true });
    });
    await assertFails(updateDoc(doc(as(OWNER_A), 'users', OWNER_A), {
      terminosVersion: '2026-12-10', privacidadVersion: '2026-12-10',
    }));
  });

  it('DENY: nadie guarda la aceptación en el documento de otro usuario', async () => {
    await assertFails(setDoc(doc(as(EXTRANO), 'users', OWNER_A), aceptacion(), { merge: true }));
  });
});

describe('profesionales -- cada profesional solo ve/edita su propia ficha', () => {
  it('ALLOW: el propio profesional lee su ficha', async () => {
    await assertSucceeds(getDoc(doc(as(PRO), 'profesionales', PRO)));
  });

  it('DENY: otro profesional no puede leer la ficha de un profesional ajeno', async () => {
    await assertFails(getDoc(doc(as(PRO_AJENO), 'profesionales', PRO)));
  });

  it('DENY: un propietario no puede leer directamente la ficha de un profesional (solo vía invitarProfesional)', async () => {
    await assertFails(getDoc(doc(as(OWNER_A), 'profesionales', PRO)));
  });

  // Mejora de perfiles, noviembre 2026 (corrección de revisión automática
  // de seguridad): fotoUrl se copia tal cual a profesionalesPublico/{uid}
  // (ver functions/index.js) y el cliente la pinta con NetworkImage --
  // tiene que ser exactamente la URL de descarga de la propia foto de ESE
  // profesional en Storage, nunca un dominio ajeno ni la foto de otro uid.
  describe('fotoUrl/descripcion -- validadas en la propia escritura (defensa en profundidad)', () => {
    const urlValida = `https://firebasestorage.googleapis.com/v0/b/repara-reglas-test.appspot.com/o/profesionales%2F${PRO}%2Ffoto?alt=media&token=abc-123`;

    it('ALLOW: el propio profesional guarda la URL de descarga real de SU foto', async () => {
      await assertSucceeds(updateDoc(doc(as(PRO), 'profesionales', PRO), { fotoUrl: urlValida }));
    });

    it('ALLOW: el propio profesional borra su foto (null)', async () => {
      await assertSucceeds(updateDoc(doc(as(PRO), 'profesionales', PRO), { fotoUrl: null }));
    });

    it('DENY: una URL de un dominio ajeno (posible rastreo/fuga de IP de quien vea el perfil)', async () => {
      await assertFails(updateDoc(doc(as(PRO), 'profesionales', PRO), { fotoUrl: 'https://evil.example.com/track.png' }));
    });

    it('DENY: la URL de descarga real, pero de la foto de OTRO profesional', async () => {
      const urlDeOtro = `https://firebasestorage.googleapis.com/v0/b/repara-reglas-test.appspot.com/o/profesionales%2F${PRO_AJENO}%2Ffoto?alt=media&token=abc-123`;
      await assertFails(updateDoc(doc(as(PRO), 'profesionales', PRO), { fotoUrl: urlDeOtro }));
    });

    it('ALLOW: una descripción de longitud normal', async () => {
      await assertSucceeds(updateDoc(doc(as(PRO), 'profesionales', PRO), { descripcion: 'Más de 10 años de experiencia.' }));
    });

    it('DENY: una descripción de más de 500 caracteres', async () => {
      await assertFails(updateDoc(doc(as(PRO), 'profesionales', PRO), { descripcion: 'x'.repeat(501) }));
    });
  });
});

describe('invitaciones -- solo las dos partes implicadas pueden leerla, y nadie la escribe directamente', () => {
  it('ALLOW: el propietario que invitó lee la invitación', async () => {
    await assertSucceeds(getDoc(doc(as(OWNER_A), 'invitaciones', 'inv-a1')));
  });

  it('ALLOW: el profesional invitado lee la invitación', async () => {
    await assertSucceeds(getDoc(doc(as(PRO), 'invitaciones', 'inv-a1')));
  });

  it('DENY: un tercero sin relación no puede leer la invitación', async () => {
    await assertFails(getDoc(doc(as(EXTRANO), 'invitaciones', 'inv-a1')));
  });

  it('DENY: un profesional ajeno (no invitado) no puede leer la invitación', async () => {
    await assertFails(getDoc(doc(as(PRO_AJENO), 'invitaciones', 'inv-a1')));
  });

  // Corrección de seguridad (noviembre 2026, apropiación de trabajos): antes
  // este caso era ALLOW -- el profesional invitado podía escribir "estado"
  // con CUALQUIER valor, incluido devolver a 'pendiente' una invitación ya
  // cancelada/rechazada/aceptada y luego aceptarla con responderInvitacion,
  // sobrescribiendo al profesional que ya tenía asignado el registro. Ningún
  // cliente escribe aquí: aceptar/rechazar pasa siempre por
  // responderInvitacion (Cloud Function, Admin SDK).
  it('DENY: el profesional invitado no puede cambiar "estado" directamente (solo vía responderInvitacion)', async () => {
    await assertFails(updateDoc(doc(as(PRO), 'invitaciones', 'inv-a1'), { estado: 'aceptada' }));
  });

  it('DENY: el profesional no puede reactivar una invitación cancelada (cancelada -> pendiente)', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), 'invitaciones', 'inv-a1'), { estado: 'cancelada' });
    });
    await assertFails(updateDoc(doc(as(PRO), 'invitaciones', 'inv-a1'), { estado: 'pendiente' }));
  });

  it('DENY: el profesional no puede reactivar una invitación que él mismo rechazó (rechazada -> pendiente)', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), 'invitaciones', 'inv-a1'), { estado: 'rechazada' });
    });
    await assertFails(updateDoc(doc(as(PRO), 'invitaciones', 'inv-a1'), { estado: 'pendiente' }));
  });

  it('DENY: el propietario que invitó no puede cambiar el estado de la invitación (solo responde el profesional)', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), 'invitaciones', 'inv-a1'), { estado: 'aceptada' }));
  });

  it('DENY: un profesional ajeno no puede responder una invitación que no es suya', async () => {
    await assertFails(updateDoc(doc(as(PRO_AJENO), 'invitaciones', 'inv-a1'), { estado: 'aceptada' }));
  });
});

// Bug real reportado por el CEO (noviembre 2026): el botón de invitar (tanto
// desde Cercanos como desde Contactos) no hacía nada -- ni mensaje de error
// ni la hoja de selección. Causa: InvitacionService.streamUltimaInvitacionDe
// (usada por eventosDisponiblesParaInvitar para evitar invitaciones
// duplicadas, ver contacto_acciones.dart) consulta 'invitaciones' filtrando
// solo por registroId, sin ningún where sobre el propio uid -- la regla de
// arriba (propietarioUid == auth.uid || profesionalUid == auth.uid) no se
// puede demostrar únicamente a partir de esa consulta, así que Firestore
// deniega la consulta ENTERA con permission-denied en vez de filtrar en
// silencio (la regla de LIST/QUERY es estructural, no se evalúa documento a
// documento). Como ninguna función de la cadena (eventosDisponiblesParaInvitar
// -> elegirEventoParaInvitar -> _invitar) atrapaba este error concreto, la
// excepción quedaba sin capturar y no se veía nada en pantalla.
describe('invitaciones -- consulta "última invitación de este registro" (streamUltimaInvitacionDe)', () => {
  it('DENY (bug real): sin filtrar también por el propio uid, ni el propio propietario puede hacer esta consulta', async () => {
    await assertFails(getDocs(query(
      collection(as(OWNER_A), 'invitaciones'),
      where('registroId', '==', REGISTRO_A1),
      orderBy('createdAt', 'desc'),
      limit(1),
    )));
  });

  it('ALLOW (corrección): añadiendo where("propietarioUid", "==", miUid) la misma consulta sí es válida', async () => {
    await assertSucceeds(getDocs(query(
      collection(as(OWNER_A), 'invitaciones'),
      where('registroId', '==', REGISTRO_A1),
      where('propietarioUid', '==', OWNER_A),
      orderBy('createdAt', 'desc'),
      limit(1),
    )));
  });
});

describe('invitacionesHogar -- dirección inversa (Fase 2): el profesional invita, el propietario responde', () => {
  it('ALLOW: el propietario invitado lee la invitación', async () => {
    await assertSucceeds(getDoc(doc(as(OWNER_A), 'invitacionesHogar', 'inv-hogar-1')));
  });

  it('ALLOW: el profesional que invitó lee la invitación', async () => {
    await assertSucceeds(getDoc(doc(as(PRO), 'invitacionesHogar', 'inv-hogar-1')));
  });

  it('DENY: un tercero sin relación no puede leer la invitación', async () => {
    await assertFails(getDoc(doc(as(EXTRANO), 'invitacionesHogar', 'inv-hogar-1')));
  });

  // Mismo cierre que en "invitaciones" (noviembre 2026): aceptar/rechazar
  // pasa siempre por responderInvitacionHogar; una escritura directa permitía
  // devolver a 'pendiente' una invitación ya respondida y aceptarla otra vez.
  it('DENY: el propietario invitado no puede cambiar "estado" directamente (solo vía responderInvitacionHogar)', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), 'invitacionesHogar', 'inv-hogar-1'), { estado: 'aceptada' }));
  });

  it('DENY: el propietario no puede reactivar una invitación ya respondida (aceptada -> pendiente)', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), 'invitacionesHogar', 'inv-hogar-1'), { estado: 'aceptada' });
    });
    await assertFails(updateDoc(doc(as(OWNER_A), 'invitacionesHogar', 'inv-hogar-1'), { estado: 'pendiente' }));
  });

  it('DENY: el profesional que invitó no puede cambiar el estado (solo responde el propietario)', async () => {
    await assertFails(updateDoc(doc(as(PRO), 'invitacionesHogar', 'inv-hogar-1'), { estado: 'aceptada' }));
  });

  it('DENY: un propietario ajeno no puede responder una invitación que no es suya', async () => {
    await assertFails(updateDoc(doc(as(OWNER_B), 'invitacionesHogar', 'inv-hogar-1'), { estado: 'aceptada' }));
  });

  it('DENY: nadie crea una invitación directamente (solo invitarClienteAHogar/canjearCodigoInvitacionHogar)', async () => {
    await assertFails(addDoc(collection(as(PRO), 'invitacionesHogar'), { propietarioUid: OWNER_A, profesionalUid: PRO, estado: 'pendiente' }));
  });

  it('DENY: nadie lee invitacionesHogarAbiertas directamente', async () => {
    await assertFails(getDoc(doc(as(PRO), 'invitacionesHogarAbiertas', 'CUALQUIERA')));
  });

  it('DENY: nadie escribe invitacionesHogarAbiertas directamente', async () => {
    await assertFails(setDoc(doc(as(PRO), 'invitacionesHogarAbiertas', 'FALSO1'), { estado: 'pendiente_registro' }));
  });
});

describe('invitaciones, códigos y datos internos -- nunca accesibles directamente', () => {
  it('DENY: nadie lee invitacionesAbiertas directamente (ni intentando adivinar el id)', async () => {
    await assertFails(getDoc(doc(as(OWNER_A), 'invitacionesAbiertas', 'CUALQUIERA')));
  });

  it('DENY: nadie escribe invitacionesAbiertas directamente', async () => {
    await assertFails(setDoc(doc(as(OWNER_A), 'invitacionesAbiertas', 'FALSO1'), { estado: 'pendiente_registro' }));
  });

  it('DENY: nadie crea una invitación directamente (solo invitarProfesional)', async () => {
    await assertFails(addDoc(collection(as(OWNER_A), 'invitaciones'), { propietarioUid: OWNER_A, profesionalUid: PRO, estado: 'pendiente' }));
  });

  it('DENY: nadie lee/escribe su propio contador de uso de IA', async () => {
    await assertFails(getDoc(doc(as(OWNER_A), 'usoIA', `${OWNER_A}_2026-01-01`)));
  });

  it('DENY: nadie lee/escribe su propio contador de intentos de código', async () => {
    await assertFails(getDoc(doc(as(OWNER_A), 'intentosCodigo', `${OWNER_A}_joinCasa_2026-01-01`)));
  });
});

describe('notificaciones -- cada usuario solo ve y marca las suyas', () => {
  it('ALLOW: el dueño de la notificación la lee', async () => {
    await assertSucceeds(getDoc(doc(as(OWNER_A), 'notificaciones', 'notif-owner-a')));
  });

  it('DENY: otro usuario no puede leer una notificación ajena', async () => {
    await assertFails(getDoc(doc(as(EXTRANO), 'notificaciones', 'notif-owner-a')));
  });

  it('ALLOW: el dueño puede marcarla como leída', async () => {
    await assertSucceeds(updateDoc(doc(as(OWNER_A), 'notificaciones', 'notif-owner-a'), { leida: true }));
  });

  it('DENY: otro usuario no puede marcar como leída una notificación ajena', async () => {
    await assertFails(updateDoc(doc(as(EXTRANO), 'notificaciones', 'notif-owner-a'), { leida: true }));
  });

  it('DENY: ni siquiera el dueño puede cambiar el contenido de su notificación, solo "leida"', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), 'notificaciones', 'notif-owner-a'), { titulo: 'manipulado' }));
  });

  it('DENY: nadie crea una notificación directamente', async () => {
    await assertFails(addDoc(collection(as(OWNER_A), 'notificaciones'), { uid: OWNER_A, titulo: 'falsa', cuerpo: 'x', leida: false }));
  });
});

describe('habitaciones, elementos y contactos -- solo miembros de la casa', () => {
  it('ALLOW: un miembro crea un elemento en su casa', async () => {
    await assertSucceeds(addDoc(collection(as(OWNER_A), `casas/${CASA_A}/elementos`), { nombre: 'Caldera' }));
  });

  it('DENY: un usuario externo no puede crear un elemento en una casa ajena', async () => {
    await assertFails(addDoc(collection(as(EXTRANO), `casas/${CASA_A}/elementos`), { nombre: 'Intruso' }));
  });

  it('DENY: un profesional asignado a un registro no puede crear elementos en la casa (solo documentos de su registro)', async () => {
    await assertFails(addDoc(collection(as(PRO), `casas/${CASA_A}/elementos`), { nombre: 'Intento de profesional' }));
  });

  it('DENY: un profesional asignado a un registro no puede leer el elemento padre', async () => {
    await assertFails(getDoc(doc(as(PRO), `casas/${CASA_A}/elementos`, ELEMENTO_A1)));
  });

  it('DENY: un usuario externo no puede leer la libreta de contactos de otra casa', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `casas/${CASA_A}/contactos`, 'c1'), { nombre: 'Fontanero', telefono: '600' });
    });
    await assertFails(getDoc(doc(as(EXTRANO), `casas/${CASA_A}/contactos`, 'c1')));
  });

  // profesionalUidVinculado (vinculación de contactos, noviembre 2026):
  // solo responderInvitacion (Cloud Function, Admin SDK) puede escribirlo
  // -- sin esto, cualquier miembro podría apuntarlo a un uid cualquiera y
  // hacer pasar valoraciones ajenas por las de su propio contacto.
  it('DENY: un miembro no puede crear un contacto ya con profesionalUidVinculado puesto', async () => {
    await assertFails(addDoc(collection(as(OWNER_A), `casas/${CASA_A}/contactos`), {
      nombre: 'Fontanero', telefono: '600', profesionalUidVinculado: PRO,
    }));
  });

  it('DENY: un miembro no puede escribir profesionalUidVinculado en un contacto ya existente', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `casas/${CASA_A}/contactos`, 'c-vinculable'), { nombre: 'Fontanero', telefono: '600' });
    });
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/contactos`, 'c-vinculable'), { profesionalUidVinculado: PRO }));
  });

  it('ALLOW: un miembro sigue pudiendo editar otros campos del mismo contacto sin tocar profesionalUidVinculado', async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `casas/${CASA_A}/contactos`, 'c-editable'), {
        nombre: 'Fontanero', telefono: '600', profesionalUidVinculado: PRO,
      });
    });
    await assertSucceeds(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/contactos`, 'c-editable'), { favorito: true }));
  });

  // Archivado/eliminación de elementos (auditoría R5, octubre 2026): solo
  // archivarElemento/restaurarElemento (Cloud Functions, Admin SDK, saltan
  // estas reglas) pueden tocar estos campos -- el cliente nunca directamente,
  // ni siquiera un miembro legítimo de la casa.
  it('DENY: un miembro no puede crear un elemento ya con "archivado" puesto', async () => {
    await assertFails(addDoc(collection(as(OWNER_A), `casas/${CASA_A}/elementos`), { nombre: 'Colado', archivado: true }));
  });

  it('DENY: un miembro no puede archivar un elemento con una escritura directa', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos`, ELEMENTO_A1), { archivado: true }));
  });

  it('DENY: un miembro no puede restaurar un elemento archivado con una escritura directa', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos`, ELEMENTO_ARCHIVADO), { archivado: false }));
  });

  it('DENY: un miembro no puede borrar "archivadoAt"/"archivadoPorUid" con una escritura directa', async () => {
    await assertFails(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos`, ELEMENTO_ARCHIVADO), { archivadoPorUid: MIEMBRO_A2 }));
  });

  it('ALLOW: un miembro sí puede editar otros campos de un elemento archivado (p.ej. renombrarlo)', async () => {
    await assertSucceeds(updateDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos`, ELEMENTO_ARCHIVADO), { nombre: 'Elemento archivado (renombrado)' }));
  });

  it('ALLOW: el propietario sigue pudiendo leer un elemento archivado (su historial no se bloquea)', async () => {
    await assertSucceeds(getDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos`, ELEMENTO_ARCHIVADO)));
  });

  // Eliminación directa deshabilitada (auditoría R6, octubre 2026): el
  // botón de Flutter ya no llama a esto, pero esta regla es lo que de
  // verdad impide que una llamada directa del cliente (saltándose la UI)
  // siga borrando el documento igual que antes de esta iteración.
  it('DENY: nadie puede borrar un elemento directamente, ni siquiera el propietario', async () => {
    await assertFails(deleteDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos`, ELEMENTO_A1)));
  });

  it('DENY: tampoco se puede borrar un elemento ya archivado directamente', async () => {
    await assertFails(deleteDoc(doc(as(OWNER_A), `casas/${CASA_A}/elementos`, ELEMENTO_ARCHIVADO)));
  });
});

// Reputación de REPARA Pro (unificación del sistema de valoraciones,
// noviembre 2026): PerfilProfesionalService.streamMisValoracionesRecibidas
// consulta valoraciones where('profesionalUid', '==', miUid) directamente
// desde el cliente -- mismo patrón ya probado en este fichero para
// invitaciones (ver "ALLOW: el profesional invitado lee la invitación")
// y ya usado en producción por InvitacionService.streamPendientesParaMi.
// Esto confirma que la regla existente (resource.data.profesionalUid ==
// request.auth.uid) ya permite esa consulta tal cual, sin ningún cambio.
describe('valoraciones -- consulta "mis valoraciones recibidas" del propio profesional', () => {
  // beforeEach (línea ~65) limpia Firestore ANTES de cada "it", incluido el
  // primero de este describe -- un before() de un solo seed no sobrevive a
  // eso. Mismo patrón que el resto del fichero: sembrar dentro de cada test.
  async function sembrarValoracion() {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'valoraciones', `${REGISTRO_A1}_${OWNER_A}`), {
        casaId: CASA_A, elementoId: ELEMENTO_A1, registroId: REGISTRO_A1,
        profesionalUid: PRO, propietarioUid: OWNER_A, puntuacion: 5,
        registroTitulo: 'Cambio de caldera',
      });
    });
  }

  it('ALLOW: el profesional consulta sus propias valoraciones con una query por su uid', async () => {
    await sembrarValoracion();
    const q = query(collection(as(PRO), 'valoraciones'), where('profesionalUid', '==', PRO));
    const snap = await assertSucceeds(getDocs(q));
    assert.equal(snap.size, 1);
  });

  it('DENY: un profesional ajeno no puede consultar valoraciones de otro con una query por un uid que no es el suyo', async () => {
    await sembrarValoracion();
    const q = query(collection(as(PRO_AJENO), 'valoraciones'), where('profesionalUid', '==', PRO));
    await assertFails(getDocs(q));
  });

  it('DENY: un extraño no puede consultar valoraciones sin relación con él', async () => {
    await sembrarValoracion();
    const q = query(collection(as(EXTRANO), 'valoraciones'), where('profesionalUid', '==', PRO));
    await assertFails(getDocs(q));
  });
});
