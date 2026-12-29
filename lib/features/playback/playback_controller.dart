/// Playing one recording back: wiring between the detail screen, the
/// stitched file and the player.
///
/// One controller per recording, alive while its screen is (`autoDispose`).
/// Nothing happens until the first play: opening a minute does not stitch
/// its audio, because most visits are to read.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../app/bootstrap.dart';
import '../../core/logging.dart';
import '../capture/capture_controller.dart';
import 'playback_engine.dart';
import 'playback_files.dart';
import 'playback_guard.dart';

export 'playback_guard.dart';

/// One line of a transcript, as a stretch of the recording to play by itself.
typedef PlayedLine = ({Duration from, Duration to});

sealed class PlaybackState {
  const PlaybackState();

  /// Where the playhead is, or null when nothing is loaded.
  Duration? get playhead => null;
}

/// Nothing loaded. The transport offers Play.
final class PlaybackIdle extends PlaybackState {
  const PlaybackIdle();
}

/// Stitching the chunks into one file. Seconds for an hour, nothing for a
/// note — said rather than spun, because it is real work.
final class PlaybackPreparing extends PlaybackState {
  const PlaybackPreparing();
}

final class PlaybackReady extends PlaybackState {
  const PlaybackReady({
    required this.position,
    required this.duration,
    required this.playing,
    this.line,
  });

  final Duration position;
  final Duration duration;
  final bool playing;

  /// The one line that was asked for, or null when it is the recording that
  /// plays.
  final PlayedLine? line;

  @override
  Duration get playhead => position;
}

/// Could not play. [message] is a sentence for the screen.
final class PlaybackFailed extends PlaybackState {
  const PlaybackFailed(this.message);

  final String message;
}

final playbackFilesProvider = Provider<PlaybackFiles>(
  (ref) => PlaybackFiles(root: getTemporaryDirectory),
);

/// A factory, not an instance: each controller owns its player, and a test
/// substitutes a fake.
final playbackEngineFactoryProvider = Provider<PlaybackEngine Function()>(
  (ref) => JustAudioPlaybackEngine.new,
);

final playbackControllerProvider = NotifierProvider.autoDispose
    .family<PlaybackController, PlaybackState, int>(PlaybackController.new);

class PlaybackController extends Notifier<PlaybackState> {
  PlaybackController(this.recordingId);

  final int recordingId;

  late PlaybackFiles _files;
  late PlaybackGuard _guard;

  PlaybackEngine? _engine;
  String? _file;
  StreamSubscription<Duration>? _positions;
  StreamSubscription<PlayerSnapshot>? _snapshots;
  Future<bool>? _opening;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _completed = false;

  /// The one line asked for, from the tap until it has ended or is stopped.
  PlayedLine? _line;

  /// True while the player is on its way to another place. Until it is there,
  /// what it reports is where it was, which may be past the end of [_line].
  bool _seeking = false;

  /// Set by [stop] for an [_open] that is still under way.
  bool _stopped = false;

  @override
  PlaybackState build() {
    // Read once and kept: teardown runs from `onDispose`, where `ref` can no
    // longer be used.
    _files = ref.read(playbackFilesProvider);
    _guard = ref.read(playbackGuardProvider);
    ref.onDispose(() => unawaited(_teardown()));
    return const PlaybackIdle();
  }

  /// Play, or pause what is playing.
  Future<void> toggle() async {
    switch (state) {
      case PlaybackPreparing():
        return;
      case PlaybackReady(playing: true):
        await _engine?.pause();
      case _:
        await playFrom(null);
    }
  }

  /// Plays from [at], or from where it is when null — from the start again
  /// if it had reached the end.
  Future<void> playFrom(Duration? at) => _play(at);

  /// Plays [line] and nothing after it.
  Future<void> playLine(PlayedLine line) => _play(line.from, line: line);

  Future<void> _play(Duration? at, {PlayedLine? line}) async {
    _line = line;
    final opened = await _ensureOpen();
    // The line was stopped while the audio was being prepared, or something
    // else was asked for.
    if (_line != line) return;
    final engine = _engine;
    if (!opened || engine == null) {
      _line = null;
      return;
    }

    if (at != null) {
      await _seekTo(engine, at);
    } else if (_completed) {
      await _seekTo(engine, Duration.zero);
    }
    if (_line != line) return;
    await engine.play();
  }

  /// Stops the line [playLine] was asked for, also before it is heard. The
  /// recording playing by itself goes on.
  Future<void> stopLine() async {
    if (_line == null) return;
    _line = null;
    _publish();
    try {
      await _engine?.pause();
    } on Object catch (error) {
      logWarning('playback', 'could not stop at the end of a line', error);
    }
  }

