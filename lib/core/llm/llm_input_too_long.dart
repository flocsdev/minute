/// The one failure of a model, on this phone or online, that its caller can do
/// something about.
library;

import '../result.dart';

/// The input does not fit the window, even with no history before it.
///
/// An [AppFailure] like any other to whoever shows it, and a type of its own
/// for a caller that can send less and try again.
class LlmInputTooLong extends AppFailure {
  const LlmInputTooLong([
    String message = 'This is too long for the model to read in one go.',
  ]) : super(FailureKind.engineFailed, message);
}
