import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/agent/tools/archive_sandbox.dart';

/// Why the sandbox is not anchored at `/`.
///
/// `resolveSafe` rejects a path by checking the normalized candidate still sits
/// under the root. Anchored at `/`, that check can never fail — `../secrets`
/// normalizes to `/secrets`, which is under `/` by definition. The first version
/// of `read_file` did exactly that and passed every escape attempt silently;
/// this file is what stops it coming back.
void main() {
  String? errorFor(String raw) => switch (confineToArchive(raw)) {
    SafePathError(:final message) => message,
    SafePathOk() => null,
  };

  String? pathFor(String raw) => switch (confineToArchive(raw)) {
    SafePathOk(:final path) => path,
    SafePathError() => null,
  };

  group('rejects an escape', () {
    test('a bare parent traversal', () {
      expect(errorFor('../secrets'), isNotNull);
      expect(errorFor('../secrets'), contains('outside the archive'));
    });

    test('a traversal that starts inside and climbs out', () {
      // The case that a `/`-anchored sandbox waves through.
      expect(errorFor('/recordings/../../etc/passwd'), isNotNull);
      expect(errorFor('recordings/../../../..'), isNotNull);
    });

    test('a deeply nested traversal', () {
      expect(errorFor('a/b/c/../../../../outside'), isNotNull);
    });
  });

  group('accepts what is inside', () {
    test('the root, in every spelling', () {
      for (final input in ['', '/', '.']) {
        expect(pathFor(input), '/', reason: '"$input"');
      }
    });

    test('a legitimate nested path, with or without a leading slash', () {
      expect(
        pathFor('/recordings/2026-07-21/platform-sync.md'),
        '/recordings/2026-07-21/platform-sync.md',
      );
      expect(
        pathFor('recordings/2026-07-21/platform-sync.md'),
        '/recordings/2026-07-21/platform-sync.md',
      );
    });

    test('an interior .. that stays inside is normalized, not rejected', () {
      // The second reason the sandbox runs before the parser: this resolves
      // rather than tripping the parser's "too deep" check.
      expect(
        pathFor('/recordings/2026-07-21/../2026-07-22/retro.md'),
        '/recordings/2026-07-22/retro.md',
      );
      expect(pathFor('/recordings/./2026-07-21'), '/recordings/2026-07-21');
    });

    test('a climb back to exactly the root is allowed', () {
      expect(pathFor('recordings/..'), '/');
    });
  });

  group('the trailing-slash case §8 insists on', () {
    test('a sibling directory sharing the root prefix cannot be reached', () {
      // §8: without the trailing-slash normalization, root `/archive` accepts
      // `/archive-evil` because the raw string starts with `/archive`. The
      // sentinel root is literally `/archive`, so this is that exact case.
      expect(errorFor('../archive-evil/secrets.md'), isNotNull);
    });
  });
}
