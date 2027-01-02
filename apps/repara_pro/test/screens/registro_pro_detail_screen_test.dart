// test/screens/pro/registro_pro_detail_screen_test.dart
//
// Mismo fix que registro_detail_screen_test.dart (auditoría de estabilidad,
// noviembre 2026), aplicado al lado profesional: PresupuestosSection,
// CambiosAlcanceSection y PagosSection viven en el mismo ListView que varios
// bloques condicionales (estado, descripción, presupuesto acordado) -- sin
// Key explícita, que uno de esos bloques pase de ausente a presente
// mientras el profesional tiene la pantalla abierta desplaza esas tres
// secciones y Flutter puede perder sus datos, igual que en el lado de
// Hogar.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:repara_pro/screens/registro_pro_detail_screen.dart';
import 'package:repara_core/pago_service.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/cita_service.dart';
import 'package:repara_core/historial_service.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/presupuesto_service.dart';
import 'package:repara_core/stream_sharing.dart';
import 'package:repara_ui/documento_ficha.dart';
import 'package:repara_ui/informe_trabajo_datos.dart';

const _casaId = 'casa-1';
const _elementoId = 'elem-1';
const _registroId = 'reg-1';

Future<FakeFirebaseFirestore> _sembrar() async {
  final db = FakeFirebaseFirestore();
  final ahora = DateTime.now();

  final registroRef = db
      .collection('casas')
      .doc(_casaId)
      .collection('elementos')
      .doc(_elementoId)
      .collection('registros')
      .doc(_registroId);
  await registroRef.set({
    'elementoNombre': 'Caldera',
    'tipo': 'reparacion',
    'esConProfesional': true,
    'titulo': 'Revisión de la caldera',
    'estado': 'enCurso',
    'fecha': Timestamp.fromDate(ahora),
    'profesionalUid': 'pro-1',
    'presupuesto': 500.0,
    'createdAt': Timestamp.fromDate(ahora),
  });

  await registroRef.collection('presupuestos').doc('p1').set({
    'numero': 1,
    'version': 1,
    'estado': 'aceptado',
    'lineas': [
      {'descripcion': 'Revisión', 'cantidad': 1, 'precioUnitario': 500.0},
    ],
    'subtotal': 413.22,
    'iva': 86.78,
    'total': 500.0,
    'fechaCreacion': Timestamp.fromDate(ahora),
  });

  return db;
}

void _conectarServicios(FakeFirebaseFirestore db) {
  RegistroService.debugFirestoreOverride = db;
  PresupuestoService.debugFirestoreOverride = db;
  CambioAlcanceService.debugFirestoreOverride = db;
  PagoService.debugFirestoreOverride = db;
  DocumentoService.debugFirestoreOverride = db;
  CitaService.debugFirestoreOverride = db;
  HistorialService.debugFirestoreOverride = db;
}

void _desconectarServicios() {
  RegistroService.debugFirestoreOverride = null;
  PresupuestoService.debugFirestoreOverride = null;
  CambioAlcanceService.debugFirestoreOverride = null;
  PagoService.debugFirestoreOverride = null;
  DocumentoService.debugFirestoreOverride = null;
  DocumentoService.debugUidOverride = null;
  CitaService.debugFirestoreOverride = null;
  HistorialService.debugFirestoreOverride = null;
  RegistroProDetailScreen.debugDescargarPdfOverride = null;
  RegistroProDetailScreen.debugCompartirOverride = null;
}

