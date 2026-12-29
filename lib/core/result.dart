/// The failure channel between layers.
///
/// Repositories and services return `Result<T>`; exceptions do not cross into
/// presentation (`docs/eng/02-architecture.md` §5). A sealed hierarchy rather
/// than freezed unions, per decision T2.
library;

/// Either a value or a typed failure.
sealed class Result<T> {
  const Result();

  /// The value, or null when this is an [Err].
  T? get valueOrNull => switch (this) {
    Ok<T>(:final value) => value,
    Err<T>() => null,
  };

  /// The failure, or null when this is an [Ok].
  AppFailure? get failureOrNull => switch (this) {
    Ok<T>() => null,
    Err<T>(:final failure) => failure,
  };

  bool get isOk => this is Ok<T>;
}

final class Ok<T> extends Result<T> {
  const Ok(this.value);

  final T value;

  @override
  String toString() => 'Ok($value)';
}

final class Err<T> extends Result<T> {
  const Err(this.failure);

  final AppFailure failure;

  @override
  String toString() => 'Err($failure)';
}

/// Failures are typed by what the user can do about them, not by where they
/// came from. Each maps to specific microcopy and a specific recovery action.
///
/// Phase 1 needs five of the eight in `docs/eng/02-architecture.md` §5; the
/// rest arrive with the features that can produce them.
enum FailureKind {
  /// The device does not have room to load the model.
  outOfMemory,

  /// The model file is not on disk.
  modelMissing,

  /// The model file is on disk but does not match its expected hash or size.
  modelCorrupt,

  /// The microphone permission was refused.
  permissionDenied,

  /// The input device went away mid-recording.
  audioRouteLost,

  /// The disk is full.
  storageFull,

  /// A download could not reach the network.
  networkUnavailable,

  /// The online model will take nothing before the user changes something: its
  /// key, its account, the model, or the address. Waiting does not help.
  needsSetup,

  /// The online model is there and takes no more for now. Waiting does help.
  serviceBusy,

  /// The ASR or LLM engine failed for a reason the user cannot act on.
  engineFailed,

  /// The model file is intact, and this build's engine does not know its
  /// format.
  ///
  /// Distinct from [engineFailed] because the user *can* act on it — a later
  /// build with a newer engine will load the same file — and distinct from
  /// [modelCorrupt] because the file must not be deleted. Weights on disk that
  /// a future release can use are not garbage.
  unsupportedModel,

  /// The thing being acted on is gone — deleted, or merged into something
  /// else while a screen was open. Distinct from a failure: nothing broke.
  notFound,

  /// The user stopped it. Not a failure to report — nothing went wrong.
  cancelled,

  /// A file could not be written or read. Separate from [storageFull], which
  /// the user can act on, because this one usually means a permission or a
  /// path the app does not control.
  io,
}

/// A failure with enough context to explain itself.
class AppFailure implements Exception {
  const AppFailure(this.kind, this.message, {this.cause});

  final FailureKind kind;

  /// User-facing. Written as a sentence, not a log line.
  final String message;

  /// The underlying error, kept for logging. Never shown to the user.
  final Object? cause;

  @override
  String toString() =>
      'AppFailure(${kind.name}: $message${cause == null ? '' : ' — $cause'})';
}
