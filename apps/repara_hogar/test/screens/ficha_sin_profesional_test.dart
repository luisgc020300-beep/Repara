// apps/repara_hogar/test/screens/ficha_sin_profesional_test.dart
//
// La ficha de un evento SIN profesional de Repara es la misma que la de un
// trabajo con profesional (CEO y su padre, 2027-01-02): misma cabecera,
// «Qué toca ahora», cifras «Coste / Pagado / Pendiente» (sin coste, sin
// tarjeta), las seis cajas (con Facturas), el menú ⋮ y el botón fijo. Sin
// el stepper ni «Acciones rápidas». El propietario apunta sus propias
// citas. Contra un Firestore falso, como el resto de pantallas.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/cita.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/historial_service.dart';
import 'package:repara_core/invitacion_service.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_core/stream_sharing.dart';
import 'package:repara_hogar/models/casa.dart';
import 'package:repara_hogar/screens/registro_detail_screen.dart';
import 'package:repara_hogar/screens/registro_pro/ficha_pro_widgets.dart';
import 'package:repara_hogar/services/contacto_service.dart';
import 'package:repara_hogar/services/elemento_service.dart';
import 'package:repara_hogar/services/habitacion_service.dart';

const _casaId = 'casa-1';
const _elementoId = 'elem-1';
const _registroId = 'reg-1';
const _uid = 'owner-1';

const _casa = Casa(
  id: _casaId,
  nombre: 'Mi casa',
  ownerUid: _uid,
  members: [_uid],
  memberProfiles: {},
);

final _citaFecha = () {
  final f = DateTime.now().add(const Duration(days: 3));
  return DateTime(f.year, f.month, f.day, 10);
}();

Future<FakeFirebaseFirestore> _sembrar({
  double? coste = 180,
  String estado = 'enCurso',
  bool conDatos = true,
}) async {
  final db = FakeFirebaseFirestore();
  final ahora = DateTime.now();
  final casa = db.collection('casas').doc(_casaId);
  await casa.set({'nombre': 'Mi casa', 'ownerUid': _uid, 'members': [_uid]});
  await casa.collection('elementos').doc(_elementoId).set({
    'nombre': 'Caldera',
    'createdAt': Timestamp.fromDate(ahora),
  });
  final registro = casa
      .collection('elementos')
      .doc(_elementoId)
      .collection('registros')
      .doc(_registroId);
  await registro.set({
    'elementoNombre': 'Caldera',
    'tipo': 'mantenimiento',
    'esConProfesional': false,
    'titulo': 'Revisión anual de la caldera',
    'estado': estado,
    'fecha': Timestamp.fromDate(ahora.subtract(const Duration(days: 2))),
    'coste': ?coste,
    'profesionalNombre': 'Fontanería Paco',
    'profesionalContacto': '600111222',
    'createdAt': Timestamp.fromDate(ahora),
  });
  if (!conDatos) return db;
  await registro.collection('pagos').doc('pg1').set({
    'fecha': Timestamp.fromDate(ahora),
    'importe': 60,
    'metodo': 'transferencia',
    'concepto': 'Señal',
    'createdBy': _uid,
  });
  Map<String, dynamic> doc(String tipo, {double? importe}) => {
    'url': 'https://firebasestorage.googleapis.com/v0/b/x/o/$tipo.pdf?alt=media',
    'nombreArchivo': '$tipo.pdf',
    'tipo': tipo,
    'importe': ?importe,
    'archivosAdicionales': <String>[],
    'elementoId': _elementoId,
    'registroId': _registroId,
    'estadoIA': 'confirmado',
    'creadoPorIA': false,
    'createdBy': _uid,
    'fecha': Timestamp.fromDate(ahora),
    'createdAt': Timestamp.fromDate(ahora),
  };
  final documentos = casa.collection('documentos');
  await documentos.doc('d-factura').set(doc('factura', importe: 90));
  await documentos.doc('d-presupuesto').set(doc('presupuesto', importe: 300));
  await documentos.doc('d-garantia').set(doc('garantia'));
  await casa.collection('citas').doc('cita-propia').set({
    'titulo': 'El fontanero viene a revisar',
    'fecha': Timestamp.fromDate(_citaFecha),
    'todoElDia': false,
    'casaId': _casaId,
    'elementoId': _elementoId,
    'registroId': _registroId,
    'registroTitulo': 'Revisión anual de la caldera',
    'completada': false,
    'propia': true,
    'creadaPor': _uid,
  });
  return db;
}

void _conectar(FakeFirebaseFirestore db) {
  RegistroService.debugFirestoreOverride = db;
  ElementoService.debugFirestoreOverride = db;
  HabitacionService.debugFirestoreOverride = db;
  ContactoService.debugFirestoreOverride = db;
  PagoService.debugFirestoreOverride = db;
  HistorialService.debugFirestoreOverride = db;
  CitaService.debugFirestoreOverride = db;
  CitaService.debugUidOverride = _uid;
  PresupuestoService.debugFirestoreOverride = db;
  CambioAlcanceService.debugFirestoreOverride = db;
  DocumentoService.debugFirestoreOverride = db;
  DocumentoService.debugUidOverride = _uid;
  InvitacionService.debugFirestoreOverride = db;
}

