// Measures how much speech has to agree on a new voice before the app enrols
// it, on the meetings tool/fetch_speaker_eval.sh prepares.
//
// Usage:
//   dart run tool/voice_evidence_eval.dart [--mic far|close]
//       [--models <file>,...] [--floors 4,6,8,10,12] [--shares 2,3,5]
//       [--redetect true] [--jobs 4]
//
// Each recording goes through what the app does: its own `SpeechFinder`, its
// own `TurnSplitter` at the model's threshold, one embedding per piece, and its
// own rule for naming voices (`ProvisionalVoices`). The speech is not
// transcribed, so a piece the recogniser finds no words in counts here and
// never reaches the archive in the app.
//
// The rows are what a new voice needs before it is enrolled:
//
// * `none` — one piece of 2 s.
// * `8 s` — that much speech that agrees on it.
// * `8 s, 3%` — the same, and that share of the speech heard so far.
// * `…, unmixed` — the same, from pieces whose halves are one voice
//   (`SpeakerTuning.isMixed`): one with two people in it founds nobody.
//
// The one the catalog ships is marked.
//
// Two ways of listening to the twelve meetings:
//
// * **alone** — every meeting with an empty archive.
// * **carried** — one archive through several meetings, so that people come
//   back: the four a/b pairs, two sessions of the same people each, and all
//   twelve in five orders (development, second four, fresh; then four seeded
//   shuffles), summed.
//
// A piece belongs to the person the reference has talking most in it. A voice
// belongs to the person it has the most seconds of. Of the seconds of every
// piece long enough to embed:
//
// * **right voice** — under the voice that has most of that person.
// * **split off** — under another voice that is also theirs.
// * **wrong person** — under somebody else's voice.
// * **no name** — under none.
//
// * **lost** — people with 20 s of speech or more and no voice of their own.
// * **known person given a new voice** — of the times a person was in a meeting
//   after an earlier one had founded a voice for them, how often this one
//   founded another.
//
// **The rule for the floor, written down before this tool was run.** Per model,
// on the table
// microphone, the smallest floor of 4, 6, 8, 10 and 12 s for which
//   (a) a known person is given a new voice in at most 10% of the
//       person-meetings, with one archive through all twelve;
//   (b) wrong-person seconds are at most 0.3 points above the row without a
//       floor;
//   (c) no-name seconds are under 10%;
// (b) and (c) both alone and with one archive through all twelve. A model none
// of them passes for gets null. The pairs are reported and decide nothing: they
// are fewer than twenty person-meetings.
//
// **The rule for what is added to it**, written before the additions were
// tried: (a) and (c) as above, (b) against the model's shipped floor alone, and
//   (d) no more people are lost than with that floor alone, alone and with one
//       archive through all twelve.
//
// **With `--redetect true`** it measures Re-detect speakers instead, in the
// same two ways: every meeting is heard as it ships, and then Re-detect runs on
// it before the next one, through the app's own `redetectedVoices` and with its
// own settings. The rows are what the user answers, *not sure* or the number of
// people there were, and for *not sure* how large a part of the speech it gave
// to anybody every voice has to hold to be left in the recording. The share is
// judged like what is added to the floor, (a) to (d), against *not sure*
// without one. No voice has a name here, so what the app does for one that has
// is not measured.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:minute/features/capture/asr/vad_segmenter.dart';
import 'package:minute/features/speakers/embedded_audio.dart';
import 'package:minute/features/speakers/redetected_voices.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'eval_support.dart';

const _maxNewVoiceRate = 0.10;
const _maxWrongIncrease = 0.003;
const _maxNoName = 0.10;

/// Speech after which a person should have a voice of their own.
const _heardEnough = 20.0;

