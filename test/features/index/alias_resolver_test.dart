import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart' show WikiKind;
import 'package:minute/features/index/alias_resolver.dart';
import 'package:minute/features/index/entity_extractor.dart';
import 'package:minute/features/index/name_matching.dart';

EntityCandidate candidate(
  String name, {
  WikiKind kind = WikiKind.person,
  int? speakerId,
}) => EntityCandidate(
  kind: kind,
  surfaceName: name,
  normalizedName: normalizeName(name),
  recordingId: 1,
  speakerId: speakerId,
);

ExistingEntry entry(
  int id,
  String name, {
  WikiKind kind = WikiKind.person,
  List<String> aliases = const [],
  int? speakerId,
  int mentions = 0,
}) => ExistingEntry(
  id: id,
  kind: kind,
  canonicalName: name,
  normalizedName: normalizeName(name),
  normalizedAliases: aliases.map(normalizeName).toList(),
  speakerId: speakerId,
  mentions: mentions,
);

void main() {
  const resolver = AliasResolver();

  test('an empty index always creates', () {
    expect(resolver.resolve(candidate('Maya Okonkwo'), []), isA<CreateEntry>());
  });

  group('rung 1 — an exact hit links without asking', () {
    test('on the canonical name', () {
      final result = resolver.resolve(candidate('Maya Okonkwo'), [
        entry(1, 'Maya Okonkwo'),
      ]);
      expect(result, isA<LinkToEntry>());
      expect((result as LinkToEntry).entryId, 1);
      expect(result.score, 1.0);
    });

    test('on an alias', () {
      final result = resolver.resolve(candidate('M.O.'), [
        entry(1, 'Maya Okonkwo', aliases: ['M.O.']),
      ]);
      expect((result as LinkToEntry).entryId, 1);
    });

    test('through diacritic folding', () {
      final result = resolver.resolve(candidate('Sahin'), [
        entry(1, 'Şahin'),
      ]);
      expect(result, isA<LinkToEntry>());
    });
  });

  group('rung 2 — a bound speaker is a fact, not a judgement', () {
    test('links and records the new surface form', () {
      final result = resolver.resolve(
        candidate('Maya', speakerId: 3),
        [entry(1, 'Maya Okonkwo', speakerId: 3)],
      );
      expect(result, isA<LinkToEntry>());
      expect((result as LinkToEntry).newAlias, 'Maya');
    });

    test('does not fire when two entries share the voice', () {
      // Two entries on one speakerId is itself a problem, but guessing between
      // them is not this file's way of solving it.
      final result = resolver.resolve(
        candidate('Someone Else', speakerId: 3),
        [entry(1, 'Maya Okonkwo', speakerId: 3), entry(2, 'M. Okonkwo', speakerId: 3)],
      );
      expect(result, isNot(isA<LinkToEntry>()));
    });
  });

  group('rungs 3 and 4 — containment', () {
    test('a given name links to the one full name containing it', () {
      final result = resolver.resolve(candidate('Maya'), [
        entry(1, 'Maya Okonkwo'),
      ]);
      expect(result, isA<LinkToEntry>());
      expect((result as LinkToEntry).newAlias, 'Maya');
    });

    test('two Mayas make it a question, not a guess', () {
      // The false-merge case risk 7 is about. Picking one silently is how a
      // running average gets poisoned.
      final result = resolver.resolve(candidate('Maya'), [
        entry(1, 'Maya Okonkwo', mentions: 2),
        entry(2, 'Maya Villalobos', mentions: 9),
      ]);
      expect(result, isA<CreateAndSuggestMerge>());
      final merge = result as CreateAndSuggestMerge;
      expect(merge.reason, 'ambiguous-given-name');
      // Against the better-established entry.
      expect(merge.targetEntryId, 2);
    });

    test('a longer name does not get absorbed by a shorter entry', () {
      final result = resolver.resolve(candidate('Maya Okonkwo'), [
        entry(1, 'Maya'),
      ]);
      expect(result, isNot(isA<LinkToEntry>()));
    });
  });

  group('rung 5 — initials ask, never link', () {
    test('M.O. against Maya Okonkwo', () {
      final result = resolver.resolve(candidate('M.O.'), [
        entry(1, 'Maya Okonkwo'),
      ]);
      expect(result, isA<CreateAndSuggestMerge>());
      final merge = result as CreateAndSuggestMerge;
      expect(merge.targetEntryId, 1);
      expect(merge.reason, 'initials');
    });

    test('a single-token entry has no initials worth matching', () {
      // Otherwise every one-letter candidate matches every entry.
      expect(
        resolver.resolve(candidate('M.'), [entry(1, 'Maya')]),
        isA<CreateEntry>(),
      );
    });
  });

  group('rungs 6 and 7 — string similarity', () {
    test('a one-character slip at equal shape links', () {
      final result = resolver.resolve(candidate('Okonkw'), [
        entry(1, 'Okonkwo'),
      ]);
      expect(result, isA<LinkToEntry>());
    });

    test('a near miss becomes a question', () {
      final result = resolver.resolve(candidate('Maia Okonkwo'), [
        entry(1, 'Maya Okonkwo'),
      ]);
      expect(result, isA<CreateAndSuggestMerge>());
      expect((result as CreateAndSuggestMerge).reason, 'similar-name');
    });

    test('an unrelated name creates', () {
      expect(
        resolver.resolve(candidate('Devrim Şahin'), [entry(1, 'Maya Okonkwo')]),
        isA<CreateEntry>(),
      );
    });
  });

  group('kind scoping', () {
    test('a project named Maya never touches the person', () {
      final result = resolver.resolve(
        candidate('Maya', kind: WikiKind.project),
        [entry(1, 'Maya Okonkwo')],
      );
      expect(result, isA<CreateEntry>());
    });
  });

  group('a rejected pair is never raised again', () {
    test('initials', () {
      final result = resolver.resolve(
        candidate('M.O.'),
        [entry(1, 'Maya Okonkwo')],
        rejectedAgainst: {normalizeName('Maya Okonkwo')},
      );
      expect(result, isA<CreateEntry>());
    });

    test('containment degrades to a plain create rather than linking', () {
      // Answering "Different" must not leave a path that links them anyway on
      // the next run — which is exactly what would happen if rejection were
      // only consulted for suggestions.
      final result = resolver.resolve(
        candidate('Maya'),
        [entry(1, 'Maya Okonkwo')],
        rejectedAgainst: {normalizeName('Maya Okonkwo')},
      );
      expect(result, isA<CreateEntry>());
    });

    test('similar-name', () {
      final result = resolver.resolve(
        candidate('Maia Okonkwo'),
        [entry(1, 'Maya Okonkwo')],
        rejectedAgainst: {normalizeName('Maya Okonkwo')},
      );
      expect(result, isA<CreateEntry>());
    });
  });

  test('a candidate that normalizes to nothing creates rather than matching', () {
    expect(
      resolver.resolve(candidate('---'), [entry(1, 'Maya Okonkwo')]),
      isA<CreateEntry>(),
    );
  });
}
