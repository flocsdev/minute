import 'package:drift/drift.dart';

/// A term the recognizer keeps getting wrong, and what it should have been.
///
/// The rule pass replaces them in every segment, and the model cleanup prompt
/// lists them after its instructions (`docs/eng/06-ported-logic.md` §9). Both
/// read the table once per recording.
///
/// [wrong] is stored lowercased and trimmed so `unique(wrong)` actually
/// deduplicates; [right] keeps its intended casing, because reproducing that
/// casing is the whole point.
@DataClassName('CorrectionRow')
class Corrections extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// What the recognizer produced, normalized. Empty means "no misheard form" —
  /// a preferred spelling to preserve rather than a replacement to make.
  TextColumn get wrong => text().unique()();

  /// What it should say, casing included.
  TextColumn get right => text()();

  /// How often this hint has been applied. Sorted on, so the prefix stays
  /// bounded when the list grows past what a 4096-token context can afford.
  IntColumn get hitCount => integer().withDefault(const Constant(0))();

  IntColumn get createdAt => integer()();
}
