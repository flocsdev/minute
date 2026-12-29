/// Did the answer's prompt contain the gold?
///
/// Retrieval recall asks whether a gold location was *returned*. Ask does not
/// show the model what was returned: it shows what fits in
/// `contextBudgetChars`, a third of which goes to the most recent recordings,
/// and a passage cut off by the budget was never seen. Search by meaning
/// returns passages, each covering several utterances, so recall by id would
/// grade it more leniently than keyword search for the same prompt. Context
/// recall grades every arm on the one thing that matters — the rendered
/// `path:line` of the gold, present in the context the answer is written from
/// (`docs/eng/11-semantic-search-plan.md` §0.5).
library;

import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/archive_document.dart';
import 'package:minute/features/agent/archive_paths.dart';
import 'package:minute/features/agent/archive_repository.dart';

import 'corpus.dart';
import 'questions.dart';

/// Each gold location as the strings that would show it in a context.
///
/// A segment is one `path:line`. A note is any line of its own file, or any of
/// its body lines inside its recording's document — the context builder shows
/// a note hit either way. A wiki entry is any line of its file.
class GoldKeys {
  GoldKeys._(this._bySegment, this._byNote);

  final Map<int, String> _bySegment;
  final Map<int, List<String>> _byNote;

  static Future<GoldKeys> build(
    AppDatabase db,
    ArchiveRepository archive,
  ) async {
    final bySegment = <int, String>{};
    final byNote = <int, List<String>>{};

    final recordings = await db.select(db.recordings).get();
    for (final row in recordings) {
      final path = await archive.recordingPath(row.id);
      if (path == null) continue;
      final document = await archive.document(parseArchivePath(path));
      if (document == null) continue;

      final notes = await (db.select(
        db.notes,
      )..where((n) => n.recordingId.equals(row.id))).get();
      final bodyLines = {
        for (final note in notes)
          note.id: {
            for (final line in note.body.split('\n'))
              if (line.trim().isNotEmpty) line.trim(),
          },
      };

      for (final line in document.lines) {
        if (line.anchor case SegmentAnchor(:final segmentId)) {
          bySegment[segmentId] = '$path:${line.number}:';
        }
        for (final MapEntry(key: noteId, value: body) in bodyLines.entries) {
          if (body.contains(line.text.trim())) {
            (byNote[noteId] ??= []).add('$path:${line.number}:');
          }
        }
      }
      for (final note in notes) {
        final notePath = await archive.notePath(note.id);
        if (notePath != null) (byNote[note.id] ??= []).add('$notePath:');
      }
    }
    return GoldKeys._(bySegment, byNote);
  }

  /// Whether [gold] is visible in [context].
  bool found(GoldRef gold, SeededCorpus seeded, String context) {
    final (:kind, :id) = gold.resolve(seeded);
    return switch (kind) {
      GoldKind.segment => context.contains(_bySegment[id] ?? '\u0000'),
      GoldKind.note => (_byNote[id] ?? const []).any(context.contains),
      GoldKind.wiki =>
        gold is GoldWiki && context.contains('/${archiveFileName(gold.slug)}:'),
    };
  }
}

/// One question's context, scored.
class ContextScore {
  const ContextScore(this.question, this.found, this.total);

  final EvalQuestion question;
  final int found;
  final int total;

  bool get hit => found > 0;
  double get recall => total == 0 ? 1 : found / total;
}

ContextScore scoreContext(
  EvalQuestion question,
  String context,
  GoldKeys keys,
  SeededCorpus seeded,
) {
  var found = 0;
  for (final gold in question.gold) {
    if (keys.found(gold, seeded, context)) found++;
  }
  return ContextScore(question, found, question.gold.length);
}

/// A row of the results table.
class ArmSummary {
  ArmSummary(this.label, this.scores);

  final String label;
  final List<ContextScore> scores;

  int get n => scores.length;
  int get hits => scores.where((s) => s.hit).length;
  double get meanRecall => scores.isEmpty
      ? 0
      : scores.map((s) => s.recall).reduce((a, b) => a + b) / scores.length;

  Set<String> get hitIds => {
    for (final s in scores)
      if (s.hit) s.question.id,
  };

  @override
  String toString() =>
      '${label.padRight(34)} hit ${'$hits/$n'.padLeft(5)}   '
      'recall ${(meanRecall * 100).toStringAsFixed(1).padLeft(5)}%';
}

/// Which kind of question a row reports on.
enum EvalGroup {
  lexical,
  paraphrase,
  multiHop,
  crossLingual,
  sameLanguage;

  static EvalGroup? of(EvalQuestion question) {
    if (question.id.startsWith('X')) return crossLingual;
    if (question.id.startsWith('S')) return sameLanguage;
    return switch (question.stratum) {
      Stratum.lexical => lexical,
      Stratum.paraphrase => paraphrase,
      Stratum.multiHop => multiHop,
      // Aggregation is answered by listing, not by retrieving a passage, and
      // the unanswerable stratum has no gold to put in a context.
      Stratum.aggregation || Stratum.unanswerable => null,
    };
  }
}
