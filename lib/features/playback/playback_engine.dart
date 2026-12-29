/// The player, behind an interface.
///
/// `just_audio` is a platform channel and cannot run in a unit test, so the
/// controller talks to this and a fake stands in — the same seam
/// `AudioSource` is for the microphone.
library;

import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart' as ja;

import '../../core/logging.dart';

/// What the player is doing, as the controller needs it.
class PlayerSnapshot {
  const PlayerSnapshot({required this.playing, required this.completed});

  final bool playing;

  /// Reached the end. The next play starts from the beginning.
  final bool completed;
}

abstract interface class PlaybackEngine {
  /// Opens [path] and returns its length, or null if the player could not say.
  Future<Duration?> open(String path);

  /// Starts playing. Returns once the request is made, not when playback ends.
  Future<void> play();

  Future<void> pause();

  Future<void> seek(Duration position);

  Stream<Duration> get positions;

  Stream<PlayerSnapshot> get snapshots;

  /// Stops, frees the player, and gives the audio session back — so that
  /// `record` can take it. Safe to call twice.
  Future<void> dispose();
}

/// [PlaybackEngine] over `just_audio`, playing a local file.
///
/// **The audio session.** `record` sets `playAndRecord` on every start, and
/// that category sends playback to the earpiece. So the session is set to
/// spoken-audio *playback* when a file is opened, and deactivated on dispose.
/// Deactivating is not tidiness: on Android it abandons audio focus, and a
/// focus still held when Record starts is lost to `record`'s own request —
/// which `audio_session` reports as an interruption, and `CaptureSession`
/// would pause a recording it had just started. `CaptureController.start`
/// therefore releases playback before it opens the microphone
/// (`PlaybackGuard`).
class JustAudioPlaybackEngine implements PlaybackEngine {
  ja.AudioPlayer? _player;
  bool _sessionTaken = false;

  ja.AudioPlayer get _active {
    final player = _player;
    if (player == null) throw StateError('no file is open');
    return player;
  }

  @override
  Future<Duration?> open(String path) async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
    _sessionTaken = true;

    final player = _player ??= ja.AudioPlayer();
    return player.setFilePath(path);
  }

  @override
  Future<void> play() async {
    // just_audio's `play()` completes when playback *stops*, so it is not
    // awaited — but its failure still has somewhere to go.
    unawaited(
      _active.play().catchError((Object error) {
        logWarning('playback', 'play failed', error);
      }),
    );
  }

  @override
  Future<void> pause() => _active.pause();

  @override
  Future<void> seek(Duration position) => _active.seek(position);

  @override
  Stream<Duration> get positions => _active.positionStream;

  @override
  Stream<PlayerSnapshot> get snapshots => _active.playerStateStream.map(
    (state) => PlayerSnapshot(
      playing: state.playing,
      completed: state.processingState == ja.ProcessingState.completed,
    ),
  );

  @override
  Future<void> dispose() async {
    final player = _player;
    _player = null;
    if (player != null) {
      try {
        await player.stop();
        await player.dispose();
      } on Object catch (error) {
        logWarning('playback', 'player did not close cleanly', error);
      }
    }
    if (_sessionTaken) {
      _sessionTaken = false;
      try {
        await (await AudioSession.instance).setActive(false);
      } on Object catch (error) {
        logWarning('playback', 'could not release the audio session', error);
      }
    }
  }
}