  /// Moves the playhead. Before anything is loaded, the strip is being used
  /// to say "play from here", and that is what it does.
  Future<void> seek(Duration at) async {
    final engine = _engine;
    if (engine == null || state is! PlaybackReady) return playFrom(at);
    _line = null;
    await _seekTo(engine, at);
  }

  Future<void> skip(Duration by) async {
    if (state is! PlaybackReady) return;
    await seek(_position + by);
  }

  /// Stops and lets go of the audio, which is about to be deleted.
  Future<void> stop() async {
    _stopped = true;
    await _release();
  }

  Future<void> _seekTo(PlaybackEngine engine, Duration at) async {
    final target = at < Duration.zero
        ? Duration.zero
        : (at > _duration ? _duration : at);
    _position = target;
    _completed = false;
    _publish();
    _seeking = true;
    try {
      await engine.seek(target);
    } finally {
      _seeking = false;
    }
  }

  Future<bool> _ensureOpen() {
    if (_engine != null && state is PlaybackReady) return Future.value(true);
    return _opening ??= _open().whenComplete(() => _opening = null);
  }

  bool _recordingNow() => switch (ref.read(captureControllerProvider)) {
    RecordPreparing() || RecordDownloadingModel() => true,
    RecordCapturing(:final capture) => capture.isActive,
    _ => false,
  };

  Future<bool> _open() async {
    if (_recordingNow()) {
      state = const PlaybackFailed(
        'Recording now. Play this back once it stops.',
      );
      return false;
    }
    _stopped = false;
    state = const PlaybackPreparing();

    try {
      final repository = ref.read(recordingRepositoryProvider);
      final recording = await repository.byId(recordingId);
      if (recording == null) {
        throw const PlaybackUnavailable('This recording is no longer here.');
      }
      final segments = await repository.segmentsOf(recordingId);
      final file = await _files.stitch(recording, segments);
      _file = file;
      // The screen may have closed while the stitch ran, Record been pressed,
      // or the audio thrown away. In each case nothing may start playing now.
      if (!ref.mounted || _stopped || _recordingNow()) {
        await _teardown();
        if (ref.mounted) state = const PlaybackIdle();
        return false;
      }

      final engine = ref.read(playbackEngineFactoryProvider)();
      _engine = engine;
      _guard.hold(_release);
      _duration = await engine.open(file) ?? recording.duration;
      _position = Duration.zero;
      _completed = false;
      _positions = engine.positions.listen((position) {
        _position = position;
        _publish();
        final line = _line;
        if (line != null && !_seeking && position >= line.to) {
          unawaited(stopLine());
        }
      });
      _snapshots = engine.snapshots.listen((snapshot) {
        _playing = snapshot.playing && !snapshot.completed;
        _completed = snapshot.completed;
        if (_completed) {
          _position = _duration;
          _line = null;
        }
        _publish();
      });
      if (!ref.mounted || _stopped) {
        await _teardown();
        return false;
      }
      _publish();
      return true;
    } on PlaybackUnavailable catch (unavailable) {
      await _teardown();
      if (ref.mounted) {
        state = _stopped
            ? const PlaybackIdle()
            : PlaybackFailed(unavailable.message);
      }
      return false;
    } on Object catch (error, stack) {
      // Files deleted from under the stitch, or a player disposed mid-open.
      if (_stopped) {
        await _teardown();
        if (ref.mounted) state = const PlaybackIdle();
        return false;
      }
      logError(
        'playback',
        'recording $recordingId failed to open',
        error,
        stack,
      );
      await _teardown();
      if (ref.mounted) {
        state = const PlaybackFailed(
          "Couldn't play this recording. The audio is unchanged.",
        );
      }
      return false;
    }
  }

  void _publish() {
    if (!ref.mounted || _engine == null) return;
    state = PlaybackReady(
      position: _position,
      duration: _duration,
      playing: _playing,
      line: _line,
    );
  }

  /// Stops, and gives the session back. What Record calls through the guard.
  Future<void> _release() async {
    await _teardown();
    if (ref.mounted) state = const PlaybackIdle();
  }

  Future<void> _teardown() async {
    _guard.drop(_release);
    // Taken before the first await, so a second teardown racing this one
    // finds nothing left to dispose or delete.
    final engine = _engine;
    final file = _file;
    _engine = null;
    _file = null;
    _playing = false;
    _line = null;

    await _positions?.cancel();
    _positions = null;
    await _snapshots?.cancel();
    _snapshots = null;
    await engine?.dispose();
    if (file != null) await _files.discard(file);
  }
}
