/// Reading a foreign audio file as PCM, through the platform's own codecs.
///
/// **Pulled, not pushed.** The caller asks for the next block and the platform
/// decodes it on a background task queue. A decoder that pushed would run at a
/// hundred times real time and fill the heap with an hour of audio before the
/// resampler caught up; pulling makes the reader's pace the decoder's pace
/// (`docs/eng/10-import-export.md` §2).
///
/// **Every block carries its own format.** A decoder's output format is only
/// known once it has decoded something — HE-AAC says 22.05 kHz in the container
/// and decodes to 44.1 kHz — so the rate and channel count travel with the
/// samples rather than being promised up front by [AudioDecoder.open].
///
/// Location-agnostic: no Riverpod, no `BuildContext`. The production
/// implementation runs inside the transcode isolate, which reaches the channel
/// through `BackgroundIsolateBinaryMessenger`.
library;

import 'package:flutter/services.dart';

import '../../core/result.dart';

/// One decoded block: interleaved little-endian PCM16.
class PcmBlock {
  const PcmBlock({
    required this.pcm16,
    required this.sampleRate,
    required this.channels,
    required this.position,
  });

  final Uint8List pcm16;
  final int sampleRate;
  final int channels;

  /// How far into the file the decoder has read, for progress.
  final Duration position;
}

/// An open file.
abstract interface class DecoderSession {
  /// The container's duration, or [Duration.zero] when it does not say.
  Duration get duration;

  /// When the container says the audio was recorded, if it says.
  DateTime? get recordedAt;

  /// The platform's handle, so a session abandoned by a killed isolate can be
  /// closed from outside it.
  int get handle;

  /// The next block, or null at the end of the audio.
  Future<PcmBlock?> read();

  Future<void> close();
}

abstract interface class AudioDecoder {
  /// Opens [path]. Throws [AppFailure] when the file cannot be decoded here.
  Future<DecoderSession> open(String path);

  /// Closes a session by its handle. For the root isolate, after it has killed
  /// a transcode isolate that held one open.
  Future<void> closeHandle(int handle);
}

/// The production decoder: `MediaExtractor`/`MediaCodec` on Android,
/// `AVAssetReader` on iOS.
class PlatformAudioDecoder implements AudioDecoder {
  const PlatformAudioDecoder({
    this.channel = const MethodChannel('dev.flocs.minute/audio_decoder'),
  });

  final MethodChannel channel;

  @override
  Future<DecoderSession> open(String path) async {
    try {
      final reply = await channel.invokeMapMethod<String, Object?>('open', {
        'path': path,
      });
      if (reply == null) throw const FormatException('empty reply');
      final created = reply['createdAtMs'] as int?;
      return _PlatformSession(
        channel: channel,
        handle: reply['handle']! as int,
        duration: Duration(milliseconds: (reply['durationMs'] as int?) ?? 0),
        recordedAt: created == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(created),
      );
    } on PlatformException catch (error) {
      throw decoderFailure(error.code, error.message);
    }
  }

  @override
  Future<void> closeHandle(int handle) async {
    try {
      await channel.invokeMethod<void>('close', {'handle': handle});
    } on PlatformException {
      // Already closed, or never opened. Either way there is nothing to free.
    }
  }
}

/// The user-facing reason for a decoder error code.
///
/// The codes are the native side's contract; the sentences are this app's. A
/// format the platform cannot read is a fact about this phone, not a fault in
/// the file, and the copy says so.
AppFailure decoderFailure(String code, String? detail) => switch (code) {
  'no_audio' => AppFailure(
    FailureKind.notFound,
    'There is no audio track in this file.',
    cause: detail,
  ),
  'unsupported' => AppFailure(
    FailureKind.engineFailed,
    detail == null || detail.isEmpty
        ? "This phone can't read this kind of audio file."
        : "This phone can't read $detail audio.",
    cause: detail,
  ),
  _ => AppFailure(
    FailureKind.io,
    "Couldn't read this file. The original is unchanged.",
    cause: detail,
  ),
};

class _PlatformSession implements DecoderSession {
  _PlatformSession({
    required this.channel,
    required this.handle,
    required this.duration,
    required this.recordedAt,
  });

  final MethodChannel channel;

  @override
  final int handle;

  @override
  final Duration duration;

  @override
  final DateTime? recordedAt;

  @override
  Future<PcmBlock?> read() async {
    try {
      final reply = await channel.invokeMapMethod<String, Object?>('read', {
        'handle': handle,
      });
      if (reply == null) return null;
      return PcmBlock(
        pcm16: reply['pcm']! as Uint8List,
        sampleRate: reply['sampleRate']! as int,
        channels: reply['channels']! as int,
        position: Duration(milliseconds: (reply['positionMs'] as int?) ?? 0),
      );
    } on PlatformException catch (error) {
      throw decoderFailure(error.code, error.message);
    }
  }

  @override
  Future<void> close() async {
    try {
      await channel.invokeMethod<void>('close', {'handle': handle});
    } on PlatformException {
      // Nothing to free.
    }
  }
}
