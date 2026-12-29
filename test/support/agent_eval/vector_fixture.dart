/// Embedding vectors for the eval, computed once on a dev machine and committed.
///
/// The retrieval eval has to run in CI in milliseconds with no model anywhere,
/// like the keyword eval beside it. So the vectors the real model produces for
/// every passage and question are stored here, keyed by a hash of the *exact*
/// string that was embedded — task prompt and title included. Edit a corpus
/// line, a prompt or the passage cutter, and the key changes: the eval then
/// fails on a missing vector rather than quietly scoring a stale one.
///
/// Regenerate with `tool/embed_eval_corpus.sh`, which builds llama.cpp at the
/// app's pinned commit and runs `embed_fixture_test.dart` against the real GGUF
/// through the same Dart package the phone uses.
///
/// Stored as float16: the full 768-wide vectors at float32 would be several
/// megabytes of fixture, and half precision moves a cosine by about 1e-4 —
/// three orders of magnitude below any gap a ranking decision rests on.
/// Pure Dart, no Flutter: the generator and the eval share it.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Where a model's fixture lives.
File vectorFixtureFile(String modelId) =>
    File('test/support/agent_eval/vectors/$modelId.f16');

/// The key a text is stored under.
String fixtureKey(String text) => sha1.convert(utf8.encode(text)).toString();

/// Every vector known for one model, full width.
class VectorFixture {
  VectorFixture(this.dim, [Map<String, Float32List>? vectors])
    : vectors = vectors ?? {};

  final int dim;
  final Map<String, Float32List> vectors;

  Float32List? operator [](String text) => vectors[fixtureKey(text)];

  void put(String text, Float32List vector) {
    if (vector.length != dim) {
      throw ArgumentError('vector of ${vector.length}, fixture is $dim wide');
    }
    vectors[fixtureKey(text)] = vector;
  }

  /// Texts with no vector yet.
  List<String> missing(Iterable<String> texts) => [
    for (final text in {...texts})
      if (!vectors.containsKey(fixtureKey(text))) text,
  ];

  static const _magic = 0x4345564d; // 'MVEC', little-endian

  /// Format: magic, dim, count (u32 LE), then per entry 20 bytes of SHA-1 and
  /// `dim` float16s. Entries sorted by key, so a regeneration that changes
  /// nothing changes no bytes.
  Uint8List encode() {
    final keys = vectors.keys.toList()..sort();
    final entry = 20 + dim * 2;
    final out = ByteData(12 + keys.length * entry);
    out
      ..setUint32(0, _magic, Endian.little)
      ..setUint32(4, dim, Endian.little)
      ..setUint32(8, keys.length, Endian.little);
    var at = 12;
    for (final key in keys) {
      final digest = _hexToBytes(key);
      for (var i = 0; i < 20; i++) {
        out.setUint8(at + i, digest[i]);
      }
      at += 20;
      final vector = vectors[key]!;
      for (var i = 0; i < dim; i++) {
        out.setUint16(at, _toHalf(vector[i]), Endian.little);
        at += 2;
      }
    }
    return out.buffer.asUint8List();
  }

  static VectorFixture decode(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    if (data.getUint32(0, Endian.little) != _magic) {
      throw const FormatException('not a vector fixture');
    }
    final dim = data.getUint32(4, Endian.little);
    final count = data.getUint32(8, Endian.little);
    final fixture = VectorFixture(dim);
    var at = 12;
    for (var n = 0; n < count; n++) {
      final key = StringBuffer();
      for (var i = 0; i < 20; i++) {
        key.write(data.getUint8(at + i).toRadixString(16).padLeft(2, '0'));
      }
      at += 20;
      final vector = Float32List(dim);
      for (var i = 0; i < dim; i++) {
        vector[i] = _fromHalf(data.getUint16(at, Endian.little));
        at += 2;
      }
      fixture.vectors[key.toString()] = vector;
    }
    return fixture;
  }

  static VectorFixture? load(String modelId) {
    final file = vectorFixtureFile(modelId);
    return file.existsSync() ? decode(file.readAsBytesSync()) : null;
  }

  void save(String modelId) {
    final file = vectorFixtureFile(modelId);
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(encode());
  }
}

List<int> _hexToBytes(String hex) => [
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
];

/// IEEE 754 binary16, round to nearest even. Embedding components are small
/// (|x| < 1), so the subnormal and overflow branches are for correctness, not
/// for any value this fixture holds.
int _toHalf(double value) {
  final bits = ByteData(4)..setFloat32(0, value);
  final f = bits.getUint32(0);
  final sign = (f >> 16) & 0x8000;
  final exponent = ((f >> 23) & 0xff) - 127 + 15;
  var mantissa = f & 0x7fffff;

  if (((f >> 23) & 0xff) == 0xff) {
    return sign | 0x7c00 | (mantissa != 0 ? 0x200 : 0);
  }
  if (exponent >= 0x1f) return sign | 0x7c00;
  if (exponent <= 0) {
    if (exponent < -10) return sign;
    mantissa |= 0x800000;
    final shift = 14 - exponent;
    var half = mantissa >> shift;
    final remainder = mantissa & ((1 << shift) - 1);
    final halfway = 1 << (shift - 1);
    if (remainder > halfway || (remainder == halfway && (half & 1) == 1)) {
      half++;
    }
    return sign | half;
  }
  var half = sign | (exponent << 10) | (mantissa >> 13);
  final remainder = mantissa & 0x1fff;
  if (remainder > 0x1000 || (remainder == 0x1000 && (half & 1) == 1)) {
    half++;
  }
  return half;
}

double _fromHalf(int half) {
  final sign = (half & 0x8000) << 16;
  var exponent = (half >> 10) & 0x1f;
  var mantissa = half & 0x3ff;
  int bits;
  if (exponent == 0) {
    if (mantissa == 0) {
      bits = sign;
    } else {
      exponent = 127 - 15 + 1;
      while ((mantissa & 0x400) == 0) {
        mantissa <<= 1;
        exponent--;
      }
      mantissa &= 0x3ff;
      bits = sign | (exponent << 23) | (mantissa << 13);
    }
  } else if (exponent == 0x1f) {
    bits = sign | 0x7f800000 | (mantissa << 13);
  } else {
    bits = sign | ((exponent - 15 + 127) << 23) | (mantissa << 13);
  }
  return (ByteData(4)..setUint32(0, bits)).getFloat32(0);
}