Future<void> main(List<String> args) async {
  final options = parseOptions(args);
  final root = Directory.current.path;
  final work = '$root/build/speaker-eval';
  final mic = options['mic'] ?? 'far';
  final library = options['sherpa-lib'] ?? sherpaLibrary(root);
  final jobs = int.tryParse(options['jobs'] ?? '') ?? 4;
  final models = options['models']?.split(',') ?? speakerModelTunings.keys;
  final floors =
      options['floors']?.split(',').map(int.parse).toList() ??
      const [4, 6, 8, 10, 12];
  final redetect = options['redetect'] == 'true';
  final shares =
      options['shares']?.split(',').map(int.parse).toList() ?? const [2, 3, 5];

  final recordings = <String>[];
  for (final set in ['dev', 'test', 'fresh']) {
    final directory = Directory('$work/ami/ami-$set-$mic');
    if (!directory.existsSync()) {
      stderr.writeln('no ami-$set-$mic set; run tool/fetch_speaker_eval.sh');
      exit(66);
    }
    recordings.addAll(
      [
        for (final entry in directory.listSync())
          if (entry.path.endsWith('.wav'))
            entry.path.substring(0, entry.path.length - 4),
      ]..sort(),
    );
  }

  print(
    '# ${redetect ? 'Re-detect speakers' : 'Evidence for a new voice'} · '
    '${recordings.length} meetings · '
    '$mic microphone',
  );
  for (final model in models) {
    final tuning = speakerModelTunings[model];
    if (tuning == null) {
      stderr.writeln('$model has no thresholds to measure with');
      exit(64);
    }
    final heard = await runPool(jobs, [
      for (final recording in recordings)
        () => Isolate.run(
          () => _piecesOf(
            library: library,
            vad: '$work/models/silero_vad.onnx',
            segmentation: '$work/models/pyannote-segmentation-3-0.fp32.onnx',
            speaker: '$work/models/$model',
            tuning: tuning,
            recording: recording,
          ),
        ),
    ]);
    if (!redetect) {
      _reportEvidence(
        model,
        tuning,
        heard,
        floors,
        shares,
        decides: mic == 'far',
      );
      continue;
    }

    Future<List<_Turns>> diarized({required bool toldHowMany}) =>
        runPool(jobs, [
          for (final recording in recordings)
            () => Isolate.run(
              () => _turnsIn(
                library: library,
                segmentation: '$work/models/pyannote-segmentation-3-0.fp32.onnx',
                speaker: '$work/models/$model',
                recording: recording,
                toldHowMany: toldHowMany,
              ),
            ),
        ]);
    _reportRedetect(
      model,
      tuning,
      heard,
      notSure: Map.fromEntries(await diarized(toldHowMany: false)),
      told: Map.fromEntries(await diarized(toldHowMany: true)),
      shares: shares,
    );
  }
}

/// The turns of one recording, under its name.
typedef _Turns = MapEntry<String, List<DiarizedTurn>>;

/// One way of deciding who is who, and how it did.
class _Row {
  _Row(this.label, this.score, {this.ships = false});

  final String label;
  final bool ships;
  final ({_Score alone, _Score pairs, _Score all}) score;
}

/// The two ways of listening to the meetings, and the pairs.
class _Sequences {
  _Sequences(List<List<_Piece>> meetings)
    : alone = [
        for (final meeting in meetings) [meeting],
      ],
      pairs = _sessionPairs(meetings),
      all = _orders(meetings);

  final List<List<List<_Piece>>> alone;
  final List<List<List<_Piece>>> pairs;
  final List<List<List<_Piece>>> all;

  static List<List<List<_Piece>>> _orders(List<List<_Piece>> meetings) {
    final shuffles = math.Random(7);
    return [
      meetings,
      for (var i = 0; i < 4; i++) [...meetings]..shuffle(shuffles),
    ];
  }

  ({_Score alone, _Score pairs, _Score all}) scored(
    SpeakerTuning tuning, {
    _Redetection? then,
  }) => (
    alone: _run(tuning, alone, then: then),
    pairs: _run(tuning, pairs, then: then),
    all: _run(tuning, all, then: then),
  );
}

/// What a new voice needs. Null, or false, leaves that part out.
typedef _Needs = ({Duration? floor, double? share, bool unmixed});

String _label(_Needs needs) => [
  if (needs.floor case final floor?) '${floor.inSeconds} s' else 'none',
  if (needs.share case final share?) '${(share * 100).round()}%',
  if (needs.unmixed) 'unmixed',
].join(', ');

