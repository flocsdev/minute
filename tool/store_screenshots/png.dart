/// An opaque PNG.
///
/// Both stores refuse a screenshot with an alpha channel, and the encoder in
/// `dart:ui` always writes one.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// [rgba] as a 24-bit sRGB PNG, its fourth channel left out.
Uint8List encodeOpaquePng(
  ByteData rgba, {
  required int width,
  required int height,
}) {
  // Every row starts with its filter. "Up" is the difference to the row above,
  // which on flat surfaces is nothing at all.
  const up = 2;
  final stride = width * 3 + 1;
  final rows = Uint8List(stride * height);
  for (var y = 0; y < height; y++) {
    rows[y * stride] = up;
    for (var x = 0; x < width; x++) {
      for (var channel = 0; channel < 3; channel++) {
        final from = (y * width + x) * 4 + channel;
        final above = y == 0 ? 0 : rgba.getUint8(from - width * 4);
        rows[y * stride + 1 + x * 3 + channel] = rgba.getUint8(from) - above;
      }
    }
  }

  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // bits a channel
    ..setUint8(9, 2); // RGB
  final png = BytesBuilder()
    ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    ..add(_chunk('IHDR', header.buffer.asUint8List()))
    ..add(_chunk('sRGB', const [0]))
    ..add(_chunk('IDAT', ZLibCodec(level: 9).encode(rows)))
    ..add(_chunk('IEND', const []));
  return png.takeBytes();
}

Uint8List _chunk(String type, List<int> data) {
  final body = [...ascii.encode(type), ...data];
  return (BytesBuilder()
        ..add(_uint32(data.length))
        ..add(body)
        ..add(_uint32(_crc32(body))))
      .takeBytes();
}

Uint8List _uint32(int value) =>
    (ByteData(4)..setUint32(0, value)).buffer.asUint8List();

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >> 8);
  }
  return crc ^ 0xFFFFFFFF;
}

final List<int> _crcTable = [
  for (var n = 0; n < 256; n++)
    Iterable<int>.generate(
      8,
    ).fold(n, (c, _) => c.isOdd ? 0xEDB88320 ^ (c >> 1) : c >> 1),
];
