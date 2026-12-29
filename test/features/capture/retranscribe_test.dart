/// *Transcribe again*: the old transcript stays until the new one is complete.
///
/// The property this feature exists for is that nothing is lost unless the
/// run succeeds, so most of these stop the run somewhere and check the old
/// transcript is still exactly there (`docs/eng/14-retranscribe-plan.md`).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/models/model_catalog.dart' show AsrArchitecture;
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/asr/deferred_transcriber.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/speakers/speaker_attributor.dart';
import 'package:minute/features/speakers/speaker_resolver.dart';
import 'package:path/path.dart' as p;

import '../../support/fakes.dart';

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late FakeAsrEngine engine;
  late Directory chunkRoot;
  late DeferredTranscriber transcriber;

  final whisper = const AsrModelPaths(
    modelId: 'whisper-small-int8',
    architecture: AsrArchitecture.whisper,
    assetPaths: {},
    vadModelPath: '/models/silero_vad.onnx',
  ).withForcedLanguage('de');

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    engine = FakeAsrEngine();
    chunkRoot = Directory.systemTemp.createTempSync('minute_again');
    transcriber = DeferredTranscriber(repository: repo, engine: engine);
  });

  tearDown(() async {
    await transcriber.dispose();
    await engine.dispose();
    await db.close();
    if (chunkRoot.existsSync()) chunkRoot.deleteSync(recursive: true);
  });

  /// A finished recording, `ready`, with two chunks of audio and a two-line
  /// transcript in the wrong language.
  Future<int> finished({int? speaker}) async {
    final recording = await repo.startRecording(
      uuid: 'again-${DateTime.now().microsecondsSinceEpoch}',
      title: 'Planungsrunde',
      startedAt: DateTime(2026, 10, 1),
      asrModelId: 'qwen3-asr-0.6b-int8-2026-03-25',
      effectiveSampleRate: 16000,
    );
    final dir = Directory(p.join(chunkRoot.path, 'rec-${recording.id}'))
      ..createSync(recursive: true);
    for (var i = 0; i < 2; i++) {
      File(p.join(dir.path, 'chunk_0000$i.wav')).writeAsBytesSync(const [0]);
    }
    await repo.appendSegments(recording.id, const [
      NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 4),
        text: 'WIR FANGEN AN',
      ),
      NewSegment(
        idx: 1,
        start: Duration(seconds: 5),
        end: Duration(seconds: 6),
        text: '是的',
      ),
    ]);
    if (speaker != null) {
      for (final idx in [0, 1]) {
        await repo.attributeSegment(
          recordingId: recording.id,
          idx: idx,
          speakerId: speaker,
        );
      }
    }
    await repo.finishRecording(
      recordingId: recording.id,
      endedAt: DateTime(2026, 10, 1, 0, 1),
      duration: const Duration(minutes: 1),
      audioPath: dir.path,
      audioBytes: 88,
      audioRetained: true,
    );
    await repo.setLlmModelId(recording.id, 'qwen3.5-2b-q4-k-m');
    await repo.setState(recording.id, RecordingLifecycle.ready);
    return recording.id;
  }

  /// The replay hears German this time: one segment per chunk.
  void hearsGerman({Float32List? embedding}) {
    var chunk = 0;
    engine.onFeedFile = (_) async {
      final at = chunk++ * 5;
      engine.emitSegment(
        text: chunk == 1 ? 'WIR FANGEN AN' : 'JA GENAU',
        start: Duration(seconds: at),
        end: Duration(seconds: at + 4),
        embedding: embedding,
      );
    };
  }

  List<String> texts(List<TranscriptSegment> segments) => [
    for (final s in segments) s.text,
  ];

  test('the new transcript replaces the old one, all at once', () async {
    final id = await finished();
    hearsGerman();

    final result = await transcriber.transcribe(id, whisper, replace: true);

    expect(result.isOk, isTrue);
    expect(texts(await repo.segmentsOf(id)), ['WIR FANGEN AN', 'JA GENAU']);
  });

  test('the old transcript is untouched while the replay runs', () async {
    final id = await finished();
    final seen = <List<String>>[];
    final states = <RecordingLifecycle?>[];
    var chunk = 0;
    engine.onFeedFile = (_) async {
      seen.add(texts(await repo.segmentsOf(id)));
      states.add((await repo.byId(id))?.state);
      engine.emitSegment(
        text: 'JA ${chunk++}',
        start: Duration(seconds: chunk * 5),
        end: Duration(seconds: chunk * 5 + 2),
      );
    };

    await transcriber.transcribe(id, whisper, replace: true);

    expect(seen, [
      ['WIR FANGEN AN', '是的'],
      ['WIR FANGEN AN', '是的'],
    ]);
    // Never `transcribing`: a process killed mid-run must leave nothing owed.
    expect(states, [RecordingLifecycle.ready, RecordingLifecycle.ready]);
  });

  test('stopped for a recording: nothing replaced, nothing owed', () async {
    final id = await finished();
    Future<void>? held;
    engine.onFeedFile = (_) async {
      engine.emitSegment(
        text: 'HALB',
        start: Duration.zero,
        end: const Duration(seconds: 2),
      );
      // Record pressed mid-replay. Not awaited here: `hold` waits for this
      // very replay to stop, which it does at the next chunk.
      held ??= transcriber.hold();
    };

    final result = await transcriber.transcribe(id, whisper, replace: true);
    await held;
    transcriber.release();

    expect(result.failureOrNull?.kind, FailureKind.cancelled);
    expect(result.failureOrNull?.message, contains('unchanged'));
    expect(texts(await repo.segmentsOf(id)), ['WIR FANGEN AN', '是的']);
    expect((await repo.byId(id))?.state, RecordingLifecycle.ready);
  });

  test('a run that hears nothing does not delete the transcript', () async {
    final id = await finished();
    engine.onFeedFile = (_) async {};

    final result = await transcriber.transcribe(id, whisper, replace: true);

    expect(result.isOk, isFalse);
    expect(result.failureOrNull?.message, contains('unchanged'));
    expect(texts(await repo.segmentsOf(id)), ['WIR FANGEN AN', '是的']);
  });

  test('an engine failure leaves the old transcript', () async {
    final id = await finished();
    engine.onFeedFile = (_) async => throw StateError('decoder died');

    final result = await transcriber.transcribe(id, whisper, replace: true);

    expect(result.failureOrNull?.message, contains('unchanged'));
    expect(texts(await repo.segmentsOf(id)), ['WIR FANGEN AN', '是的']);
  });

  test('says what produced it, and owes the model and the index', () async {
    final id = await finished();
    await db.customStatement(
      'UPDATE recordings SET indexed_at = 1 WHERE id = ?',
      [id],
    );
    hearsGerman();

    await transcriber.transcribe(id, whisper, replace: true);

    final recording = await repo.byId(id);
    expect(recording?.asrModelId, 'whisper-small-int8');
    expect(recording?.asrLanguage, 'de');
    // The new text has not been through the model.
    expect(recording?.isModelCleaned, isFalse);
    final row = await (db.select(
      db.recordings,
    )..where((r) => r.id.equals(id))).getSingle();
    expect(row.indexedAt, isNull);
    expect(row.embeddedAt, isNull);
  });

  test('search finds the new words and not the old', () async {
    final id = await finished();
    hearsGerman();

    await transcriber.transcribe(id, whisper, replace: true);

    Future<int> hits(String term) async =>
        (await db
                .customSelect(
                  "SELECT rowid FROM segment_search WHERE segment_search MATCH ?",
                  variables: [Variable.withString(term)],
                )
                .get())
            .length;
    expect(await hits('genau'), 1);
    expect(await hits('是的'), 0);
  });

  test('speakers carry over by time, and their samples are renewed', () async {
    final voice = Float32List.fromList(List.filled(192, 0.1));
    final speakerId = await repo.enrollSpeaker(
      name: 'Dana',
      embedding: voice,
      embeddingModelId: 'campplus-sv-en-voxceleb-16k',
    );
    final id = await finished(speaker: speakerId);
    final profileBefore = (await repo.speakerProfiles()).single.speaker;
    transcriber = DeferredTranscriber(
      repository: repo,
      engine: engine,
      attributor: SpeakerAttributor(
        repository: repo,
        tuning: const SpeakerTuning(matchDistanceThreshold: 0.5),
        embeddingModelId: 'campplus-sv-en-voxceleb-16k',
      ),
    );
    hearsGerman(embedding: voice);

    await transcriber.transcribe(id, whisper, replace: true);

    final segments = await repo.segmentsOf(id);
    expect([for (final s in segments) s.speakerId], [speakerId, speakerId]);
    // The profile was not taught the same audio a second time.
    final profileAfter = (await repo.speakerProfiles()).single.speaker;
    expect(profileAfter.updateCount, profileBefore.updateCount);
    // Samples now line up with the new segments, so Re-detect still works.
    expect((await repo.samplesOf(id)).keys.toSet(), {
      for (final s in segments) s.id,
    });
  });

  test('refused while the recording is still being worked on', () async {
    final id = await finished();
    await repo.setState(id, RecordingLifecycle.cleaning);
    hearsGerman();

    final result = await transcriber.transcribe(id, whisper, replace: true);

    expect(result.isOk, isFalse);
    expect(engine.filesFed, isEmpty);
    expect(texts(await repo.segmentsOf(id)), ['WIR FANGEN AN', '是的']);
  });

  test('a first transcription records its language too', () async {
    final id = await finished();
    await repo.setState(id, RecordingLifecycle.transcribing);
    hearsGerman();

    await transcriber.transcribe(id, whisper);

    final recording = await repo.byId(id);
    expect(recording?.asrLanguage, 'de');
    expect(recording?.asrModelId, 'whisper-small-int8');
  });
}
