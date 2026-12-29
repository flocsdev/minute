/// Ask's history: threads of questions, kept on this phone so they can be read
/// again and continued.
///
/// Plain Dart over drift. The controller decides *when* a turn is kept; this
/// decides how, and owns the one thing about deletion that is not obvious —
/// undo is a re-insert of what was deleted, not a soft-delete flag. A delete
/// is committed the moment it is asked for, so a process killed while the
/// Undo bar is showing leaves the thread gone, which is what the user asked
/// for, rather than half-gone.
library;

import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/db/database.dart';
import '../../core/llm/online_provider.dart';
import '../library/gist.dart';
import 'cited_answer.dart';
import 'online_route.dart';

/// One step of the working an answer showed, as kept.
class AskStep {
  const AskStep({required this.summary, this.output, this.isError = false});

  factory AskStep.fromJson(Map<String, Object?> json) => AskStep(
    summary: json['summary'] as String? ?? '',
    output: json['output'] as String?,
    isError: json['isError'] as bool? ?? false,
  );

  final String summary;
  final String? output;
  final bool isError;

  Map<String, Object?> toJson() => {
    'summary': summary,
    if (output != null) 'output': output,
    if (isError) 'isError': true,
  };
}

/// A question and its answer, about to be kept.
class NewAskTurn {
  const NewAskTurn({
    required this.question,
    required this.answer,
    required this.provenance,
    required this.offDevice,
    this.notice,
    this.trail = const [],
  });

  final String question;
  final String answer;
  final String provenance;
  final bool offDevice;
  final String? notice;
  final List<AskStep> trail;
}

/// A kept turn, as the thread view shows it.
class SavedAskTurn {
  const SavedAskTurn({
    required this.id,
    required this.threadId,
    required this.position,
    required this.question,
    required this.answer,
    required this.provenance,
    required this.offDevice,
    required this.askedAt,
    this.notice,
    this.trail = const [],
  });

  factory SavedAskTurn.fromRow(AskTurnRow row) => SavedAskTurn(
    id: row.id,
    threadId: row.threadId,
    position: row.position,
    question: row.question,
    answer: row.answer,
    provenance: row.provenance,
    offDevice: row.offDevice,
    askedAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    notice: row.notice,
    trail: _decodeTrail(row.trailJson),
  );

  final int id;
  final int threadId;
  final int position;
  final String question;
  final String answer;
  final String provenance;
  final bool offDevice;
  final DateTime askedAt;
  final String? notice;
  final List<AskStep> trail;
}

/// A thread as the list shows it: enough to recognize it, nothing more.
class AskThreadSummary {
  const AskThreadSummary({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    required this.turnCount,
    required this.firstAnswer,
    this.onlineWriters = const {},
    this.lastNotice,
  });

  final int id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int turnCount;

  /// The head of the answer to the first question, which is what the thread is
  /// called: a later one answers something the title does not ask.
  final String firstAnswer;

  /// The providers that wrote an answer in the thread. Empty when all of it was
  /// written on this phone.
  final Set<OnlineProvider> onlineWriters;

  /// What was kept beside the newest answer, when it did not end by itself.
  final String? lastNotice;

  /// The first sentence of [firstAnswer], without the paths in it.
  String? get gist => gistOf(
    CitedAnswer.of(
      firstAnswer,
      // The cut may be through the middle of one.
      unfinished: firstAnswer.length >= _answerOpeningChars,
    ).words,
  );
}

/// How much of an answer the list reads. More than a sentence takes, because a
/// citation in it can be as long as the sentence.
const int _answerOpeningChars = 600;

/// An opened thread.
class AskThread {
  const AskThread({required this.id, required this.title, required this.turns});

  final int id;
  final String title;
  final List<SavedAskTurn> turns;
}

/// Everything a delete removed, held so Undo can put it back.
class AskThreadSnapshot {
  const AskThreadSnapshot({required this.thread, required this.turns});

  final AskThreadRow thread;
  final List<AskTurnRow> turns;

  String get title => thread.title;
}

