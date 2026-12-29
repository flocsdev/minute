/// Which voices are strays, one condition at a time.
///
/// Everything here is about what is *not* removed: a voice goes only when
/// every line of the rule says so.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/speakers/stray_voices.dart';

const _floor = Duration(seconds: 8);
const _floors = {'measured': _floor, 'measured-too': Duration(seconds: 5)};

VoiceEvidence _voice({
  int id = 1,
  String? name = 'Recognized Voice 3',
  bool isSelf = false,
  String model = 'measured',
  Duration? heard = const Duration(seconds: 2),
  bool isReferenced = false,
}) => VoiceEvidence(
  id: id,
  displayName: name,
  isSelf: isSelf,
  embeddingModelId: model,
  heard: heard,
  isReferenced: isReferenced,
);

void main() {
  for (final (what, voice, stray) in [
    ('two seconds and a number for a name', _voice(), true),
    ('no name at all', _voice(name: null), true),
    ('a name a person chose', _voice(name: 'Priya'), false),
    (
      'a chosen name that starts like a number',
      _voice(name: 'Recognized Voice 3 (Priya?)'),
      false,
    ),
    ('the owner of the phone', _voice(isSelf: true), false),
    ('a model without a measured floor', _voice(model: 'unmeasured'), false),
    (
      'just under the floor',
      _voice(heard: _floor - const Duration(milliseconds: 1)),
      true,
    ),
    ('exactly the floor', _voice(heard: _floor), false),
    (
      'over the floor',
      _voice(heard: _floor + const Duration(milliseconds: 1)),
      false,
    ),
    ('no samples to measure it by', _voice(heard: null), false),
    ('something else that refers to it', _voice(isReferenced: true), false),
  ]) {
    test('$what: ${stray ? 'a stray' : 'stays'}', () {
      expect(strayFloorOf(voice, _floors), stray ? _floor : isNull);
    });
  }

  test('strays under one floor name it', () {
    final strays = StrayVoices.among([
      _voice(),
      _voice(id: 2),
      _voice(id: 3, name: 'Priya'),
      // Another floor, and not a stray under it: nothing to do with these two.
      _voice(id: 4, model: 'measured-too', heard: const Duration(seconds: 6)),
    ], _floors);
    expect(strays.ids, {1, 2});
    expect(strays.count, 2);
    expect(strays.floor, _floor);
  });

  test('strays under different floors have no one number to name', () {
    final strays = StrayVoices.among([
      _voice(),
      _voice(id: 2, model: 'measured-too'),
    ], _floors);
    expect(strays.count, 2);
    expect(strays.floor, isNull);
  });

  test('none is none', () {
    expect(StrayVoices.among(const [], _floors).count, 0);
  });
}
