/// Which speech is listened to in halves, and what the halves are.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/speakers/embedded_audio.dart';

const _second = 16000;

void main() {
  late List<Float32List> heard;

  setUp(() => heard = []);

  /// The first half points one way and the second a little off it.
  Float32List? embed(Float32List half) {
    heard.add(half);
    return Float32List.fromList(heard.length == 1 ? [1, 0] : [3, 4]);
  }

  test('four seconds are two halves, and one sample less is not asked', () {
    final apart = halvesApart(Float32List(4 * _second), embed: embed);
    expect(apart, closeTo(0.4, 1e-6));
    expect([for (final half in heard) half.length], [2 * _second, 2 * _second]);

    heard.clear();
    expect(halvesApart(Float32List(4 * _second - 1), embed: embed), isNull);
    expect(heard, isEmpty);
  });

  test('the halves are the piece, without a gap or an overlap', () {
    final samples = Float32List.fromList([
      for (var i = 0; i < 4 * _second + 1; i++) i.toDouble(),
    ]);
    halvesApart(samples, embed: embed);
    expect([...heard.first, ...heard.last], samples);
  });

  test('a half longer than an embedding may be is read from its middle', () {
    // TitaNet ends the process on 123 s.
    halvesApart(Float32List(260 * _second), embed: embed);
    expect(heard, hasLength(2));
    expect(
      heard,
      everyElement(hasLength((maxEmbeddedSeconds * _second).round())),
    );
  });

  test('a half that cannot be described is not an answer', () {
    expect(halvesApart(Float32List(4 * _second), embed: (_) => null), isNull);
    expect(
      halvesApart(
        Float32List(4 * _second),
        embed: (half) => heard.isEmpty ? embed(half) : null,
      ),
      isNull,
    );
  });
}
