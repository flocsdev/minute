/// The tray's state matrix: every phase draws a word, a reading, and the
/// actions that are true for it — and nothing more.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/features/import/import_providers.dart';
import 'package:minute/features/import/import_queue.dart';
import 'package:minute/features/import/ui/import_tray.dart';

class _Fixed extends ImportController {
  _Fixed(this.jobs);
  final List<ImportJob> jobs;

  @override
  List<ImportJob> build() => jobs;
}

void main() {
  Future<void> pump(
    WidgetTester tester,
    List<ImportJob> jobs, {
    bool reduceMotion = false,
  }) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        importControllerProvider.overrideWith(() => _Fixed(jobs)),
      ],
      child: MaterialApp(
        theme: MinuteTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child ?? const SizedBox(),
        ),
        home: const Scaffold(body: ImportTray()),
      ),
    ),
  );

  testWidgets('an empty tray draws nothing', (tester) async {
    await pump(tester, const []);
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('a file arriving and leaving is shown at once under reduced '
      'motion', (tester) async {
    await pump(tester, const [], reduceMotion: true);
    final controller =
        ProviderScope.containerOf(
              tester.element(find.byType(ImportTray)),
            ).read(importControllerProvider.notifier)
            as _Fixed;
    double height() => tester.getSize(find.byType(ImportTray)).height;
    expect(height(), 0);

    controller.state = const [
      ImportJob(id: 'a', name: 'One.m4a', phase: ImportWaiting(null)),
    ];
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('One.m4a'), findsOneWidget);
    expect(height(), greaterThan(48));

    controller.state = const [];
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(height(), 0);
  });

  testWidgets('reading shows the file, a clock reading and Cancel', (
    tester,
  ) async {
    await pump(tester, const [
      ImportJob(
        id: 'a',
        name: 'Interview with Dana.m4a',
        phase: ImportReading(
          read: Duration(minutes: 25, seconds: 31),
          total: Duration(hours: 1, minutes: 2, seconds: 10),
        ),
      ),
    ]);

    expect(find.text('READING'), findsOneWidget);
    expect(find.text('Interview with Dana.m4a'), findsOneWidget);
    expect(find.text('25:31 of 1:02:10'), findsOneWidget);
    expect(find.text('41%'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(
      find.text('Open'),
      findsNothing,
      reason: 'there is no recording yet',
    );
  });

  testWidgets('transcribing offers Open and no Cancel', (tester) async {
    await pump(tester, const [
      ImportJob(
        id: 'a',
        name: 'Lecture.mp3',
        recordingId: 4,
        phase: ImportTranscribing(done: 12, total: 125),
      ),
    ]);
    expect(find.text('TRANSCRIBING'), findsOneWidget);
    expect(find.text('chunk 12 of 125'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
  });

  testWidgets('waiting says why, in words', (tester) async {
    await pump(tester, const [
      ImportJob(
        id: 'a',
        name: 'One.m4a',
        phase: ImportWaiting(ImportWaitReason.recording),
      ),
      ImportJob(
        id: 'b',
        name: 'Two.m4a',
        phase: ImportWaiting(ImportWaitReason.pausedForRecording),
        recordingId: 2,
      ),
    ]);
    expect(find.text('Waits for the recording to finish'), findsOneWidget);
    expect(find.text('PAUSED'), findsOneWidget);
    expect(
      find.text('Picks up again when the recording stops'),
      findsOneWidget,
    );
  });

  testWidgets('a failure states the reason and can be dismissed', (
    tester,
  ) async {
    await pump(tester, const [
      ImportJob(
        id: 'a',
        name: 'voice-note.opus',
        phase: ImportFailed("This phone can't read Opus audio."),
      ),
    ]);
    expect(find.text('IMPORT FAILED'), findsOneWidget);
    expect(find.text("This phone can't read Opus audio."), findsOneWidget);
    expect(find.text('Dismiss'), findsOneWidget);
  });

  testWidgets('a filed import says where it went', (tester) async {
    await pump(tester, [
      ImportJob(
        id: 'a',
        name: 'Standup.m4a',
        recordingId: 3,
        phase: ImportFiled(DateTime(2025, 9, 3)),
      ),
    ]);
    expect(find.text('FILED'), findsOneWidget);
    expect(find.text('Filed under Wednesday 3 September 2025'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Dismiss'), findsOneWidget);
  });

  testWidgets('three panels at most, and the rest counted', (tester) async {
    await pump(tester, [
      for (var i = 0; i < 7; i++)
        ImportJob(
          id: '$i',
          name: 'File $i.m4a',
          phase: const ImportWaiting(null),
        ),
    ]);
    expect(find.textContaining('File '), findsNWidgets(3));
    expect(find.text('and 4 more queued'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    expect(find.text('Queued behind 2 files'), findsOneWidget);
  });
}
