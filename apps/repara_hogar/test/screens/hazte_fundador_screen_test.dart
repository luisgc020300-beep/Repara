// test/screens/hazte_fundador_screen_test.dart
//
// «Hazte Fundador» (CEO, 2027-01-02) con una tienda falsa: textos, casilla
// obligatoria antes de pagar, iOS sin venta, restaurar y las respuestas del
// servidor. La verificación real con Google Play y las plazas están en
// functions-tests/fundador.test.js.
import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/design_tokens.dart';
import 'package:repara_hogar/screens/hazte_fundador_screen.dart';
import 'package:repara_hogar/services/compra_fundador.dart';
import 'package:repara_hogar/services/fundador_service.dart';

class _TiendaFalsa implements TiendaFundador {
  final controlador = StreamController<List<CompraTienda>>.broadcast();
  bool hayTienda = true;
  ProductoFundador? productoFalso = const ProductoFundador(
    id: productoFundadorId,
    precio: '19,00 €',
  );
  int comprasLanzadas = 0;
  int restauraciones = 0;
  final completadas = <CompraTienda>[];

  @override
  Future<bool> disponible() async => hayTienda;

  @override
  Future<ProductoFundador?> cargarProducto() async => productoFalso;

  @override
  Stream<List<CompraTienda>> get compras => controlador.stream;

  @override
  Future<bool> comprar(ProductoFundador producto) async {
    comprasLanzadas++;
    return true;
  }

  @override
  Future<void> restaurar() async => restauraciones++;

  @override
  Future<void> completar(CompraTienda compra) async => completadas.add(compra);

  void emitir(String token, EstadoCompraTienda estado) => controlador.add([
    CompraTienda(
      productId: productoFundadorId,
      purchaseToken: token,
      estado: estado,
      pendienteCompletar: true,
    ),
  ]);
}

