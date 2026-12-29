/// What a recording is summarized as.
///
/// Persisted by name — in `recordings.summary_shape` and under the
/// `summary.default_shape` preference — so a value may be added but never
/// renamed.
///
/// Only the names live here, because the store and the preferences both need
/// them. What each one asks the model for, and what it is called on screen, is
/// `features/cleanup/summary_shape.dart`.
library;

enum SummaryShape { general, meeting, interview, talk, voiceNote }
