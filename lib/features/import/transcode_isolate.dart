/// Running [Transcoder] off the root isolate.
///
/// Import runs the resampler at roughly a hundred times real time. During
/// capture it costs about 1 ms per 128 ms of audio on the root isolate; at a
/// hundred times that pace it would be most of the UI thread for the length of
/// the read, and the progress meter the user is watching would stutter.
///
/// A spawned isolate rather than `Isolate.run`, because an import can be
/// cancelled and the isolate has to be told so.
///
/// **Cancellation is a message, never `Isolate.kill`.** The isolate talks to
/// the platform decoder through `BackgroundIsolateBinaryMessenger`, and a
/// decoder reply that arrives after its isolate is gone is a fatal engine
/// check — `platform_message_response_dart_port.cc: Check failed: did_send` —
/// that aborts the whole app. Measured on the S23: three native crashes in a
/// minute, each one a Cancel during a read. So the isolate is asked to stop,
/// stops at its next block boundary with its decoder closed, and exits on its
/// own; nothing is ever in flight when it goes.
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

import '../../core/logging.dart';
import '../../core/result.dart';
import 'audio_decoder.dart';
import 'transcoder.dart';

/// A transcode in flight.
class TranscodeJob {
  TranscodeJob(this.result, this._cancel);

  /// Completes with the result, or an [AppFailure] — [FailureKind.cancelled]
  /// after [cancel].
  final Future<TranscodeResult> result;
  final Future<void> Function() _cancel;

  Future<void> cancel() => _cancel();
}

/// Starts transcoding [sourcePath] into [outDir] on a new isolate.
TranscodeJob spawnTranscode({
  required String sourcePath,
  required Directory outDir,
  void Function(Duration read, Duration total)? onProgress,
}) {
  final token = RootIsolateToken.instance;
  final completer = Completer<TranscodeResult>();
  final port = ReceivePort();
  SendPort? control;
  var cancelRequested = false;

  void finish() => port.close();

  port.listen((message) {
    switch (message) {
      case ['control', final SendPort p]:
        control = p;
        if (cancelRequested) p.send('cancel');
      case null:
        // `onExit`. After a result this is a no-op; before one, the isolate
        // ended without saying why — an error the handler below
        // did not catch. The job must still end, or the queue waits forever.
        finish();
        if (!completer.isCompleted) {
          completer.completeError(
            const AppFailure(
              FailureKind.io,
              "Couldn't read this file. The original is unchanged.",
            ),
          );
        }
      case ['progress', final int readMs, final int totalMs]:
        onProgress?.call(
          Duration(milliseconds: readMs),
          Duration(milliseconds: totalMs),
        );
      case [
        'done',
        final int chunks,
        final int durationUs,
        final int bytes,
        final int rate,
        final int? recordedAtMs,
      ]:
        finish();
        completer.complete(
          TranscodeResult(
            chunks: chunks,
            duration: Duration(microseconds: durationUs),
            bytes: bytes,
            sourceSampleRate: rate,
            recordedAt: recordedAtMs == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(recordedAtMs),
          ),
        );
      case ['error', final int kind, final String text]:
        finish();
        if (!completer.isCompleted) {
          completer.completeError(AppFailure(FailureKind.values[kind], text));
        }
    }
  });

  if (token == null) {
    // Only true off the root isolate, which is not where imports start.
    port.close();
    completer.completeError(
      const AppFailure(
        FailureKind.engineFailed,
        'Import must start from the app.',
      ),
    );
  } else {
    Isolate.spawn<_Request>(
      _main,
      _Request(token, port.sendPort, sourcePath, outDir.path),
      errorsAreFatal: true,
      onExit: port.sendPort,
      debugName: 'minute-transcode',
    ).then(
      (_) {},
      onError: (Object error) {
        finish();
        if (!completer.isCompleted) {
          completer.completeError(
            AppFailure(
              FailureKind.engineFailed,
              "Couldn't start reading this file.",
              cause: error,
            ),
          );
        }
      },
    );
  }

  /// Asks the isolate to stop and returns once it has. The result completes
  /// with [FailureKind.cancelled] from inside the isolate, after its decoder is
  /// closed — see the library note for why this never kills it.
  Future<void> cancel() async {
    cancelRequested = true;
    control?.send('cancel');
    await completer.future.then((_) {}, onError: (Object _) {});
  }

  return TranscodeJob(completer.future, cancel);
}

class _Request {
  const _Request(this.token, this.reply, this.sourcePath, this.outDir);

  final RootIsolateToken token;
  final SendPort reply;
  final String sourcePath;
  final String outDir;
}

Future<void> _main(_Request request) async {
  BackgroundIsolateBinaryMessenger.ensureInitialized(request.token);
  final reply = request.reply;

  // The root's way to stop this isolate. Checked between decoder blocks, so a
  // cancel lands with no platform call in flight.
  final control = ReceivePort();
  var cancelled = false;
  control.listen((message) {
    if (message == 'cancel') cancelled = true;
  });
  reply.send(['control', control.sendPort]);

  // Progress at most every 100 ms. The decoder returns a block per ~half
  // second of audio, which at import speed is hundreds of messages a second —
  // more than any meter can show.
  var lastProgress = DateTime.fromMillisecondsSinceEpoch(0);

  try {
    final result = await Transcoder(decoder: const PlatformAudioDecoder()).run(
      request.sourcePath,
      Directory(request.outDir),
      isCancelled: () => cancelled,
      onProgress: (read, total) {
        final now = DateTime.now();
        if (now.difference(lastProgress).inMilliseconds < 100) return;
        lastProgress = now;
        reply.send(['progress', read.inMilliseconds, total.inMilliseconds]);
      },
    );
    reply.send([
      'done',
      result.chunks,
      result.duration.inMicroseconds,
      result.bytes,
      result.sourceSampleRate,
      result.recordedAt?.millisecondsSinceEpoch,
    ]);
  } on AppFailure catch (failure) {
    reply.send(['error', failure.kind.index, failure.message]);
  } on FileSystemException catch (error) {
    // ENOSPC is the one worth naming: everything else about a write failing
    // is the same sentence.
    final full = error.osError?.errorCode == 28;
    reply.send([
      'error',
      (full ? FailureKind.storageFull : FailureKind.io).index,
      full
          ? 'There is not enough space on this phone to import this file.'
          : "Couldn't write the imported audio. The original is unchanged.",
    ]);
  } on Object catch (error, stack) {
    logError('import', 'transcode failed', error, stack);
    reply.send([
      'error',
      FailureKind.io.index,
      "Couldn't read this file. The original is unchanged.",
    ]);
  } finally {
    control.close();
  }
}