void main() {
  late _TiendaFalsa tienda;
  late CompraFundador compra;
  late List<String> verificados;
  late Future<String> Function(String token) respuestaServidor;
  late PlazasFundador plazasAlComprar;

  setUp(() {
    tienda = _TiendaFalsa();
    verificados = [];
    respuestaServidor = (_) async => 'ok';
    plazasAlComprar = const PlazasFundador(total: 20, vendidas: 13);
    CompraFundador.debugRegistrar = (_, _) {};
    compra = CompraFundador(
      tienda: tienda,
      verificar: ({required purchaseToken, required productId}) {
        verificados.add(purchaseToken);
        return respuestaServidor(purchaseToken);
      },
      leerPlazas: () async => plazasAlComprar,
      esperaRestaurar: const Duration(milliseconds: 200),
    );
  });

  tearDown(() {
    compra.dispose();
    CompraFundador.debugRegistrar = null;
  });

  Future<void> abrir(
    WidgetTester tester, {
    bool seVende = true,
    bool yaEs = false,
    PlazasFundador plazas = const PlazasFundador(total: 20, vendidas: 13),
    OrigenFundador? origen,
  }) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildReparaLightTheme(),
        home: HazteFundadorScreen(
          origen: origen,
          compra: compra,
          seVende: seVende,
          esFundador: Stream.value(yaEs),
          plazas: Stream.value(plazas),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('muestra lo que incluye, las plazas, el precio de Play y el texto legal', (
    tester,
  ) async {
    await abrir(tester, origen: OrigenFundador.dossierPdf);

    expect(find.text(textoFundadorTitulo), findsOneWidget);
    expect(find.text('El dossier PDF completo es para Fundadores.'), findsOneWidget);
    expect(find.text(textoFundadorBeneficioPdf), findsOneWidget);
    expect(find.text(textoFundadorBeneficioViviendas), findsOneWidget);
    expect(find.text(textoFundadorBeneficioIA), findsOneWidget);
    expect(find.text('Solo 20 plazas · quedan 7'), findsOneWidget);
    expect(find.text('Comprar por 19,00 €'), findsOneWidget);
    expect(find.text(textoFundadorCasilla), findsOneWidget);
    expect(find.text(textoFundadorLegal), findsOneWidget);
    expect(find.text('Términos de uso'), findsOneWidget);
    expect(find.text('Política de privacidad'), findsOneWidget);
    expect(find.text(textoFundadorRestaurar), findsOneWidget);
    // La casilla empieza sin marcar.
    expect(tester.widget<Checkbox>(find.byKey(const Key('fundadorCasilla'))).value, isFalse);
  });

  testWidgets('sin marcar la casilla no se lanza la compra; marcada, sí', (tester) async {
    await abrir(tester);

    await tester.tap(find.byKey(const Key('fundadorComprar')));
    await tester.pumpAndSettle();
    expect(tienda.comprasLanzadas, 0);
    expect(find.text(textoFundadorErrorCasilla), findsOneWidget);

    await tester.tap(find.byKey(const Key('fundadorCasilla')));
    await tester.pumpAndSettle();
    expect(find.text(textoFundadorErrorCasilla), findsNothing);

    await tester.tap(find.byKey(const Key('fundadorComprar')));
    // Sin pumpAndSettle: mientras espera a Google Play gira un indicador.
    await tester.pump();
    await tester.pump();
    expect(tienda.comprasLanzadas, 1);
  });

  testWidgets('compra completa: verifica el token, la completa y avisa', (tester) async {
    await abrir(tester);
    await tester.tap(find.byKey(const Key('fundadorCasilla')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('fundadorComprar')));
    await tester.pump();
    await tester.pump();

    tienda.emitir('tok-1', EstadoCompraTienda.comprada);
    await tester.pumpAndSettle();

    expect(verificados, ['tok-1']);
    expect(tienda.completadas, hasLength(1));
    expect(find.text(textoFundadorExito), findsOneWidget);
  });

  testWidgets('si se agotan mientras paga, avisa y NO completa la compra (Google la reembolsa)', (
    tester,
  ) async {
    respuestaServidor = (_) async => 'agotado';
    await abrir(tester);
    await tester.tap(find.byKey(const Key('fundadorCasilla')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('fundadorComprar')));
    await tester.pump();
    await tester.pump();

    tienda.emitir('tok-2', EstadoCompraTienda.comprada);
    await tester.pumpAndSettle();

    expect(tienda.completadas, isEmpty);
    expect(find.text(textoFundadorAgotadoAlComprar), findsOneWidget);
  });

  testWidgets('si el servidor ya no tiene plazas al ir a comprar, no abre Google Play', (
    tester,
  ) async {
    plazasAlComprar = const PlazasFundador(total: 20, vendidas: 20);
    await abrir(tester);
    await tester.tap(find.byKey(const Key('fundadorCasilla')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('fundadorComprar')));
    await tester.pumpAndSettle();

    expect(tienda.comprasLanzadas, 0);
    expect(find.text(textoFundadorAgotado), findsOneWidget);
  });

  testWidgets('con las plazas agotadas no hay botón de compra', (tester) async {
    await abrir(tester, plazas: const PlazasFundador(total: 20, vendidas: 20));

    expect(find.text(textoFundadorAgotado), findsOneWidget);
    expect(find.byKey(const Key('fundadorComprar')), findsNothing);
    expect(find.byKey(const Key('fundadorCasilla')), findsNothing);
  });

  testWidgets('restaurar: pide las compras a Play y activa la que llega', (tester) async {
    await abrir(tester);

    await tester.tap(find.byKey(const Key('fundadorRestaurar')));
    await tester.pump();
    expect(tienda.restauraciones, 1);

    tienda.emitir('tok-antiguo', EstadoCompraTienda.restaurada);
    await tester.pumpAndSettle();

    expect(verificados, ['tok-antiguo']);
    expect(find.text(textoFundadorExito), findsOneWidget);
  });

  testWidgets('restaurar sin compras: lo dice', (tester) async {
    await abrir(tester);

    await tester.tap(find.byKey(const Key('fundadorRestaurar')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(verificados, isEmpty);
    expect(find.text(textoFundadorSinCompras), findsOneWidget);
  });

  testWidgets('una compra de otra cuenta se explica y no se completa', (tester) async {
    respuestaServidor = (_) async => throw FirebaseFunctionsException(
      code: 'already-exists',
      message: 'Esta compra ya está asociada a otra cuenta de Repara.',
    );
    await abrir(tester);
    await tester.tap(find.byKey(const Key('fundadorRestaurar')));
    await tester.pump();
    tienda.emitir('tok-ajeno', EstadoCompraTienda.restaurada);
    await tester.pumpAndSettle();

    expect(tienda.completadas, isEmpty);
    expect(find.text(textoFundadorOtraCuenta), findsOneWidget);
  });

  testWidgets('un pago pendiente en Play no se verifica todavía', (tester) async {
    await abrir(tester);
    tienda.emitir('tok-pend', EstadoCompraTienda.pendiente);
    await tester.pumpAndSettle();

    expect(verificados, isEmpty);
    expect(find.text(textoFundadorPendiente), findsOneWidget);
  });

  testWidgets('en iOS no se vende: «Disponible en Android», sin botón ni restaurar', (
    tester,
  ) async {
    await abrir(tester, seVende: false);

    expect(find.text(textoFundadorSoloAndroid), findsOneWidget);
    expect(find.byKey(const Key('fundadorComprar')), findsNothing);
    expect(find.byKey(const Key('fundadorCasilla')), findsNothing);
    expect(find.byKey(const Key('fundadorRestaurar')), findsNothing);
    expect(find.textContaining('Comprar por'), findsNothing);
  });

  testWidgets('quien ya es Fundador lo ve y no puede volver a comprar', (tester) async {
    await abrir(tester, yaEs: true);

    expect(find.text(textoFundadorYaEres), findsOneWidget);
    expect(find.byKey(const Key('fundadorComprar')), findsNothing);
  });

  testWidgets('sin Google Play en el dispositivo lo dice en vez del botón', (tester) async {
    tienda.hayTienda = false;
    await abrir(tester);

    expect(find.text(textoFundadorTiendaNoDisponible), findsOneWidget);
    expect(find.byKey(const Key('fundadorComprar')), findsNothing);
  });
}
