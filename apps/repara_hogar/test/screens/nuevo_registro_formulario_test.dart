// Un solo formulario de evento (CEO, 2027-01-02): el mismo para crear a
// mano, editar y crear escaneando. Al editar, los mismos campos en el mismo
// orden; lo que no se puede cambiar se ve deshabilitado con el porqué (antes
// era otra hoja, editar_registro_sheet.dart, que ahora abre este
// formulario). Al escanear llega relleno por la IA con el documento
// adjunto.
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart' hide Type;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/registro.dart';
import 'package:repara_core/registro_service.dart';
import 'package:repara_hogar/models/casa.dart';
import 'package:repara_hogar/screens/editar_registro_sheet.dart';
import 'package:repara_hogar/screens/nuevo_registro_screen.dart';
import 'package:repara_hogar/services/contacto_service.dart';
import 'package:repara_ui/documento_adjunto.dart';

const _casaId = 'casa-1';
const _elemento = 'elem-1';
const _casa = Casa(
  id: _casaId,
  nombre: 'Mi casa',
  ownerUid: 'u1',
  members: ['u1'],
  memberProfiles: {},
);

Registro _registro({String? profesionalUid, double? coste}) => Registro(
  id: 'reg-1',
  elementoNombre: 'Caldera',
  tipo: TipoRegistro.reparacion,
  esConProfesional: profesionalUid != null,
  titulo: 'Fuga',
  estado: EstadoRegistro.terminado,
  fecha: DateTime(2026, 11, 3),
  profesionalUid: profesionalUid,
  coste: coste,
);

