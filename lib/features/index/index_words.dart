/// The words the app has for what is in the index, and for why it waits.
library;

import '../library/recording.dart' show WikiKind;
import 'index_providers.dart' show IndexWait;
import 'index_service.dart' show EntryStep;

extension WikiKindWords on WikiKind {
  /// `person`
  String get noun => switch (this) {
    WikiKind.person => 'person',
    WikiKind.project => 'project',
    WikiKind.topic => 'topic',
    WikiKind.org => 'organisation',
  };

  /// `4 of 11 people`
  String get plural => switch (this) {
    WikiKind.person => 'people',
    WikiKind.project => 'projects',
    WikiKind.topic => 'topics',
    WikiKind.org => 'organisations',
  };
}

extension EntryStepWords on EntryStep {
  /// The words a summary's steps have, for the same steps.
  String state({required bool rewriting}) => switch (this) {
    EntryStep.waiting => 'WAITING FOR THE MODEL',
    EntryStep.loading => 'LOADING THE MODEL',
    EntryStep.writing => rewriting ? 'REWRITING' : 'WRITING',
  };
}

extension IndexWaitWords on IndexWait {
  /// `WAITING FOR THE RECORDING`
  String get state => switch (this) {
    IndexWait.recording => 'WAITING FOR THE RECORDING',
    IndexWait.transcription => 'WAITING FOR A TRANSCRIPT',
    IndexWait.importing => 'WAITING FOR AN IMPORT',
    IndexWait.summary => 'WAITING FOR A SUMMARY',
    IndexWait.reading => 'WAITING FOR THE UPDATE',
  };

  /// What ends the wait, as the end of a sentence that begins with what does
  /// the waiting.
  String get until => switch (this) {
    IndexWait.recording => 'when the recording stops',
    IndexWait.transcription => 'when the transcript is finished',
    IndexWait.importing => 'when the import is finished',
    IndexWait.summary => 'when the summary is finished',
    IndexWait.reading => 'when your recordings have been read',
  };
}
