// apps/repara_hogar/lib/services/compra_fundador.dart
//
// Compra de Fundador con Google Play Billing (paquete oficial
// in_app_purchase). Solo Android: en iOS no se vende (no hay App Store).
//
// Orden de la compra (ver functions/fundador.js):
// 1. Antes de lanzarla se vuelve a leer config/fundador: sin plazas, no se
//    deja comprar.
// 2. Play cobra y entrega la compra por purchaseStream.
// 3. El purchaseToken va a verificarCompraFundador, que verifica con Google,
//    asigna la plaza y CONFIRMA la compra en Play.
// 4. Solo si el servidor dice 'ok' se llama a completePurchase (en Android
//    también confirma: sirve de reintento si la confirmación del servidor
//    falló). Si dice 'agotado' o 'yaFundador' NO se completa: Google
//    reembolsa solo las compras sin confirmar a los 3 días.
import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'fundador_service.dart';

/// Producto tal y como lo devuelve la tienda: el precio es el texto
/// localizado de Play («19,00 €»), nunca uno escrito en el código.
class ProductoFundador {
  const ProductoFundador({required this.id, required this.precio, this.original});

  final String id;
  final String precio;
  final Object? original;
}

enum EstadoCompraTienda { pendiente, comprada, restaurada, error, cancelada }

class CompraTienda {
  const CompraTienda({
    required this.productId,
    required this.purchaseToken,
    required this.estado,
    this.pendienteCompletar = false,
    this.original,
  });

  final String productId;
  final String purchaseToken;
  final EstadoCompraTienda estado;
  final bool pendienteCompletar;
  final Object? original;
}

/// Lo mínimo de la tienda que usa Fundador, para poder probar la pantalla
/// sin Google Play.
abstract class TiendaFundador {
  Future<bool> disponible();
  Future<ProductoFundador?> cargarProducto();
  Stream<List<CompraTienda>> get compras;
  Future<bool> comprar(ProductoFundador producto);
  Future<void> restaurar();
  Future<void> completar(CompraTienda compra);
}

class TiendaFundadorPlay implements TiendaFundador {
  InAppPurchase get _iap => InAppPurchase.instance;

  @override
  Future<bool> disponible() => _iap.isAvailable();

  @override
  Future<ProductoFundador?> cargarProducto() async {
    final res = await _iap.queryProductDetails({productoFundadorId});
    if (res.error != null) {
      debugPrint('Fundador: error al cargar el producto: ${res.error}');
    }
    for (final p in res.productDetails) {
      if (p.id == productoFundadorId) {
        return ProductoFundador(id: p.id, precio: p.price, original: p);
      }
    }
    return null;
  }

  @override
  Stream<List<CompraTienda>> get compras => _iap.purchaseStream.map(
    (lista) => lista.map(_convertir).toList(),
  );

  CompraTienda _convertir(PurchaseDetails p) => CompraTienda(
    productId: p.productID,
    // En Android serverVerificationData es el purchaseToken de Play.
    purchaseToken: p.verificationData.serverVerificationData,
    estado: switch (p.status) {
      PurchaseStatus.pending => EstadoCompraTienda.pendiente,
      PurchaseStatus.purchased => EstadoCompraTienda.comprada,
      PurchaseStatus.restored => EstadoCompraTienda.restaurada,
      PurchaseStatus.error => EstadoCompraTienda.error,
      PurchaseStatus.canceled => EstadoCompraTienda.cancelada,
    },
    pendienteCompletar: p.pendingCompletePurchase,
    original: p,
  );

  @override
  Future<bool> comprar(ProductoFundador producto) => _iap.buyNonConsumable(
    purchaseParam: PurchaseParam(
      productDetails: producto.original! as ProductDetails,
    ),
  );

  @override
  Future<void> restaurar() => _iap.restorePurchases();

  @override
  Future<void> completar(CompraTienda compra) async {
    final original = compra.original;
    if (original is PurchaseDetails && original.pendingCompletePurchase) {
      await _iap.completePurchase(original);
    }
  }
}

enum EstadoFundador {
  inactivo,
  comprando,
  verificando,
  restaurando,
  exito,
  pendiente,
  agotado,
  yaFundador,
  otraCuenta,
  sinCompras,
  error,
}

typedef VerificarCompraFundador =
    Future<String> Function({
      required String purchaseToken,
      required String productId,
    });

// Textos de la compra (visibles al usuario).
const textoFundadorExito =
    '¡Ya eres Fundador! Gracias por apoyar Repara desde el principio. Como '
    'aceptaste, Fundador se ha activado al momento, así que no se aplica el '
    'derecho de desistimiento. Google Play te envía el recibo por correo.';