void _reportEvidence(
  String model,
  SpeakerTuning tuning,
  List<List<_Piece>> meetings,
  List<int> floors,
  List<int> shares, {
  required bool decides,
}) {
  final sequences = _Sequences(meetings);
  final _Needs shipped = (
    floor: tuning.minimumEnrollEvidence,
    share: tuning.minimumEnrollShare,
    unmixed: tuning.ignoresMixedPieces,
  );
  _Row measure(_Needs needs) => _Row(
    _label(needs),
    sequences.scored(
      SpeakerTuning(
        matchDistanceThreshold: tuning.matchDistanceThreshold,
        minimumEnrollEvidence: needs.floor,
        minimumEnrollShare: needs.share,
        ignoresMixedPieces: needs.unmixed,
      ),
    ),
    ships: needs == shipped,
  );

  final none = measure((floor: null, share: null, unmixed: false));
  final byFloor = [
    for (final floor in floors)
      measure((
        floor: Duration(seconds: floor),
        share: null,
        unmixed: false,
      )),
  ];
  // Added to the floor that ships, and compared with it.
  final before = measure((floor: shipped.floor, share: null, unmixed: false));
  final added = [
    for (final unmixed in [false, true])
      for (final share in [
        null,
        // Nothing without a floor to raise.
        if (shipped.floor != null)
          for (final share in shares) share / 100,
      ])
        if (unmixed || share != null)
          measure((floor: shipped.floor, share: share, unmixed: unmixed)),
  ];

  print('\n## $model · match ${tuning.matchDistanceThreshold}');
  _printScores('a new voice needs', [none, ...byFloor, ...added]);

  print('\n### The rule for the floor, against none\n');
  final passing = _judge(byFloor, none);
  print(
    decides
        ? '\nFloor by the rule: '
              '${passing.isEmpty ? 'null' : passing.first.label}'
        : '\nFor comparison: the rule goes by the table microphone.',
  );
  print('\n### The rule for what is added, against ${before.label} alone\n');
  _judge(added, before, loses: true);
}

/// Re-detect on every meeting after it was heard, by its answers and shares.
void _reportRedetect(
  String model,
  SpeakerTuning tuning,
  List<List<_Piece>> meetings, {
  required Map<String, List<DiarizedTurn>> notSure,
  required Map<String, List<DiarizedTurn>> told,
  required List<int> shares,
}) {
  final sequences = _Sequences(meetings);
  _Row measure(String label, _Redetection? then, {bool ships = false}) =>
      _Row(label, sequences.scored(tuning, then: then), ships: ships);
  _Redetection holding(double? share) => (
    turns: notSure,
    toldHowMany: false,
    tuning: SpeakerTuning(
      matchDistanceThreshold: tuning.matchDistanceThreshold,
      minimumEnrollEvidence: tuning.minimumEnrollEvidence,
      minimumEnrollShare: share,
    ),
  );

  final before = measure('not sure', holding(null));
  final byShare = [
    for (final share in shares)
      measure(
        'not sure, $share%',
        holding(share / 100),
        ships: share / 100 == tuning.minimumEnrollShare,
      ),
  ];
  print('\n## $model · match ${tuning.matchDistanceThreshold}');
  _printScores('Re-detect was told', [
    measure('(as recorded, no Re-detect)', null),
    before,
    ...byShare,
    measure('how many', (turns: told, toldHowMany: true, tuning: tuning)),
  ]);
  print('\n### The rule for the share, against not sure without one\n');
  _judge(byShare, before, loses: true);
}

void _printScores(String heading, List<_Row> rows) {
  for (final (title, scoreOf) in [
    ('Every meeting alone', (_Row row) => row.score.alone),
    ('One archive through each a/b pair', (_Row row) => row.score.pairs),
    (
      'One archive through all twelve, five orders',
      (_Row row) => row.score.all,
    ),
  ]) {
    print('\n### $title\n');
    print(
      '| $heading | voices (people) | names per recording (people) '
      '| right voice | split off | wrong person | no name | lost '
      '| known person given a new voice |',
    );
    print('|---|---|---|---|---|---|---|---|---|');
    for (final row in rows) {
      print(
        '| ${row.ships ? '**${row.label}** (ships)' : row.label} '
        '| ${scoreOf(row).cells} |',
      );
    }
  }
}

/// Prints which conditions each of [rows] meets against [before], and returns
/// the rows that meet all of them. [loses] adds (d), the people lost.
List<_Row> _judge(List<_Row> rows, _Row before, {bool loses = false}) {
  print(
    '| | (a) new voices | (b) wrong person | (c) no name '
    '|${loses ? ' (d) lost |' : ''}',
  );
  print('|---|---|---|---|${loses ? '---|' : ''}');
  String verdict(bool passes) => passes ? 'passes' : '**fails**';
  final passing = <_Row>[];
  for (final row in rows) {
    final against = [
      (row.score.alone, before.score.alone),
      (row.score.all, before.score.all),
    ];
    final verdicts = [
      row.score.all.newVoiceRate <= _maxNewVoiceRate,
      against.every((r) => r.$1.wrongShare - r.$2.wrongShare <= _maxWrongIncrease),
      against.every((r) => r.$1.noNameShare < _maxNoName),
      if (loses) against.every((r) => r.$1.lost <= r.$2.lost),
    ];
    print('| ${row.label} | ${verdicts.map(verdict).join(' | ')} |');
    if (verdicts.every((passes) => passes)) passing.add(row);
  }
  return passing;
}

