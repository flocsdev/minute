/// Playing a recording back: what the screen sees, what is on disk, and that
/// Record always gets the audio session back.
///
/// The stitching is real — chunk WAVs in a temporary directory, through the
/// export's own code — and only the player is faked, so "the stitched copy is
/// gone when the screen is" is checked against actual files.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/capture/audio/wav.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/playback/playback_controller.dart';
import 'package:minute/features/playback/playback_engine.dart';
import 'package:minute/features/playback/playback_files.dart';

class FakePlaybackEngine implements PlaybackEngine {
  String? opened;
  Duration? seekedTo;
  int plays = 0;
  int pauses = 0;

  /// Holds a seek until it is completed.
  Completer<void>? seeking;
  bool disposed = false;
  final _positions = StreamController<Duration>.broadcast();
  final _snapshots = StreamController<PlayerSnapshot>.broadcast();

  void emitPosition(Duration at) => _positions.add(at);

  void finish() =>
      _snapshots.add(const PlayerSnapshot(playing: true, completed: true));

  @override
  Future<Duration?> open(String path) async {
    opened = path;
    return const Duration(seconds: 3);
  }

  @override
  Future<void> play() async {
    plays++;
    _snapshots.add(const PlayerSnapshot(playing: true, completed: false));
  }

  @override
  Future<void> pause() async {
    pauses++;
    _snapshots.add(const PlayerSnapshot(playing: false, completed: false));
  }

  @override
  Future<void> seek(Duration position) async {
    seekedTo = position;
    await seeking?.future;
  }

  @override
  Stream<Duration> get positions => _positions.stream;

  @override
  Stream<PlayerSnapshot> get snapshots => _snapshots.stream;

  @override
  Future<void> dispose() async {
    disposed = true;
    await _positions.close();
    await _snapshots.close();
  }
}

/// Record has been pressed and is getting ready.
class _RecordingNow extends CaptureController {
  @override
  RecordUiState build() => const RecordPreparing();
}