const textoFundadorAgotadoAlComprar =
    'Lo sentimos: las plazas de Fundador se han agotado mientras comprabas. '
    'No hemos activado la compra y Google Play te devolverá el importe '
    'automáticamente en un máximo de 3 días.';
const textoFundadorAgotado = 'Las plazas de Fundador están agotadas.';
const textoFundadorYaEras =
    'Ya eras Fundador con esta cuenta. Esta segunda compra no se activa y '
    'Google Play te la devolverá automáticamente en un máximo de 3 días.';
const textoFundadorPendiente =
    'Tu pago está pendiente en Google Play. Cuando se complete, vuelve aquí '
    'y pulsa «Restaurar compra».';
const textoFundadorOtraCuenta =
    'Esta compra ya está asociada a otra cuenta de Repara. Entra con esa '
    'cuenta o escríbenos a soporte.';
const textoFundadorSinCompras =
    'No hemos encontrado ninguna compra de Fundador en tu cuenta de Google Play.';
const textoFundadorErrorVerificar =
    'No hemos podido confirmar la compra. Tu pago está a salvo: inténtalo de '
    'nuevo con «Restaurar compra».';
const textoFundadorErrorTienda =
    'No se pudo completar la compra en Google Play.';
const textoFundadorTiendaNoDisponible =
    'Google Play no está disponible en este dispositivo.';

/// Estado de la compra de Fundador, compartido por la pantalla y el arranque
/// de la app (para verificar compras que se quedaron a medias).
class CompraFundador extends ChangeNotifier {
  CompraFundador({
    TiendaFundador? tienda,
    VerificarCompraFundador? verificar,
    Future<PlazasFundador> Function()? leerPlazas,
    this.esperaRestaurar = const Duration(seconds: 6),
  }) : _tienda = tienda ?? TiendaFundadorPlay(),
       _verificar = verificar ?? FundadorService.verificarCompra,
       _leerPlazas = leerPlazas ?? FundadorService.leerPlazas;

  static CompraFundador? _instancia;

  /// La de la app real (Google Play + Cloud Function).
  static CompraFundador get instancia => _instancia ??= CompraFundador();

  final TiendaFundador _tienda;
  final VerificarCompraFundador _verificar;
  final Future<PlazasFundador> Function() _leerPlazas;
  final Duration esperaRestaurar;

  StreamSubscription<List<CompraTienda>>? _sub;
  Timer? _timerRestaurar;
  bool _iniciada = false;

  EstadoFundador estado = EstadoFundador.inactivo;
  String? mensaje;
  bool? tiendaDisponible;
  ProductoFundador? producto;

  bool get ocupada =>
      estado == EstadoFundador.comprando ||
      estado == EstadoFundador.verificando ||
      estado == EstadoFundador.restaurando;

  void _poner(EstadoFundador nuevo, [String? texto]) {
    estado = nuevo;
    mensaje = texto;
    notifyListeners();
  }

  /// Escucha la tienda y carga el producto. Idempotente.
  Future<void> iniciar() async {
    if (!_iniciada) {
      _iniciada = true;
      _sub = _tienda.compras.listen(
        _alRecibirCompras,
        onError: (Object e, StackTrace st) => _registrar(e, st),
      );
    }
    if (producto != null) return;
    try {
      tiendaDisponible = await _tienda.disponible();
      if (tiendaDisponible == true) producto = await _tienda.cargarProducto();
    } catch (e, st) {
      tiendaDisponible ??= false;
      _registrar(e, st);
    }
    notifyListeners();
  }

  /// Lanza la compra si quedan plazas. Devuelve false si no se lanzó.
  Future<bool> comprar() async {
    final p = producto;
    if (p == null || ocupada) return false;
    _poner(EstadoFundador.comprando);
    try {
      final plazas = await _leerPlazas();
      if (plazas.agotadas) {
        _poner(EstadoFundador.agotado, textoFundadorAgotado);
        return false;
      }
      final lanzada = await _tienda.comprar(p);
      if (!lanzada) _poner(EstadoFundador.error, textoFundadorErrorTienda);
      return lanzada;
    } catch (e, st) {
      _registrar(e, st);
      _poner(EstadoFundador.error, textoFundadorErrorTienda);
      return false;
    }
  }