void _desconectar() {
  RegistroService.debugFirestoreOverride = null;
  ElementoService.debugFirestoreOverride = null;
  HabitacionService.debugFirestoreOverride = null;
  ContactoService.debugFirestoreOverride = null;
  PagoService.debugFirestoreOverride = null;
  HistorialService.debugFirestoreOverride = null;
  CitaService.debugFirestoreOverride = null;
  CitaService.debugUidOverride = null;
  PresupuestoService.debugFirestoreOverride = null;
  CambioAlcanceService.debugFirestoreOverride = null;
  DocumentoService.debugFirestoreOverride = null;
  DocumentoService.debugUidOverride = null;
  InvitacionService.debugFirestoreOverride = null;
}

Future<void> _abrir(
  WidgetTester tester, {
  ThemeData? tema,
  double ancho = 800,
  double escala = 1,
}) async {
  tester.view.physicalSize = Size(ancho, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: tema ?? buildReparaLightTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(escala)),
        child: child!,
      ),
      home: const RegistroDetailScreen(
        casa: _casa,
        elementoId: _elementoId,
        registroId: _registroId,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Registro _registro({
  String? profesionalUid,
  double? presupuesto,
  double? coste,
  bool esConProfesional = false,
}) => Registro(
  id: 'r',
  elementoNombre: 'Caldera',
  tipo: TipoRegistro.reparacion,
  esConProfesional: esConProfesional,
  titulo: 'Fuga',
  estado: EstadoRegistro.enCurso,
  fecha: DateTime(2027, 1, 1),
  profesionalUid: profesionalUid,
  presupuesto: presupuesto,
  coste: coste,
);

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  tearDown(() {
    _desconectar();
    debugLimpiarCacheDeStreamsCompartidos();
  });

  group('cifras de la ficha', () {
    test('sin profesional: el coste, como «Coste»', () {
      final c = cifrasFichaHogar(_registro(coste: 180));
      expect(c.total, 180);
      expect(c.etiqueta, 'Coste');
    });

    test('sin profesional y sin coste: sin tarjeta ni línea', () {
      final c = cifrasFichaHogar(_registro());
      expect(c.total, isNull);
      expect(c.linea, isFalse);
    });

    test('con profesional: el presupuesto aceptado o la línea', () {
      final con = cifrasFichaHogar(
        _registro(profesionalUid: 'pro', presupuesto: 500, coste: 90),
      );
      expect(con.total, 500);
      expect(con.etiqueta, 'Presupuesto');
      final sinAceptar = cifrasFichaHogar(_registro(profesionalUid: 'pro'));
      expect(sinAceptar.total, isNull);
      expect(sinAceptar.linea, isTrue);
    });

    test('profesional que no usa la app sin presupuesto: sigue la línea', () {
      expect(cifrasFichaHogar(_registro(esConProfesional: true)).linea, isTrue);
    });
  });

  testWidgets('la misma ficha que con profesional: cabecera, cifras, Qué toca ahora, seis cajas y botón fijo', (
    tester,
  ) async {
    _conectar(await _sembrar());
    await _abrir(tester);

    // Cabecera con foto, título y estado.
    expect(find.byKey(const ValueKey('ficha-pro-cabecera')), findsOneWidget);
    expect(find.byKey(const ValueKey('ficha-pro-titulo')), findsOneWidget);
    expect(find.text('Revisión anual de la caldera'), findsOneWidget);

    // Coste / Pagado / Pendiente.
    expect(find.byKey(const ValueKey('ficha-pro-resumen-economico')), findsOneWidget);
    expect(find.text('Coste'), findsOneWidget);
    expect(find.text('Pagado'), findsOneWidget);
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.text('180,00 €'), findsOneWidget);
    expect(find.text('120,00 €'), findsOneWidget);

    // Qué toca ahora: el pago pendiente va primero.
    expect(find.text('Quedan 120,00 € por pagar'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ficha-que-toca-accion')),
        matching: find.text('Apuntar pago'),
      ),
      findsOneWidget,
    );

    // Las seis cajas, cada documento en la suya.
    for (final s in SeccionFichaTrabajo.values) {
      expect(find.byKey(ValueKey('ficha-caja-${s.name}')), findsOneWidget, reason: s.name);
    }
    expect(find.text('1 presupuesto · 300,00 €'), findsOneWidget);
    expect(find.text('Has pagado 60,00 € · Te quedan 120,00 €'), findsOneWidget);
    expect(
      find.text(fechaCitaCorta(Cita(id: 'x', titulo: '', fecha: _citaFecha))),
      findsOneWidget,
    );
    expect(find.text('1 factura · 90,00 €'), findsOneWidget);
    expect(find.text('1 documento'), findsOneWidget);

    // Finalizar / Compartir / PDF y el botón fijo.
    expect(find.byKey(const ValueKey('resumen-acciones')), findsOneWidget);
    expect(find.text(textoBotonAnadirFicha), findsOneWidget);

    // Nada del diseño viejo.
    expect(find.text('Acciones rápidas'), findsNothing);
    expect(find.text('Realizado'), findsNothing);
    expect(find.text('Facturas/Notas'), findsNothing);
    expect(find.text('Marcar como realizado'), findsNothing);
  });

  testWidgets('menú ⋮: editar, repetir mantenimiento y eliminar', (tester) async {
    _conectar(await _sembrar());
    await _abrir(tester);
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('Editar evento'), findsOneWidget);
    expect(find.text('Repetir mantenimiento'), findsOneWidget);
    expect(find.text('Eliminar evento'), findsOneWidget);
  });

  testWidgets('el botón fijo ofrece pago, documento y fotos', (tester) async {
    _conectar(await _sembrar());
    await _abrir(tester);
    await tester.tap(find.text(textoBotonAnadirFicha));
    await tester.pumpAndSettle();
    expect(find.text('Añadir pago'), findsOneWidget);
    expect(find.text('Escanear documento'), findsOneWidget);
    expect(find.text('Añadir fotos'), findsOneWidget);
  });

  testWidgets('sin coste: sin tarjeta de cifras; terminado y sin nada pendiente, «Todo al día»', (
    tester,
  ) async {
    _conectar(await _sembrar(coste: null, estado: 'terminado', conDatos: false));
    await _abrir(tester);
    expect(find.byKey(const ValueKey('ficha-cifras')), findsNothing);
    expect(find.byKey(const ValueKey('ficha-pro-resumen-economico')), findsNothing);
    expect(find.byKey(const ValueKey('ficha-cifras-linea')), findsNothing);
    expect(find.text('Todo al día'), findsOneWidget);
    expect(find.text('Sin facturas todavía'), findsOneWidget);
    expect(find.text('Sin presupuestos todavía'), findsOneWidget);
  });

  testWidgets('cajas sin profesional: el propietario añade en todas', (tester) async {
    _conectar(await _sembrar());
    await _abrir(tester);

    Future<void> abrir(SeccionFichaTrabajo s) async {
      await tester.tap(find.byKey(ValueKey('ficha-caja-${s.name}')));
      await tester.pumpAndSettle();
    }

    Future<void> volver() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    await abrir(SeccionFichaTrabajo.presupuestos);
    expect(find.text('Añadir presupuesto'), findsOneWidget);
    expect(find.byKey(const ValueKey('hogar-documento-d-presupuesto')), findsOneWidget);
    await volver();

    await abrir(SeccionFichaTrabajo.pagos);
    expect(find.text('Añadir pago'), findsWidgets);
    await volver();

    await abrir(SeccionFichaTrabajo.citas);
    expect(find.text('Añadir cita'), findsOneWidget);
    expect(find.text('El fontanero viene a revisar'), findsOneWidget);
    await volver();

    await abrir(SeccionFichaTrabajo.facturas);
    expect(find.text('Añadir factura'), findsOneWidget);
    expect(find.byKey(const ValueKey('hogar-documento-d-factura')), findsOneWidget);
    expect(find.byKey(const ValueKey('hogar-documento-d-garantia')), findsNothing);
    await volver();

    await abrir(SeccionFichaTrabajo.documentos);
    expect(find.text('Añadir documento'), findsOneWidget);
    expect(find.byKey(const ValueKey('hogar-documento-d-garantia')), findsOneWidget);
    expect(find.byKey(const ValueKey('hogar-documento-d-factura')), findsNothing);
    expect(find.byKey(const ValueKey('hogar-documento-d-presupuesto')), findsNothing);
    await volver();

    // Información general: quién lo hizo (con Llamar / WhatsApp) y la
    // tarjeta discreta para invitarle; nunca valorar.
    await abrir(SeccionFichaTrabajo.informacion);
    expect(find.text('Fontanería Paco'), findsOneWidget);
    expect(find.text('Llamar'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text(textoInvitarProfesionalDiscreto), findsOneWidget);
    expect(find.text('Valorar el trabajo'), findsNothing);
    expect(find.text('Añadir foto'), findsOneWidget);
  });

  for (final ancho in [320.0, 375.0]) {
    testWidgets('modo oscuro, ${ancho.toInt()} pt y texto ×1,3: sin desbordes', (tester) async {
      _conectar(await _sembrar());
      await _abrir(
        tester,
        tema: buildReparaDarkTheme(),
        ancho: ancho,
        escala: 1.3,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Quedan 120,00 € por pagar'), findsOneWidget);
    });
  }
}
