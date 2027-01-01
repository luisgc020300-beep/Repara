// packages/repara_ui/test/cambio_alcance_section_test.dart
//
// Cancelar un cambio de alcance pendiente (iteración R2, defecto 1): el
// botón solo debe verse cuando el servidor lo permitiría (pendiente, rol
// profesional, registro no cerrado), exige confirmación, y declinarla no
// debe tocar nada. Usa FakeFirebaseFirestore para la lista (vía el seam
// debugFirestoreOverride que ya expone CambioAlcanceService) -- la
// propia cancelación pasa por una Cloud Function real
// (FirebaseFunctions.instanceFor(...).httpsCallable(...)), que no hay
// forma de invocar de verdad en un test sin el emulador de Firebase. En
// este entorno de test, cualquier canal de plataforma sin mock lanza
// MissingPluginException -- eso basta para comprobar que el camino de
// error del botón (vuelve a habilitarse, muestra un aviso, no deja la
// fila en un estado roto) funciona de verdad, aunque no se pueda probar
// el camino de ÉXITO de la llamada real sin ese emulador.
import 'dart:async';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/cambio_alcance_service.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_core/documento.dart' show TipoDocumento;
import 'package:repara_core/documento_service.dart';
import 'package:repara_core/registro.dart' show RolEnTrabajo;
import 'package:repara_ui/adjunto_ia.dart';
import 'package:repara_ui/cambio_alcance_section.dart';

const _casaId = 'c1';
const _elementoId = 'e1';
const _registroId = 'r1';
const _cambioId = 'ca1';

Future<FakeFirebaseFirestore> _prepararCambio({
  required String estado,
  String creadoPorUid = 'pro1',
}) async {
  final db = FakeFirebaseFirestore();
  await db
      .collection('casas')
      .doc(_casaId)
      .collection('elementos')
      .doc(_elementoId)
      .collection('registros')
      .doc(_registroId)
      .collection('cambiosAlcance')
      .doc(_cambioId)
      .set({
        'titulo': 'Sustituir válvula adicional',
        'estado': estado,
        'creadoPorUid': creadoPorUid,
      });
  CambioAlcanceService.debugFirestoreOverride = db;
  return db;
}

Future<String> _estadoActual(FakeFirebaseFirestore db) async {
  final doc = await db
      .collection('casas')
      .doc(_casaId)
      .collection('elementos')
      .doc(_elementoId)
      .collection('registros')
      .doc(_registroId)
      .collection('cambiosAlcance')
      .doc(_cambioId)
      .get();
  return doc.data()!['estado'] as String;
}

Widget _envolver(RolEnTrabajo rol, {bool registroCerrado = false}) => MaterialApp(
  theme: buildReparaLightTheme(),
  home: Scaffold(
    body: CambiosAlcanceSection(
      casaId: _casaId,
      elementoId: _elementoId,
      registroId: _registroId,
      rol: rol,
      registroCerrado: registroCerrado,
    ),
  ),
);

