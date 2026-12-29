/// Import's transcode: a file in whatever format it was made, out as the
/// 16 kHz chunk directory a recording has.
///
/// The recogniser is 16 kHz only and says nothing when given anything else.
/// Every assertion about rate here stands between an imported interview and a
/// transcript of fluent nonsense.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/audio/wav.dart';
import 'package:minute/features/import/audio_decoder.dart';
import 'package:minute/features/import/transcoder.dart';
import 'package:path/path.dart' as p;

/// Serves a tone in fixed-size blocks, optionally switching format midway.
class _ToneDecoder implements AudioDecoder {
  _ToneDecoder({
    required this.seconds,
    this.rate = 48000,
    this.channels = 2,
    this.switchTo,
    this.recordedAt,
  });

  final double seconds;
  final int rate;
  final int channels;

  /// `(afterSeconds, rate, channels)` — a decoder discovering its real format.
  final (double, int, int)? switchTo;
  final DateTime? recordedAt;

  bool closed = false;

  @override
  Future<DecoderSession> open(String path) async => _ToneSession(this);

  @override
  Future<void> closeHandle(int handle) async => closed = true;
}

class _ToneSession implements DecoderSession {
  _ToneSession(this.source);

  final _ToneDecoder source;
  double _at = 0;

  @override
  int get handle => 7;

  @override
  Duration get duration =>
      Duration(microseconds: (source.seconds * 1000000).round());

  @override
  DateTime? get recordedAt => source.recordedAt;

  @override
  Future<PcmBlock?> read() async {
    if (_at >= source.seconds) return null;
    var rate = source.rate;
    var channels = source.channels;
    if (source.switchTo case (
      final after,
      final r,
      final c,
    ) when _at >= after) {
      rate = r;
      channels = c;
    }
    final blockSeconds = math.min(0.5, source.seconds - _at);
    final frames = (blockSeconds * rate).round();
    final data = ByteData(frames * channels * 2);
    for (var f = 0; f < frames; f++) {
      final t = _at + f / rate;
      final v = (math.sin(2 * math.pi * 440 * t) * 0.5 * 32767).round();
      for (var c = 0; c < channels; c++) {
        data.setInt16((f * channels + c) * 2, v, Endian.little);
      }
    }
    _at += blockSeconds;
    return PcmBlock(
      pcm16: data.buffer.asUint8List(),
      sampleRate: rate,
      channels: channels,
      position: Duration(microseconds: (_at * 1000000).round()),
    );
  }

  @override
  Future<void> close() async => source.closed = true;
}

void main() {
  late Directory out;

  setUp(() => out = Directory.systemTemp.createTempSync('minute_transcode'));
  tearDown(() => out.deleteSync(recursive: true));

  List<File> chunks() =>
      out.listSync().whereType<File>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  WavLayout layoutOf(File f) {
    final bytes = f.readAsBytesSync();
    return parseWavLayout(bytes, fileLength: bytes.length);
  }

  test('48 kHz stereo becomes 16 kHz mono, in 30-second chunks', () async {
    final decoder = _ToneDecoder(seconds: 65);
    final result = await Transcoder(decoder: decoder).run('in.m4a', out);

    final files = chunks();
    expect(files.map((f) => p.basename(f.path)), [
      'chunk_00000.wav',
      'chunk_00001.wav',
      'chunk_00002.wav',
    ]);
    for (final file in files) {
      final layout = layoutOf(file);
      expect(layout.sampleRate, 16000);
      expect(layout.isMonoPcm16, isTrue);
    }
    expect(layoutOf(files[0]).duration, const Duration(seconds: 30));
    // The resampler holds back half its filter as lookahead, so the tail is a
    // couple of milliseconds short of five seconds — never longer.
    expect(
      layoutOf(files[2]).duration.inMilliseconds,
      inInclusiveRange(4990, 5000),
    );

    expect(result.chunks, 3);
    expect(result.sourceSampleRate, 48000);
    expect(result.duration.inMilliseconds, inInclusiveRange(64990, 65000));
    expect(result.bytes, files.fold<int>(0, (s, f) => s + f.lengthSync()));
    expect(decoder.closed, isTrue);
  });

  test('a format discovered mid-file is followed, not ignored', () async {
    // HE-AAC: the container says 22.05 kHz, the decoder produces 44.1 kHz.
    // Resampling the second half as if it were the first would play it back
    // at the wrong speed into the recogniser.
    final decoder = _ToneDecoder(
      seconds: 10,
      rate: 22050,
      channels: 1,
      switchTo: (4, 44100, 2),
    );
    final result = await Transcoder(decoder: decoder).run('in.m4a', out);

    expect(result.sourceSampleRate, 22050, reason: 'the first format seen');
    expect(result.duration.inMilliseconds, inInclusiveRange(9980, 10000));
  });

  test('progress is reported against the container duration', () async {
    final seen = <(Duration, Duration)>[];
    await Transcoder(
      decoder: _ToneDecoder(seconds: 3),
    ).run('in.m4a', out, onProgress: (read, total) => seen.add((read, total)));
    expect(seen, isNotEmpty);
    expect(seen.last.$1, const Duration(seconds: 3));
    expect(seen.every((e) => e.$2 == const Duration(seconds: 3)), isTrue);
  });

  test('the recording date comes from the container when it has one', () async {
    final when = DateTime(2026, 9, 3, 14, 5);
    final result = await Transcoder(
      decoder: _ToneDecoder(seconds: 1, recordedAt: when),
    ).run('in.m4a', out);
    expect(result.recordedAt, when);
  });

  test(
    'a file with no samples is a failure, and the decoder is closed',
    () async {
      final decoder = _ToneDecoder(seconds: 0);
      await expectLater(
        Transcoder(decoder: decoder).run('in.m4a', out),
        throwsA(
          isA<AppFailure>().having((f) => f.kind, 'kind', FailureKind.notFound),
        ),
      );
      expect(decoder.closed, isTrue);
      expect(chunks(), isEmpty);
    },
  );

  test(
    'a write that fails closes the decoder and surfaces the error',
    () async {
      final decoder = _ToneDecoder(seconds: 40);
      await expectLater(
        Transcoder(
          decoder: decoder,
          writeChunk: (path, wav) async =>
              throw const FileSystemException('No space left on device'),
        ).run('in.m4a', out),
        throwsA(isA<FileSystemException>()),
      );
      expect(decoder.closed, isTrue);
    },
  );

  test('a cancel lands between blocks, with the decoder closed', () async {
    // Never mid-call: the isolate around this is told to stop rather than
    // killed, because a platform reply to a dead isolate aborts the app.
    final decoder = _ToneDecoder(seconds: 30);
    var blocks = 0;
    await expectLater(
      Transcoder(decoder: decoder).run(
        'in.m4a',
        out,
        isCancelled: () => blocks >= 3,
        onProgress: (_, _) => blocks++,
      ),
      throwsA(isA<AppFailure>().having((f) => f.kind, 'kind', FailureKind.cancelled)),
    );
    expect(decoder.closed, isTrue);
    expect(blocks, 3);
  });

  test('decoder error codes become sentences about this phone', () {
    expect(
      decoderFailure('unsupported', 'Opus').message,
      "This phone can't read Opus audio.",
    );
    expect(
      decoderFailure('unsupported', null).message,
      "This phone can't read this kind of audio file.",
    );
    expect(decoderFailure('no_audio', null).kind, FailureKind.notFound);
  });
}
