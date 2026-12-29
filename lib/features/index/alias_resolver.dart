/// Deciding whether a name the transcript used is someone already in the index.
///
/// Pure and synchronous: it takes a candidate and the entries of the same kind,
/// and returns what should happen. It writes nothing — `IndexRepository` does
/// that — which is what makes every rung of the ladder below a one-line test.
///
/// The product rule this file exists to enforce is absolute: **an automatic
/// merge is a suggestion the user confirms, never a silent fact**
/// (`docs/design/00-system.md`). So the ladder has exactly two outcomes
/// that write on their own — an exact hit and an unambiguous containment — and
/// everything less certain becomes a question.
library;

import '../../core/db/database.dart' show WikiKind;
import 'entity_extractor.dart';
import 'name_matching.dart';

/// An entry as the resolver needs to see it.
class ExistingEntry {
  const ExistingEntry({
    required this.id,
    required this.kind,
    required this.canonicalName,
    required this.normalizedName,
    this.normalizedAliases = const [],
    this.speakerId,
    this.mentions = 0,
  });

  final int id;
  final WikiKind kind;
  final String canonicalName;
  final String normalizedName;
  final List<String> normalizedAliases;
  final int? speakerId;

  /// How many links this entry already has. Only used to pick which of two
  /// entries a merge should treat as the survivor.
  final int mentions;

  Iterable<String> get allNormalizedNames sync* {
    yield normalizedName;
    yield* normalizedAliases;
  }
}

sealed class Resolution {
  const Resolution();
}

/// The candidate is this entry. Write the link.
final class LinkToEntry extends Resolution {
  const LinkToEntry({
    required this.entryId,
    required this.score,
    this.newAlias,
  });

  final int entryId;
  final double score;

  /// A surface form worth remembering, when the candidate arrived under a name
  /// the entry does not yet answer to.
  final String? newAlias;
}

/// Nothing matched. This is a new subject.
final class CreateEntry extends Resolution {
  const CreateEntry();
}

/// Create the entry *and* ask whether it is really [targetEntryId].
///
/// Both halves matter. Holding the candidate back until the user answers would
/// make its mentions vanish from the archive in the meantime and make the
/// indexer's progress count a lie about work it did not do. Creating it and
/// asking leaves the archive complete and the question outstanding, which is
/// the honest state.
final class CreateAndSuggestMerge extends Resolution {
  const CreateAndSuggestMerge({
    required this.targetEntryId,
    required this.score,
    required this.reason,
  });

  final int targetEntryId;
  final double score;

  /// Which rung fired. Stored on the suggestion so a threshold change can be
  /// evaluated against questions already asked.
  final String reason;
}

class AliasResolver {
  const AliasResolver({this.autoThreshold = 0.97, this.suggestThreshold = 0.92});

  /// Above this, a same-token-count string difference links without asking.
  /// Tuned for the diacritic and one-character-recognizer-slip cases
  /// (`Şahin`/`Sahin`, `Okonkwo`/`Okonkw`) and nothing looser.
  final double autoThreshold;

  /// Above this, it becomes a question.
  final double suggestThreshold;

