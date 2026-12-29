import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/features/agent/archive_paths.dart';

void main() {
  group('slugify', () {
    test('lowercases and joins on a single separator', () {
      expect(slugify('Platform Sync'), 'platform-sync');
    });

    test('collapses runs of non-alphanumerics', () {
      expect(slugify('Q3 audit // readiness  review'), 'q3-audit-readiness-review');
    });

    test('trims leading and trailing separators', () {
      expect(slugify('  ...Platform sync!!! '), 'platform-sync');
    });

    test('falls back to untitled when nothing survives', () {
      // A voice note titled with only punctuation is not hypothetical — the
      // title can come from the first words of a transcript.
      expect(slugify(''), 'untitled');
      expect(slugify('---'), 'untitled');
      expect(slugify('!!! ??? ...'), 'untitled');
    });

    test('caps at 60 characters without leaving a dangling separator', () {
      final slug = slugify('a' * 58 + ' bcdefgh');
      expect(slug.length, lessThanOrEqualTo(60));
      expect(slug, isNot(endsWith('-')));

      // The cut landing exactly on a separator is the case that would produce
      // `...something-` and then a path ending in `-.md`.
      final onBoundary = slugify('${'b' * 60} tail');
      expect(onBoundary, isNot(endsWith('-')));
      expect(onBoundary.length, 60);
    });

    test('non-ASCII becomes a separator rather than a transliteration', () {
      // Deliberate: the slug is an address, and a silent transliteration would
      // make two distinct people share one. Search handles names properly —
      // `remove_diacritics 2` in search.drift is where that belongs.
      expect(slugify('Şahin Yılmaz'), 'ahin-y-lmaz');
      expect(slugify('日本語'), 'untitled');
    });

    test('digits survive', () {
      expect(slugify('Q3 2026 review'), 'q3-2026-review');
    });
  });

  group('archiveFileName', () {
    test('is plain when the slug is unique', () {
      expect(archiveFileName('platform-sync'), 'platform-sync.md');
    });

    test('carries the row id when it is not', () {
      expect(
        archiveFileName('platform-sync', disambiguateWith: 42),
        'platform-sync-42.md',
      );
    });
  });

  group('dayDirectory', () {
    test('is zero-padded ISO', () {
      expect(dayDirectory(DateTime(2026, 7, 21)), '2026-07-21');
      expect(dayDirectory(DateTime(2026, 12, 3)), '2026-12-03');
    });
  });

  group('parseArchivePath', () {
    test('the root, in every spelling of it', () {
      for (final input in ['', '/', '.', '   ']) {
        expect(
          parseArchivePath(input).kind,
          ArchiveKind.root,
          reason: '"$input" should reach the root',
        );
      }
    });

    test('a leading slash is optional and a trailing one is ignored', () {
      expect(parseArchivePath('/recordings/').kind, ArchiveKind.recordings);
      expect(parseArchivePath('recordings').kind, ArchiveKind.recordings);
    });

    test('a recording, plain form', () {
      final path = parseArchivePath(
        '/recordings/2026-07-21/platform-sync.md',
      );
      expect(path.kind, ArchiveKind.recording);
      expect(path.day, '2026-07-21');
      expect(path.slug, 'platform-sync');
      expect(path.id, isNull);
    });

    test('a recording, disambiguated form', () {
      final path = parseArchivePath(
        '/recordings/2026-07-21/platform-sync-42.md',
      );
      expect(path.slug, 'platform-sync');
      expect(path.id, 42);
    });

    test('a slug ending in a number reads as an id, and that is on purpose', () {
      // `q3-review-3.md` is genuinely ambiguous: it could be entry `q3-review`
      // disambiguated by id 3, or an entry slugged `q3-review-3`. Parsing
      // cannot decide without the database, so it reports the id reading and
      // the repository falls back to a slug match when no such row exists.
      final path = parseArchivePath('/notes/q3-review-3.md');
      expect(path.slug, 'q3-review');
      expect(path.id, 3);
    });

    test('the day directory', () {
      final path = parseArchivePath('/recordings/2026-07-21');
      expect(path.kind, ArchiveKind.recordingDay);
      expect(path.day, '2026-07-21');
      expect(path.isDirectory, isTrue);
    });

    test('notes are flat', () {
      final path = parseArchivePath('/notes/platform-sync-summary.md');
      expect(path.kind, ArchiveKind.note);
      expect(path.slug, 'platform-sync-summary');
    });

    test('wiki sections map to kinds', () {
      expect(
        parseArchivePath('/wiki/people/maya-okonkwo.md').wikiKind,
        WikiKind.person,
      );
      expect(
        parseArchivePath('/wiki/projects/migration.md').wikiKind,
        WikiKind.project,
      );
      expect(parseArchivePath('/wiki/topics').kind, ArchiveKind.wikiKind);
      expect(parseArchivePath('/wiki/orgs').wikiKind, WikiKind.org);
    });

    test('every WikiKind has a directory and round-trips', () {
      for (final kind in WikiKind.values) {
        final directory = wikiDirectoryFor(kind);
        expect(
          wikiKindForDirectory(directory),
          kind,
          reason: '$directory should resolve back to $kind',
        );
      }
    });
  });

  group('parseArchivePath rejections say what to do instead', () {
    void expectRejection(String input, Matcher messageMatcher) {
      expect(
        () => parseArchivePath(input),
        throwsA(
          isA<PathParseError>().having((e) => e.message, 'message', messageMatcher),
        ),
        reason: '"$input" should be rejected',
      );
    }

    test('an unknown top-level directory names the real ones', () {
      // The model can only recover from a failure it can read. Naming the three
      // directories turns a dead end into a next call.
      expectRejection('/secrets/keys.md', allOf(contains('/recordings'), contains('/notes'), contains('/wiki')));
    });

    test('a malformed date says what the format is', () {
      expectRejection(
        '/recordings/July-21/platform-sync.md',
        allOf(contains('YYYY-MM-DD'), contains('list /recordings')),
      );
    });

    test('a missing .md extension is named as such', () {
      expectRejection('/notes/platform-sync', contains('.md'));
    });

    test('too deep is rejected with the correct shape', () {
      expectRejection(
        '/recordings/2026-07-21/nested/deep.md',
        contains('/recordings/YYYY-MM-DD/<name>.md'),
      );
      expectRejection('/notes/nested/deep.md', contains('flat'));
      expectRejection('/wiki/people/nested/deep.md', contains('<section>'));
    });

    test('an unknown wiki section lists the real ones', () {
      expectRejection(
        '/wiki/persons/maya.md',
        allOf(contains('people'), contains('projects'), contains('topics'), contains('orgs')),
      );
    });

    test('an empty file name is rejected', () {
      expectRejection('/notes/.md', contains('no file name'));
    });
  });

  group('round-trip', () {
    test('a formatted path parses back to the same addressing pair', () {
      // The invariant list_dir and grep depend on: whatever they print, the
      // model can hand straight back to read_file.
      const slug = 'q3-audit-readiness-review';
      final day = dayDirectory(DateTime(2026, 7, 21));

      for (final id in [null, 7]) {
        final formatted =
            '/$recordingsDir/$day/${archiveFileName(slug, disambiguateWith: id)}';
        final parsed = parseArchivePath(formatted);
        expect(parsed.slug, slug);
        expect(parsed.id, id);
        expect(parsed.day, day);
        expect(parsed.toString(), formatted);
      }
    });

    test('toString never emits a double slash or a bare relative path', () {
      for (final input in [
        '/recordings',
        'recordings/2026-07-21/',
        '/wiki/people/maya-okonkwo.md',
      ]) {
        expect(parseArchivePath(input).toString(), startsWith('/'));
        expect(parseArchivePath(input).toString(), isNot(contains('//')));
      }
    });
  });
}
