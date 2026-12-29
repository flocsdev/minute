import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/capture/ui/recording_screen.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/speaker_order.dart';
import 'package:minute/features/library/ui/archive_row.dart';
import 'package:minute/features/library/ui/minute_detail_screen.dart';
import 'package:minute/shared/widgets/utterance_strip.dart';

import '../../support/detail_screen.dart';
import '../../support/summaries.dart';

class _Capturing extends CaptureController {
  @override
  RecordUiState build() => const RecordCapturing(
    CaptureState(
      status: CaptureStatus.recording,
      recordingId: 1,
      elapsed: Duration(minutes: 1),
      heardAnything: true,
    ),
  );
}

void main() {
  test('first to speak is first, whatever their ids', () {
    expect(speakerOrder([41, 7, 41, null, 3, 7]), {41: 0, 7: 1, 3: 2});
    expect(speakerOrder([null, null]), isEmpty);
    expect(speakerOrder(const []), isEmpty);
  });

  testWidgets('a voice has one colour in the archive, in its recording and '
      'while it is recorded', (tester) async {
    const spoke = [41, null, 7, 41, 3];
    final segments = [
      for (final (i, speaker) in spoke.indexed)
        TranscriptSegment(
          id: i,
          recordingId: 1,
          idx: i,
          start: Duration(seconds: i * 10),
          end: Duration(seconds: i * 10 + 8),
          text: 'line $i',
          cleanedText: null,
          confidence: null,
          isGap: false,
          source: SegmentSource.offline,
          speakerId: speaker,
        ),
    ];
    final summary = summaryOf(id: 1, speakerCount: 2);

    Future<List<int?>> drawnOn(Widget screen) async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            ...detailOverrides,
            captureControllerProvider.overrideWith(_Capturing.new),
            segmentsProvider.overrideWith((ref, id) => Stream.value(segments)),
            utteranceBoundsProvider.overrideWith(
              (ref, id) => Stream.value([
                for (final s in segments)
                  UtteranceBounds(
                    start: s.start,
                    end: s.end,
                    speakerId: s.speakerId,
                  ),
              ]),
            ),
          ],
          child: MaterialApp(theme: MinuteTheme.light(), home: screen),
        ),
      );
      // Not `pumpAndSettle`: the live strip never settles.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final strip = tester.widget<UtteranceStrip>(
        find.byType(UtteranceStrip).first,
      );
      return [for (final utterance in strip.utterances) utterance.speaker];
    }

    const colours = [0, null, 1, 0, 2];
    expect(
      await drawnOn(Scaffold(body: ArchiveRow(summary: summary, onTap: () {}))),
      colours,
    );
    expect(
      await drawnOn(MinuteDetailScreen(recording: summary.recording)),
      colours,
    );
    expect(await drawnOn(const RecordingScreen()), colours);
  });
}
