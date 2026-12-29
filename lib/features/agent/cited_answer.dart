/// An answer as a person reads it: the words, and numbered marks where the
/// model wrote the path of a file.
///
/// The model is asked to cite `path:line`, and it does, in whatever shape it
/// likes: with and without the leading slash, in brackets or in the middle of a
/// sentence, two in one pair of parentheses, or alone on the last line. The
/// path is right for the model, for a follow-up and for the archive that has to
/// find what was read. It is noise to the person who asked. What is kept
/// (`ask_threads.dart`) is what the model wrote; this is only how it is shown.
library;

import 'package:flutter/foundation.dart';

/// A place in the archive an answer names.
@immutable
class Citation {
  const Citation(this.file, {this.line, this.at});

  /// `recordings/2026-07-21/platform-sync.md`: no slash in front, no line.
  final String file;

  /// The line of [file] as the model was shown it, or null when it named the
  /// file alone. The first, when it named several.
  final int? line;

  /// The moment, when it cited one instead of a line. Search prints its hits
  /// that way.
  final Duration? at;

  @override
  bool operator ==(Object other) =>
      other is Citation &&
      other.file == file &&
      other.line == line &&
      other.at == at;

  @override
  int get hashCode => Object.hash(file, line, at);

  @override
  String toString() => 'Citation($file, line: $line, at: $at)';
}

/// A run of an answer: some words, or the mark of a source.
sealed class AnswerSpan {
  const AnswerSpan();
}

final class WordsSpan extends AnswerSpan {
  const WordsSpan(this.text);

  final String text;
}

final class MarkSpan extends AnswerSpan {
  const MarkSpan(this.citation);

  /// Which of [CitedAnswer.citations].
  final int citation;
}

class CitedAnswer {
  const CitedAnswer._(this.spans, this.citations);

  /// Reads [written].
  ///
  /// [unfinished] while more of it may come: a path that is still being written
  /// is held back until it is whole, so nobody watches one being spelled out.
  factory CitedAnswer.of(String written, {bool unfinished = false}) {
    final citations = <Citation>[];
    final text = (unfinished ? _heldBack(written) : written).replaceAllMapped(
      _path,
      (match) {
        final citation = _citationOf(match);
        var index = citations.indexOf(citation);
        if (index < 0) {
          index = citations.length;
          citations.add(citation);
        }
        return '$_open$index$_close';
      },
    );
    return CitedAnswer._(
      citations.isEmpty ? [WordsSpan(text.trim())] : _spansOf(_tidied(text)),
      citations,
    );
  }

  final List<AnswerSpan> spans;

  /// What it names, each once, in the order it first does.
  final List<Citation> citations;

  /// The words without the marks, for a reader who cannot follow one: a line in
  /// the list of questions, a voice.
  String get words => [
    for (final span in spans)
      if (span case WordsSpan(:final text)) text,
  ].join().replaceAll(_spaceBeforeStop, '').trim();
}

// ── What a path looks like ──────────────────────────────────────────────────

/// A path of the archive with what may follow it: a line, a few, a moment, or
/// the label search prints behind a note.
///
/// Not preceded by more of a path, so `src/notes/list.md` is left alone.
const String _pathPattern =
    r'(?<![\w./-])/?((?:recordings|notes|wiki)/[^\s:()\[\]{}<>"“”`*,;|]+\.md)'
    r'(?![\w/-])'
    r'(?::(?:(\d{1,2}):(\d{2}):(\d{2})|(\d+)(?:[-–,]\d+)*'
    r'|(?:summary|keyPoints|actionItems|userNote|cleanup'
    r'|people|projects|topics|orgs)\b))?';

final RegExp _path = RegExp(_pathPattern);

Citation _citationOf(Match match) {
  final file = match[1] ?? '';
  if ((match[2], match[3], match[4]) case (final h?, final m?, final s?)) {
    return Citation(
      file,
      at: Duration(
        hours: int.parse(h),
        minutes: int.parse(m),
        seconds: int.parse(s),
      ),
    );
  }
  return Citation(file, line: int.tryParse(match[5] ?? ''));
}

