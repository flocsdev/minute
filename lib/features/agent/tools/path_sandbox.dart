/// Confines every agent tool to the virtual archive namespace.
///
/// Ported from `GhostPepper/QA/PathSandbox.swift` and specified in
/// `docs/eng/06-ported-logic.md` §8.
///
/// The paths these tools operate on are virtual — `/recordings/…`, `/notes/…`,
/// `/wiki/…` are synthesized from the database, not read from disk
/// (`docs/eng/05-data-layer.md` §4). Symlink resolution is therefore dropped,
/// which removes the entire symlink-escape class of bug: there is no
/// filesystem behind these paths to escape into.
library;

import 'package:path/path.dart' as p;

/// The outcome of a sandbox check.
sealed class SandboxResult {
  const SandboxResult();
}

/// The path is inside the archive. [path] is normalized and rooted.
final class SandboxOk extends SandboxResult {
  const SandboxOk(this.path);

  final String path;

  @override
  bool operator ==(Object other) => other is SandboxOk && other.path == path;

  @override
  int get hashCode => path.hashCode;

  @override
  String toString() => 'SandboxOk($path)';
}

/// The path escapes the archive. [message] is shown to the model verbatim.
final class SandboxError extends SandboxResult {
  const SandboxError(this.message);

  final String message;

  @override
  bool operator ==(Object other) =>
      other is SandboxError && other.message == message;

  @override
  int get hashCode => message.hashCode;

  @override
  String toString() => 'SandboxError($message)';
}

/// Resolves [relative] against [root], rejecting anything that escapes.
SandboxResult resolveSafe(String relative, {required String root}) {
  if (relative.isEmpty || relative == '.') return SandboxOk(root);
  if (relative.startsWith('/')) {
    return SandboxError("Path '$relative' is outside the archive.");
  }

  final candidate = p.normalize(p.join(root, relative)); // collapses ../
  final normRoot = p.normalize(root);

  // The trailing slash is the whole point: without it, root '/archive' accepts
  // '/archive-evil' because the raw string starts with '/archive'.
  final rootPrefix = normRoot.endsWith('/') ? normRoot : '$normRoot/';

  if (candidate == normRoot || candidate.startsWith(rootPrefix)) {
    return SandboxOk(candidate);
  }
  return SandboxError("Path '$relative' is outside the archive.");
}

/// Resolves a `write_file` target, which is more restricted than a read.
///
/// Three further rules, all of them real: the filename may contain no `/`, it
/// must end in `.md`, and it must not begin with `.` or `_` — which is what
/// protects internal manifest files from being overwritten by the model.
SandboxResult resolveSafeForWrite(String relative, {required String root}) {
  if (relative.contains('/')) {
    return SandboxError(
      "Path '$relative' must be a plain file name with no directories.",
    );
  }
  if (!relative.endsWith('.md')) {
    return SandboxError("Path '$relative' must end in .md");
  }
  if (relative.startsWith('.') || relative.startsWith('_')) {
    return SandboxError("Path '$relative' may not start with '.' or '_'.");
  }
  return resolveSafe(relative, root: root);
}