/// What a thread is called before anyone renames it: its first question, on
/// one line, short enough for a two-line row.
String threadTitleFor(String question) {
  final line = _onOneLine(question);
  if (line.length <= _titleChars) return line;
  return '${line.substring(0, _titleChars).trimRight()}…';
}

/// Whether [title] is [question] in full. Not when the question was too long to
/// be one, and not once somebody has renamed the thread.
bool titleSays(String? title, String question) =>
    title == _onOneLine(question);

String _onOneLine(String question) =>
    question.replaceAll(RegExp(r'\s+'), ' ').trim();

const int _titleChars = 120;

/// A step's raw output is kept, but not without limit. The loop already tapers
/// what it shows the model; this bounds what a thread can cost on disk when a
/// tool returned a whole document.
const int _stepOutputChars = 4000;

abstract interface class AskThreadRepository {
  /// Newest activity first.
  Stream<List<AskThreadSummary>> watchThreads();

  Future<AskThread?> open(int threadId);

  /// Keeps [turn] at the end of [threadId], or in a new thread when that is
  /// null. Returns the kept turn, whose `threadId` is the thread it landed in.
  Future<SavedAskTurn> record(NewAskTurn turn, {int? threadId});

  Future<void> rename(int threadId, String title);

  /// Deletes the thread and its turns, returning what was removed — or null
  /// when there was no such thread.
  Future<AskThreadSnapshot?> delete(int threadId);

  /// Puts a deleted thread back exactly as it was, ids included.
  Future<void> restore(AskThreadSnapshot snapshot);

  /// Deletes every thread. Returns how many there were.
  Future<int> deleteAll();
}

class DriftAskThreadRepository implements AskThreadRepository {
  DriftAskThreadRepository(this._db, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _now;

  @override
  Stream<List<AskThreadSummary>> watchThreads() {
    // One query rather than a thread list plus N turn lookups: the list is a
    // stream, and N+1 re-run on every write is the cost that shows up as a
    // dropped frame when an answer is kept.
    return _db
        .customSelect(
          'SELECT t.id, t.title, t.created_at, t.updated_at, '
          '(SELECT COUNT(*) FROM ask_turns u WHERE u.thread_id = t.id) '
          'AS turn_count, '
          '(SELECT substr(u.answer, 1, $_answerOpeningChars) FROM ask_turns u '
          'WHERE u.thread_id = t.id ORDER BY u.position LIMIT 1) '
          'AS first_answer, '
          '(SELECT u.notice FROM ask_turns u '
          'WHERE u.thread_id = t.id ORDER BY u.position DESC LIMIT 1) '
          'AS last_notice, '
          '(SELECT json_group_array(DISTINCT u.provenance) FROM ask_turns u '
          'WHERE u.thread_id = t.id AND u.off_device = 1) '
          'AS online_provenances '
          'FROM ask_threads t ORDER BY t.updated_at DESC, t.id DESC',
          readsFrom: {_db.askThreads, _db.askTurns},
        )
        .watch()
        .map(
          (rows) => [
            for (final row in rows)
              AskThreadSummary(
                id: row.read<int>('id'),
                title: row.read<String>('title'),
                createdAt: DateTime.fromMillisecondsSinceEpoch(
                  row.read<int>('created_at'),
                ),
                updatedAt: DateTime.fromMillisecondsSinceEpoch(
                  row.read<int>('updated_at'),
                ),
                turnCount: row.read<int>('turn_count'),
                firstAnswer: row.readNullable<String>('first_answer') ?? '',
                onlineWriters: {
                  for (final provenance
                      in jsonDecode(row.read<String>('online_provenances'))
                          as List<Object?>)
                    onlineWriterOf('$provenance'),
                },
                lastNotice: row.readNullable<String>('last_notice'),
              ),
          ],
        );
  }

  @override
  Future<AskThread?> open(int threadId) async {
    final thread = await (_db.select(
      _db.askThreads,
    )..where((t) => t.id.equals(threadId))).getSingleOrNull();
    if (thread == null) return null;
    final turns =
        await (_db.select(_db.askTurns)
              ..where((u) => u.threadId.equals(threadId))
              ..orderBy([(u) => OrderingTerm.asc(u.position)]))
            .get();
    return AskThread(
      id: thread.id,
      title: thread.title,
      turns: [for (final row in turns) SavedAskTurn.fromRow(row)],
    );
  }

  @override
  Future<SavedAskTurn> record(NewAskTurn turn, {int? threadId}) {
    return _db.transaction(() async {
      final at = _now().millisecondsSinceEpoch;

      // A thread that was deleted while its answer was still being written
      // starts again rather than failing on the foreign key: the user asked a
      // question and got an answer, and losing the answer to a race is worse
      // than one more row in the list.
      final existing = threadId == null
          ? null
          : await (_db.select(
              _db.askThreads,
            )..where((t) => t.id.equals(threadId))).getSingleOrNull();

      final int id;
      if (existing == null) {
        id = await _db
            .into(_db.askThreads)
            .insert(
              AskThreadsCompanion.insert(
                title: threadTitleFor(turn.question),
                createdAt: at,
                updatedAt: at,
              ),
            );
      } else {
        id = existing.id;
        await (_db.update(_db.askThreads)..where((t) => t.id.equals(id))).write(
          AskThreadsCompanion(updatedAt: Value(at)),
        );
      }

      final last = _db.askTurns.position.max();
      final position =
          await (_db.selectOnly(_db.askTurns)
                ..addColumns([last])
                ..where(_db.askTurns.threadId.equals(id)))
              .map((row) => row.read(last))
              .getSingle();

      final row = await _db
          .into(_db.askTurns)
          .insertReturning(
            AskTurnsCompanion.insert(
              threadId: id,
              position: (position ?? -1) + 1,
              question: turn.question,
              answer: turn.answer,
              provenance: turn.provenance,
              offDevice: turn.offDevice,
              notice: Value(turn.notice),
              trailJson: _encodeTrail(turn.trail),
              createdAt: at,
            ),
          );
      return SavedAskTurn.fromRow(row);
    });
  }

  @override
  Future<void> rename(int threadId, String title) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    await (_db.update(_db.askThreads)..where((t) => t.id.equals(threadId)))
        .write(AskThreadsCompanion(title: Value(trimmed)));
  }

