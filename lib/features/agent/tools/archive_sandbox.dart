/// Where the sandbox is anchored, and why it is not `/`.
///
/// `resolveSafe` rejects a path by checking that the normalized candidate still
/// sits under the root. Anchored at `/`, that check can never fail: `../secrets`
/// normalizes to `/secrets`, which is under `/` by definition, so the sandbox
/// would silently pass everything.
///
/// So the root is an internal sentinel the model never sees. Paths arrive
/// archive-relative, are resolved against the sentinel, and are handed back
/// archive-relative — which also normalizes `a/../b` to `/b` before the parser
/// ever sees it, so a legitimate `..` resolves instead of being rejected as a
/// malformed path.
library;

import 'path_sandbox.dart';

/// Never shown to the model, never parsed. Only `resolveSafe` sees it.
const String _sandboxRoot = '/archive';

/// The outcome of confining a model-supplied path to the archive.
sealed class SafePath {
  const SafePath();
}

/// The path is inside the archive. [path] is normalized and archive-relative,
/// always with a leading `/`.
final class SafePathOk extends SafePath {
  const SafePathOk(this.path);
  final String path;
}

/// The path escapes. [message] is shown to the model verbatim.
final class SafePathError extends SafePath {
  const SafePathError(this.message);
  final String message;
}

/// Confines [raw] to the archive namespace.
SafePath confineToArchive(String raw) {
  final relative = raw.startsWith('/') ? raw.substring(1) : raw;

  return switch (resolveSafe(relative, root: _sandboxRoot)) {
    SandboxError(:final message) => SafePathError(message),
    SandboxOk(:final path) => SafePathOk(_stripRoot(path)),
  };
}

/// `/archive/recordings/x.md` → `/recordings/x.md`, and `/archive` → `/`.
String _stripRoot(String resolved) {
  if (resolved == _sandboxRoot) return '/';
  final stripped = resolved.substring(_sandboxRoot.length);
  return stripped.isEmpty ? '/' : stripped;
}
