/// Audio export: thirty-second chunks in, one ordinary WAV out, with every
/// interruption put back as silence of its real length.
///
/// The property that matters is alignment. `00:42:10` in the transcript has to
/// be `00:42:10` in the file the user takes away, or the export is a second,
/// subtly different record of the same conversation.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/audio/wav.dart';
import 'package:minute/features/export/audio_export.dart';
import 'package:minute/features/export/export_service.dart';
import 'package:minute/features/index/index_repository.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:path/path.dart' as p;

TranscriptSegment _gap(int startMs, int endMs) => TranscriptSegment(
  id: startMs,
  recordingId: 1,
  idx: startMs,
  start: Duration(milliseconds: startMs),
  end: Duration(milliseconds: endMs),
  text: '',
  cleanedText: null,
  confidence: null,
  isGap: true,
  source: SegmentSource.offline,
);

/// A chunk whose every sample is [value], so the stitched file can be read
/// back as a sequence of runs.
File _chunk(
  Directory dir,
  int index,
  int samples,
  int value, {
  int rate = 16000,
}) {
  final data = ByteData(samples * 2);
  for (var i = 0; i < samples; i++) {
    data.setInt16(i * 2, value, Endian.little);
  }
  final pcm = data.buffer.asUint8List();
  return File(p.join(dir.path, 'chunk_${index.toString().padLeft(5, '0')}.wav'))
    ..writeAsBytesSync([
      ...encodeWavHeader(dataBytes: pcm.length, sampleRate: rate),
      ...pcm,
    ]);
}

/// `[(value, length), ...]` — the file as runs of equal samples.
List<(int, int)> _runs(File wav) {
  final bytes = wav.readAsBytesSync();
  final layout = parseWavLayout(bytes, fileLength: bytes.length);
  final view = ByteData.sublistView(bytes, layout.dataOffset);
  final runs = <(int, int)>[];
  for (var i = 0; i < layout.dataBytes ~/ 2; i++) {
    final v = view.getInt16(i * 2, Endian.little);
    if (runs.isNotEmpty && runs.last.$1 == v) {
      runs[runs.length - 1] = (v, runs.last.$2 + 1);
    } else {
      runs.add((v, 1));
    }
  }
  return runs;
}