/// The meetings the corpus names alike but for the last letter: ES2004a and
/// ES2004b are two sessions of the same people.
List<List<List<_Piece>>> _sessionPairs(List<List<_Piece>> meetings) {
  final bySeries = <String, List<List<_Piece>>>{};
  for (final meeting in meetings) {
    if (meeting.isEmpty) continue;
    final name = meeting.first.recording;
    (bySeries[name.substring(0, name.length - 1)] ??= []).add(meeting);
  }
  return [
    for (final sessions in bySeries.values)
      if (sessions.length > 1) sessions,
  ];
}

// ── From audio to pieces ────────────────────────────────────────────────────

class _Piece {
  _Piece({
    required this.recording,
    required this.start,
    required this.length,
    required this.person,
    required this.embedding,
    required this.apart,
  });

  final String recording;
  final Duration start;
  final Duration length;

  /// Who talks most in it, or null when the reference has nobody talking.
  final String? person;
  final Float32List embedding;

  /// `halvesApart` of its audio.
  final double? apart;

  double get seconds => length.inMilliseconds / 1000;
}

List<_Piece> _piecesOf({
  required String library,
  required String vad,
  required String segmentation,
  required String speaker,
  required SpeakerTuning tuning,
  required String recording,
}) {
  sherpa.initBindings(library);
  final reference = readTurns('$recording.tsv');
  final samples = sherpa.readWave('$recording.wav').samples;
  final extractor = sherpa.SpeakerEmbeddingExtractor(
    config: sherpa.SpeakerEmbeddingExtractorConfig(
      model: speaker,
      numThreads: 1,
      debug: false,
    ),
  );
  try {
    final pieces = <_Piece>[];
    for (final piece in speechPieces(
      vad: vad,
      segmentation: segmentation,
      speaker: speaker,
      splitThreshold: speakerTurnSplitThreshold,
      samples: samples,
    )) {
      final length = lengthOf(piece);
      // The engine embeds nothing shorter.
      if (length < tuning.minimumMatchDuration) continue;
      Float32List? embed(Float32List samples) => embedVoice(extractor, samples);
      final embedding = embed(middleOf(piece.samples, maxEmbeddedSeconds));
      if (embedding == null) continue;
      pieces.add(
        _Piece(
          recording: _nameOf(recording),
          start: Duration(milliseconds: piece.startMs),
          length: length,
          person: _personIn(reference, piece),
          embedding: embedding,
          apart: halvesApart(piece.samples, embed: embed),
        ),
      );
    }
    return pieces;
  } finally {
    extractor.free();
  }
}

String _nameOf(String recording) => recording.split('/').last;

/// What Re-detect separates [recording] into, not sure or told how many people
/// the reference has.
_Turns _turnsIn({
  required String library,
  required String segmentation,
  required String speaker,
  required String recording,
  required bool toldHowMany,
}) {
  sherpa.initBindings(library);
  return MapEntry(
    _nameOf(recording),
    diarizedTurns(
      segmentation: segmentation,
      speaker: speaker,
      count: toldHowMany ? readTurns('$recording.tsv').speakers : null,
      threshold: speakerClusterThreshold,
      samples: sherpa.readWave('$recording.wav').samples,
    ),
  );
}

/// On a 10 ms grid.
String? _personIn(Reference reference, SpeechSpan piece) {
  final spoken = <String, int>{};
  const step = evalSampleRate ~/ 100;
  for (final turn in reference.turns) {
    final from = math.max(piece.start, (turn.start * evalSampleRate).round());
    final to = math.min(piece.end, (turn.end * evalSampleRate).round());
    if (to <= from) continue;
    spoken[turn.speaker] =
        (spoken[turn.speaker] ?? 0) + (to - from + step - 1) ~/ step;
  }
  return _most(spoken);
}

/// The key with the most behind it, or null when there is none.
K? _most<K>(Map<K, num> amounts) {
  K? most;
  num best = 0;
  amounts.forEach((key, amount) {
    if (amount > best) {
      best = amount;
      most = key;
    }
  });
  return most;
}

// ── From pieces to scores ───────────────────────────────────────────────────

/// Re-detect as it is run on a meeting that has been heard.
typedef _Redetection = ({
  Map<String, List<DiarizedTurn>> turns,
  bool toldHowMany,
  SpeakerTuning tuning,
});

