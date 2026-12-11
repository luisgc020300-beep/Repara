// test/services/trabajo_profesional_service_test.dart
//
// Trabajos privados del profesional (Fase 1, noviembre 2026): escritura
// directa a Firestore bajo profesionales/{uid}/trabajosPro -- crear,
// listar (todos y por cliente), actualizar estado, eliminar y aislamiento
// por uid (mismo criterio que cliente_profesional_service_test.dart).
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_pro/models/trabajo_profesional.dart';
import 'package:repara_pro/services/trabajo_profesional_service.dart';
import 'package:repara_core/profesional.dart';
import 'package:repara_core/registro.dart';

const _uid = 'pro-1';
const _otroUid = 'pro-2';

TrabajoProfesional _trabajo({
  String clienteId = 'cliente-1',
  String clienteNombre = 'María López',
  String titulo = 'Cambiar grifo',
  EstadoTrabajoProfesional estado = EstadoTrabajoProfesional.abierto,
}) => TrabajoProfesional(
  id: '',
  clienteId: clienteId,
  clienteNombre: clienteNombre,
  titulo: titulo,
  tipo: TipoRegistro.reparacion,
  estado: estado,
);

void main() {
  tearDown(() {
    TrabajoProfesionalService.debugFirestoreOverride = null;
    TrabajoProfesionalService.debugUidOverride = null;
    TrabajoProfesionalService.debugExisteRegistroVinculadoOverride = null;
    TrabajoProfesionalService.debugLimpiarComprobacionesVinculo();
  });

  test(
    'crear() guarda el trabajo bajo profesionales/{uid}/trabajosPro y streamTrabajos() lo devuelve',
    () async {
      final db = FakeFirebaseFirestore();
      TrabajoProfesionalService.debugFirestoreOverride = db;
      TrabajoProfesionalService.debugUidOverride = _uid;

      final id = await TrabajoProfesionalService.crear(_trabajo());
      expect(id, isNotNull);

      final trabajos = await TrabajoProfesionalService.streamTrabajos().first;
      expect(trabajos, hasLength(1));
      expect(trabajos.single.titulo, 'Cambiar grifo');
      expect(trabajos.single.estado, EstadoTrabajoProfesional.abierto);

      final doc = await db
          .collection('profesionales')
          .doc(_uid)
          .collection('trabajosPro')
          .get();
      expect(doc.docs, hasLength(1));
    },
  );

  test(
    'streamTrabajosDeCliente() solo devuelve los trabajos de ese cliente',
    () async {
      final db = FakeFirebaseFirestore();
      TrabajoProfesionalService.debugFirestoreOverride = db;
      TrabajoProfesionalService.debugUidOverride = _uid;

      await TrabajoProfesionalService.crear(
        _trabajo(clienteId: 'cliente-1', titulo: 'Trabajo de cliente 1'),
      );
      await TrabajoProfesionalService.crear(
        _trabajo(clienteId: 'cliente-2', titulo: 'Trabajo de cliente 2'),
      );

      final deCliente1 = await TrabajoProfesionalService.streamTrabajosDeCliente(
        'cliente-1',
      ).first;
      expect(deCliente1, hasLength(1));
      expect(deCliente1.single.titulo, 'Trabajo de cliente 1');
    },
  );

  test('actualizar() cambia los datos de un trabajo existente', () async {
    final db = FakeFirebaseFirestore();
    TrabajoProfesionalService.debugFirestoreOverride = db;
    TrabajoProfesionalService.debugUidOverride = _uid;

    final id = await TrabajoProfesionalService.crear(_trabajo());
    await TrabajoProfesionalService.actualizar(
      id!,
      _trabajo(titulo: 'Cambiar grifo y sifón', estado: EstadoTrabajoProfesional.enCurso),
    );

    final trabajos = await TrabajoProfesionalService.streamTrabajos().first;
    expect(trabajos.single.titulo, 'Cambiar grifo y sifón');
    expect(trabajos.single.estado, EstadoTrabajoProfesional.enCurso);
  });

  test('actualizarEstado() solo cambia ese campo', () async {
    final db = FakeFirebaseFirestore();
    TrabajoProfesionalService.debugFirestoreOverride = db;
    TrabajoProfesionalService.debugUidOverride = _uid;

    final id = await TrabajoProfesionalService.crear(_trabajo());
    await TrabajoProfesionalService.actualizarEstado(
      id!,
      EstadoTrabajoProfesional.terminado,
    );

    final trabajos = await TrabajoProfesionalService.streamTrabajos().first;
    expect(trabajos.single.estado, EstadoTrabajoProfesional.terminado);
    expect(trabajos.single.titulo, 'Cambiar grifo');
  });

  test('eliminar() quita el trabajo', () async {
    final db = FakeFirebaseFirestore();
    TrabajoProfesionalService.debugFirestoreOverride = db;
    TrabajoProfesionalService.debugUidOverride = _uid;

    final id = await TrabajoProfesionalService.crear(_trabajo());
    await TrabajoProfesionalService.eliminar(id!);

    expect(await TrabajoProfesionalService.streamTrabajos().first, isEmpty);
  });

  test(
    'un profesional nunca ve los trabajos privados de otro profesional',
    () async {
      final db = FakeFirebaseFirestore();
      TrabajoProfesionalService.debugFirestoreOverride = db;

      TrabajoProfesionalService.debugUidOverride = _uid;
      await TrabajoProfesionalService.crear(
        _trabajo(titulo: 'Trabajo de pro-1'),
      );

      TrabajoProfesionalService.debugUidOverride = _otroUid;
      await TrabajoProfesionalService.crear(
        _trabajo(titulo: 'Trabajo de pro-2'),
      );

      final deOtro = await TrabajoProfesionalService.streamTrabajos().first;
      expect(deOtro, hasLength(1));
      expect(deOtro.single.titulo, 'Trabajo de pro-2');
    },
  );

  test(
    'sin uid (sesión cerrada), streamTrabajos() devuelve vacío y crear() no escribe nada',
    () async {
      final db = FakeFirebaseFirestore();
      TrabajoProfesionalService.debugFirestoreOverride = db;
      TrabajoProfesionalService.debugUidOverride = null;

      expect(await TrabajoProfesionalService.streamTrabajos().first, isEmpty);
      final id = await TrabajoProfesionalService.crear(
        _trabajo(titulo: 'No debería guardarse'),
      );
      expect(id, isNull);

      final snap = await db.collectionGroup('trabajosPro').get();
      expect(snap.docs, isEmpty);
    },
  );

  group('vínculo huérfano (prueba del CEO, 2026-12-11)', () {
    const vinculo = RegistroProRef(
      casaId: 'casa-1',
      elementoId: 'elem-1',
      elementoNombre: 'Tele',
      registroId: 'reg-1',
      registroTitulo: 'Reparación tele',
      casaNombre: 'Casa de Ana',
    );
    const vinculado = TrabajoProfesional(
      id: 'tp-1',
      clienteId: 'cliente-1',
      clienteNombre: 'Ana',
      titulo: 'Reparación tele',
      tipo: TipoRegistro.reparacion,
      estado: EstadoTrabajoProfesional.abierto,
      vinculo: vinculo,
    );

    FakeFirebaseFirestore usar() {
      final db = FakeFirebaseFirestore();
      TrabajoProfesionalService.debugFirestoreOverride = db;
      TrabajoProfesionalService.debugUidOverride = _uid;
      return db;
    }

    test('un trabajo sin vínculo nunca es huérfano', () async {
      usar();
      expect(
        await TrabajoProfesionalService.vinculoHuerfano(_trabajo()),
        isFalse,
      );
    });

    test('si el Registro existe, no es huérfano (lectura real)', () async {
      final db = usar();
      await db
          .collection('casas')
          .doc('casa-1')
          .collection('elementos')
          .doc('elem-1')
          .collection('registros')
          .doc('reg-1')
          .set({'titulo': 'Reparación tele'});
      expect(
        await TrabajoProfesionalService.vinculoHuerfano(vinculado),
        isFalse,
      );
    });

    test('si el Registro no existe, es huérfano', () async {
      usar();
      TrabajoProfesionalService.debugExisteRegistroVinculadoOverride = (_) async =>
          false;
      expect(
        await TrabajoProfesionalService.vinculoHuerfano(vinculado),
        isTrue,
      );
    });

    test('permission-denied (casa borrada) cuenta como huérfano', () async {
      usar();
      TrabajoProfesionalService.debugExisteRegistroVinculadoOverride = (_) =>
          Future.error(
            FirebaseException(
              plugin: 'cloud_firestore',
              code: 'permission-denied',
            ),
          );
      expect(
        await TrabajoProfesionalService.vinculoHuerfano(vinculado),
        isTrue,
      );
    });

    test('un error de red no lo marca como huérfano', () async {
      usar();
      TrabajoProfesionalService.debugExisteRegistroVinculadoOverride = (_) =>
          Future.error(
            FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
          );
      expect(
        await TrabajoProfesionalService.vinculoHuerfano(vinculado),
        isFalse,
      );
    });

    test('«no se puede saber» (solo caché local) no lo marca', () async {
      usar();
      TrabajoProfesionalService.debugExisteRegistroVinculadoOverride = (_) async =>
          null;
      expect(
        await TrabajoProfesionalService.vinculoHuerfano(vinculado),
        isFalse,
      );
    });

    test('reutiliza el mismo Future: una sola lectura por Registro', () async {
      usar();
      var lecturas = 0;
      TrabajoProfesionalService.debugExisteRegistroVinculadoOverride = (_) async {
        lecturas++;
        return false;
      };
      final a = TrabajoProfesionalService.vinculoHuerfano(vinculado);
      final b = TrabajoProfesionalService.vinculoHuerfano(vinculado);
      expect(identical(a, b), isTrue);
      expect(await a, isTrue);
      expect(await TrabajoProfesionalService.vinculoHuerfano(vinculado), isTrue);
      expect(lecturas, 1);
    });

    test('quitarVinculo() borra solo el campo vinculo', () async {
      final db = usar();
      final ref = await db
          .collection('profesionales')
          .doc(_uid)
          .collection('trabajosPro')
          .add({
            'clienteId': 'cliente-1',
            'clienteNombre': 'Ana',
            'titulo': 'Reparación tele',
            'tipo': 'reparacion',
            'estado': 'enCurso',
            'presupuestoEstimado': 80,
            'vinculo': {
              'casaId': 'casa-1',
              'elementoId': 'elem-1',
              'registroId': 'reg-1',
              'casaNombre': 'Casa de Ana',
            },
          });

      await TrabajoProfesionalService.quitarVinculo(ref.id);

      final data = (await ref.get()).data()!;
      expect(data.containsKey('vinculo'), isFalse);
      expect(data['titulo'], 'Reparación tele');
      expect(data['estado'], 'enCurso');
      expect(data['presupuestoEstimado'], 80);
      expect(data['clienteNombre'], 'Ana');
    });
  });
}