void main() {
  setUpAll(() => initializeDateFormatting('es_ES'));
  tearDown(() {
    _desconectarServicios();
    debugLimpiarCacheDeStreamsCompartidos();
  });

  testWidgets(
    'un cambio de forma del árbol (descripción null -> con valor) no vacía Presupuestos/Cambios/Pagos',
    (tester) async {
      final db = await _sembrar();
      _conectarServicios(db);
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaDarkTheme(),
          home: const RegistroProDetailScreen(
            casaId: _casaId,
            elementoId: _elementoId,
            registroId: _registroId,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final registroRef = db
          .collection('casas')
          .doc(_casaId)
          .collection('elementos')
          .doc(_elementoId)
          .collection('registros')
          .doc(_registroId);

      // Pantalla principal sin pestañas (CEO, 2026-12-30): Presupuestos y
      // cambios viven en su caja.
      await tester.tap(find.byKey(const ValueKey('ficha-caja-presupuestos')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fila-presupuesto-p1')), findsOneWidget);

      // Antes del arreglo, insertar `descripcion` (null -> con valor)
      // desplazaba PresupuestosSection/CambiosAlcanceSection/PagosSection;
      // sin Key, Flutter podía perder sus suscripciones.
      await registroRef.update({'descripcion': 'Revisar termostato'});
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('fila-presupuesto-p1')), findsOneWidget);
      expect(find.text('Aceptado'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ficha-caja-informacion')));
      await tester.pumpAndSettle();
      expect(find.text('Revisar termostato'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ficha-caja-pagos')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pro-pagos')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  // Ficha común (CEO, 2026-12-22): misma cabecera, cifras y pestañas que
  // Hogar, estado según los hechos y el botón «Añadir presupuesto, cita o
  // foto» con sus opciones.
  testWidgets(
    'ficha común: cabecera, estado derivado, referencia y hoja de añadir de Pro',
    (tester) async {
      final db = await _sembrar();
      // Guardado «presupuestado» con presupuesto aceptado: se enseña En curso.
      await db
          .collection('casas')
          .doc(_casaId)
          .collection('elementos')
          .doc(_elementoId)
          .collection('registros')
          .doc(_registroId)
          .update({'estado': 'presupuestado'});
      _conectarServicios(db);
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const RegistroProDetailScreen(
            casaId: _casaId,
            elementoId: _elementoId,
            registroId: _registroId,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('ficha-pro-cabecera')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ficha-cabecera-fondo-neutro')),
        findsOneWidget,
      );
      expect(find.text('EN CURSO'), findsOneWidget);
      expect(find.text('PRESUPUESTADO'), findsNothing);
      expect(find.textContaining('T-EG-1'), findsOneWidget);
      // Cabecera como antes (CEO, 2026-12-31): título, «ELEMENTO · TIPO»,
      // estado, fecha y referencia SOBRE la foto; sin bloque debajo.
      expect(find.byKey(const ValueKey('ficha-pro-titulo')), findsOneWidget);
      expect(find.text('CALDERA · REPARACIÓN'), findsOneWidget);
      expect(find.byKey(const ValueKey('ficha-bloque-titulo')), findsNothing);
      // Presupuesto aceptado: la tarjeta de cifras de siempre.
      expect(
        find.byKey(const ValueKey('ficha-pro-resumen-economico')),
        findsOneWidget,
      );
      expect(find.text('Pagado'), findsOneWidget);
      expect(find.text('Pendiente'), findsOneWidget);
      // «Qué toca ahora»: el cobro pendiente, sin botón (Pro no apunta
      // pagos) y nunca «valorar».
      expect(find.text('Cobro pendiente de 500,00 €'), findsOneWidget);
      expect(find.byKey(const ValueKey('ficha-que-toca-accion')), findsNothing);
      // Sin pestañas: seis cajas con su resumen.
      expect(find.byKey(const ValueKey('segmento-documentos')), findsNothing);
      expect(
        find.text('Cobrado 0,00 € · Pendiente 500,00 €'),
        findsOneWidget,
      );
      expect(find.text('Aceptado: 500,00 €'), findsOneWidget);
      expect(find.text('Sin documentos todavía'), findsOneWidget);
      // «Finalizar» fuera de la hoja: al pie de la ficha (y en el menú ⋮).
      expect(find.byKey(const ValueKey('pro-finalizar')), findsOneWidget);
      // Con presupuesto aceptado, el estado no se elige a mano (ni en
      // Información general).
      await tester.tap(find.byKey(const ValueKey('ficha-caja-informacion')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pro-estado')), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Añadir presupuesto, cita o foto'));
      await tester.pumpAndSettle();
      expect(find.text('¿Qué quieres añadir?'), findsOneWidget);
      Finder enHoja(String t) => find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(t),
      );
      // Hay presupuesto aceptado: se ofrece el cambio, no otro presupuesto.
      expect(enHoja('Cambio de presupuesto'), findsOneWidget);
      expect(enHoja('Presupuesto'), findsNothing);
      expect(enHoja('Cita'), findsOneWidget);
      expect(enHoja('Fotos'), findsOneWidget);
      expect(enHoja('Documento'), findsOneWidget);
      expect(enHoja('Finalizar trabajo'), findsNothing);
    },
  );

  // Pantalla principal (CEO, 2026-12-30): sin presupuesto, una sola línea
  // en vez de las tres cifras y «Manda el presupuesto» con su botón.
  testWidgets('sin presupuesto: línea única y «Crear presupuesto»', (
    tester,
  ) async {
    final db = await _sembrar();
    final registroRef = db
        .collection('casas')
        .doc(_casaId)
        .collection('elementos')
        .doc(_elementoId)
        .collection('registros')
        .doc(_registroId);
    await registroRef.update({
      'presupuesto': FieldValue.delete(),
      'estado': 'nuevo',
    });
    await registroRef.collection('presupuestos').doc('p1').delete();
    _conectarServicios(db);
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: const RegistroProDetailScreen(
          casaId: _casaId,
          elementoId: _elementoId,
          registroId: _registroId,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sin presupuesto todavía'), findsNWidgets(2));
    expect(
      find.byKey(const ValueKey('ficha-pro-resumen-economico')),
      findsNothing,
    );
    expect(find.text('Manda el presupuesto'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ficha-que-toca-accion')),
        matching: find.text('Crear presupuesto'),
      ),
      findsOneWidget,
    );

    // Cada caja abre su pantalla con el AppBar de su nombre.
    await tester.tap(find.byKey(const ValueKey('ficha-caja-documentos')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Documentos')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('ficha-pro-cabecera')), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Sin presupuesto: «Nuevo presupuesto».
    await tester.tap(find.byKey(const ValueKey('ficha-caja-presupuestos')));
    await tester.pumpAndSettle();
    expect(find.text('Nuevo presupuesto'), findsOneWidget);
    expect(find.text('Cambio de presupuesto'), findsNothing);
  });

  // Parte B (CEO, 2026-12-30): en cada caja, solo los botones de añadir
  // de Pro. Con presupuesto aceptado: el cambio, no otro presupuesto; en
  // Pagos nada; en Citas «Nueva cita»; en Documentos «Añadir documento».
  testWidgets('pantallas de las cajas: botones de añadir de Pro', (
    tester,
  ) async {
    final db = await _sembrar();
    _conectarServicios(db);
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: const RegistroProDetailScreen(
          casaId: _casaId,
          elementoId: _elementoId,
          registroId: _registroId,
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> abrirCaja(String nombre) async {
      await tester.tap(find.byKey(ValueKey('ficha-caja-$nombre')));
      await tester.pumpAndSettle();
    }

    Future<void> volver() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    await abrirCaja('presupuestos');
    expect(find.text('Cambio de presupuesto'), findsOneWidget);
    expect(find.text('Nuevo presupuesto'), findsNothing);
    expect(find.textContaining('Presupuestos (500,00 €)'), findsOneWidget);
    await volver();

    await abrirCaja('pagos');
    expect(find.byKey(const ValueKey('pro-pagos')), findsOneWidget);
    expect(find.text('Añadir pago'), findsNothing);
    await volver();

    await abrirCaja('citas');
    expect(find.text('Nueva cita'), findsOneWidget);
    await volver();

    await abrirCaja('facturas');
    expect(find.text('Añadir factura'), findsOneWidget);
    expect(find.text('Sin facturas todavía.'), findsOneWidget);
    await volver();

    await abrirCaja('documentos');
    expect(find.text('Añadir documento'), findsOneWidget);
    await volver();

    // Información general en Pro: el trabajo, fotos y actividad; nunca
    // valorar (eso es del propietario).
    await abrirCaja('informacion');
    expect(find.byKey(const ValueKey('pro-el-trabajo')), findsOneWidget);
    expect(find.text('Añadir foto'), findsOneWidget);
    expect(find.text('Valorar el trabajo'), findsNothing);
    expect(find.text('T-EG-1'), findsOneWidget);
  });

  // El escenario de "oyente tardío" (trabajo_pro_agregado.dart ya
  // suscrito cuando se abre el detalle del mismo trabajo -- el bug real
  // de "se queda cargando para siempre" en producción, noviembre 2026) se
  // prueba en test/services/registro_service_late_subscriber_test.dart
  // contra el servicio real, sin widgets: un widget test equivalente
  // aquí se colgaba de forma consistente al desmontar el StreamBuilder,
  // pero aislado (confirmado con fake_cloud_firestore + RegistroService
  // directamente, sin flutter_test de por medio) el mecanismo funciona
  // correctamente y no cuelga -- es un artefacto del reloj simulado de
  // flutter_test al cerrar este Stream.multi concreto, no un fallo real.

  // CEO, 2026-12-10: «en documentos la lista se pueda abrir para ver los
  // documentos y los datos; ahora mismo solo es una lista en la que no
  // puedes entrar».
  group('Documentos del evento', () {
    Future<void> sembrarDocumentos(FakeFirebaseFirestore db) async {
      final col = db.collection('casas').doc(_casaId).collection('documentos');
      await col.doc('doc-cliente').set({
        'url': 'https://firebasestorage.googleapis.com/v0/b/x/o/casas%2Fcasa-1%2Fdocumentos%2FporRegistro%2Felem-1%2Freg-1%2F1_presupuesto.pdf?alt=media',
        'nombreArchivo': 'presupuesto.pdf',
        // Garantía y no presupuesto: los presupuestos en documento van a
        // la caja Presupuestos, no a Documentos (CEO, 2027-01-02).
        'tipo': 'garantia',
        'proveedor': 'Fontanería Paco',
        'importe': 320.5,
        'descripcionTrabajo': 'Garantía del grifo',
        'archivosAdicionales': <String>[],
        'elementoId': _elementoId,
        'registroId': _registroId,
        'estadoIA': 'confirmado',
        'creadoPorIA': true,
        'createdBy': 'cliente-1',
        'fecha': Timestamp.fromDate(DateTime(2026, 12, 3)),
        'createdAt': Timestamp.fromDate(DateTime(2026, 12, 3)),
      });
      await col.doc('doc-pro').set({
        'url': 'https://firebasestorage.googleapis.com/v0/b/x/o/casas%2Fcasa-1%2Fdocumentos%2FporRegistro%2Felem-1%2Freg-1%2F2_fin_IMG_1.jpg?alt=media',
        'nombreArchivo': 'fin_IMG_1.jpg',
        'tipo': 'otro',
        'descripcionTrabajo': 'Fin de trabajo',
        'archivosAdicionales': [
          'https://firebasestorage.googleapis.com/v0/b/x/o/casas%2Fcasa-1%2Fdocumentos%2FporRegistro%2Felem-1%2Freg-1%2F3_fin_IMG_2.jpg?alt=media',
        ],
        'elementoId': _elementoId,
        'registroId': _registroId,
        'estadoIA': 'confirmado',
        'creadoPorIA': false,
        'createdBy': 'pro-1',
        'fecha': Timestamp.fromDate(DateTime(2026, 12, 10)),
        'createdAt': Timestamp.fromDate(DateTime(2026, 12, 10)),
      });
    }

    Future<void> abrirPantalla(WidgetTester tester) async {
      final db = await _sembrar();
      await sembrarDocumentos(db);
      _conectarServicios(db);
      DocumentoService.debugUidOverride = 'pro-1';
      tester.view.physicalSize = const Size(800, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const RegistroProDetailScreen(
            casaId: _casaId,
            elementoId: _elementoId,
            registroId: _registroId,
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Pantalla principal (CEO, 2026-12-30): los documentos, en su caja.
      await tester.tap(find.byKey(const ValueKey('ficha-caja-documentos')));
      await tester.pumpAndSettle();
    }

    testWidgets('cada fila: importe con coma decimal, origen, quién lo subió y se puede abrir', (
      tester,
    ) async {
      await abrirPantalla(tester);

      final filaCliente = find.byKey(const ValueKey('pro-documento-doc-cliente'));
      final filaPro = find.byKey(const ValueKey('pro-documento-doc-pro'));
      expect(filaCliente, findsOneWidget);
      expect(filaPro, findsOneWidget);
      // `.euros`, nunca '320 €' redondeado.
      expect(find.text('320,50 €'), findsOneWidget);
      expect(find.text('320 €'), findsNothing);
      // Siempre dice qué es (CEO, 2026-12-31): «<Tipo> · <fecha>», y
      // debajo el proveedor y quién lo subió.
      expect(
        find.descendant(
          of: filaCliente,
          matching: find.text('Garantía · 3 dic'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: filaCliente,
          matching: find.text('Fontanería Paco · $textoSubidoPorCliente'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: filaPro,
          matching: find.text('Otro documento · 10 dic'),
        ),
        findsOneWidget,
      );
      // Ya no son filas muertas: chevron y ≥ 48 px.
      expect(
        find.descendant(of: filaPro, matching: find.byIcon(Icons.chevron_right)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: filaCliente, matching: find.byIcon(Icons.chevron_right)),
        findsOneWidget,
      );
      expect(tester.getSize(filaCliente).height, greaterThanOrEqualTo(48));
    });

    testWidgets('tocar un documento del cliente abre su ficha, solo lectura', (tester) async {
      await abrirPantalla(tester);

      final fila = find.byKey(const ValueKey('pro-documento-doc-cliente'));
      await tester.ensureVisible(fila);
      await tester.tap(fila);
      await tester.pumpAndSettle();

      expect(find.byType(DocumentoFichaScreen), findsOneWidget);
      expect(find.text('320,50 €'), findsOneWidget);
      expect(find.text(textoSubidoPorCliente), findsWidgets);
      expect(find.text('Ver PDF'), findsOneWidget);
      expect(find.text('Editar datos'), findsNothing);
      expect(find.text('Eliminar documento'), findsNothing);
    });

    testWidgets('las fotos de «Terminar trabajo»: ficha con todas las fotos y «Subido por ti»', (
      tester,
    ) async {
      await abrirPantalla(tester);

      final fila = find.byKey(const ValueKey('pro-documento-doc-pro'));
      await tester.ensureVisible(fila);
      await tester.tap(fila);
      await tester.pumpAndSettle();

      expect(find.text(textoSubidoPorTi), findsWidgets);
      expect(find.text('Fin de trabajo'), findsOneWidget);
      expect(find.text('Foto 1 de 2'), findsOneWidget);
      expect(find.text('Foto 2 de 2'), findsOneWidget);
    });

    // CEO, 2027-01-02: facturas en su caja, presupuestos en documento en
    // Presupuestos y ninguno repetido en Documentos.
    testWidgets('facturas y presupuestos en documento, cada uno en su caja', (
      tester,
    ) async {
      final db = await _sembrar();
      await sembrarDocumentos(db);
      final col = db.collection('casas').doc(_casaId).collection('documentos');
      Map<String, dynamic> doc(String tipo, double importe) => {
        'url': 'https://firebasestorage.googleapis.com/v0/b/x/o/casas%2Fcasa-1%2Fdocumentos%2FporRegistro%2Felem-1%2Freg-1%2F9_$tipo.pdf?alt=media',
        'nombreArchivo': '$tipo.pdf',
        'tipo': tipo,
        'importe': importe,
        'archivosAdicionales': <String>[],
        'elementoId': _elementoId,
        'registroId': _registroId,
        'estadoIA': 'confirmado',
        'creadoPorIA': false,
        'createdBy': 'pro-1',
        'fecha': Timestamp.fromDate(DateTime(2026, 12, 12)),
        'createdAt': Timestamp.fromDate(DateTime(2026, 12, 12)),
      };
      await col.doc('doc-factura').set(doc('factura', 242));
      await col.doc('doc-presupuesto').set(doc('presupuesto', 300));
      _conectarServicios(db);
      DocumentoService.debugUidOverride = 'pro-1';
      tester.view.physicalSize = const Size(800, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const RegistroProDetailScreen(
            casaId: _casaId,
            elementoId: _elementoId,
            registroId: _registroId,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 factura · 242,00 €'), findsOneWidget);
      expect(find.text('2 documentos'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ficha-caja-facturas')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pro-documento-doc-factura')), findsOneWidget);
      expect(find.byKey(const ValueKey('pro-documento-doc-cliente')), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ficha-caja-documentos')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pro-documento-doc-factura')), findsNothing);
      expect(find.byKey(const ValueKey('pro-documento-doc-presupuesto')), findsNothing);
      expect(find.byKey(const ValueKey('pro-documento-doc-cliente')), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ficha-caja-presupuestos')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pro-documento-doc-presupuesto')), findsOneWidget);
    });

    // CEO, 2026-12-11: título legible y el dinero del pago en la ficha.
    testWidgets('justificante de pago: título «Justificante de pago» y la ficha enseña el importe del pago', (
      tester,
    ) async {
      final db = await _sembrar();
      await sembrarDocumentos(db);
      final registro = db
          .collection('casas')
          .doc(_casaId)
          .collection('elementos')
          .doc(_elementoId)
          .collection('registros')
          .doc(_registroId);
      const urlRecibo =
          'https://firebasestorage.googleapis.com/v0/b/x/o/casas%2Fcasa-1%2Fdocumentos%2FporRegistro%2Felem-1%2Freg-1%2F4_image_picker_33828362-A9E3.jpg?alt=media';
      await registro.collection('pagos').doc('pg1').set({
        'fecha': Timestamp.fromDate(DateTime(2026, 12, 9)),
        'importe': 400,
        'metodo': 'transferencia',
        'concepto': 'Señal',
        'comprobante': urlRecibo,
        'createdBy': 'cliente-1',
      });
      await db.collection('casas').doc(_casaId).collection('documentos').doc('doc-justificante').set({
        'url': urlRecibo,
        'nombreArchivo': 'image_picker_33828362-A9E3.jpg',
        'tipo': 'justificante',
        'descripcionTrabajo': 'Pago: Señal',
        'archivosAdicionales': <String>[],
        'elementoId': _elementoId,
        'registroId': _registroId,
        'estadoIA': 'confirmado',
        'creadoPorIA': false,
        'createdBy': 'cliente-1',
        'origen': 'pago',
        'origenId': 'pg1',
        'fecha': Timestamp.fromDate(DateTime(2026, 12, 9)),
        'createdAt': Timestamp.fromDate(DateTime(2026, 12, 9)),
      });
      _conectarServicios(db);
      DocumentoService.debugUidOverride = 'pro-1';
      tester.view.physicalSize = const Size(800, 3600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const RegistroProDetailScreen(
            casaId: _casaId,
            elementoId: _elementoId,
            registroId: _registroId,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ficha-caja-documentos')));
      await tester.pumpAndSettle();

      final fila = find.byKey(const ValueKey('pro-documento-doc-justificante'));
      expect(
        find.descendant(of: fila, matching: find.text('Justificante de pago')),
        findsOneWidget,
      );
      // La descripción no se repite debajo; solo quién lo subió.
      expect(
        find.descendant(of: fila, matching: find.text(textoSubidoPorCliente)),
        findsOneWidget,
      );
      expect(find.descendant(of: fila, matching: find.textContaining('image_picker')), findsNothing);

      await tester.ensureVisible(fila);
      await tester.tap(fila);
      await tester.pumpAndSettle();

      expect(find.byType(DocumentoFichaScreen), findsOneWidget);
      expect(find.text('Importe del pago'), findsOneWidget);
      expect(find.text('400,00 €'), findsOneWidget);
      expect(find.text('Transferencia'), findsOneWidget);
    });
  });

  // CEO, 2026-12-11: «Descargar PDF» en Pro, el mismo Informe de
  // intervención que Hogar, en cualquier estado del trabajo.
  group('Descargar PDF', () {
    Future<FakeFirebaseFirestore> abrir(
      WidgetTester tester, {
      String estado = 'enCurso',
    }) async {
      final db = await _sembrar();
      final registroRef = db
          .collection('casas')
          .doc(_casaId)
          .collection('elementos')
          .doc(_elementoId)
          .collection('registros')
          .doc(_registroId);
      await registroRef.update({'estado': estado});
      await registroRef.collection('pagos').doc('pg1').set({
        'fecha': Timestamp.fromDate(DateTime(2026, 12, 9)),
        'importe': 400,
        'metodo': 'transferencia',
        'concepto': 'Señal',
        'createdBy': 'cliente-1',
      });
      // Informe completo (CEO, 2026-12-11): también cambios y documentos.
      await registroRef.collection('cambiosAlcance').doc('c1').set({
        'titulo': 'Válvula de seguridad',
        'estado': 'aprobado',
        'importeAdicional': 80,
        'createdAt': Timestamp.fromDate(DateTime(2026, 12, 8)),
      });
      await db.collection('casas').doc(_casaId).collection('documentos').doc('d1').set({
        'url': 'https://example.invalid/presupuesto.pdf',
        'nombreArchivo': 'presupuesto.pdf',
        'tipo': 'presupuesto',
        'archivosAdicionales': <String>[],
        'elementoId': _elementoId,
        'registroId': _registroId,
        'estadoIA': 'confirmado',
        'createdBy': 'pro-1',
        'createdAt': Timestamp.fromDate(DateTime(2026, 12, 7)),
      });
      _conectarServicios(db);
      tester.view.physicalSize = const Size(800, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const RegistroProDetailScreen(
            casaId: _casaId,
            elementoId: _elementoId,
            registroId: _registroId,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return db;
    }

    testWidgets('genera el informe con el registro, pagos, presupuestos, cambios y documentos', (
      tester,
    ) async {
      Registro? registroRecibido;
      DatosInformeTrabajo? datosRecibidos;
      RegistroProDetailScreen.debugDescargarPdfOverride =
          (context, {required registro, required datos}) async {
            registroRecibido = registro;
            datosRecibidos = datos;
          };
      await abrir(tester);

      // Los botones van al final, debajo de Documentos (CEO, 2026-12-11):
      // el ListView no los construye hasta acercarse, así que se baja antes.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('pro-descargar-pdf')),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('ficha-pro-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      final boton = find.byKey(const ValueKey('pro-descargar-pdf'));
      expect(boton, findsOneWidget);
      expect(
        find.descendant(of: boton, matching: find.byIcon(Icons.download_outlined)),
        findsOneWidget,
      );
      await tester.ensureVisible(boton);
      await tester.tap(find.text('Descargar PDF'));
      await tester.pumpAndSettle();

      expect(registroRecibido?.titulo, 'Revisión de la caldera');
      expect(datosRecibidos?.pagos, hasLength(1));
      expect(datosRecibidos?.totalPagado, 400);
      expect(datosRecibidos?.presupuestos, hasLength(1));
      expect(datosRecibidos?.cambios.single.titulo, 'Válvula de seguridad');
      expect(datosRecibidos?.documentos.single.id, 'd1');
      expect(tester.takeException(), isNull);
    });

    testWidgets('también está disponible con el trabajo terminado', (tester) async {
      var llamadas = 0;
      RegistroProDetailScreen.debugDescargarPdfOverride =
          (context, {required registro, required datos}) async {
            llamadas++;
          };
      await abrir(tester, estado: 'terminado');

      final texto = find.text('Descargar PDF');
      expect(texto, findsOneWidget);
      await tester.ensureVisible(texto);
      await tester.tap(texto);
      await tester.pumpAndSettle();
      expect(llamadas, 1);
    });
  });

  // CEO, 2026-12-11: «Compartir resumen» en Pro, igual que en Hogar pero
  // sin la casa (el profesional no la puede leer): con el elemento.
  group('Compartir resumen', () {
    Future<void> abrir(WidgetTester tester, {bool conPago = true}) async {
      final db = await _sembrar();
      if (conPago) {
        await db
            .collection('casas')
            .doc(_casaId)
            .collection('elementos')
            .doc(_elementoId)
            .collection('registros')
            .doc(_registroId)
            .collection('pagos')
            .doc('pg1')
            .set({
              'fecha': Timestamp.fromDate(DateTime(2026, 12, 9)),
              'importe': 400,
              'metodo': 'transferencia',
              'concepto': 'Señal',
              'createdBy': 'cliente-1',
            });
      }
      _conectarServicios(db);
      tester.view.physicalSize = const Size(800, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const RegistroProDetailScreen(
            casaId: _casaId,
            elementoId: _elementoId,
            registroId: _registroId,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<String?> tocarCompartir(WidgetTester tester) async {
      String? compartido;
      RegistroProDetailScreen.debugCompartirOverride = (texto) async {
        compartido = texto;
      };
      // Los botones van al final, debajo de Documentos (CEO, 2026-12-11):
      // el ListView no los construye hasta acercarse, así que se baja antes.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('pro-compartir-resumen')),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('ficha-pro-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      final boton = find.byKey(const ValueKey('pro-compartir-resumen'));
      expect(
        find.descendant(of: boton, matching: find.byIcon(Icons.share_outlined)),
        findsOneWidget,
      );
      await tester.ensureVisible(boton);
      await tester.tap(find.text('Compartir'));
      await tester.pumpAndSettle();
      return compartido;
    }

    testWidgets('comparte título · elemento, presupuesto, pagado y estado', (tester) async {
      await abrir(tester);
      final texto = await tocarCompartir(tester);
      expect(
        texto,
        'Expediente de "Revisión de la caldera" · Caldera\n'
        'Presupuesto: ${500.0.euros} €\n'
        'Pagado: ${400.0.euros} €\n'
        'Estado: En curso\n'
        'Gestionado con Repara.',
      );
    });

    testWidgets('sin pagos no incluye la línea «Pagado»', (tester) async {
      await abrir(tester, conPago: false);
      final texto = await tocarCompartir(tester);
      expect(texto, isNotNull);
      expect(texto, isNot(contains('Pagado:')));
      expect(texto, endsWith('Gestionado con Repara.'));
    });
  });

  test('textoResumenTrabajoPro: sin elemento no deja « · » colgando', () {
    final registro = Registro(
      id: 'r',
      elementoNombre: '',
      tipo: TipoRegistro.reparacion,
      esConProfesional: true,
      titulo: 'Grifo',
      estado: EstadoRegistro.nuevo,
      fecha: DateTime(2026, 12, 1),
    );
    expect(
      textoResumenTrabajoPro(registro, null).split('\n').first,
      'Expediente de "Grifo"',
    );
  });
}
