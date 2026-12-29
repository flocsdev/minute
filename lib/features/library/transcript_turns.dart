/// How a transcript is set for reading: segments joined into turns.
///
/// A segment is what the voice detector cut, a few seconds at a time, and a
/// page of them reads like a log. A turn is what one person said until someone
/// else spoke, until they stopped for a while, or until the paragraph got long
/// enough. Nothing is lost by the joining: every segment keeps its own bounds,
/// so it can still be played, copied and marked by itself.
///
/// Plain Dart, no widgets.
library;

import 'dart:ui' show TextRange;

import 'recording.dart';

/// A longer silence than this between two segments starts a new turn, whoever
/// is speaking: it is usually where the subject changed.
const Duration turnSilence = Duration(seconds: 20);

/// A turn stops growing here. About a dozen lines on a phone, which is as much
/// as a paragraph can be before the eye loses its place in it, and what keeps
/// an hour of monologue a list rather than one endless block.
const int turnMaxChars = 600;

/// One row of the transcript.
sealed class TranscriptItem {
  const TranscriptItem();
}

/// Where the recording was interrupted. Never joined across.
final class TranscriptGap extends TranscriptItem {
  const TranscriptGap(this.length);

  final Duration length;
}

/// One stretch of one voice, set as a paragraph.
final class TranscriptTurn extends TranscriptItem {
  TranscriptTurn(this.segments) : assert(segments.isNotEmpty);

  /// In time order, all with words in them.
  final List<TranscriptSegment> segments;

  int get recordingId => segments.first.recordingId;

  int? get speakerId => segments.first.speakerId;

  Duration get start => segments.first.start;

  /// What segment [index] contributes to the paragraph.
  String textAt(int index) => segments[index].displayText.trim();

  /// The paragraph, which is [textAt] of each segment with [separator] between.
  late final String text = [
    for (var i = 0; i < segments.length; i++) textAt(i),
  ].join(separator);

  static const String separator = ' ';

  /// Where in [text] segment [index] is.
  TextRange charactersOf(int index) {
    var start = 0;
    for (var i = 0; i < index; i++) {
      start += textAt(i).length + separator.length;
    }
    return TextRange(start: start, end: start + textAt(index).length);
  }

  /// Which segment is being heard at [at], or null when none of them is.
  int? segmentHeardAt(Duration? at) {
    if (at == null) return null;
    for (final (index, segment) in segments.indexed) {
      if (at >= segment.start && at < segment.end) return index;
    }
    return null;
  }

  /// Which segment character [offset] of [text] belongs to. The space after a
  /// segment counts as that segment's, and anything past the end as the last.
  int segmentAtCharacter(int offset) {
    var end = 0;
    for (var i = 0; i < segments.length; i++) {
      end += textAt(i).length + separator.length;
      if (offset < end) return i;
    }
    return segments.length - 1;
  }

  /// Which segment has the database id [id], or null.
  int? indexOfSegment(int? id) {
    final index = segments.indexWhere((s) => s.id == id);
    return index < 0 ? null : index;
  }
}

/// [segments] as rows. They must be in time order, as the repository returns
/// them; one with no words in it is left out, as it is in an export.
List<TranscriptItem> transcriptItems(List<TranscriptSegment> segments) {
  final items = <TranscriptItem>[];
  var open = <TranscriptSegment>[];
  var chars = 0;

  void close() {
    if (open.isEmpty) return;
    items.add(TranscriptTurn(open));
    open = [];
    chars = 0;
  }

  for (final segment in segments) {
    if (segment.isGap) {
      close();
      items.add(TranscriptGap(segment.length));
      continue;
    }
    final length = segment.displayText.trim().length;
    if (length == 0) continue;

    if (open.isNotEmpty) {
      final last = open.last;
      final joins =
          segment.speakerId == last.speakerId &&
          segment.start - last.end <= turnSilence &&
          chars + TranscriptTurn.separator.length + length <= turnMaxChars;
      if (!joins) close();
    }
    chars += (open.isEmpty ? 0 : TranscriptTurn.separator.length) + length;
    open.add(segment);
  }
  close();
  return items;
}
