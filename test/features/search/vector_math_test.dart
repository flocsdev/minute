import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/local/embedding_runtime.dart';
import 'package:minute/core/power_probe.dart';
import 'package:minute/core/settings/preferences.dart';
import 'package:minute/features/search/search_providers.dart';
import 'package:minute/features/search/vector_math.dart';

void main() {
  group('toStoredVector', () {
    test('truncates and re-normalises, so a dot product stays a cosine', () {
      // Normalised at full width, as the runtime returns it. Its first half
      // alone has length 0.6 — and a dot product of two such prefixes would
      // be the cosine scaled by 0.36.
      final full = Float32List.fromList([0.6, 0, 0, 0.8]);
      final stored = toStoredVector(full, 2);

      expect(stored, hasLength(2));
      expect(stored[0], closeTo(1, 1e-6));
      expect(dot(stored, stored), closeTo(1, 1e-6));
    });

    test('refuses a narrower vector or one with no length', () {
      expect(() => toStoredVector(Float32List(128), 256), throwsArgumentError);
      expect(() => toStoredVector(Float32List(4), 2), throwsArgumentError);
    });
  });

  group('topK', () {
    test('returns the best rows, best first', () {
      final rows = [
        [1.0, 0.0],
        [0.0, 1.0],
        [math.sqrt1_2, math.sqrt1_2],
        [-1.0, 0.0],
      ];
      final matrix = Float32List.fromList([for (final r in rows) ...r]);
      final query = Float32List.fromList([1, 0]);

      final best = topK(matrix, query, 2);

      expect([for (final r in best) r.row], [0, 2]);
      expect(best.first.score, closeTo(1, 1e-6));
    });

    test('skips rows the caller excludes', () {
      final matrix = Float32List.fromList([1, 0, 0.9, 0.1]);
      final best = topK(
        matrix,
        Float32List.fromList([1, 0]),
        5,
        accept: (row) => row != 0,
      );
      expect([for (final r in best) r.row], [1]);
    });
  });

  group('packBatches', () {
    test('caps both the count and the characters of a batch', () {
      final batches = packBatches(
        ['aaaa', 'bbbb', 'cccc', 'dd', 'e'],
        maxCount: 2,
        maxChars: 7,
      );
      expect(batches, [
        ['aaaa'],
        ['bbbb'],
        ['cccc', 'dd'],
        ['e'],
      ]);
    });

    test('cuts a text longer than a whole batch rather than dropping it', () {
      final batches = packBatches(['x' * 20], maxCount: 8, maxChars: 10);
      expect(batches.single.single, hasLength(10));
    });
  });

  group('backfillAllowed', () {
    Future<bool> allowed(
      SearchBackfill policy,
      PowerReading? reading, {
      bool foreground = true,
    }) => backfillAllowed(
      policy: policy,
      power: _FixedPower(reading),
      inForeground: foreground,
    );

    const onBattery = PowerReading(level: 60, charging: false);
    const low = PowerReading(level: 15, charging: false);
    const lowCharging = PowerReading(level: 15, charging: true);

    test('never with the app in the background', () async {
      expect(
        await allowed(SearchBackfill.anytime, lowCharging, foreground: false),
        isFalse,
      );
    });

    test('any time: on battery above the floor, or charging', () async {
      expect(await allowed(SearchBackfill.anytime, onBattery), isTrue);
      expect(await allowed(SearchBackfill.anytime, low), isFalse);
      expect(await allowed(SearchBackfill.anytime, lowCharging), isTrue);
      // A phone that will not say is not held hostage by the floor.
      expect(await allowed(SearchBackfill.anytime, null), isTrue);
    });

    test('only while charging: the charger, and nothing else', () async {
      expect(await allowed(SearchBackfill.charging, onBattery), isFalse);
      expect(await allowed(SearchBackfill.charging, lowCharging), isTrue);
      expect(await allowed(SearchBackfill.charging, null), isFalse);
    });
  });

  test('the backfill preference reads Any time unless it says otherwise', () {
    expect(const Preferences.empty().searchBackfill, SearchBackfill.anytime);
    expect(
      const Preferences({
        PreferenceKey.searchBackfill: 'charging',
      }).searchBackfill,
      SearchBackfill.charging,
    );
    expect(
      const Preferences({
        PreferenceKey.searchBackfill: 'garbage',
      }).searchBackfill,
      SearchBackfill.anytime,
    );
  });
}

class _FixedPower implements PowerProbe {
  const _FixedPower(this.reading);

  final PowerReading? reading;

  @override
  Future<PowerReading?> read() async => reading;
}
