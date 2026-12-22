// test/push_pendiente_test.dart
//
// PushPendiente (QA 2026-12-21, M-2): el destino de una push tocada con la
// app cerrada se guarda y lo abre el shell cuando ya hay sesión, una sola
// vez.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/push_pendiente.dart';

void main() {
  setUp(PushPendiente.debugReiniciar);

  test('guarda sin oyente y lo entrega al registrarse el shell', () {
    PushPendiente.guardar({'tipo': 'presupuesto_enviado', 'casaId': 'c1'});
    expect(PushPendiente.hayPendiente, isTrue);

    var avisos = 0;
    PushPendiente.escuchar(() => avisos++);
    expect(avisos, 1);
    expect(PushPendiente.consumir(), {'tipo': 'presupuesto_enviado', 'casaId': 'c1'});
    expect(PushPendiente.consumir(), isNull, reason: 'nunca se navega dos veces');
  });

  test('con el shell ya montado avisa al guardar', () {
    var avisos = 0;
    PushPendiente.escuchar(() => avisos++);
    expect(avisos, 0);
    PushPendiente.guardar({'tipo': 'cita_creada'});
    expect(avisos, 1);
  });

  test('el mismo messageId no se guarda dos veces', () {
    var avisos = 0;
    PushPendiente.escuchar(() => avisos++);
    PushPendiente.guardar({'tipo': 'cita_creada'}, id: 'm1');
    PushPendiente.consumir();
    PushPendiente.guardar({'tipo': 'cita_creada'}, id: 'm1');
    expect(avisos, 1);
    expect(PushPendiente.hayPendiente, isFalse);
  });

  test('dejarDeEscuchar solo quita al oyente que se registró', () {
    var viejo = 0;
    var nuevo = 0;
    void oyenteViejo() => viejo++;
    void oyenteNuevo() => nuevo++;
    PushPendiente.escuchar(oyenteViejo);
    PushPendiente.escuchar(oyenteNuevo);
    PushPendiente.dejarDeEscuchar(oyenteViejo);
    PushPendiente.guardar({'tipo': 'x'});
    expect(viejo, 0);
    expect(nuevo, 1);
  });
}
