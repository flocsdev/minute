import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:minute/app/bootstrap.dart';
import 'package:minute/features/cleanup/cleanup_service.dart';
import 'package:minute/features/cleanup/summary_service.dart';
import 'package:minute/features/playback/playback_controller.dart';

/// What `MinuteDetailScreen` reads besides the transcript, with nothing in it:
/// for a test about whatever opens that screen, and not about the screen.
final List<Override> detailOverrides = [
  preferencesProvider.overrideWith((ref) => Stream.value(const Preferences({}))),
  summaryControllerProvider.overrideWith(_NoSummaries.new),
  cleanupControllerProvider.overrideWith(_NoCleanup.new),
  playbackControllerProvider.overrideWith2(_NoPlayback.new),
  llmReadinessProvider.overrideWithValue(LlmReadiness.unsupportedDevice),
  deferredTranscriberProvider.overrideWith((ref) async => null),
  recordingProvider.overrideWith((ref, id) => null),
  notesProvider.overrideWith((ref, id) => Stream.value(const [])),
  speakersInProvider.overrideWith((ref, id) => Stream.value(const [])),
];

class _NoSummaries extends SummaryController {
  @override
  Map<int, SummaryState> build() => const {};
}

class _NoCleanup extends CleanupController {
  @override
  Map<int, CleanupProgress> build() => const {};
}

class _NoPlayback extends PlaybackController {
  _NoPlayback(super.recordingId);

  @override
  PlaybackState build() => const PlaybackIdle();
}