/// [written] without what may still turn out to be a path at its end.
String _heldBack(String written) => written
    .replaceFirst(
      RegExp(
        r'[\s(\[`*]*(?<![\w./-])/?(?:recordings|notes|wiki)(?:/[^\s)\]]*)?$',
      ),
      '',
    )
    .replaceFirst(
      RegExp('\\s*[(\\[][`*]*(?:$_pathPattern[\\s,;&`*]*)+\$'),
      '',
    );

// ── Marks in the text ───────────────────────────────────────────────────────

// A citation while the text is being put right: its index between two
// characters nobody writes.
const String _open = '\u{E000}';
const String _close = '\u{E001}';
const String _mark = '$_open\\d+$_close';
const String _marks = '$_mark(?:[\\s,;&]*(?:and\\s+)?$_mark)*';

final RegExp _quoted = RegExp('(`+|\\*+)($_marks)\\1');
final RegExp _link = RegExp('\\[([^\\[\\]\\n]+)\\]\\(($_marks)\\)');
final RegExp _bracketed = RegExp('\\(\\s*($_marks)\\s*\\)|\\[\\s*($_marks)\\s*\\]');
final RegExp _repeated = RegExp('($_mark)(?:[ ,;]*\\1)+');
final RegExp _missingSpace = RegExp('([^\\s(\\["“‘$_close])(?=$_open)');
final RegExp _oneMark = RegExp('$_open(\\d+)$_close');
final RegExp _spaceBeforeStop = RegExp(r'[ \t]+(?=[.,;:!?])');

/// Marks on a line of their own, behind a bullet or a word like `Source:` in
/// any language.
final RegExp _onlyMarks = RegExp(
  r'^\s*(?:[-*•–>]\s*|\d+[.)]\s*)?'
  r'(?:[*_]*\p{L}+(?: \p{L}+)?[*_]*\s*:[*_]*\s*)?'
  '$_marks[\\s.]*\$',
  unicode: true,
);

/// `Sources:`, `**Quellen**`, `## References`: what is left over a list that
/// has gone.
final RegExp _listHeading = RegExp(
  r'^\s*(?:[#*_]+\s*\p{L}+(?: \p{L}+)?\s*:?\s*[*_]*:?|\p{L}+(?: \p{L}+)?\s*:)\s*$',
  unicode: true,
);

/// Marks standing between two paragraphs belong to the one above.
final RegExp _stranded = RegExp('\\n[ \\t\\n]*($_marks)\\.?[ \\t]*(?=\\n)');

String _tidied(String text) {
  final inline = text
      .replaceAllMapped(_quoted, (match) => match[2] ?? '')
      .replaceAllMapped(_link, (match) => '${match[1]} ${match[2]}')
      // The brackets were there for the path. A mark brings its own.
      .replaceAllMapped(
        _bracketed,
        (match) => _oneMark
            .allMatches(match[1] ?? match[2] ?? '')
            .map((mark) => mark[0])
            .join(' '),
      )
      .replaceAllMapped(_repeated, (match) => match[1] ?? '')
      .replaceAllMapped(_missingSpace, (match) => '${match[1]} ');

  final lines = inline.trimRight().split('\n');
  var listed = false;
  while (lines.isNotEmpty) {
    final last = lines.last;
    if (_onlyMarks.hasMatch(last)) {
      listed = true;
    } else if (last.trim().isNotEmpty &&
        !(listed && _listHeading.hasMatch(last))) {
      break;
    }
    lines.removeLast();
  }
  return lines
      .join('\n')
      .replaceAllMapped(_stranded, (match) => ' ${match[1]}')
      .trim();
}

List<AnswerSpan> _spansOf(String text) {
  final spans = <AnswerSpan>[];
  var end = 0;
  for (final match in _oneMark.allMatches(text)) {
    if (match.start > end) spans.add(WordsSpan(text.substring(end, match.start)));
    spans.add(MarkSpan(int.parse(match[1] ?? '')));
    end = match.end;
  }
  if (end < text.length) spans.add(WordsSpan(text.substring(end)));
  return spans;
}
