import 'package:cloud_firestore/cloud_firestore.dart' hide Type;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_hogar/models/invitacion_hogar.dart';

void main() {
  test('lee la cita del trabajo si viene, y la ignora si no es fecha', () async {
    final db = FakeFirebaseFirestore();
    final col = db.collection('invitacionesHogar');
    await col.doc('con').set({
      'titulo': 'Fuga del fregadero',
      'estado': 'pendiente',
      'fechaProgramada': Timestamp.fromDate(DateTime(2027, 1, 8, 10)),
    });
    await col.doc('rara').set({
      'titulo': 'Otra',
      'estado': 'pendiente',
      'fechaProgramada': 'mañana',
    });

    final con = InvitacionHogar.fromDoc(await col.doc('con').get());
    final rara = InvitacionHogar.fromDoc(await col.doc('rara').get());
    expect(con.fechaProgramada, DateTime(2027, 1, 8, 10));
    expect(rara.fechaProgramada, isNull);
  });
}
