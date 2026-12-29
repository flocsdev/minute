import 'package:minute/features/library/recording.dart';

/// A row of the archive with only what a test is about.
RecordingSummary summaryOf({
  required int id,
  String title = 'Kitchen renovation',
  bool titleIsAuto = false,
  DateTime? startedAt,
  Duration duration = const Duration(minutes: 9),
  RecordingLifecycle state = RecordingLifecycle.ready,
  SummaryShape? shape,
  String? importedFrom,
  int segmentCount = 8,
  int speakerCount = 0,
  bool audioRetained = false,
  String? gist,
}) => RecordingSummary(
  segmentCount: segmentCount,
  speakerCount: speakerCount,
  gist: gist,
  recording: Recording(
    id: id,
    uuid: 'summary-$id',
    title: title,
    titleIsAuto: titleIsAuto,
    startedAt: startedAt ?? DateTime(2026, 7, 21, 14, 5),
    endedAt: null,
    duration: duration,
    kind: RecordingKind.meeting,
    audioPath: audioRetained ? '/recordings/summary-$id' : null,
    audioRetained: audioRetained,
    asrModelId: 'm',
    effectiveSampleRate: 16000,
    state: state,
    errorMessage: null,
    importedFrom: importedFrom,
    summaryShape: shape,
  ),
);
