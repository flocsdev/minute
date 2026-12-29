/// One sentence for "this phone cannot run that model", shared by the
/// downloads list and the picker so they cannot drift apart again.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/settings/device_fit.dart';

const int gb = 1 << 30;
const int s23 = 7242452 * 1024;

void main() {
  test('a flagship model on the reference phone is not compatible', () {
    expect(isIncompatible(gemma4E4b, s23), isTrue);
    expect(
      incompatibleLine(
        gemma4E4b,
        const MemoryReading(totalBytes: s23, availableBytes: 3 * gb),
      ),
      'Not compatible with this device. It needs a phone with 12 GB, '
      'this one has 8 GB.',
    );
  });

  test('a model the phone clears is compatible', () {
    expect(isIncompatible(lfm25_1_2b, s23), isFalse);
    expect(isIncompatible(moonshineV2TinyEn, s23), isFalse);
  });

  test('what a language model takes, and whether anyone has checked', () {
    expect(
      loadedMemoryLine(gemma4E2b),
      allOf(startsWith('2.6 GB measured on '), contains('S23')),
    );
    expect(
      loadedMemoryLine(gemma4E4b),
      allOf(startsWith('About '), endsWith(', not measured yet')),
    );
    expect(loadedMemoryLine(moonshineV2TinyEn), isNull);
  });

  test('an unanswered probe gates nothing', () {
    // Flashing every large model as incompatible while the probe is in
    // flight, then changing its mind, is worse than waiting.
    expect(isIncompatible(gemma4E4b, null), isFalse);
    expect(
      incompatibleLine(gemma4E4b, null),
      'Not compatible with this device. It needs a phone with 12 GB.',
    );
  });
}