void _pantallaGrande(WidgetTester tester) {
  tester.view.physicalSize = const Size(800 * 3, 3200 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Abre «Editar evento» como lo hace la ficha (mostrarEditarRegistroSheet).
Future<FakeFirebaseFirestore> _editar(
  WidgetTester tester,
  Registro registro,
) async {
  final db = FakeFirebaseFirestore();
  await db
      .collection('casas')
      .doc(_casaId)
      .collection('elementos')
      .doc(_elemento)
      .collection('registros')
      .doc(registro.id)
      .set(registro.toMap());
  RegistroService.debugFirestoreOverride = db;
  addTearDown(() => RegistroService.debugFirestoreOverride = null);
  _pantallaGrande(tester);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => mostrarEditarRegistroSheet(
              context,
              casaId: _casaId,
              elementoId: _elemento,
              registro: registro,
            ),
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return db;
}

Future<Map<String, dynamic>> _leido(FakeFirebaseFirestore db) async {
  final doc = await db
      .collection('casas')
      .doc(_casaId)
      .collection('elementos')
      .doc(_elemento)
      .collection('registros')
      .doc('reg-1')
      .get();
  return doc.data()!;
}

final _tiposBloqueados = find.descendant(
  of: find.byKey(const ValueKey('registro-tipos')),
  matching: find.byType(ChoiceChip),
);

Future<void> _escanear(WidgetTester tester, DocumentoAdjunto documento) async {
  ContactoService.debugFirestoreOverride = FakeFirebaseFirestore();
  addTearDown(() => ContactoService.debugFirestoreOverride = null);
  _pantallaGrande(tester);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildReparaLightTheme(),
      home: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () => abrirNuevoRegistroScreen(
            context,
            casa: _casa,
            elementoId: _elemento,
            elementoNombre: 'Caldera',
            documento: documento,
          ),
          child: const Text('abrir'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

final _pagina = PaginaDocumento(
  archivo: File('no-existe.pdf'),
  mediaType: 'application/pdf',
  nombre: 'factura-fontanero.pdf',
);

void main() {
  group('crear a mano', () {
    testWidgets('sin documento ni «Revísalo», con «¿Ya se ha realizado?»', (
      tester,
    ) async {
      _pantallaGrande(tester);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildReparaLightTheme(),
          home: const NuevoRegistroScreen(
            casa: _casa,
            casaId: _casaId,
            elementoId: _elemento,
            elementoNombre: 'Caldera',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Añadir evento'), findsOneWidget);
      expect(find.text('Documento adjunto'), findsNothing);
      expect(find.text('Datos del documento'), findsNothing);
      expect(find.text(InsigniaRevisalo.texto), findsNothing);
      expect(find.text('¿Ya se ha realizado el evento?'), findsOneWidget);
      expect(find.byKey(const ValueKey('registro-estado')), findsNothing);
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const ValueKey('registro-con-profesional')),
            )
            .onChanged,
        isNotNull,
      );
    });
  });

  group('editar', () {
    testWidgets('sin profesional: mismo formulario, relleno; guardar escribe tipo y fecha', (
      tester,
    ) async {
      final db = await _editar(tester, _registro(coste: 80));
      expect(find.byType(NuevoRegistroScreen), findsOneWidget);
      expect(find.text('Editar evento'), findsWidgets);
      expect(find.widgetWithText(TextField, 'Fuga'), findsOneWidget);
      expect(find.widgetWithText(TextField, '80'), findsOneWidget);
      expect(find.text('3/11/2026'), findsOneWidget);
      // Tipo editable.
      expect(_tiposBloqueados, findsNWidgets(TipoRegistro.values.length));
      expect(
        tester.widgetList<ChoiceChip>(_tiposBloqueados).every(
          (c) => c.onSelected != null,
        ),
        isTrue,
      );
      expect(find.text(textoTipoLoPusoElProfesional), findsNothing);
      // «¿Lo hace un profesional?» deshabilitado, con el porqué.
      final conPro = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey('registro-con-profesional')),
      );
      expect(conPro.onChanged, isNull);
      expect(conPro.value, isFalse);
      expect(find.text(textoConProfesionalSeCambiaEnLaFicha), findsOneWidget);
      // En lugar de «¿Ya se ha realizado?», el estado.
      expect(find.text('¿Ya se ha realizado el evento?'), findsNothing);
      expect(find.text('Estado: Terminado'), findsOneWidget);
      expect(find.text(textoEstadoSeCambiaEnLaFicha), findsOneWidget);

      await tester.tap(
        find.widgetWithText(ChoiceChip, nombreTipoRegistro(TipoRegistro.compra)),
      );
      await tester.pump();
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();

      final datos = await _leido(db);
      expect(datos['tipo'], 'compra');
      expect(datos['fecha'], isA<Timestamp>());
      expect((datos['fecha'] as Timestamp).toDate(), DateTime(2026, 11, 3));
      expect(datos['coste'], 80);
      expect(datos['estado'], 'terminado');
      expect(find.byType(NuevoRegistroScreen), findsNothing);
    });

    testWidgets('con profesional: el tipo se ve deshabilitado con el porqué y no se escribe', (
      tester,
    ) async {
      final db = await _editar(tester, _registro(profesionalUid: 'pro-1'));
      expect(find.text('Editar trabajo'), findsWidgets);
      expect(_tiposBloqueados, findsNWidgets(TipoRegistro.values.length));
      expect(
        tester.widgetList<ChoiceChip>(_tiposBloqueados).every(
          (c) => c.onSelected == null,
        ),
        isTrue,
      );
      expect(
        tester
            .widget<ChoiceChip>(
              find.widgetWithText(
                ChoiceChip,
                nombreTipoRegistro(TipoRegistro.reparacion),
              ),
            )
            .selected,
        isTrue,
      );
      expect(find.byKey(const ValueKey('registro-tipo-bloqueado')), findsOneWidget);
      expect(find.text(textoTipoLoPusoElProfesional), findsOneWidget);
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const ValueKey('registro-con-profesional')),
            )
            .value,
        isTrue,
      );
      // Con profesional, coste y profesionales no se editan aquí.
      expect(find.byKey(const ValueKey('registro-coste')), findsNothing);
      expect(find.text('Profesionales (opcional)'), findsNothing);

      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();
      final datos = await _leido(db);
      expect(datos['tipo'], 'reparacion');
      expect(datos['profesionalUid'], 'pro-1');
    });

    testWidgets('sin título no guarda', (tester) async {
      final db = await _editar(tester, _registro());
      await tester.enterText(find.byKey(const ValueKey('registro-titulo')), ' ');
      await tester.tap(find.text('Guardar cambios'));
      await tester.pump();
      expect(find.text('Obligatorio'), findsOneWidget);
      expect((await _leido(db))['titulo'], 'Fuga');
    });
  });

  group('escaneando', () {
    testWidgets('relleno por la IA, con el documento adjunto y «Revísalo»', (
      tester,
    ) async {
      await _escanear(
        tester,
        DocumentoAdjunto(
          paginas: [_pagina],
          sugerencia: SugerenciaIA(
            tipo: TipoDocumento.factura,
            numeroReferencia: 'F-12',
            fecha: DateTime(2026, 12, 1),
            importe: 150,
            proveedor: 'Fontanería López',
            nifCif: 'B22222222',
            descripcionTrabajo: 'Cambio de válvula',
          ),
        ),
      );
      expect(find.text('Añadir evento'), findsOneWidget);
      expect(find.byKey(const ValueKey('documento-adjunto')), findsOneWidget);
      expect(find.text('factura-fontanero.pdf'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Factura · F-12'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Cambio de válvula'), findsOneWidget);
      expect(find.widgetWithText(TextField, '150'), findsOneWidget);
      expect(find.text('1/12/2026'), findsOneWidget);
      expect(find.text('Fontanería López'), findsOneWidget);
      expect(
        tester
            .widget<ChoiceChip>(
              find.widgetWithText(
                ChoiceChip,
                nombreTipoRegistro(TipoRegistro.reparacion),
              ),
            )
            .selected,
        isTrue,
      );
      // Tipo, título, descripción, coste, fecha, profesionales y la sección.
      expect(find.text(InsigniaRevisalo.texto), findsNWidgets(7));
      await tester.enterText(
        find.byKey(const ValueKey('registro-titulo')),
        'Válvula nueva',
      );
      await tester.pump();
      expect(find.text(InsigniaRevisalo.texto), findsNWidgets(6));

      final pagada = find.byKey(const ValueKey('registro-ya-pagada'));
      expect(pagada, findsOneWidget);
      expect(tester.widget<SwitchListTile>(pagada).value, isTrue);
      // «¿Ya se ha realizado?» desactivado: sin pregunta de pago.
      await tester.tap(find.text('¿Ya se ha realizado el evento?'));
      await tester.pump();
      expect(pagada, findsNothing);

      expect(find.text('NIF/CIF (opcional)'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('datos-documento-cabecera')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'B22222222'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'F-12'), findsOneWidget);
      // La descripción es del evento: no se repite en la sección.
      expect(find.text('Descripción del servicio/reparación'), findsNothing);
    });

    testWidgets('el emisor que coincide con un contacto queda elegido', (
      tester,
    ) async {
      await _escanear(
        tester,
        DocumentoAdjunto(
          paginas: [_pagina],
          sugerencia: const SugerenciaIA(
            tipo: TipoDocumento.factura,
            proveedor: 'FONTANERIA LOPEZ S.L.',
            proveedorSugerido: 'Fontanería López',
          ),
          contactos: const [
            (id: 'ct1', nombre: 'Fontanería López', especialidad: 'Fontanero'),
          ],
        ),
      );
      expect(find.text('Fontanería López'), findsOneWidget);
      expect(find.text('FONTANERIA LOPEZ S.L.'), findsNothing);
    });
  });
}