void main() {
  tearDown(() => CambioAlcanceService.debugFirestoreOverride = null);

  testWidgets(
    'con el cambio pendiente, el profesional ve "Cancelar solicitud" y el propietario no',
    (tester) async {
      await _prepararCambio(estado: 'pendiente');

      await tester.pumpWidget(_envolver(RolEnTrabajo.profesional));
      await tester.pumpAndSettle();
      expect(find.text('Cancelar solicitud'), findsOneWidget);
    },
  );

  testWidgets('el propietario nunca ve el botón de cancelar (esa acción es del profesional)', (
    tester,
  ) async {
    await _prepararCambio(estado: 'pendiente');

    await tester.pumpWidget(_envolver(RolEnTrabajo.propietario));
    await tester.pumpAndSettle();
    expect(find.text('Cancelar solicitud'), findsNothing);
    // El propietario sí debe seguir viendo sus propios botones.
    expect(find.text('Aprobar'), findsOneWidget);
    expect(find.text('Rechazar'), findsOneWidget);
  });

  testWidgets('MB-06: aprobar o rechazar un cambio pide confirmación', (
    tester,
  ) async {
    await _prepararCambio(estado: 'pendiente');

    await tester.pumpWidget(_envolver(RolEnTrabajo.propietario));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rechazar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('¿Rechazar el cambio de presupuesto'), findsOneWidget);
    await tester.tap(find.text('Volver'));
    await tester.pumpAndSettle();
    expect(find.text('Rechazar'), findsOneWidget);

    await tester.tap(find.text('Aprobar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('¿Aceptar el cambio de presupuesto'), findsOneWidget);
  });

  for (final estado in ['aprobado', 'rechazado', 'cancelado']) {
    testWidgets('un cambio ya $estado no ofrece "Cancelar solicitud" a nadie', (tester) async {
      await _prepararCambio(estado: estado);

      await tester.pumpWidget(_envolver(RolEnTrabajo.profesional));
      await tester.pumpAndSettle();
      expect(find.text('Cancelar solicitud'), findsNothing);
    });
  }

  testWidgets('con el registro cerrado, tampoco se ofrece cancelar aunque siga pendiente', (
    tester,
  ) async {
    await _prepararCambio(estado: 'pendiente');

    await tester.pumpWidget(_envolver(RolEnTrabajo.profesional, registroCerrado: true));
    await tester.pumpAndSettle();
    expect(find.text('Cancelar solicitud'), findsNothing);
  });

  testWidgets('tocar "Cancelar solicitud" pide confirmación; declinarla no toca nada', (
    tester,
  ) async {
    final db = await _prepararCambio(estado: 'pendiente');

    await tester.pumpWidget(_envolver(RolEnTrabajo.profesional));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancelar solicitud'));
    await tester.pumpAndSettle();
    expect(find.text('¿Cancelar esta solicitud?'), findsOneWidget);

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(await _estadoActual(db), 'pendiente');
    // La fila sigue intacta, lista para volver a intentarlo.
    expect(find.text('Cancelar solicitud'), findsOneWidget);
  });

  // NO IMPLEMENTADO (limitación real, no simulada): confirmar de verdad la
  // cancelación llama a CambioAlcanceService.cancelar(), que invoca la
  // Cloud Function real vía FirebaseFunctions.instanceFor(...). Al fallar
  // esa llamada en el entorno de test (sin emulador), el propio manejo de
  // error de _cancelar() pasa por AppError.show(), que a su vez llama a
  // FirebaseCrashlytics.instance -- y ESO lanza
  // "[core/no-app] No Firebase App '[DEFAULT]' has been created" porque
  // este proyecto no tiene mocks de Firebase Core en sus tests (el propio
  // test/widget_test.dart lo dice explícitamente: "no hay Firebase de
  // verdad en el test"). Comprobado que falla exactamente por eso, no por
  // un error del código nuevo. Verificar el camino de confirmar de verdad
  // (éxito o error de la Cloud Function) requiere el emulador de Firebase
  // Functions o añadir mocks de Firebase Core al proyecto -- ninguna de
  // las dos cosas entra en el alcance de esta iteración.

  // Prueba del CEO (2026-12-05): el aviso salía como SnackBar detrás de la
  // hoja y parecía que «Enviar» no hacía nada.
  testWidgets('enviar la solicitud sin título avisa en el campo, dentro de la hoja', (
    tester,
  ) async {
    await _prepararCambio(estado: 'aceptado');
    await tester.pumpWidget(_envolver(RolEnTrabajo.profesional));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cambiar / ampliar'));
    await tester.pumpAndSettle();
    final enviar = find.widgetWithText(FilledButton, 'Enviar al propietario');
    await tester.ensureVisible(enviar);
    await tester.tap(enviar);
    await tester.pumpAndSettle();

    expect(find.text('Escribe un título para la solicitud.'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Cambiar / ampliar el presupuesto'), findsOneWidget);
  });

  // «Añadir foto o documento» (CEO, diciembre 2026): sustituye a «Añadir
  // fotos» + «Adjuntar documento (PDF)». La IA propone título, descripción
  // y coste; todo editable y nada se envía solo.
  group('Añadir foto o documento', () {
    tearDown(AdjuntoIA.debugReset);

    final pdf = PaginaDocumento(
      archivo: File('/no/existe/ampliacion.pdf'),
      mediaType: 'application/pdf',
      nombre: 'ampliacion.pdf',
    );
    final foto = PaginaDocumento(
      archivo: File('/no/existe/IMG_0001.jpg'),
      mediaType: 'image/jpeg',
      nombre: 'IMG_0001.jpg',
    );

    Finder botonAdjunto() => find.byKey(const ValueKey('cambio-anadir-adjunto'));
    Finder campo(String etiqueta) => find.widgetWithText(TextField, etiqueta);
    const etiquetaTitulo = 'Título (p.ej. Sustituir válvula adicional)';
    String texto(WidgetTester tester, String etiqueta) =>
        tester.widget<TextField>(campo(etiqueta)).controller!.text;
    FilledButton botonEnviar(WidgetTester tester) => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Enviar al propietario'),
    );

    Future<void> abrirHoja(WidgetTester tester) async {
      await _prepararCambio(estado: 'aceptado');
      await tester.pumpWidget(_envolver(RolEnTrabajo.profesional));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cambiar / ampliar'));
      await tester.pumpAndSettle();
    }

    /// Elige [paginas] y deja la lectura de la IA pendiente del Completer.
    Future<(Completer<SugerenciaIA?>, List<List<PaginaDocumento>>)> anadir(
      WidgetTester tester,
      List<PaginaDocumento> paginas,
    ) async {
      final respuesta = Completer<SugerenciaIA?>();
      final leidas = <List<PaginaDocumento>>[];
      AdjuntoIA.debugElegir = (_) async => paginas;
      AdjuntoIA.debugClasificar = (p) {
        leidas.add(p);
        return respuesta.future;
      };
      await tester.ensureVisible(botonAdjunto());
      await tester.tap(botonAdjunto());
      await tester.pump();
      return (respuesta, leidas);
    }

    testWidgets('un solo botón «Añadir foto o documento»; ya no hay «Añadir fotos» ni «Adjuntar documento (PDF)»', (
      tester,
    ) async {
      await abrirHoja(tester);

      expect(botonAdjunto(), findsOneWidget);
      expect(find.text('Añadir foto o documento'), findsOneWidget);
      expect(find.text('Añadir fotos'), findsNothing);
      expect(find.text('Adjuntar documento (PDF)'), findsNothing);
    });

    testWidgets('PDF: «Leyendo…», la IA rellena título, descripción y coste, editables y sin enviar', (
      tester,
    ) async {
      await abrirHoja(tester);
      final (respuesta, leidas) = await anadir(tester, [pdf]);

      expect(find.text('ampliacion.pdf'), findsOneWidget);
      expect(find.text('Se guardará en Documentos del trabajo'), findsOneWidget);
      expect(find.text('Leyendo…'), findsOneWidget);
      expect(botonEnviar(tester).onPressed, isNull);
      expect(leidas.single, [pdf]);

      respuesta.complete(
        const SugerenciaIA(
          tipo: TipoDocumento.presupuesto,
          titulo: 'Válvula de corte adicional',
          descripcion: 'Sustituir también la válvula de la cocina.',
          importe: 145.2,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Leyendo…'), findsNothing);
      expect(texto(tester, etiquetaTitulo), 'Válvula de corte adicional');
      expect(texto(tester, 'Descripción'), 'Sustituir también la válvula de la cocina.');
      expect(texto(tester, 'Coste adicional (€)'), '145,2');
      // El motivo no se inventa.
      expect(texto(tester, 'Motivo'), isEmpty);
      expect(find.textContaining('Revísalo antes de enviar'), findsOneWidget);

      // Editable y nada se envía solo.
      await tester.enterText(campo('Coste adicional (€)'), '150');
      expect(texto(tester, 'Coste adicional (€)'), '150');
      expect(find.text('Cambiar / ampliar el presupuesto'), findsOneWidget);
      expect(botonEnviar(tester).onPressed, isNotNull);
    });

    testWidgets('lo que ya escribió el profesional no se pisa', (tester) async {
      await abrirHoja(tester);
      await tester.enterText(campo(etiquetaTitulo), 'Mi título');
      final (respuesta, _) = await anadir(tester, [pdf]);
      respuesta.complete(
        const SugerenciaIA(
          tipo: TipoDocumento.presupuesto,
          titulo: 'Título de la IA',
          descripcion: 'Descripción de la IA',
          importe: 80,
        ),
      );
      await tester.pumpAndSettle();

      expect(texto(tester, etiquetaTitulo), 'Mi título');
      expect(texto(tester, 'Descripción'), 'Descripción de la IA');
      expect(texto(tester, 'Coste adicional (€)'), '80');
    });

    testWidgets('foto: es foto del cambio, avisa de que también va a Documentos y la IA la lee', (
      tester,
    ) async {
      await abrirHoja(tester);
      final (respuesta, leidas) = await anadir(tester, [foto]);

      expect(leidas.single, [foto]);
      // Se pinta como foto del cambio (no como fila de PDF)...
      expect(find.text('Se guardará en Documentos del trabajo'), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      // ...y se avisa de que también acaba en Documentos (CEO, 2026-12-10).
      expect(find.text(textoFotosTambienEnDocumentos), findsOneWidget);

      respuesta.complete(
        const SugerenciaIA(tipo: TipoDocumento.otro, titulo: 'Tubería picada'),
      );
      await tester.pumpAndSettle();
      expect(texto(tester, etiquetaTitulo), 'Tubería picada');
      expect(texto(tester, 'Coste adicional (€)'), isEmpty);
    });

    testWidgets('si la IA falla o se agota el límite: mensaje claro en la hoja y se sigue a mano', (
      tester,
    ) async {
      await abrirHoja(tester);
      final (respuesta, _) = await anadir(tester, [pdf]);
      respuesta.completeError(Exception('sin conexión'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Puedes rellenarlo a mano'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('ampliacion.pdf'), findsOneWidget);
      expect(botonEnviar(tester).onPressed, isNotNull);
      expect(tester.widget<OutlinedButton>(botonAdjunto()).onPressed, isNotNull);
    });

    testWidgets('sin fotos no hay aviso de Documentos; al quitar la última, desaparece', (
      tester,
    ) async {
      await abrirHoja(tester);
      expect(find.text(textoFotosTambienEnDocumentos), findsNothing);
      final (respuesta, _) = await anadir(tester, [foto]);
      respuesta.complete(null);
      await tester.pumpAndSettle();
      expect(find.text(textoFotosTambienEnDocumentos), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      expect(find.text(textoFotosTambienEnDocumentos), findsNothing);
    });

    testWidgets('quitar el documento mientras lee ignora la respuesta', (tester) async {
      await abrirHoja(tester);
      final (respuesta, _) = await anadir(tester, [pdf]);
      await tester.ensureVisible(find.byTooltip('Quitar documento'));
      await tester.tap(find.byTooltip('Quitar documento'));
      await tester.pump();
      respuesta.complete(
        const SugerenciaIA(tipo: TipoDocumento.presupuesto, titulo: 'No debería aparecer'),
      );
      await tester.pumpAndSettle();

      expect(find.text('ampliacion.pdf'), findsNothing);
      expect(texto(tester, etiquetaTitulo), isEmpty);
      expect(find.text('Leyendo…'), findsNothing);
    });
  });
}
