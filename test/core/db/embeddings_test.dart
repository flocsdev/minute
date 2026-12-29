import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/embeddings.dart';

void main() {
  Float32List sample(int dim) => Float32List.fromList(
    List<double>.generate(dim, (i) => (i - dim / 2) * 0.013),
  );

  test('a 192-dim CAM++ vector round-trips exactly', () {
    final original = sample(192);
    final decoded = decodeEmbedding(encodeEmbedding(original));

    expect(decoded.length, 192);
    expect(decoded, original);
  });

  test('the encoded form is 4 bytes per dimension', () {
    expect(encodeEmbedding(sample(192)).lengthInBytes, 768);
  });

  test('a deliberately unaligned buffer decodes rather than throwing', () {
    // SQLite hands back blobs whose backing buffer may start at any byte
    // offset. `Float32List.view` on an odd offset throws on some devices and
    // not others; the copy inside decodeEmbedding is what makes this safe.
    final original = sample(192);
    final bytes = encodeEmbedding(original);

    final padded = Uint8List(bytes.lengthInBytes + 1)
      ..setRange(1, bytes.lengthInBytes + 1, bytes);
    final unaligned = Uint8List.view(padded.buffer, 1, bytes.lengthInBytes);

    expect(unaligned.offsetInBytes % 4, isNot(0), reason: 'must be unaligned');
    expect(decodeEmbedding(unaligned), original);
  });

  test('every offset from 1 to 4 decodes identically', () {
    final original = sample(64);
    final bytes = encodeEmbedding(original);

    for (var offset = 1; offset <= 4; offset++) {
      final padded = Uint8List(bytes.lengthInBytes + offset)
        ..setRange(offset, bytes.lengthInBytes + offset, bytes);
      final view = Uint8List.view(padded.buffer, offset, bytes.lengthInBytes);
      expect(decodeEmbedding(view), original, reason: 'offset $offset');
    }
  });

  test('an empty vector round-trips', () {
    expect(decodeEmbedding(encodeEmbedding(Float32List(0))), isEmpty);
  });

  test('non-finite values survive the round trip', () {
    // Validation rejects these upstream; the codec must not mangle them first.
    final original = Float32List.fromList([
      double.infinity,
      double.negativeInfinity,
      0.0,
      -0.0,
    ]);
    final decoded = decodeEmbedding(encodeEmbedding(original));

    expect(decoded[0], double.infinity);
    expect(decoded[1], double.negativeInfinity);
    expect(decoded[2], 0.0);
  });
}
