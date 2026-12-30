// Fotos que se suben como archivo para la IA (CEO, 2026-12-30): JPEG de
// calidad 85 con 1600 px de lado como mucho, quedándose con la más
// pequeña (la original o la reducida). Un PDF no se toca.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:repara_core/documento_service.dart';
import 'package:repara_ui/nuevo_documento_flow.dart';

Future<File> _escribir(String nombre, List<int> bytes) async {
  final dir = await Directory.systemTemp.createTemp('reducir_test');
  addTearDown(() => dir.delete(recursive: true));
  final f = File('${dir.path}/$nombre');
  await f.writeAsBytes(bytes);
  return f;
}

/// Imagen con algo de detalle (un PNG liso comprime casi a nada).
img.Image _imagen(int ancho, int alto) {
  final i = img.Image(width: ancho, height: alto);
  for (var y = 0; y < alto; y++) {
    for (var x = 0; x < ancho; x++) {
      i.setPixelRgb(x, y, (x * 7 + y) % 256, (y * 3) % 256, (x ^ y) % 256);
    }
  }
  return i;
}

void main() {
  test('una foto grande se reduce a JPEG de 1600 px como mucho', () async {
    final png = img.encodePng(_imagen(3200, 1000));
    final archivo = await _escribir('factura.png', png);
    final resultado = await reducirImagenParaIA(
      PaginaDocumento(archivo: archivo, mediaType: 'image/png', nombre: 'factura.png'),
    );
    expect(resultado.mediaType, 'image/jpeg');
    expect(resultado.nombre, 'factura.jpg');
    final bytes = await resultado.archivo.readAsBytes();
    expect(bytes.length, lessThan(png.length));
    final decodificada = img.decodeJpg(bytes)!;
    expect(decodificada.width, 1600);
    expect(decodificada.height, 500);
  });

  test('reducirBytesJpegParaIA no amplía una foto pequeña', () {
    final bytes = img.encodePng(_imagen(800, 600));
    final jpeg = reducirBytesJpegParaIA(bytes)!;
    final d = img.decodeJpg(jpeg)!;
    expect(d.width, 800);
    expect(d.height, 600);
    expect(reducirBytesJpegParaIA(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('si la reducida no es más pequeña, se queda la original', () async {
    // Un JPEG pequeño ya comprimido: volver a codificarlo no lo mejora.
    final jpeg = img.encodeJpg(img.Image(width: 10, height: 10), quality: 10);
    final archivo = await _escribir('ticket.jpg', jpeg);
    final pagina = PaginaDocumento(archivo: archivo, mediaType: 'image/jpeg', nombre: 'ticket.jpg');
    final resultado = await reducirImagenParaIA(pagina);
    expect(identical(resultado, pagina), isTrue);
  });

  test('un PDF no se toca', () async {
    final archivo = await _escribir('manual.pdf', [37, 80, 68, 70]);
    final pagina = PaginaDocumento(archivo: archivo, mediaType: 'application/pdf', nombre: 'manual.pdf');
    expect(identical(await reducirImagenParaIA(pagina), pagina), isTrue);
  });
}
