// packages/repara_core/test/documento_titulo_test.dart
//
// Títulos legibles (CEO, 2026-12-11): en iOS el selector nombra las fotos
// «image_picker_3382…», y eso salía como título de los adjuntos de pagos,
// cambios, presupuestos y fin de trabajo. El título sale ahora del origen y
// de la descripción ya guardada, sin tocar el dato.
import 'package:flutter_test/flutter_test.dart';
import 'package:repara_core/documento.dart';
import 'package:repara_core/pago.dart';

const _tecnico = 'image_picker_33828362-A9E3-4F6B-9C51-1D2E3F4A5B6C.jpg';

Documento _doc({
  OrigenDocumento origen = OrigenDocumento.manual,
  String? descripcion,
  String? proveedor,
  String nombreArchivo = _tecnico,
  TipoDocumento tipo = TipoDocumento.otro,
  DateTime? fecha,
}) => Documento(
  id: 'd1',
  url: 'https://x/a.jpg',
  nombreArchivo: nombreArchivo,
  tipo: tipo,
  proveedor: proveedor,
  descripcionTrabajo: descripcion,
  origen: origen,
  fecha: fecha,
);

void main() {
  test('cada origen tiene su título, con el detalle de la descripción', () {
    expect(
      tituloVisibleDocumento(_doc(origen: OrigenDocumento.pago, descripcion: 'Pago: Señal')),
      'Justificante · Señal',
    );
    expect(
      tituloVisibleDocumento(_doc(origen: OrigenDocumento.cambio, descripcion: 'Cambio: Válvula extra')),
      'Cambio · Válvula extra',
    );
    expect(
      tituloVisibleDocumento(
        _doc(origen: OrigenDocumento.presupuesto, descripcion: 'Presupuesto: Reforma baño'),
      ),
      // El presupuesto lleva su tipo de documento, nunca la descripción
      // (prueba del padre del CEO, diciembre 2026).
      'Presupuesto',
    );
    expect(
      detalleDeOrigenDocumento(
        _doc(origen: OrigenDocumento.presupuesto, descripcion: 'Presupuesto: Reforma baño'),
      ),
      'Reforma baño',
    );
    expect(
      tituloVisibleDocumento(_doc(origen: OrigenDocumento.finTrabajo, descripcion: 'Fin de trabajo')),
      'Fin de trabajo',
    );
  });

  test('sin detalle (o descripción editada a mano): solo la etiqueta del origen', () {
    expect(tituloVisibleDocumento(_doc(origen: OrigenDocumento.pago, descripcion: 'Pago')), 'Justificante');
    expect(tituloVisibleDocumento(_doc(origen: OrigenDocumento.presupuesto, descripcion: 'Presupuesto')), 'Presupuesto');
    expect(tituloVisibleDocumento(_doc(origen: OrigenDocumento.cambio)), 'Cambio');
    expect(tituloVisibleDocumento(_doc(origen: OrigenDocumento.pago, descripcion: 'Otra cosa')), 'Justificante');
  });

  test('nunca enseña el nombre técnico del archivo en un adjunto con origen', () {
    for (final origen in OrigenDocumento.values.where((o) => o != OrigenDocumento.manual)) {
      expect(tituloVisibleDocumento(_doc(origen: origen)), isNot(contains('image_picker')), reason: '$origen');
    }
  });

  test('con proveedor, el título sigue siendo el proveedor', () {
    expect(
      tituloVisibleDocumento(
        _doc(origen: OrigenDocumento.pago, descripcion: 'Pago: Señal', proveedor: 'Fontanería Paco'),
      ),
      'Fontanería Paco',
    );
  });

  test('manual: como siempre (proveedor, nombre de archivo o tipo)', () {
    expect(tituloDeOrigenDocumento(_doc()), isNull);
    expect(tituloVisibleDocumento(_doc(nombreArchivo: 'factura.pdf')), 'factura.pdf');
    expect(tituloVisibleDocumento(_doc(nombreArchivo: ' ', tipo: TipoDocumento.garantia)), 'Garantía');
  });

  test('nombreMetodoPago', () {
    expect(nombreMetodoPago(MetodoPago.bizum), 'Bizum');
    expect(nombreMetodoPago(MetodoPago.transferencia), 'Transferencia');
  });

  // CEO, 2026-12-11: que no se vea «image_picker_…» en ningún sitio, tampoco
  // en los documentos subidos a mano.
  test('manual con nombre técnico: «<Tipo> · <fecha>» (o solo el tipo sin fecha)', () {
    final fecha = DateTime(2026, 12, 9);
    for (final tecnico in [
      _tecnico,
      'IMG_0001.jpg',
      'img_20261209_101010.jpg',
      '33828362-A9E3-4F6B-9C51-1D2E3F4A5B6C.jpg',
      '1733840000000.jpg',
      'scaled_foto.jpg',
    ]) {
      expect(
        tituloVisibleDocumento(_doc(nombreArchivo: tecnico, tipo: TipoDocumento.factura, fecha: fecha)),
        'Factura · 9 dic 2026',
        reason: tecnico,
      );
    }
    expect(tituloVisibleDocumento(_doc(tipo: TipoDocumento.garantia)), 'Garantía');
  });

  test('manual con nombre escrito por una persona: se queda tal cual', () {
    for (final legible in ['factura-caldera.pdf', 'Garantía lavadora.jpg', 'imagen del grifo.png']) {
      expect(tituloVisibleDocumento(_doc(nombreArchivo: legible, fecha: DateTime(2026, 1, 2))), legible);
    }
  });

  test('esNombreArchivoTecnico, nombreDocumentoLegible y fechaCortaEs', () {
    expect(esNombreArchivoTecnico(_tecnico), isTrue);
    expect(esNombreArchivoTecnico(''), isTrue);
    expect(esNombreArchivoTecnico('factura.pdf'), isFalse);
    expect(nombreDocumentoLegible('IMG_1.jpg', 'Otro'), 'Otro');
    expect(nombreDocumentoLegible('IMG_1.jpg', 'Otro', fechaTexto: '1 ene 2026'), 'Otro · 1 ene 2026');
    expect(fechaCortaEs(DateTime(2026, 9, 30)), '30 sept 2026');
    expect(fechaCortaEs(DateTime(2027, 1, 5)), '5 ene 2027');
  });
}
