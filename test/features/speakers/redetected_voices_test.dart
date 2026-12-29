/// Which voices *Re-detect speakers* leaves in a recording.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/speakers/redetected_voices.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';
import 'package:minute/features/speakers/turn_assignment.dart';

/// The numbers of the shipped model, on vectors made up for the test.
const _tuning = SpeakerTuning(
  matchDistanceThreshold: 0.48,
  minimumEnrollEvidence: Duration(seconds: 8),
  minimumEnrollShare: 0.03,
);

/// Voice [n], nothing like any other.
Float32List _voice(int n) => Float32List(6)..[n] = 1;

KnownSpeaker _known(int id, {required int voice}) =>
    KnownSpeaker(id: id, embedding: _voice(voice), updateCount: 5);

/// A recording in which one stretch follows another, a line and a turn each.
class _Talk {
  final lines = <AssignableSegment>[];
  final turns = <DiarizedTurn>[];
  var _at = Duration.zero;

  /// [cluster] sounds like voice [as], or like nothing that can be embedded.
  void add(int cluster, double seconds, {int? as}) {
    final end = _at + Duration(milliseconds: (seconds * 1000).round());
    lines.add(AssignableSegment(id: lines.length, start: _at, end: end));
    turns.add(
      DiarizedTurn(
        start: _at,
        end: end,
        speaker: cluster,
        embedding: as == null ? null : _voice(as),
      ),
    );
    _at = end;
  }

  /// Who each line goes to: an id, `new` for somebody new, or null.
  List<Object?> heard({
    List<KnownSpeaker> known = const [],
    Set<int> vouchedFor = const {},
    SpeakerTuning tuning = _tuning,
    bool toldHowMany = false,
  }) {
    final voices = redetectedVoices(
      lines: lines,
      turns: turns,
      known: known,
      vouchedFor: vouchedFor,
      tuning: tuning,
      toldHowMany: toldHowMany,
    );
    return [
      for (final line in lines)
        voices
            .where((voice) => voice.lines.contains(line.id))
            .map<Object>((voice) => voice.speakerId ?? 'new')
            .firstOrNull,
    ];
  }
}

void main() {
  group('Not sure', () {
    /// Ten minutes of a new voice, then [seconds] that sound like voice 1.
    _Talk talkWith(double seconds) => _Talk()
      ..add(0, 600 - seconds, as: 0)
      ..add(1, seconds, as: 1);

    test('a stored voice with less than the share is not left', () {
      expect(talkWith(15).heard(known: [_known(7, voice: 1)]), ['new', null]);
    });

    test('one with exactly the share is', () {
      expect(talkWith(18).heard(known: [_known(7, voice: 1)]), ['new', 7]);
      expect(talkWith(17.999).heard(known: [_known(7, voice: 1)]), [
        'new',
        null,
      ]);
    });

    test('a new voice needs the share as well as the floor', () {
      expect(talkWith(15).heard(), ['new', null]);
      expect(talkWith(18).heard(), ['new', 'new']);
    });

    test('and the floor as well as the share', () {
      // 7 s of 100 is 7 %.
      final talk = _Talk()
        ..add(0, 93, as: 0)
        ..add(1, 7, as: 1);
      expect(talk.heard(), ['new', null]);
    });

    test('a voice somebody has answered for stays however little it says', () {
      expect(talkWith(2).heard(known: [_known(7, voice: 1)], vouchedFor: {7}), [
        'new',
        7,
      ]);
    });

    test('its speech still counts in the share of the others', () {
      // 18 s is 3 % of 600 s, and less of the 620 with the named voice in it.
      final talk = talkWith(18)..add(2, 20, as: 2);
      expect(
        talk.heard(
          known: [_known(7, voice: 1), _known(8, voice: 2)],
          vouchedFor: {8},
        ),
        ['new', null, 8],
      );
    });

    test('two clusters of one stored voice count together', () {
      final talk = _Talk()
        ..add(0, 580, as: 0)
        ..add(1, 10, as: 1)
        ..add(2, 10, as: 1);
      expect(talk.heard(known: [_known(7, voice: 1)]), ['new', 7, 7]);
    });

    test('two new clusters do not', () {
      final talk = _Talk()
        ..add(0, 580, as: 0)
        ..add(1, 10, as: 1)
        ..add(2, 10, as: 2);
      expect(talk.heard(), ['new', null, null]);
    });

    test('the share is of all the speech given to a cluster, also of one that '
        'is nobody', () {
      final talk = _Talk()
        ..add(0, 200, as: 0)
        ..add(1, 400)
        ..add(2, 15, as: 1);
      expect(talk.heard(known: [_known(7, voice: 1)]), ['new', null, null]);
    });

    test('speech no cluster was given is not part of it', () {
      final talk = talkWith(18);
      talk.lines.add(
        const AssignableSegment(
          id: 2,
          start: Duration(minutes: 20),
          end: Duration(minutes: 40),
        ),
      );
      expect(talk.heard(known: [_known(7, voice: 1)]), ['new', 7, null]);
    });

    test('a model without a share leaves whoever is matched', () {
      expect(
        talkWith(2).heard(
          known: [_known(7, voice: 1)],
          tuning: const SpeakerTuning(matchDistanceThreshold: 0.48),
        ),
        ['new', 7],
      );
    });
  });

  test('told how many there were, nobody goes for saying little', () {
    final talk = _Talk()
      ..add(0, 585, as: 0)
      ..add(1, 3, as: 1)
      ..add(2, 12, as: 2);
    final known = [_known(7, voice: 1)];
    expect(talk.heard(known: known, toldHowMany: true), ['new', 7, 'new']);
    expect(talk.heard(known: known), ['new', null, null]);
  });

  test('nobody to hear is nobody found', () {
    expect(_Talk().heard(), isEmpty);
  });
}