  /// [rejectedAgainst] holds the normalized names this candidate has already
  /// been declared *different* from. Passed in rather than looked up so this
  /// method stays pure — and so "never ask twice" is a rule with a test rather
  /// than a property of a query somewhere.
  Resolution resolve(
    EntityCandidate candidate,
    List<ExistingEntry> entries, {
    Set<String> rejectedAgainst = const {},
  }) {
    // Kind-scoped throughout. A project and a person may share a name — the
    // `(kind, slug)` unique index already says so — and merging across kinds
    // would be a category error, not a near miss.
    final sameKind = entries.where((e) => e.kind == candidate.kind).toList();
    if (sameKind.isEmpty) return const CreateEntry();

    final normalized = candidate.normalizedName;
    if (normalized.isEmpty) return const CreateEntry();
    final tokens = nameTokens(normalized).toSet();

    // 1 — an exact hit on a name the entry already answers to.
    for (final entry in sameKind) {
      if (entry.allNormalizedNames.contains(normalized)) {
        return LinkToEntry(entryId: entry.id, score: 1);
      }
    }

    // 2 — the candidate came from a speaker attribution and exactly one entry
    // is already bound to that voice. This is the only rung that is a fact
    // rather than a judgement: the binding was made by a person or by the
    // attributor, and either way it is not this file's to second-guess.
    if (candidate.speakerId case final speakerId?) {
      final bound = sameKind.where((e) => e.speakerId == speakerId).toList();
      if (bound.length == 1) {
        return LinkToEntry(
          entryId: bound.single.id,
          score: 1,
          newAlias: candidate.surfaceName,
        );
      }
    }

    // 3 and 4 — containment. "maya" inside "maya okonkwo" is the single most
    // common shape in a transcript, because people use first names.
    final containing = sameKind
        .where(
          (e) => e.allNormalizedNames.any((name) {
            final other = nameTokens(name).toSet();
            return tokens.length < other.length && other.containsAll(tokens);
          }),
        )
        .toList();

    if (containing.length == 1) {
      final entry = containing.single;
      if (!_rejected(entry, rejectedAgainst)) {
        return LinkToEntry(
          entryId: entry.id,
          score: 0.95,
          newAlias: candidate.surfaceName,
        );
      }
    } else if (containing.length > 1) {
      // Two Mayas. Guessing here is exactly the false merge risk 7 warns
      // about, so it becomes a question against the better-established one.
      final target = _mostEstablished(containing);
      if (!_rejected(target, rejectedAgainst)) {
        return CreateAndSuggestMerge(
          targetEntryId: target.id,
          score: 0.9,
          reason: 'ambiguous-given-name',
        );
      }
    }

    // 5 — initials. "M.O." normalizes to `m o`, whose tokens joined are `mo`,
    // which is `initialsOf('maya okonkwo')`. Never automatic: initials collide
    // constantly, and two people in one company sharing them is ordinary.
    final asInitials = tokens.join();
    for (final entry in sameKind) {
      if (nameTokens(entry.normalizedName).length < 2) continue;
      if (initialsOf(entry.normalizedName) != asInitials) continue;
      if (_rejected(entry, rejectedAgainst)) continue;
      return CreateAndSuggestMerge(
        targetEntryId: entry.id,
        score: 0.9,
        reason: 'initials',
      );
    }

    // 6 and 7 — string similarity, best match only.
    ExistingEntry? best;
    var bestScore = 0.0;
    var bestSameShape = false;
    for (final entry in sameKind) {
      for (final name in entry.allNormalizedNames) {
        final score = jaroWinkler(normalized, name);
        if (score <= bestScore) continue;
        bestScore = score;
        best = entry;
        bestSameShape =
            nameTokens(name).length == nameTokens(normalized).length;
      }
    }

    if (best == null || _rejected(best, rejectedAgainst)) {
      return const CreateEntry();
    }

    // The equal-token-count condition is what keeps this rung narrow. Without
    // it, "Maya" and "Maia Okonkwo" score high enough to link automatically,
    // and a two-name entry absorbing a one-name candidate is precisely the
    // ambiguity rung 4 exists to refuse.
    if (bestScore >= autoThreshold && bestSameShape) {
      return LinkToEntry(
        entryId: best.id,
        score: bestScore,
        newAlias: candidate.surfaceName,
      );
    }

    if (bestScore >= suggestThreshold) {
      return CreateAndSuggestMerge(
        targetEntryId: best.id,
        score: bestScore,
        reason: 'similar-name',
      );
    }

    return const CreateEntry();
  }

  bool _rejected(ExistingEntry entry, Set<String> rejectedAgainst) =>
      entry.allNormalizedNames.any(rejectedAgainst.contains);

  ExistingEntry _mostEstablished(List<ExistingEntry> entries) {
    var best = entries.first;
    for (final entry in entries.skip(1)) {
      if (entry.mentions > best.mentions) best = entry;
    }
    return best;
  }
}
