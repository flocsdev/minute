import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/agent/tools/path_sandbox.dart';

/// The required-test list from `docs/eng/06-ported-logic.md` §8.
void main() {
  const root = '/archive';

  group('resolveSafe', () {
    test('empty path resolves to the root', () {
      expect(resolveSafe('', root: root), const SandboxOk(root));
    });

    test('"." resolves to the root', () {
      expect(resolveSafe('.', root: root), const SandboxOk(root));
    });

    test('an absolute path is rejected', () {
      expect(
        resolveSafe('/etc/passwd', root: root),
        const SandboxError("Path '/etc/passwd' is outside the archive."),
      );
    });

    test('an absolute path inside the root is still rejected', () {
      // Tools address the archive relatively; an absolute form is a mistake
      // even when it happens to point somewhere legal.
      expect(resolveSafe('/archive/notes', root: root), isA<SandboxError>());
    });

    test('"../secrets" is rejected', () {
      expect(
        resolveSafe('../secrets', root: root),
        const SandboxError("Path '../secrets' is outside the archive."),
      );
    });

    test('deep traversal is rejected', () {
      expect(
        resolveSafe('a/b/../../../../etc', root: root),
        isA<SandboxError>(),
      );
    });

    test('"a/../b" normalizes to root/b', () {
      expect(resolveSafe('a/../b', root: root), const SandboxOk('/archive/b'));
    });

    test('a sibling directory sharing the root prefix is rejected', () {
      // The trailing-slash normalization is what makes this fail. Without it,
      // '/archive-evil'.startsWith('/archive') is true and the escape lands.
      expect(
        resolveSafe('../archive-evil/x.md', root: root),
        const SandboxError(
          "Path '../archive-evil/x.md' is outside the archive.",
        ),
      );
    });

    test('a root that already ends in a slash behaves identically', () {
      expect(
        resolveSafe('../archive-evil', root: '/archive/'),
        isA<SandboxError>(),
      );
      expect(
        resolveSafe('notes/x.md', root: '/archive/'),
        const SandboxOk('/archive/notes/x.md'),
      );
    });

    test('a legitimate nested path is accepted', () {
      expect(
        resolveSafe('recordings/2026-07-21/platform-sync.md', root: root),
        const SandboxOk('/archive/recordings/2026-07-21/platform-sync.md'),
      );
    });

    test('"./x" is accepted and normalized', () {
      expect(resolveSafe('./x', root: root), const SandboxOk('/archive/x'));
    });

    test('traversal that returns to the root is accepted', () {
      expect(resolveSafe('a/..', root: root), const SandboxOk(root));
    });
  });

  group('resolveSafeForWrite', () {
    test('a plain markdown filename is accepted', () {
      expect(
        resolveSafeForWrite('platform-sync.md', root: root),
        const SandboxOk('/archive/platform-sync.md'),
      );
    });

    test('"../x.md" is rejected', () {
      expect(resolveSafeForWrite('../x.md', root: root), isA<SandboxError>());
    });

    test('a nested path is rejected even when it is legal to read', () {
      expect(
        resolveSafeForWrite('notes/x.md', root: root),
        isA<SandboxError>(),
      );
    });

    test('"x.txt" is rejected', () {
      expect(resolveSafeForWrite('x.txt', root: root), isA<SandboxError>());
    });

    test('".hidden.md" is rejected', () {
      expect(
        resolveSafeForWrite('.hidden.md', root: root),
        isA<SandboxError>(),
      );
    });

    test('"_manifest.json" is rejected', () {
      expect(
        resolveSafeForWrite('_manifest.json', root: root),
        isA<SandboxError>(),
      );
    });

    test('"_notes.md" is rejected — the underscore protects manifests', () {
      expect(resolveSafeForWrite('_notes.md', root: root), isA<SandboxError>());
    });
  });
}
