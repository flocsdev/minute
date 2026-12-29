/// How Record takes the audio session back from a player.
///
/// Its own file so `CaptureController` can depend on it without depending on
/// playback: the capture path needs to know only that something may be
/// holding the session, and how to make it let go.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

class PlaybackGuard {
  final Set<Future<void> Function()> _holders = {};

  /// A player that has the session, and how to make it stop.
  void hold(Future<void> Function() release) => _holders.add(release);

  void drop(Future<void> Function() release) => _holders.remove(release);

  /// Stops every player and gives the session back. Awaited by Record before
  /// the microphone opens — see `JustAudioPlaybackEngine` for why a player
  /// still holding Android's audio focus would pause the new recording.
  Future<void> releaseForRecording() async {
    final holders = [..._holders];
    _holders.clear();
    for (final release in holders) {
      await release();
    }
  }
}

final playbackGuardProvider = Provider<PlaybackGuard>((ref) => PlaybackGuard());