/// Lets the stream listeners and unawaited teardowns run.
Future<void> settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late AppDatabase db;
  late RecordingRepository repo;
  late Directory temp;
  late Directory tempRoot;
  late List<FakePlaybackEngine> engines;

  setUp(() {
    db = AppDatabase.memory();
    repo = DriftRecordingRepository(db);
    temp = Directory.systemTemp.createTempSync('minute-playback');
    tempRoot = Directory('${temp.path}/tmp')..createSync();
    engines = [];
  });

  tearDown(() async {
    await db.close();
    temp.deleteSync(recursive: true);
  });

  Directory playbackDir() => Directory('${tempRoot.path}/playback');

  List<FileSystemEntity> stitched() =>
      playbackDir().existsSync() ? playbackDir().listSync() : const [];

  /// A finished recording: two seconds of audio in two chunks, kept or not.
  Future<int> recording({bool retained = true}) async {
    final rec = await repo.startRecording(
      uuid: 'r1',
      title: 'Platform sync',
      startedAt: DateTime.fromMillisecondsSinceEpoch(1764000000000),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    final chunks = Directory('${temp.path}/chunks')..createSync();
    for (final name in ['chunk_0000.wav', 'chunk_0001.wav']) {
      File('${chunks.path}/$name').writeAsBytesSync(
        encodeWavPcm16(
          Float32List(16000)..fillRange(0, 16000, 0.1),
          sampleRate: 16000,
        ),
      );
    }
    await repo.appendSegments(rec.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 2),
        text: 'THE AUDIT CLOSES ON THE TWENTY THIRD',
      ),
    ]);
    await repo.finishRecording(
      recordingId: rec.id,
      endedAt: DateTime.fromMillisecondsSinceEpoch(1764000002000),
      duration: const Duration(seconds: 2),
      audioPath: chunks.path,
      audioRetained: retained,
    );
    return rec.id;
  }

  ProviderContainer container({bool recordingNow = false}) {
    final c = ProviderContainer(
      overrides: [
        recordingRepositoryProvider.overrideWithValue(repo),
        playbackFilesProvider.overrideWithValue(
          PlaybackFiles(root: () async => tempRoot),
        ),
        playbackEngineFactoryProvider.overrideWithValue(() {
          final engine = FakePlaybackEngine();
          engines.add(engine);
          return engine;
        }),
        if (recordingNow)
          captureControllerProvider.overrideWith(_RecordingNow.new),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('nothing is stitched until the first play', () async {
    final id = await recording();
    final c = container();
    c.listen(playbackControllerProvider(id), (_, _) {});

    expect(c.read(playbackControllerProvider(id)), isA<PlaybackIdle>());
    expect(stitched(), isEmpty);
    expect(engines, isEmpty);
  });

  test('play stitches, opens and plays', () async {
    final id = await recording();
    final c = container();
    c.listen(playbackControllerProvider(id), (_, _) {});

    await c.read(playbackControllerProvider(id).notifier).toggle();
    await settle();

    final state = c.read(playbackControllerProvider(id));
    expect(state, isA<PlaybackReady>());
    expect((state as PlaybackReady).playing, isTrue);
    expect(state.duration, const Duration(seconds: 3));
    expect(engines.single.opened, isNotNull);
    expect(File(engines.single.opened!).existsSync(), isTrue);
    // 44-byte header + two seconds of 16 kHz PCM16.
    expect(File(engines.single.opened!).lengthSync(), 44 + 2 * 16000 * 2);
  });

  test('the playhead follows the player', () async {
    final id = await recording();
    final c = container();
    c.listen(playbackControllerProvider(id), (_, _) {});
    await c.read(playbackControllerProvider(id).notifier).toggle();
    await settle();

    engines.single.emitPosition(const Duration(milliseconds: 1500));
    await settle();
    expect(
      c.read(playbackControllerProvider(id)).playhead,
      const Duration(milliseconds: 1500),
    );
  });

  test('seeking before anything is loaded plays from there', () async {
    final id = await recording();
    final c = container();
    c.listen(playbackControllerProvider(id), (_, _) {});

    await c
        .read(playbackControllerProvider(id).notifier)
        .seek(const Duration(seconds: 1));
    await settle();

    expect(engines.single.seekedTo, const Duration(seconds: 1));
    expect(engines.single.plays, 1);
  });

  test('skips are clamped to the recording', () async {
    final id = await recording();
    final c = container();
    c.listen(playbackControllerProvider(id), (_, _) {});
    final controller = c.read(playbackControllerProvider(id).notifier);
    await controller.toggle();
    await settle();

    await controller.skip(const Duration(seconds: -10));
    expect(engines.single.seekedTo, Duration.zero);
    await controller.skip(const Duration(seconds: 60));
    expect(engines.single.seekedTo, const Duration(seconds: 3));
  });

  test('play after the end starts again from the beginning', () async {
    final id = await recording();
    final c = container();
    c.listen(playbackControllerProvider(id), (_, _) {});
    final controller = c.read(playbackControllerProvider(id).notifier);
    await controller.toggle();
    await settle();

    engines.single.finish();
    await settle();
    expect(
      (c.read(playbackControllerProvider(id)) as PlaybackReady).playing,
      isFalse,
    );

    await controller.toggle();
    expect(engines.single.seekedTo, Duration.zero);
    expect(engines.single.plays, 2);
  });

  group('one line', () {
    const line = (
      from: Duration(milliseconds: 500),
      to: Duration(milliseconds: 1500),
    );

    Future<(PlaybackController, PlaybackReady Function())> opened() async {
      final id = await recording();
      final c = container();
      c.listen(playbackControllerProvider(id), (_, _) {});
      return (
        c.read(playbackControllerProvider(id).notifier),
        () => c.read(playbackControllerProvider(id)) as PlaybackReady,
      );
    }

    test('plays from its start and stops at its end', () async {
      final (controller, state) = await opened();

      await controller.playLine(line);
      await settle();
      expect(engines.single.seekedTo, line.from);
      expect(state().playing, isTrue);
      expect(state().line, line);

      engines.single.emitPosition(const Duration(milliseconds: 1400));
      await settle();
      expect(engines.single.pauses, 0);

      engines.single.emitPosition(line.to);
      engines.single.emitPosition(const Duration(milliseconds: 1600));
      await settle();
      expect(engines.single.pauses, 1);
      expect(state().playing, isFalse);
      expect(state().line, isNull);
    });

    test('where the player was before is not the end of the line', () async {
      final (controller, state) = await opened();
      await controller.playFrom(const Duration(seconds: 2));
      await settle();

      final seeking = engines.single.seeking = Completer();
      final asked = controller.playLine(line);
      engines.single.emitPosition(const Duration(milliseconds: 2100));
      await settle();
      seeking.complete();
      await asked;
      await settle();

      expect(engines.single.pauses, 0);
      expect(state().line, line);
    });

    test('is stopped by hand, and can be played again', () async {
      final (controller, state) = await opened();
      await controller.playLine(line);
      await settle();

      await controller.stopLine();
      await settle();
      expect(state().playing, isFalse);

      await controller.playLine(line);
      await settle();
      expect(engines.single.plays, 2);
      expect(state().line, line);
    });

    test('stopped while the audio is prepared, it is never heard', () async {
      final (controller, state) = await opened();

      final asked = controller.playLine(line);
      await controller.stopLine();
      await asked;
      await settle();

      expect(engines.single.plays, 0);
      expect(engines.single.seekedTo, isNull);
      expect(state().playing, isFalse);
    });

    test('stopping it leaves the recording playing', () async {
      final (controller, state) = await opened();
      await controller.toggle();
      await settle();

      await controller.stopLine();
      await settle();

      expect(engines.single.pauses, 0);
      expect(state().playing, isTrue);
    });

    for (final (what, go) in [
      (
        'playing from somewhere',
        (PlaybackController c) => c.playFrom(Duration.zero),
      ),
      ('moving the playhead', (PlaybackController c) => c.seek(Duration.zero)),
    ]) {
      test('$what goes past its end', () async {
        final (controller, state) = await opened();
        await controller.playLine(line);
        await settle();

        await go(controller);
        engines.single.emitPosition(const Duration(seconds: 2));
        await settle();

        expect(engines.single.pauses, 0);
        expect(state().line, isNull);
      });
    }

    test('the last line ends with the recording', () async {
      final (controller, state) = await opened();
      await controller.playLine((from: line.from, to: const Duration(days: 1)));
      engines.single.finish();
      await settle();

      expect(state().playing, isFalse);
      expect(state().line, isNull);
    });
  });

  test('audio that was not kept says so, and opens no player', () async {
    final id = await recording(retained: false);
    final c = container();
    c.listen(playbackControllerProvider(id), (_, _) {});

    await c.read(playbackControllerProvider(id).notifier).toggle();

    final state = c.read(playbackControllerProvider(id));
    expect(state, isA<PlaybackFailed>());
    expect(
      (state as PlaybackFailed).message,
      contains('no longer on this phone'),
    );
    expect(engines, isEmpty);
  });

  test('nothing plays while Record is starting', () async {
    final id = await recording();
    final c = container(recordingNow: true);
    c.listen(playbackControllerProvider(id), (_, _) {});

    await c.read(playbackControllerProvider(id).notifier).toggle();

    expect(c.read(playbackControllerProvider(id)), isA<PlaybackFailed>());
    expect(engines, isEmpty);
    expect(stitched(), isEmpty);
  });

  test('Record takes the session back: player gone, file gone', () async {
    final id = await recording();
    final c = container();
    c.listen(playbackControllerProvider(id), (_, _) {});
    await c.read(playbackControllerProvider(id).notifier).toggle();
    await settle();
    final file = engines.single.opened!;

    await c.read(playbackGuardProvider).releaseForRecording();

    expect(engines.single.disposed, isTrue);
    expect(File(file).existsSync(), isFalse);
    expect(c.read(playbackControllerProvider(id)), isA<PlaybackIdle>());
  });

  test('stop, before the audio is deleted: player gone, file gone', () async {
    final id = await recording();
    final c = container();
    c.listen(playbackControllerProvider(id), (_, _) {});
    final controller = c.read(playbackControllerProvider(id).notifier);
    await controller.toggle();
    await settle();
    final file = engines.single.opened!;

    await controller.stop();

    expect(engines.single.disposed, isTrue);
    expect(File(file).existsSync(), isFalse);
    expect(c.read(playbackControllerProvider(id)), isA<PlaybackIdle>());
  });

  test('stop while it is still opening: nothing plays, no failure', () async {
    final id = await recording();
    final c = container();
    c.listen(playbackControllerProvider(id), (_, _) {});
    final controller = c.read(playbackControllerProvider(id).notifier);

    final playing = controller.toggle();
    await controller.stop();
    await playing;
    await settle();

    expect(engines.where((e) => e.plays > 0), isEmpty);
    expect(c.read(playbackControllerProvider(id)), isA<PlaybackIdle>());
    expect(stitched(), isEmpty);

    // And it is not stuck there: a stop is not a refusal.
    await controller.toggle();
    await settle();
    expect(c.read(playbackControllerProvider(id)), isA<PlaybackReady>());
  });

  test('leaving the screen deletes the stitched copy', () async {
    final id = await recording();
    final c = container();
    final listening = c.listen(playbackControllerProvider(id), (_, _) {});
    await c.read(playbackControllerProvider(id).notifier).toggle();
    await settle();
    final file = engines.single.opened!;

    listening.close();
    await settle();
    // Let the autoDispose fire and the unawaited teardown finish.
    for (var i = 0; i < 50 && File(file).existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(engines.single.disposed, isTrue);
    expect(File(file).existsSync(), isFalse);
  });

  test('a stitched copy left behind by a crash is swept', () async {
    final id = await recording();
    playbackDir().createSync(recursive: true);
    final leftover = File('${playbackDir().path}/7-123.wav')
      ..writeAsBytesSync([0]);
    final c = container();
    c.listen(playbackControllerProvider(id), (_, _) {});

    await c.read(playbackControllerProvider(id).notifier).toggle();
    await settle();

    expect(leftover.existsSync(), isFalse);
    expect(stitched(), hasLength(1));
  });
}
