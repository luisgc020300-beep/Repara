// Datos de prueba compartidos por Pagos, Presupuestos y Documentos de Pro:
// dos trabajos vinculados de dos clientes, con presupuesto, pagos y
// documentos en un FakeFirebaseFirestore.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/historial_service.dart';
import 'package:repara_pro/services/trabajo_profesional_service.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/profesional_service.dart';
import 'package:repara_core/registro_service.dart';

const uidPro = 'pro-1';

void aplicarOverridesPro(FakeFirebaseFirestore db) {
  ProfesionalService.debugFirestoreOverride = db;
  ProfesionalService.debugUidOverride = uidPro;
  RegistroService.debugFirestoreOverride = db;
  PagoService.debugFirestoreOverride = db;
  PresupuestoService.debugFirestoreOverride = db;
  CambioAlcanceService.debugFirestoreOverride = db;
  DocumentoService.debugFirestoreOverride = db;
  DocumentoService.debugUidOverride = uidPro;
  CitaService.debugFirestoreOverride = db;
  CitaService.debugUidOverride = uidPro;
  HistorialService.debugFirestoreOverride = db;
  TrabajoProfesionalService.debugFirestoreOverride = db;
  TrabajoProfesionalService.debugUidOverride = uidPro;
}

void limpiarOverridesPro() {
  ProfesionalService.debugFirestoreOverride = null;
  ProfesionalService.debugUidOverride = null;
  RegistroService.debugFirestoreOverride = null;
  PagoService.debugFirestoreOverride = null;
  PresupuestoService.debugFirestoreOverride = null;
  CambioAlcanceService.debugFirestoreOverride = null;
  DocumentoService.debugFirestoreOverride = null;
  DocumentoService.debugUidOverride = null;
  CitaService.debugFirestoreOverride = null;
  CitaService.debugUidOverride = null;
  HistorialService.debugFirestoreOverride = null;
  TrabajoProfesionalService.debugFirestoreOverride = null;
  TrabajoProfesionalService.debugUidOverride = null;
}

DocumentReference<Map<String, dynamic>> registroRef(
  FakeFirebaseFirestore db,
  String casa,
  String elemento,
  String registro,
) => db
    .collection('casas')
    .doc(casa)
    .collection('elementos')
    .doc(elemento)
    .collection('registros')
    .doc(registro);

/// Trabajo «Caldera» (id …7k3f, Casa Pérez): presupuesto aceptado de 242 €,
/// pagos de 50 € (octubre 2026) y 100 € (marzo 2026).
/// Trabajo «Baño» (id …9qd2, Casa Ruiz): presupuesto enviado de 1.000 €,
/// sin pagos.
Future<FakeFirebaseFirestore> crearTrabajosPro({String sufijo = ''}) async {
  final db = FakeFirebaseFirestore();
  final caldera = 'reg-caldera$sufijo-7k3f';
  final bano = 'reg-bano$sufijo-9qd2';
  await db.collection('users').doc(uidPro).set({
    'registrosProRefs': [
      {
        'casaId': 'c1',
        'elementoId': 'e1',
        'elementoNombre': 'Caldera',
        'registroId': caldera,
        'registroTitulo': 'Caldera',
        'casaNombre': 'Casa Pérez',
      },
      {
        'casaId': 'c2',
        'elementoId': 'e2',
        'elementoNombre': 'Baño',
        'registroId': bano,
        'registroTitulo': 'Baño',
        'casaNombre': 'Casa Ruiz',
      },
    ],
  });
  final r1 = registroRef(db, 'c1', 'e1', caldera);
  await r1.set({
    'elementoNombre': 'Caldera',
    'tipo': 'reparacion',
    'esConProfesional': true,
    'titulo': 'Caldera',
    'estado': 'enCurso',
    'fecha': Timestamp.fromDate(DateTime(2026, 3, 1)),
    'presupuesto': 242,
  });
  await r1.collection('presupuestos').doc('p1').set({
    'numero': 1,
    'version': 1,
    'estado': 'aceptado',
    'lineas': [],
    'subtotal': 200,
    'iva': 42,
    'total': 242,
    'fechaCreacion': Timestamp.fromDate(DateTime(2026, 3, 1)),
  });
  await r1.collection('pagos').doc('pg-oct').set({
    'fecha': Timestamp.fromDate(DateTime(2026, 10, 18)),
    'importe': 50,
    'metodo': 'bizum',
  });
  await r1.collection('pagos').doc('pg-mar').set({
    'fecha': Timestamp.fromDate(DateTime(2026, 3, 5)),
    'importe': 100,
  });
  final r2 = registroRef(db, 'c2', 'e2', bano);
  await r2.set({
    'elementoNombre': 'Baño',
    'tipo': 'reparacion',
    'esConProfesional': true,
    'titulo': 'Baño',
    'estado': 'nuevo',
    'fecha': Timestamp.fromDate(DateTime(2026, 11, 1)),
  });
  await r2.collection('presupuestos').doc('p2').set({
    'numero': 1,
    'version': 1,
    'estado': 'enviado',
    'lineas': [],
    'subtotal': 1000,
    'iva': 0,
    'total': 1000,
    'fechaCreacion': Timestamp.fromDate(DateTime(2026, 11, 2)),
  });
  // Documentos: uno de cada trabajo.
  await db.collection('casas').doc('c1').collection('documentos').add({
    'url': 'https://x/1.pdf',
    'nombreArchivo': 'Factura material.pdf',
    'tipo': 'factura',
    'proveedor': 'Ferretería Sol',
    'importe': 35,
    'fecha': Timestamp.fromDate(DateTime(2026, 11, 10)),
    'elementoId': 'e1',
    'registroId': caldera,
    'createdBy': 'propietario-1',
    'origen': 'manual',
  });
  await db.collection('casas').doc('c2').collection('documentos').add({
    'url': 'https://x/2.pdf',
    'nombreArchivo': 'Presupuesto baño.pdf',
    'tipo': 'presupuesto',
    'importe': 1000,
    'fecha': Timestamp.fromDate(DateTime(2026, 5, 2)),
    'elementoId': 'e2',
    'registroId': bano,
    'createdBy': uidPro,
    'origen': 'presupuesto',
  });
  return db;
}
