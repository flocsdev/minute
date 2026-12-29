/// The mock archive, used in every widget test and preview.
///
/// From `docs/design/00-system.md`. **Never "Item 1", never lorem ipsum.** It
/// includes on purpose: an uncomfortably long title, a non-ASCII name, a
/// single-word title, a failed recording, and a zero-segment voice note —
/// because those are the rows that break a layout, and a fixture that only
/// contains comfortable data tests nothing.
library;

import 'package:minute/features/library/recording.dart';

const List<String> mockSpeakers = [
  'Maya Okonkwo',
  'Devrim Şahin',
  'Amaranta Villalobos-戸田',
  'Me',
];

DateTime _at(int day, int hour, int minute) =>
    DateTime(2026, 7, day, hour, minute);

Recording _recording({
  required int id,
  required String title,
  required DateTime startedAt,
  required Duration duration,
  RecordingKind kind = RecordingKind.meeting,
  RecordingLifecycle state = RecordingLifecycle.ready,
  int effectiveSampleRate = 16000,
  String? errorMessage,
}) => Recording(
  id: id,
  uuid: 'mock-$id',
  title: title,
  startedAt: startedAt,
  endedAt: startedAt.add(duration),
  duration: duration,
  kind: kind,
  audioPath: null,
  audioRetained: false,
  asrModelId: 'sensevoice-small-int8-2025-09-09',
  effectiveSampleRate: effectiveSampleRate,
  state: state,
  errorMessage: errorMessage,
);

/// Two days of entries, deliberately awkward.
final List<RecordingSummary> mockMinutes = [
  RecordingSummary(
    segmentCount: 34,
    recording: _recording(
      id: 1,
      title: 'Platform sync',
      startedAt: _at(21, 14, 5),
      duration: const Duration(minutes: 42),
    ),
  ),
  RecordingSummary(
    segmentCount: 3,
    recording: _recording(
      id: 2,
      title: 'Walk — pricing idea',
      startedAt: _at(21, 12, 40),
      duration: const Duration(minutes: 6),
      kind: RecordingKind.voiceNote,
    ),
  ),
  // The row that breaks a layout: wraps to two lines and carries the longest
  // duration in the set.
  RecordingSummary(
    segmentCount: 121,
    recording: _recording(
      id: 3,
      title: 'Q3 audit readiness review with Finance, Legal, '
          'and the platform team',
      startedAt: _at(21, 9, 30),
      duration: const Duration(hours: 1, minutes: 51),
    ),
  ),
  // Non-ASCII, and a Bluetooth route that clamped to 48 kHz.
  RecordingSummary(
    segmentCount: 27,
    recording: _recording(
      id: 4,
      title: '1:1 with Amaranta Villalobos-戸田',
      startedAt: _at(20, 16, 0),
      duration: const Duration(minutes: 28),
      effectiveSampleRate: 48000,
    ),
  ),
  // Single word. No special case, left-aligned like everything else.
  RecordingSummary(
    segmentCount: 11,
    recording: _recording(
      id: 5,
      title: 'Tuesday',
      startedAt: _at(20, 11, 15),
      duration: const Duration(minutes: 14),
    ),
  ),
  // Failed, with a partial transcript kept. Never silently discarded.
  RecordingSummary(
    segmentCount: 4,
    recording: _recording(
      id: 6,
      title: 'Client call',
      startedAt: _at(20, 8, 45),
      duration: const Duration(minutes: 31),
      state: RecordingLifecycle.failed,
      errorMessage: 'The model file was incomplete.',
    ),
  ),
  // Still working. The row is present and tappable immediately.
  RecordingSummary(
    segmentCount: 7,
    recording: _recording(
      id: 7,
      title: 'Standup',
      startedAt: _at(20, 8, 0),
      duration: const Duration(minutes: 8),
      state: RecordingLifecycle.transcribing,
    ),
  ),
];

/// A transcript with the shapes that matter: an ordinary segment, an
/// uncomfortably long one, and an explicit gap.
final List<TranscriptSegment> mockTranscript = [
  const TranscriptSegment(
    id: 1,
    recordingId: 1,
    idx: 0,
    start: Duration(minutes: 4, seconds: 12),
    end: Duration(minutes: 4, seconds: 19),
    text: "The migration can't land before the audit closes.",
    cleanedText: null,
    confidence: null,
    isGap: false,
    source: SegmentSource.offline,
  ),
  const TranscriptSegment(
    id: 2,
    recordingId: 1,
    idx: 1,
    start: Duration(minutes: 4, seconds: 20),
    end: Duration(minutes: 4, seconds: 24),
    text: 'Then we cut scope.',
    cleanedText: null,
    confidence: null,
    isGap: false,
    source: SegmentSource.offline,
  ),
  // The hole. Never a silent splice.
  const TranscriptSegment(
    id: 3,
    recordingId: 1,
    idx: 2,
    start: Duration(minutes: 14, seconds: 22),
    end: Duration(minutes: 16, seconds: 26),
    text: '',
    cleanedText: null,
    confidence: null,
    isGap: true,
    source: SegmentSource.offline,
  ),
  const TranscriptSegment(
    id: 4,
    recordingId: 1,
    idx: 3,
    start: Duration(minutes: 16, seconds: 26),
    end: Duration(minutes: 16, seconds: 48),
    text: 'Sorry — I can confirm Thursday. The audit team has the read-path '
        'changes queued behind the schema migration, so if that slips we are '
        'looking at the following Tuesday at the earliest.',
    cleanedText: null,
    confidence: null,
    isGap: false,
    source: SegmentSource.offline,
  ),
];