/// Runs every sequence of meetings through an archive of its own, with
/// [then] after each.
_Score _run(
  SpeakerTuning tuning,
  List<List<List<_Piece>>> sequences, {
  _Redetection? then,
}) {
  final total = _Score();
  for (final meetings in sequences) {
    final archive = EvalArchive<_Piece>(tuning);
    for (final meeting in meetings) {
      archive.begin();
      for (final piece in meeting) {
        archive.hear(
          piece,
          piece.embedding,
          piece.length,
          halvesApart: piece.apart,
        );
      }
      if (then == null || meeting.isEmpty) continue;
      archive.redetect(
        meeting,
        turns: then.turns[meeting.first.recording] ?? const [],
        spanOf: (piece) => (
          start: piece.start,
          end: piece.start + piece.length,
        ),
        tuning: then.tuning,
        toldHowMany: then.toldHowMany,
      );
    }
    _score(total, archive, meetings);
  }
  return total;
}

class _Score {
  var voices = 0;
  var people = 0;
  var names = 0;
  var present = 0;
  var meetings = 0;
  var right = 0.0;
  var split = 0.0;
  var wrong = 0.0;
  var noName = 0.0;
  var lost = 0;

  /// Times a person was in a meeting after an earlier one had founded a voice
  /// for them, and how many of those founded another.
  var returns = 0;
  var returnsWithNewVoice = 0;

  double get _seconds => right + split + wrong + noName;
  double get wrongShare => wrong / _seconds;
  double get noNameShare => noName / _seconds;
  double get newVoiceRate => returns == 0 ? 0 : returnsWithNewVoice / returns;

  String get cells =>
      '$voices ($people) '
      '| ${(names / meetings).toStringAsFixed(1)} '
      '(${(present / meetings).toStringAsFixed(1)}) '
      '| ${percent(right / _seconds)} | ${percent(split / _seconds)} '
      '| ${percent(wrongShare)} | ${percent(noNameShare)} | $lost '
      '| ${returns == 0 ? '—' : '$returnsWithNewVoice of $returns '
                '(${percent(newVoiceRate)})'}';
}

void _score(
  _Score score,
  EvalArchive<_Piece> archive,
  List<List<_Piece>> meetings,
) {
  final spoken = <String, double>{};
  final byVoice = <int, Map<String, double>>{};
  for (final piece in meetings.expand((meeting) => meeting)) {
    final person = piece.person;
    if (person == null) continue;
    spoken[person] = (spoken[person] ?? 0) + piece.seconds;
    if (archive.voiceOf(piece) case final voice?) {
      final people = byVoice[voice] ??= {};
      people[person] = (people[person] ?? 0) + piece.seconds;
    }
  }
  final ownerOf = {
    for (final MapEntry(key: voice, value: people) in byVoice.entries)
      voice: _most(people),
  };
  final voicesOf = <String, Map<int, double>>{};
  ownerOf.forEach((voice, owner) {
    if (owner == null) return;
    (voicesOf[owner] ??= {})[voice] = byVoice[voice]?[owner] ?? 0;
  });
  final mainVoiceOf = {
    for (final MapEntry(key: person, value: voices) in voicesOf.entries)
      person: _most(voices),
  };

  score
    ..voices += archive.voices
    ..people += spoken.length
    ..lost += spoken.entries
        .where((e) => e.value >= _heardEnough && !voicesOf.containsKey(e.key))
        .length;

  // Voices are numbered as they are founded, so the ones a meeting founded are
  // the ones no earlier meeting used.
  final founded = <int>{};
  final known = <String>{};
  for (final meeting in meetings) {
    final names = <int>{};
    final present = <String>{};
    final newVoices = <int, Map<String, double>>{};
    for (final piece in meeting) {
      final voice = archive.voiceOf(piece);
      final person = piece.person;
      if (voice != null) names.add(voice);
      if (person == null) continue;
      present.add(person);
      if (voice != null && !founded.contains(voice)) {
        final people = newVoices[voice] ??= {};
        people[person] = (people[person] ?? 0) + piece.seconds;
      }

      if (voice == null) {
        score.noName += piece.seconds;
      } else if (ownerOf[voice] != person) {
        score.wrong += piece.seconds;
      } else if (mainVoiceOf[person] == voice) {
        score.right += piece.seconds;
      } else {
        score.split += piece.seconds;
      }
    }

    final foundedFor = {for (final people in newVoices.values) ?_most(people)};
    final returning = present.intersection(known);
    score
      ..meetings += 1
      ..names += names.length
      ..present += present.length
      ..returns += returning.length
      ..returnsWithNewVoice += returning.intersection(foundedFor).length;
    founded.addAll(names);
    known.addAll(foundedFor);
  }
}