void main() {
  group('where the silence goes', () {
    test('each gap lands at its wall-clock start less the gaps before it', () {
      // 10 s of audio, a 2 s gap, 5 s of audio, a 3 s gap. On the wall clock
      // the second gap starts at 17 s; in the audio it is at 15 s.
      final inserts = silenceFor([_gap(10000, 12000), _gap(17000, 20000)]);
      expect(inserts, [
        const SilenceInsert(atSample: 160000, samples: 32000),
        const SilenceInsert(atSample: 240000, samples: 48000),
      ]);
    });

    test(
      'order of the segments does not matter, and spoken lines are ignored',
      () {
        final spoken = _gap(0, 1000);
        final inserts = silenceFor([
          _gap(17000, 20000),
          TranscriptSegment(
            id: 9,
            recordingId: 1,
            idx: 9,
            start: spoken.start,
            end: spoken.end,
            text: 'Hello.',
            cleanedText: null,
            confidence: null,
            isGap: false,
            source: SegmentSource.offline,
          ),
          _gap(10000, 12000),
        ]);
        expect(inserts.map((i) => i.atSample), [160000, 240000]);
      },
    );
  });

  group('stitching', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('minute_stitch'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('chunks join in order with the silence where it happened', () async {
      final a = _chunk(dir, 0, 100, 1000);
      final b = _chunk(dir, 1, 100, 2000);
      final out = p.join(dir.path, 'out.wav');

      final result = await stitchWav(
        chunkPaths: [a.path, b.path],
        // One gap inside the first chunk, one exactly on the boundary, one
        // after the end of the audio.
        silences: const [
          SilenceInsert(atSample: 40, samples: 10),
          SilenceInsert(atSample: 100, samples: 5),
          SilenceInsert(atSample: 200, samples: 3),
        ],
        outPath: out,
      );

      expect(_runs(File(out)), [
        (1000, 40),
        (0, 10),
        (1000, 60),
        (0, 5),
        (2000, 100),
        (0, 3),
      ]);
      expect(result.bytes, File(out).lengthSync());
      expect(result.bytes, 44 + (200 + 18) * 2);
    });

    test(
      'a chunk at the wrong rate is refused rather than stitched into noise',
      () async {
        final wrong = _chunk(dir, 0, 10, 1, rate: 48000);
        await expectLater(
          stitchWav(
            chunkPaths: [wrong.path],
            silences: const [],
            outPath: p.join(dir.path, 'out.wav'),
          ),
          throwsFormatException,
        );
      },
    );

    test('the quoted size is the size written', () async {
      final a = _chunk(dir, 0, 300, 5);
      const silences = [SilenceInsert(atSample: 10, samples: 7)];
      final out = p.join(dir.path, 'out.wav');
      await stitchWav(chunkPaths: [a.path], silences: silences, outPath: out);
      expect(
        stitchedBytes(chunkDataBytes: 600, silences: silences),
        File(out).lengthSync(),
      );
    });
  });

  group('ExportService.exportAudio', () {
    late AppDatabase db;
    late RecordingRepository library;
    late Directory temp;
    late List<String> shared;

    setUp(() {
      db = AppDatabase.memory();
      library = DriftRecordingRepository(db);
      temp = Directory.systemTemp.createTempSync('minute_export_audio');
      shared = [];
    });
    tearDown(() async {
      await db.close();
      temp.deleteSync(recursive: true);
    });

    ExportService service() => ExportService(
      library: library,
      index: IndexRepository(db),
      directory: () async => temp,
      share: (files, {String? subject}) async =>
          shared.addAll(files.map((f) => p.basename(f.path))),
    );

    Future<Recording> withAudio({required bool retained}) async {
      final recording = await library.startRecording(
        uuid: 'r1',
        title: 'Interview with Dana',
        startedAt: DateTime(2026, 9, 3, 14, 5),
        asrModelId: 'sensevoice-small-int8-2025-09-09',
        effectiveSampleRate: 44100,
        importedFrom: 'Interview with Dana.m4a',
      );
      final audio = Directory(p.join(temp.path, 'chunks', 'r1'))
        ..createSync(recursive: true);
      _chunk(audio, 0, 16000, 100);
      _chunk(audio, 1, 8000, 200);
      await library.appendSegments(recording.id, [
        const NewSegment(
          idx: 0,
          start: Duration(seconds: 1),
          end: Duration(seconds: 3),
          text: '',
          isGap: true,
        ),
      ]);
      await library.finishRecording(
        recordingId: recording.id,
        endedAt: DateTime(2026, 9, 3, 14, 6),
        duration: const Duration(seconds: 3, milliseconds: 500),
        audioPath: audio.path,
        audioBytes: 48000,
        audioRetained: retained,
      );
      return recording;
    }

    test('one dated WAV, quoted before it is written, then shared', () async {
      final recording = await withAudio(retained: true);
      AudioExportSize? quoted;

      final result = await service().exportAudio(
        recording.id,
        onPrepared: (size) => quoted = size,
      );

      expect(result.isOk, isTrue);
      expect(shared, ['2026-09-03-interview-with-dana.wav']);
      final file = File(
        p.join(
          temp.path,
          'minute-export',
          '2026-09-03-interview-with-dana.wav',
        ),
      );
      expect(quoted?.bytes, file.lengthSync());
      // 1.5 s of audio and a 2 s hole: 3.5 s, matching the transcript.
      expect(quoted?.duration, const Duration(milliseconds: 3500));
      expect(_runs(file), [(100, 16000), (0, 32000), (200, 8000)]);
    });

    test('a recording whose audio was discarded says so', () async {
      final recording = await withAudio(retained: false);
      final result = await service().exportAudio(recording.id);
      expect(result.failureOrNull?.kind, FailureKind.notFound);
      expect(shared, isEmpty);
    });
  });
}
