// test/services/canje_codigo_hogar_test.dart
//
// «Tengo un código» del onboarding de Hogar (revisión de Pro, 2026-12-04):
// un mismo campo para el código de un profesional y el de una casa. Las
// llamadas reales a las Cloud Functions se sustituyen por funciones falsas;
// el comportamiento del servidor (límite de intentos, ya usado, caducado)
// está cubierto en functions-tests.
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_hogar/services/canje_codigo_hogar.dart';

// FirebaseException (lo que extiende FirebaseFunctionsException): su
// constructor es público y canjearCodigoHogar solo mira `code`.
FirebaseException _error(String code, [String message = 'x']) =>
    FirebaseException(plugin: 'firebase_functions', code: code, message: message);

void main() {
  test('código de profesional: no intenta unirse a ninguna casa', () async {
    final llamadas = <String>[];
    final r = await canjearCodigoHogar(
      'AB12CD',
      canjearProfesional: (c) async {
        llamadas.add('pro:$c');
        return (titulo: 'Pérgola', profesionalNombre: 'Antonio');
      },
      unirseACasa: (c) async {
        llamadas.add('casa:$c');
        return 'casa-1';
      },
    );
    expect(r.tipo, TipoCodigoHogar.profesional);
    expect(r.titulo, 'Pérgola');
    expect(r.profesionalNombre, 'Antonio');
    expect(llamadas, ['pro:AB12CD']);
  });

  test('código de casa: si no es de profesional, se une a la casa', () async {
    final llamadas = <String>[];
    final r = await canjearCodigoHogar(
      'XK7P2M',
      canjearProfesional: (c) async {
        llamadas.add('pro:$c');
        throw _error('not-found');
      },
      unirseACasa: (c) async {
        llamadas.add('casa:$c');
        return 'casa-1';
      },
    );
    expect(r.tipo, TipoCodigoHogar.casa);
    expect(r.casaId, 'casa-1');
    expect(llamadas, ['pro:XK7P2M', 'casa:XK7P2M']);
  });

  test('limpia el código pegado antes de canjearlo', () async {
    String? recibido;
    await canjearCodigoHogar(
      ' ab-12 cd\n',
      canjearProfesional: (c) async {
        recibido = c;
        return (titulo: null, profesionalNombre: null);
      },
      unirseACasa: (c) async => 'casa-1',
    );
    expect(recibido, 'AB12CD');
  });

  test('código de profesional ya usado: muestra ese error y no prueba como casa', () async {
    var intentosCasa = 0;
    await expectLater(
      canjearCodigoHogar(
        'AB12CD',
        canjearProfesional: (c) async =>
            throw _error('failed-precondition', 'Este código ya se ha usado.'),
        unirseACasa: (c) async {
          intentosCasa++;
          return 'casa-1';
        },
      ),
      throwsA(isA<FirebaseException>().having((e) => e.code, 'code', 'failed-precondition')),
    );
    expect(intentosCasa, 0);
  });

  test('demasiados intentos con el primer canje: no gasta otro en el de casa', () async {
    var intentosCasa = 0;
    await expectLater(
      canjearCodigoHogar(
        'AB12CD',
        canjearProfesional: (c) async => throw _error('resource-exhausted'),
        unirseACasa: (c) async {
          intentosCasa++;
          return 'casa-1';
        },
      ),
      throwsA(isA<FirebaseException>()),
    );
    expect(intentosCasa, 0);
  });

  test('no existe en ninguno de los dos: propaga not-found', () async {
    await expectLater(
      canjearCodigoHogar(
        'ZZZZZZ',
        canjearProfesional: (c) async => throw _error('not-found'),
        unirseACasa: (c) async => throw _error('not-found', 'No existe ninguna casa con ese código.'),
      ),
      throwsA(isA<FirebaseException>().having((e) => e.code, 'code', 'not-found')),
    );
  });

  test('código vacío tras limpiar: no llama a nada', () async {
    var llamadas = 0;
    await expectLater(
      canjearCodigoHogar(
        ' - ',
        canjearProfesional: (c) async {
          llamadas++;
          return (titulo: null, profesionalNombre: null);
        },
        unirseACasa: (c) async {
          llamadas++;
          return 'casa-1';
        },
      ),
      throwsArgumentError,
    );
    expect(llamadas, 0);
  });

  group('mensajeErrorCodigoHogar', () {
    test('not-found no habla de casa ni de invitación', () {
      expect(
        mensajeErrorCodigoHogar('not-found', 'No existe ninguna casa con ese código.'),
        'Ese código no existe. Revisa que esté bien escrito.',
      );
    });

    test('ya usado / casa llena: mensaje exacto del servidor', () {
      expect(
        mensajeErrorCodigoHogar('failed-precondition', 'Esta casa ya tiene el máximo de miembros.'),
        'Esta casa ya tiene el máximo de miembros.',
      );
    });

    test('límite de intentos', () {
      expect(
        mensajeErrorCodigoHogar('resource-exhausted', 'x'),
        'Demasiados intentos. Inténtalo de nuevo mañana.',
      );
    });

    test('desconocido: genérico', () {
      expect(mensajeErrorCodigoHogar(null, null), 'No se pudo usar el código. Inténtalo de nuevo.');
    });
  });

  test('texto tras aceptar el código de un profesional', () {
    expect(
      textoCodigoProfesionalAceptado(titulo: 'Pérgola', profesionalNombre: 'Antonio'),
      'Código correcto: Antonio quiere compartir «Pérgola» contigo. '
      'Ponle nombre a tu vivienda y lo tendrás en Inicio para aceptarlo.',
    );
    expect(
      textoCodigoProfesionalAceptado(),
      'Código correcto: tu profesional quiere compartir su trabajo contigo. '
      'Ponle nombre a tu vivienda y lo tendrás en Inicio para aceptarlo.',
    );
  });
}
