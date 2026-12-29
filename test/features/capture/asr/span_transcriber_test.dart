/// Cut, then decode, then embed — each piece on its own.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/asr/span_transcriber.dart';
import 'package:minute/features/capture/asr/turn_splitter.dart';
import 'package:minute/features/capture/asr/vad_segmenter.dart';

import '../../../support/log_capture.dart';

const _second = 16000;

class _Detector implements TurnDetector {
  _Detector(this.answer);

  final List<VoiceTurn> Function() answer;

  @override
  List<VoiceTurn> detect(Float32List samples) => answer();

  @override
  void free() {}
}

/// Two voices, ten seconds each: the first is all 1, the second all 2.
SpeechSpan _twoVoices({int startMs = 0}) => SpeechSpan(
  start: 0,
  samples: Float32List(20 * _second)
    ..fillRange(0, 10 * _second, 1)
    ..fillRange(10 * _second, 20 * _second, 2),
  startMs: startMs,
);

final _changesAtTen = _Detector(
  () => const [
    VoiceTurn(start: 0, end: 10 * _second, voice: 0),
    VoiceTurn(start: 10 * _second, end: 20 * _second, voice: 1),
  ],
);

void main() {
  late List<Float32List> decoded;
  late List<Float32List> embedded;

  setUp(() {
    decoded = [];
    embedded = [];
  });

  SpanTranscriber transcriber(
    TurnDetector? detector, {
    bool comparesHalves = false,
  }) => SpanTranscriber(
    comparesHalves: comparesHalves,
    decode: (samples) {
      decoded.add(samples);
      return 'voice ${samples.first.toInt()}';
    },
    embed: (samples, durationMs) {
      embedded.add(samples);
      return Float32List.fromList([samples.first, samples.last]);
    },
    splitter: detector == null
        ? null
        : TurnSplitter.fromTuning(const VadTuning(), detector),
  );

  test('two voices are two segments, decoded and embedded apart', () {
    final done = transcriber(
      _changesAtTen,
    ).transcribe([_twoVoices(startMs: 5000)]);

    expect(
      [for (final s in done.segments) (s.startMs, s.endMs, s.text)],
      [(5000, 15000, 'voice 1'), (15000, 25000, 'voice 2')],
    );
    // One voice in each embedding, which is the whole point.
    expect(done.segments.first.embedding, [1, 1]);
    expect(done.segments.last.embedding, [2, 2]);
    expect(decoded, hasLength(2));
    expect(embedded, hasLength(2));
    expect(done.segments.first.halvesApart, isNull);
    expect(done.speech, const Duration(seconds: 20));
  });

  test('without a detector it is one segment, as before', () {
    final done = transcriber(null).transcribe([_twoVoices()]);
    expect(done.segments, hasLength(1));
    expect(
      (done.segments.single.startMs, done.segments.single.endMs),
      (0, 20000),
    );
    expect(decoded.single, hasLength(20 * _second));
  });

  test('asked to, it hears each piece whole and in two halves', () {
    final done = transcriber(
      _changesAtTen,
      comparesHalves: true,
    ).transcribe([_twoVoices()]);
    expect([for (final e in embedded) e.length ~/ _second], [10, 5, 5, 10, 5, 5]);
    // One person in both halves of either.
    expect(done.segments.first.halvesApart, closeTo(0, 1e-6));
    expect(done.segments.last.halvesApart, closeTo(0, 1e-6));
  });

  test('a piece with two voices nobody cut says how far apart they are', () {
    final done = SpanTranscriber(
      decode: (_) => 'words',
      // Voice 1 points one way, voice 2 at a right angle to it.
      embed: (samples, _) =>
          Float32List.fromList(samples.last == 1 ? [1, 0] : [0, 1]),
      comparesHalves: true,
    ).transcribe([_twoVoices()]);
    expect(done.segments.single.halvesApart, closeTo(1, 1e-6));
  });

  test('without a speaker model the halves are not asked about', () {
    var asked = 0;
    final done = SpanTranscriber(
      decode: (_) => 'words',
      embed: (_, _) {
        asked++;
        return null;
      },
      comparesHalves: true,
    ).transcribe([_twoVoices()]);
    expect(asked, 1);
    expect(done.segments.single.halvesApart, isNull);
  });

  test('a detector that fails costs the cuts, not the words, and the log '
      'gets its type only', () async {
    late TranscribedSpans done;
    final log = await printedBy(() {
      done = transcriber(
        _Detector(() => throw Exception('heard: the merger is off')),
      ).transcribe([_twoVoices()]);
    });

    expect(done.segments.single.text, 'voice 1');
    expect(log.single, contains('turn splitting failed'));
    expect(log.join(), isNot(contains('merger')));
  });

  test('however long the speech, the voice is read from twenty seconds', () {
    // TitaNet ends the process on 123 s, and the voice detector does hand over
    // stretches that long.
    final done = transcriber(null, comparesHalves: true).transcribe([
      SpeechSpan(start: 0, samples: Float32List(130 * _second), startMs: 0),
    ]);
    expect(decoded.single, hasLength(130 * _second));
    expect(embedded, hasLength(3));
    expect(embedded, everyElement(hasLength(20 * _second)));
    expect(done.segments.single.endMs, 130000);
  });

  test('a piece with no words is left out, and the rest stay in place', () {
    final done = SpanTranscriber(
      decode: (samples) => samples.first == 1 ? '' : 'words',
      embed: (_, _) => null,
      splitter: TurnSplitter.fromTuning(const VadTuning(), _changesAtTen),
    ).transcribe([_twoVoices()]);

    expect(done.segments.single.startMs, 10000);
    expect(done.speech, const Duration(seconds: 20));
  });
}