  @override
  Future<AskThreadSnapshot?> delete(int threadId) {
    return _db.transaction(() async {
      final thread = await (_db.select(
        _db.askThreads,
      )..where((t) => t.id.equals(threadId))).getSingleOrNull();
      if (thread == null) return null;
      final turns = await (_db.select(
        _db.askTurns,
      )..where((u) => u.threadId.equals(threadId))).get();
      // Turns go by the cascade; asserted in the tests rather than trusted.
      await (_db.delete(
        _db.askThreads,
      )..where((t) => t.id.equals(threadId))).go();
      return AskThreadSnapshot(thread: thread, turns: turns);
    });
  }

  @override
  Future<void> restore(AskThreadSnapshot snapshot) {
    return _db.transaction(() async {
      await _db
          .into(_db.askThreads)
          .insert(snapshot.thread, mode: InsertMode.insertOrReplace);
      await _db.batch((batch) {
        batch.insertAll(
          _db.askTurns,
          snapshot.turns,
          mode: InsertMode.insertOrReplace,
        );
      });
    });
  }

  @override
  Future<int> deleteAll() => _db.delete(_db.askThreads).go();
}

String _encodeTrail(List<AskStep> trail) => jsonEncode([
  for (final step in trail)
    AskStep(
      summary: step.summary,
      output: switch (step.output) {
        final output? when output.length > _stepOutputChars =>
          '${output.substring(0, _stepOutputChars)}\n…[not kept: '
              '${output.length - _stepOutputChars} more characters]',
        final output => output,
      },
      isError: step.isError,
    ).toJson(),
]);

List<AskStep> _decodeTrail(String json) {
  try {
    final decoded = jsonDecode(json);
    if (decoded is! List) return const [];
    return [
      for (final item in decoded)
        if (item is Map<String, Object?>) AskStep.fromJson(item),
    ];
  } on FormatException {
    // A trail that will not parse costs the working, not the answer.
    return const [];
  }
}
