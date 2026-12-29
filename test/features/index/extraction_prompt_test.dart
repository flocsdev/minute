import 'dart:convert';

import 'package:flutter_edge_ai/flutter_edge_ai.dart' show ResponseFormat;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart' show WikiKind;
import 'package:minute/features/index/extraction_prompt.dart';

ExtractionSegment segment(
  int idx,
  String text, {
  int? speakerId,
  String? speakerName,
}) => ExtractionSegment(
  id: idx + 1,
  idx: idx,
  startMs: idx * 2000,
  text: text,
  speakerId: speakerId,
  speakerName: speakerName,
);

void main() {
  group('the instructions', () {
    for (final (name, instructions) in [
      ('JSON', entityJsonInstructions),
      ('lines', entityLineInstructions),
    ]) {
      test('$name: carry nothing recording-specific', () {
        // One session serves a whole indexing run, so anything about one
        // recording in here would be said about all of them. The date and
        // title live in renderChunk.
        expect(instructions, isNot(contains('{')));
        expect(instructions, isNot(contains(r'$')));
        expect(instructions, isNot(matches(RegExp(r'\d{4}-\d{2}-\d{2}'))));
      });

      test('$name: name all four kinds', () {
        for (final kind in WikiKind.values) {
          expect(instructions, contains(kind.name));
        }
      });
    }
  });

  test('the schema stays inside the dialect the engine accepts', () {
    // `ResponseFormat.jsonSchema` throws on a keyword it cannot enforce, and
    // on a phone that would read as "no constrained decoding here".
    expect(() => ResponseFormat.jsonSchema(entitySchema), returnsNormally);
  });

  group('chunkTranscript', () {
    test('keeps a short transcript in one chunk', () {
      final chunks = chunkTranscript([
        segment(0, 'The audit closes Thursday.'),
        segment(1, 'Maya owns the sign-off.'),
      ]);
      expect(chunks, hasLength(1));
      expect(chunks.single.segments, hasLength(2));
    });

    test('splits on the character budget and never mid-segment', () {
      final long = List.generate(10, (i) => segment(i, 'x' * 100));
      final chunks = chunkTranscript(long, maxChars: 250, overlapSegments: 0);

      expect(chunks.length, greaterThan(1));
      // Every segment lands whole in some chunk — a chunker that split inside
      // an utterance would sever names from the clause explaining them.
      final seen = chunks.expand((c) => c.segments).map((s) => s.id).toSet();
      expect(seen, hasLength(10));
    });

    test('repeats the tail of a window at the head of the next', () {
      final long = List.generate(10, (i) => segment(i, 'x' * 100));
      final chunks = chunkTranscript(long, maxChars: 250, overlapSegments: 2);

      expect(chunks.length, greaterThan(1));
      final firstTail = chunks[0].segments.map((s) => s.id).toList();
      final secondHead = chunks[1].segments.map((s) => s.id).toList();
      expect(secondHead.take(2), firstTail.skip(firstTail.length - 2));
    });

    test('a single segment over the budget gets its own chunk, not the bin', () {
      // Dropping it would lose whatever was said, permanently and silently.
      final chunks = chunkTranscript([
        segment(0, 'short'),
        segment(1, 'y' * 5000),
      ], maxChars: 100);

      final all = chunks.expand((c) => c.segments).map((s) => s.id).toSet();
      expect(all, containsAll([1, 2]));
    });

    test('drops blank segments and returns nothing for an empty transcript', () {
      expect(chunkTranscript([segment(0, '   ')]), isEmpty);
      expect(chunkTranscript([]), isEmpty);
    });

    test('prefixes a speaker name when there is one', () {
      final chunks = chunkTranscript([
        segment(0, 'I will confirm.', speakerId: 1, speakerName: 'Maya'),
      ]);
      expect(chunks.single.body, 'Maya: I will confirm.');
    });
  });

  group('parseEntities', () {
    test('parses the three tab-separated fields', () {
      final lines = parseEntities(
        'person\tMaya Okonkwo\tOwns the sign-off.\n'
        'project\tPlatform migration\tBlocked on the audit.\n',
      );
      expect(lines, hasLength(2));
      expect(lines.first.kind, WikiKind.person);
      expect(lines.first.name, 'Maya Okonkwo');
      expect(lines.first.fact, 'Owns the sign-off.');
      expect(lines.last.kind, WikiKind.project);
    });

    test('keeps complete lines when the last one is truncated', () {
      // Running out of tokens is ordinary for a small model on a long excerpt,
      // and it must cost one entity rather than all of them.
      final lines = parseEntities(
        'person\tMaya Okonkwo\tOwns the sign-off.\n'
        'project\tPlatform migr',
      );
      expect(lines, hasLength(1));
      expect(lines.single.name, 'Maya Okonkwo');
    });

    test('rejects an unknown kind', () {
      expect(parseEntities('people\tMaya\tSomething.\n'), isEmpty);
      expect(parseEntities('PERSON:\tMaya\tSomething.\n'), isEmpty);
    });

    test('rejects pronouns and one-off nouns', () {
      expect(parseEntities('person\twe\tShipped it.\n'), isEmpty);
      expect(parseEntities('topic\tthe team\tIs busy.\n'), isEmpty);
    });

    test('rejects a name too short to be one', () {
      expect(parseEntities('person\tM\tSaid something.\n'), isEmpty);
    });

    test('accepts a line with an empty fact', () {
      // A real name with nothing said about it beats an invented clause.
      final lines = parseEntities('person\tMaya Okonkwo\t\n');
      expect(lines, hasLength(1));
      expect(lines.single.fact, isEmpty);
    });

    test('rejoins extra tabs into the fact rather than dropping the line', () {
      final lines = parseEntities('topic\tAudit\tcloses\tThursday\n');
      expect(lines.single.fact, 'closes Thursday');
    });

    test('caps at maxEntities', () {
      final many = List.generate(
        20,
        (i) => 'person\tName$i\tA fact.',
      ).join('\n');
      expect(parseEntities(many, maxEntities: 8), hasLength(8));
    });

    test('strips a think block', () {
      final lines = parseEntities(
        '<think>Let me consider who matters here.</think>\n'
        'person\tMaya Okonkwo\tOwns the sign-off.\n',
      );
      expect(lines, hasLength(1));
      expect(lines.single.name, 'Maya Okonkwo');
    });

    test('yields nothing rather than throwing on junk', () {
      expect(parseEntities(''), isEmpty);
      expect(parseEntities('I could not find any subjects.'), isEmpty);
    });
  });

  group('parseEntities on JSON', () {
    String entity(String kind, String name, [String fact = 'A fact.']) =>
        jsonEncode({'kind': kind, 'name': name, 'fact': fact});

    test('reads an array of subjects', () {
      final found = parseEntities(
        '[${entity('person', 'Maya Okonkwo')}, ${entity('org', 'Aldergate')}]',
      );
      expect(found.map((e) => e.name), ['Maya Okonkwo', 'Aldergate']);
      expect(found.last.kind, WikiKind.org);
      expect(found.last.fact, 'A fact.');
    });

    test('keeps what came before the cut when the reply is truncated', () {
      final found = parseEntities(
        '[${entity('person', 'Maya')},{"kind":"project","name":"Platf',
      );
      expect(found.map((e) => e.name), ['Maya']);
    });

    test('is not confused by braces and quotes inside a fact', () {
      final found = parseEntities(
        '[${entity('topic', 'Audit', 'She said "use {braces}" twice.')}]',
      );
      expect(found.single.fact, 'She said "use {braces}" twice.');
    });

    test('applies the same rules as lines', () {
      final found = parseEntities(
        '[${entity('people', 'Maya')},${entity('person', 'we')},'
        '${entity('person', 'M')},{"kind":1,"name":"Maya"},{"name":"Maya"}]',
      );
      expect(found, isEmpty);
    });

    test('an empty array is no subjects', () {
      expect(parseEntities('[]'), isEmpty);
    });
  });

  group('renderChunk', () {
    test('dates the excerpt so the model can place it', () {
      final rendered = renderChunk(
        title: 'Platform sync',
        startedAt: DateTime(2026, 3, 7),
        body: 'The audit closes Thursday.',
      );
      expect(rendered, startsWith('# Platform sync · 2026-03-07'));
      expect(rendered, contains('The audit closes Thursday.'));
    });
  });
}