  /// Pide a Play las compras ya hechas; si en unos segundos no llega
  /// ninguna de Fundador, se avisa.
  Future<void> restaurar() async {
    if (ocupada) return;
    _poner(EstadoFundador.restaurando);
    _timerRestaurar?.cancel();
    _timerRestaurar = Timer(esperaRestaurar, () {
      if (estado == EstadoFundador.restaurando) {
        _poner(EstadoFundador.sinCompras, textoFundadorSinCompras);
      }
    });
    try {
      await _tienda.restaurar();
    } catch (e, st) {
      _timerRestaurar?.cancel();
      _registrar(e, st);
      _poner(EstadoFundador.error, textoFundadorErrorTienda);
    }
  }

  /// Al arrancar (con sesión y si aún no es Fundador): pide a Play, sin
  /// mostrar nada, las compras ya pagadas que no llegaron a verificarse
  /// (app cerrada a mitad de compra, fallo de red...). Así no se quedan sin
  /// confirmar y Google no las reembolsa por error.
  Future<void> revisarComprasPendientes() async {
    try {
      await iniciar();
      if (tiendaDisponible == true && !ocupada) await _tienda.restaurar();
    } catch (e, st) {
      _registrar(e, st);
    }
  }

  Future<void> _alRecibirCompras(List<CompraTienda> compras) async {
    for (final c in compras) {
      if (c.productId != productoFundadorId) continue;
      switch (c.estado) {
        case EstadoCompraTienda.pendiente:
          _timerRestaurar?.cancel();
          _poner(EstadoFundador.pendiente, textoFundadorPendiente);
        case EstadoCompraTienda.cancelada:
          await _completarSiHaceFalta(c);
          _poner(EstadoFundador.inactivo);
        case EstadoCompraTienda.error:
          await _completarSiHaceFalta(c);
          _poner(EstadoFundador.error, textoFundadorErrorTienda);
        case EstadoCompraTienda.comprada:
        case EstadoCompraTienda.restaurada:
          _timerRestaurar?.cancel();
          await _verificarYCompletar(c);
      }
    }
  }

  Future<void> _verificarYCompletar(CompraTienda c) async {
    _poner(EstadoFundador.verificando);
    try {
      final resultado = await _verificar(
        purchaseToken: c.purchaseToken,
        productId: c.productId,
      );
      switch (resultado) {
        case 'ok':
          // Nunca debe impedir el éxito: el servidor ya asignó la plaza.
          try {
            await _tienda.completar(c);
          } catch (e, st) {
            _registrar(e, st);
          }
          _poner(EstadoFundador.exito, textoFundadorExito);
        case 'agotado':
          _poner(EstadoFundador.agotado, textoFundadorAgotadoAlComprar);
        case 'yaFundador':
          _poner(EstadoFundador.yaFundador, textoFundadorYaEras);
        case 'pendiente':
          _poner(EstadoFundador.pendiente, textoFundadorPendiente);
        default:
          _poner(EstadoFundador.error, textoFundadorErrorVerificar);
      }
    } on FirebaseFunctionsException catch (e, st) {
      if (e.code == 'already-exists') {
        _poner(EstadoFundador.otraCuenta, textoFundadorOtraCuenta);
      } else {
        _registrar(e, st);
        _poner(EstadoFundador.error, textoFundadorErrorVerificar);
      }
    } catch (e, st) {
      _registrar(e, st);
      _poner(EstadoFundador.error, textoFundadorErrorVerificar);
    }
  }

  Future<void> _completarSiHaceFalta(CompraTienda c) async {
    if (!c.pendienteCompletar) return;
    try {
      await _tienda.completar(c);
    } catch (e, st) {
      _registrar(e, st);
    }
  }

  /// Vuelve al estado normal tras mostrar un mensaje.
  void limpiarMensaje() {
    if (ocupada) return;
    _poner(EstadoFundador.inactivo);
  }

  void _registrar(Object e, StackTrace st) {
    final sustituto = debugRegistrar;
    if (sustituto != null) {
      sustituto(e, st);
      return;
    }
    FirebaseCrashlytics.instance.recordError(e, st, fatal: false);
  }

  /// Seam de solo test: en los tests no hay Crashlytics.
  @visibleForTesting
  static void Function(Object error, StackTrace? stackTrace)? debugRegistrar;

  @override
  void dispose() {
    _timerRestaurar?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}

/// true si en esta plataforma se puede comprar Fundador (solo Android).
bool get fundadorSeVendeAqui =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Llamado una vez por sesión desde CasaShellScreen.
Future<void> revisarComprasFundadorAlArrancar() async {
  if (!fundadorSeVendeAqui) return;
  try {
    if (await FundadorService.esFundador()) return;
    await CompraFundador.instancia.revisarComprasPendientes();
  } catch (e, st) {
    await FirebaseCrashlytics.instance.recordError(e, st, fatal: false);
  }
}
