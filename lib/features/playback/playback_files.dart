/// A recording's audio as one file a player can open, for as long as someone
/// is listening and no longer.
///
/// The chunks are stitched with the export's own code (`audio_export.dart`),
/// so interruptions come back as silence of their real length and every
/// timecode in the transcript is the same instant in the player.
///
/// The stitched copy lives in the temporary directory and only while its
/// screen is open: a copy that outlived *Discard audio* or *Delete* would be
/// audio the user was told was gone (`docs/eng/13-capture-quality-plan.md` §1).
library;

import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../../core/logging.dart';
import '../export/audio_export.dart';
import '../library/recording.dart';

/// Why there is nothing to play. A sentence, because the screen shows it.
class PlaybackUnavailable implements Exception, LogSafeError {
  const PlaybackUnavailable(this.message);

  final String message;

  /// A fixed sentence.
  @override
  String get logText => toString();

  @override
  String toString() => 'PlaybackUnavailable: $message';
}

class PlaybackFiles {
  PlaybackFiles({required this._root});

  final Future<Directory> Function() _root;

  /// Files a player may have open right now. Everything else in the directory
  /// is left over — from a crash, or a process killed with a screen open.
  final Set<String> _open = {};
  bool _sweptLeftovers = false;

  Future<Directory> _directory() async {
    final dir = Directory(p.join((await _root()).path, 'playback'));
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  /// Stitches [recording]'s audio and returns the file's path.
  ///
  /// Throws [PlaybackUnavailable] when the audio is not on the phone, and
  /// whatever the file system throws otherwise.
  Future<String> stitch(
    Recording recording,
    List<TranscriptSegment> segments,
  ) async {
    final audioPath = recording.audioPath;
    final chunks = audioPath == null || !recording.audioRetained
        ? const <File>[]
        : await chunkFilesIn(Directory(audioPath));
    if (chunks.isEmpty) {
      throw const PlaybackUnavailable(
        'The audio for this recording is no longer on this phone.',
      );
    }

    final dir = await _directory();
    await _sweepLeftovers(dir);

    // A name per stitch rather than per recording: the same minute can be open
    // twice in the navigation stack, and one screen closing must not delete
    // the file the other is playing.
    final out = p.join(
      dir.path,
      '${recording.id}-${DateTime.now().microsecondsSinceEpoch}.wav',
    );
    final paths = [for (final chunk in chunks) chunk.path];
    final silences = silenceFor(segments);
    _open.add(out);
    try {
      // Off the root isolate: an hour is 115 MB through a byte loop.
      await Isolate.run(
        () => stitchWav(chunkPaths: paths, silences: silences, outPath: out),
      );
    } on Object {
      await discard(out);
      rethrow;
    }
    return out;
  }

  /// Deletes one stitched file. Never throws: a file that cannot be deleted
  /// now is swept at the next stitch.
  Future<void> discard(String path) async {
    _open.remove(path);
    try {
      final file = File(path);
      if (file.existsSync()) await file.delete();
    } on Object catch (error) {
      logWarning('playback', 'could not delete $path', error);
    }
  }

  Future<void> _sweepLeftovers(Directory dir) async {
    if (_sweptLeftovers) return;
    _sweptLeftovers = true;
    try {
      await for (final entry in dir.list()) {
        if (entry is File && !_open.contains(entry.path)) await entry.delete();
      }
    } on Object catch (error) {
      logWarning('playback', 'could not clear old playback files', error);
    }
  }
}
