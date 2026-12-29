/// Every screen, rendered to `build/screens/<theme>/<name>.png`.
///
///     flutter test test/screens
///
/// A way to look at the app without a phone. It asserts only that each screen
/// lays out with no exception and no overflow; judging it is the reader's job.
///
/// Everyone and everything named here is invented.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show TextField;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope, Ref;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart' show LocalAuthExceptionCode;
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/shell.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/core/result.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/agent/agent_loop.dart' show serverWriter;
import 'package:minute/features/agent/ask_threads.dart';
import 'package:minute/features/agent/ui/ask_controller.dart';
import 'package:minute/features/app_lock/app_lock_controller.dart';
import 'package:minute/features/app_lock/device_authenticator.dart';
import 'package:minute/features/app_lock/ui/app_lock_gate.dart';
import 'package:minute/features/app_lock/ui/app_lock_screen.dart';
import 'package:minute/features/app_lock/ui/not_locked_notice.dart';
import 'package:minute/features/backup/backup_service.dart';
import 'package:minute/features/backup/ui/backup_screen.dart';
import 'package:minute/features/backup/ui/restore_screens.dart';
import 'package:minute/features/calendar/calendar_names_controller.dart';
import 'package:minute/features/calendar/calendar_port.dart';
import 'package:minute/features/capture/audio/audio_source.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/capture/ui/recording_screen.dart';
import 'package:minute/features/cleanup/summary_service.dart';
import 'package:minute/features/import/import_providers.dart';
import 'package:minute/features/index/entry_prose.dart';
import 'package:minute/features/index/index_repository.dart';
import 'package:minute/features/index/index_service.dart';
import 'package:minute/features/index/ui/index_entry_screen.dart';
import 'package:minute/features/index/ui/index_screen.dart';
import 'package:minute/features/library/archive_search.dart';
import 'package:minute/features/library/gist.dart';
import 'package:minute/features/library/minute_status.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/library/search_excerpt.dart';
import 'package:minute/features/library/ui/minute_detail_screen.dart';
import 'package:minute/features/library/ui/redetect_sheet.dart';
import 'package:minute/features/onboarding/ui/onboarding_screen.dart';
import 'package:minute/features/playback/playback_controller.dart';
import 'package:minute/features/settings/licences.dart';
import 'package:minute/features/settings/model_bundle.dart';
import 'package:minute/features/settings/online_controller.dart';
import 'package:minute/features/settings/settings_controller.dart';
import 'package:minute/features/settings/ui/ask_backend_row.dart';
import 'package:minute/features/settings/ui/calendar_names_row.dart';
import 'package:minute/features/settings/ui/models_screen.dart';
import 'package:minute/features/settings/ui/corrections_screen.dart';
import 'package:minute/features/settings/ui/licences_screen.dart';
import 'package:minute/features/settings/ui/privacy_screen.dart';
import 'package:minute/features/settings/ui/online_model_screen.dart';
import 'package:minute/features/settings/ui/online_summaries_row.dart';
import 'package:minute/features/settings/ui/settings_screen.dart';
import 'package:minute/features/settings/ui/summary_shape_row.dart';
import 'package:minute/features/settings/ui/tidy_voices_row.dart';
import 'package:minute/features/speakers/voice_tidy_controller.dart';
import 'package:minute/features/todo/to_do.dart';
import 'package:minute/features/todo/ui/to_do_screen.dart';
import 'package:minute/shared/widgets/surfaces.dart';

import '../features/backup/backup_fakes.dart';
import '../features/settings/settings_fixtures.dart';
import '../support/app_lock.dart';
import '../support/ask.dart';
import '../support/fake_browser.dart';
import '../support/fake_model_server.dart';
import '../support/index.dart';
import '../support/render_screen.dart';

void main() {
  setUpAll(loadAppFonts);

  for (final brightness in Brightness.values) {
    group(brightness.name, () {
      void screen(
        String name,
        Widget home, {
        List<Override> overrides = const [],
        double textScale = 1,
        double? width,
        double? height,
        Finder? tap,
        Future<void> Function(WidgetTester tester)? act,
      }) => testWidgets(name, (tester) async {
        await renderScreen(
          tester,
          name,
          home,
          brightness: brightness,
          overrides: overrides,
          textScale: textScale,
          width: width,
          height: height,
          act: switch ((tap, act)) {
            (final tap?, _) => () => tester.tap(tap),
            (_, final act?) => () => act(tester),
            _ => null,
          },
        );
        expect(tester.takeException(), isNull);
      });

      const shell = AppShell();
      // The screen's own title may say the same word, above the bar.
      Finder tab(String label) => find.text(label).last;
      final detail = MinuteDetailScreen(recording: _archive.first.recording);

      screen('archive', shell, overrides: _app());
      screen(
        'archive-no-people',
        shell,
        overrides: _app(people: const []),
      );
      // Tall enough for the failed row, whose tag is the longest there is.
      screen(
        'archive-2x',
        shell,
        overrides: _app(),
        height: 2300,
        textScale: 2,
      );
      screen('archive-360', shell, overrides: _app(), width: 360);
      screen(
        'archive-360-2x',
        shell,
        overrides: _app(),
        width: 360,
        height: 1560,
        textScale: 2,
      );
      // No two kinds, so nothing to filter by.
      screen('archive-working', shell, overrides: _app(recordings: _working));
      for (final (suffix, scale, width, height) in const [
        ('', 1.0, null, null),
        ('-2x', 2.0, null, 1900.0),
        ('-360', 1.0, 360.0, null),
        ('-360-2x', 2.0, 360.0, 2100.0),
      ]) {
        screen(
          'archive-unnamed$suffix',
          shell,
          overrides: _app(recordings: _unnamed),
          textScale: scale,
          width: width,
          height: height,
        );
        screen(
          'archive-named$suffix',
          shell,
          overrides: _app(recordings: _named),
          textScale: scale,
          width: width,
          height: height,
        );
        screen(
          'archive-calendar$suffix',
          shell,
          overrides: _app(recordings: _fromCalendar),
          textScale: scale,
          width: width,
          height: height,
        );
        screen(
          'archive-states$suffix',
          shell,
          overrides: _app(recordings: _rowStates, summarizing: 4),
          textScale: scale,
          width: width,
          height: height,
        );
      }
      Future<void> look(WidgetTester tester, String forWhat) async {
        await tester.enterText(find.byType(EditableText), forWhat);
        await tester.pump(const Duration(milliseconds: 300));
      }

      // Held where a thumb would, on the words.
      Future<void> hold(WidgetTester tester, String words) =>
          tester.longPressAt(
            tester.getTopLeft(find.textContaining(words).first) +
                const Offset(96, 12),
          );
      for (final (suffix, scale, width, height) in const [
        ('', 1.0, null, null),
        ('-2x', 2.0, null, 1900.0),
        ('-360', 1.0, 360.0, 720.0),
        ('-360-2x', 2.0, 360.0, 720.0),
      ]) {
        screen(
          'archive-menu$suffix',
          shell,
          overrides: _app(),
          textScale: scale,
          width: width,
          height: height,
          act: (tester) => hold(tester, 'Kitchen renovation'),
        );
        screen(
          'search-menu$suffix',
          shell,
          overrides: _app(found: _found),
          textScale: scale,
          width: width,
          height: height,
          act: (tester) async {
            await look(tester, 'window');
            await tester.pump(const Duration(milliseconds: 300));
            await hold(tester, 'Kitchen renovation');
          },
        );
      }
      // At the bottom of the page, where the menu has to open upwards.
      screen(
        'archive-menu-low',
        shell,
        overrides: _app(),
        act: (tester) => hold(tester, 'Walk, pricing idea'),
      );
      // The summary asked for in the menu could not be written.
      for (final (suffix, scale, width, height) in const [
        ('', 1.0, null, null),
        ('-360-2x', 2.0, 360.0, 720.0),
      ]) {
        screen(
          'archive-summary-failed$suffix',
          shell,
          overrides: _app(),
          textScale: scale,
          width: width,
          height: height,
          act: (tester) async {
            await hold(tester, 'Kitchen renovation');
            await tester.pumpAndSettle();
            await tester.tap(find.textContaining('ewrite summary'));
          },
        );
      }
      // While it is being made: nothing that ends it or needs the end of it.
      screen(
        'archive-menu-recording',
        shell,
        overrides: _app(recordings: _working, capture: _capturing),
        act: (tester) => tester.longPress(find.text('Recording').first),
      );
      for (final (suffix, tap) in [
        ('', null),
        ('-transcript', find.text('Transcript')),
        ('-menu', find.byTooltip('More')),
      ]) {
        screen(
          'detail-recording$suffix',
          MinuteDetailScreen(recording: _working.first.recording),
          overrides: _app(
            recordings: _working,
            capture: _capturing,
            notes: const [],
          ),
          tap: tap,
        );
      }
      screen(
        'archive-filtered',
        shell,
        overrides: _app(),
        tap: find.text('Voice notes'),
      );

      for (final (suffix, scale, width, height) in const [
        ('', 1.0, null, null),
        ('-2x', 2.0, null, 1900.0),
        ('-360', 1.0, 360.0, null),
        ('-360-2x', 2.0, 360.0, 2100.0),
      ]) {
        screen(
          'search-people$suffix',
          shell,
          overrides: _app(found: _found, foundEntries: _foundEntries),
          textScale: scale,
          width: width,
          height: height,
          act: (tester) => look(tester, 'window'),
        );
        screen(
          'search$suffix',
          shell,
          overrides: _app(found: _found),
          textScale: scale,
          width: width,
          height: height,
          act: (tester) => look(tester, 'window'),
        );
      }
      screen(
        'search-unnamed',
        shell,
        overrides: _app(recordings: _unnamed, found: _foundUnnamed),
        act: (tester) => look(tester, 'window'),
      );
      screen(
        'search-people-only',
        shell,
        overrides: _app(foundEntries: _foundEntries),
        act: (tester) async {
          await tester.tap(find.text('Voice notes'));
          await look(tester, 'window');
        },
      );
      screen(
        'search-nothing-360',
        shell,
        overrides: _app(),
        width: 360,
        act: (tester) => look(tester, 'greenhouse'),
      );
      screen(
        'search-nothing',
        shell,
        overrides: _app(),
        act: (tester) => look(tester, 'greenhouse'),
      );
      screen(
        'search-nothing-filtered',
        shell,
        overrides: _app(),
        act: (tester) async {
          await tester.tap(find.text('Voice notes'));
          await look(tester, 'greenhouse');
        },
      );
      screen(
        'archive-loading',
        shell,
        overrides: _app(loading: true),
      );
      screen('archive-empty', shell, overrides: _app(recordings: const []));
      screen(
        'archive-empty-downloading',
        shell,
        overrides: _app(recordings: const [], speech: _speechArriving),
      );
      screen(
        'archive-empty-no-speech',
        shell,
        overrides: _app(recordings: const [], speech: _speechAbsent),
      );
      screen(
        'record-failed',
        shell,
        overrides: _app(
          capture: const RecordFailed(
            AppFailure(
              FailureKind.permissionDenied,
              'Minute has no access to the microphone. Allow it in Settings, '
              'then tap Record again.',
            ),
          ),
        ),
      );
      screen('detail', detail, overrides: _app(), height: 1560);
      screen(
        'detail-2x',
        detail,
        overrides: _app(),
        height: 2900,
        textScale: 2,
      );
      for (final MapEntry(key: name, value: shaped) in _shaped.entries) {
        screen(
          'detail-$name',
          MinuteDetailScreen(recording: shaped.of.recording),
          overrides: _app(
            recordings: [shaped.of],
            notes: shaped.notes,
            segments: shaped.segments,
            speakers: shaped.speakers,
          ),
          height: 1100,
        );
      }
      final talk = _shaped['talk']!;
      screen(
        'detail-talk-2x',
        MinuteDetailScreen(recording: talk.of.recording),
        overrides: _app(
          recordings: [talk.of],
          notes: talk.notes,
          segments: talk.segments,
          speakers: talk.speakers,
        ),
        height: 2000,
        textScale: 2,
      );
      final unwritten = _app(
        recordings: [_shaped['voice-note']!.of.unwritten],
        notes: const [],
        segments: _shaped['voice-note']!.segments,
        speakers: [_speakers.first],
      );
      screen(
        'detail-not-written',
        MinuteDetailScreen(
          recording: _shaped['voice-note']!.of.unwritten.recording,
        ),
        overrides: unwritten,
      );
      screen(
        'detail-not-written-2x',
        MinuteDetailScreen(
          recording: _shaped['voice-note']!.of.unwritten.recording,
        ),
        overrides: unwritten,
        height: 1500,
        textScale: 2,
      );
      screen(
        'detail-rewrite-failed',
        MinuteDetailScreen(recording: talk.of.recording),
        overrides: [
          ..._app(
            recordings: [talk.of],
            notes: talk.notes,
            segments: talk.segments,
            speakers: talk.speakers,
          ),
          summaryStatusProvider.overrideWith(
            (ref, id) => SummaryState(
              recordingId: id,
              status: SummaryStatus.failed,
              failure: const AppFailure(
                FailureKind.engineFailed,
                "The model didn't produce a usable summary. Try again, or "
                'pick a larger model in Settings.',
              ),
            ),
          ),
        ],
        height: 1200,
      );
      screen(
        'shape-sheet',
        MinuteDetailScreen(recording: talk.of.recording),
        overrides: _app(
          recordings: [talk.of],
          notes: talk.notes,
          segments: talk.segments,
          speakers: talk.speakers,
        ),
        tap: find.text('Change'),
      );
      final transcript = MinuteDetailScreen(
        recording: _archive.first.recording,
        initialView: DetailView.transcript,
      );
      screen('detail-transcript', transcript, overrides: _app(), height: 1560);
      screen(
        'detail-transcript-2x',
        transcript,
        overrides: _app(),
        height: 2900,
        textScale: 2,
      );
      // As it is on the phone, with the player over the end of the page.
      screen(
        'detail-transcript-scrolled',
        transcript,
        overrides: _app(),
        act: (tester) => tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -420),
        ),
      );
      screen(
        'detail-transcript-focused',
        MinuteDetailScreen(
          recording: _archive.first.recording,
          focusSegmentId: 13,
        ),
        // Three times over, so that there is a page above it and below.
        overrides: _app(
          segments: [
            for (var i = 0; i < 27; i++)
              _segments[i % 9].at(i, const Duration(seconds: 570) * (i ~/ 9)),
          ],
        ),
      );
      // One voice in one paragraph, and the sentence being played marked.
      screen(
        'detail-transcript-heard',
        transcript,
        overrides: _app(
          segments: [
            for (final (index, (from, seconds)) in const [
              (0, 170),
              (6, -135),
              (8, -215),
              (7, -90),
            ].indexed)
              _segments[from].at(index, Duration(seconds: seconds)),
          ],
        ),
      );
      screen(
        'detail-transcript-menu',
        transcript,
        overrides: _app(),
        act: (tester) => tester.longPressAt(
          tester.getCenter(find.textContaining('Two days if the valve')),
        ),
      );
      // The last word is the one that was misheard.
      Future<void> correct(WidgetTester tester, String now) async {
        await tester.longPressAt(
          tester.getCenter(find.textContaining('How long does moving')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Correct…'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(EditableText), now);
      }

      for (final (suffix, scale) in const [('', 1.0), ('-2x', 2.0)]) {
        screen(
          'correct-sheet$suffix',
          transcript,
          overrides: _app(),
          textScale: scale,
          height: scale == 1 ? null : 1800,
          act: (tester) =>
              correct(tester, 'How long does moving the pipe take?'),
        );
        screen(
          'correct-sheet-always$suffix',
          transcript,
          overrides: _app(),
          textScale: scale,
          height: scale == 1 ? null : 1800,
          act: (tester) async {
            await correct(tester, 'How long does moving the boiler take?');
            await tester.pumpAndSettle();
            await tester.tap(find.textContaining('Always change'));
          },
        );
      }
      final walk = _shaped['voice-note']!;
      screen(
        'detail-transcript-no-speakers',
        MinuteDetailScreen(
          recording: walk.of.recording,
          initialView: DetailView.transcript,
        ),
        overrides: _app(
          recordings: [walk.of],
          notes: walk.notes,
          segments: _spoken([
            for (final segment in walk.segments) segment.text,
          ], by: null),
          speakers: const [],
        ),
      );
      final silent = _recording(
        1,
        'Kitchen renovation with the builder',
        at: DateTime(2026, 7, 21, 14, 5),
        length: const Duration(minutes: 9, seconds: 30),
        turns: 8,
        audioRetained: false,
      );
      screen(
        'detail-no-audio',
        MinuteDetailScreen(recording: silent.recording),
        overrides: _app(recordings: [silent]),
      );
      screen(
        'speaker-sheet-no-audio',
        MinuteDetailScreen(recording: silent.recording),
        overrides: _app(
          recordings: [silent],
          segments: _introduced,
          peopleIn: _named4.sublist(0, 1),
        ),
        tap: find.text(_speakers.last.label).first,
      );
      screen(
        'detail-failed',
        MinuteDetailScreen(recording: _archive[3].recording),
        overrides: _app(notes: const []),
      );
      final annotated = _app(notes: [..._notes, _userNote]);
      screen('detail-note', detail, overrides: annotated, height: 1160);
      screen(
        'note-sheet',
        detail,
        overrides: annotated,
        height: 1160,
        tap: find.text('Edit'),
      );
      for (final (suffix, scale) in const [('', 1.0), ('-2x', 2.0)]) {
        screen(
          'details-sheet$suffix',
          MinuteDetailScreen(recording: _imported.recording),
          overrides: _app(recordings: [_imported]),
          textScale: scale,
          act: (tester) async {
            await tester.tap(find.byTooltip('More'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Details'));
          },
        );
      }
      screen(
        'speaker-sheet',
        transcript,
        overrides: _app(),
        height: 1560,
        // The legend says it first, then the turn.
        tap: find.text(_speakers.last.label).at(1),
      );
      for (final (suffix, scale, width, height) in const [
        ('', 1.0, null, null),
        ('-2x', 2.0, null, 1560.0),
        ('-360', 1.0, 360.0, 720.0),
        ('-360-2x', 2.0, 360.0, 720.0),
      ]) {
        screen(
          'speaker-sheet-names$suffix',
          transcript,
          overrides: _app(segments: _introduced, peopleIn: _named4),
          textScale: scale,
          width: width,
          height: height,
          tap: find.text(_speakers.last.label).first,
        );
        screen(
          'speaker-sheet-names-end$suffix',
          transcript,
          overrides: _app(segments: _introduced, peopleIn: _named4),
          textScale: scale,
          width: width,
          height: height,
          act: (tester) async {
            await tester.tap(find.text(_speakers.last.label).first);
            await tester.pumpAndSettle();
            await tester.drag(find.text('Who is this?'), const Offset(0, -900));
          },
        );
        // Once the field is tapped. It opens without the keyboard.
        screen(
          'speaker-sheet-names-keyboard$suffix',
          transcript,
          overrides: _app(segments: _introduced, peopleIn: _named4),
          textScale: scale,
          width: width,
          height: height,
          act: (tester) async {
            await tester.tap(find.text(_speakers.last.label).first);
            await tester.pumpAndSettle();
            await tester.ensureVisible(find.byType(TextField));
            await tester.tap(find.byType(TextField));
            tester.view.viewInsets = FakeViewPadding(
              bottom: 300 * tester.view.devicePixelRatio,
            );
          },
        );
      }
      for (final (name, playback) in [
        ('preparing', const PlaybackPreparing()),
        (
          'playing',
          PlaybackReady(
            position: _introduced[1].start,
            duration: const Duration(minutes: 9, seconds: 30),
            playing: true,
            line: (from: _introduced[1].start, to: _introduced[1].end),
          ),
        ),
        (
          'failed',
          const PlaybackFailed(
            "Couldn't play this recording. The audio is unchanged.",
          ),
        ),
      ]) {
        screen(
          'speaker-sheet-$name',
          transcript,
          overrides: _app(
            segments: _introduced,
            peopleIn: _named4.sublist(0, 1),
            playback: playback,
          ),
          tap: find.text(_speakers.last.label).first,
        );
      }
      for (final (suffix, scale, width, height) in const [
        ('', 1.0, null, 1160.0),
        ('-2x', 2.0, null, 2000.0),
        ('-360', 1.0, 360.0, 720.0),
        ('-360-2x', 2.0, 360.0, 720.0),
      ]) {
        screen(
          'speaker-sheet-voices$suffix',
          transcript,
          overrides: _app(
            segments: _split,
            speakers: _splitSpeakers,
            peopleIn: _named4.sublist(0, 1),
            playback: PlaybackReady(
              position: _split[3].start,
              duration: const Duration(minutes: 9, seconds: 30),
              playing: true,
              line: (from: _split[3].start, to: _split[3].end),
            ),
          ),
          textScale: scale,
          width: width,
          height: height,
          act: (tester) async {
            await tester.tap(find.text(_speakers.last.label).first);
            await tester.pumpAndSettle();
            await tester.drag(find.text('Who is this?'), const Offset(0, -1600));
          },
        );
      }
      screen(
        'speaker-sheet-voices-ask',
        transcript,
        overrides: _app(segments: _split, speakers: _splitSpeakers),
        height: 1160,
        act: (tester) async {
          await tester.tap(find.text(_speakers.last.label).first);
          await tester.pumpAndSettle();
          await tester.tap(
            find.bySemanticsLabel('The same person as Recognized Voice 5'),
          );
        },
      );
      // Maya is named, and not heard in this one.
      screen(
        'speaker-sheet-voices-elsewhere',
        transcript,
        overrides: _app(
          segments: _split.sublist(1, 4),
          speakers: _splitSpeakers.sublist(1),
        ),
        height: 1160,
        tap: find.text(_speakers.last.label).first,
      );
      for (final (suffix, scale, width, height) in const [
        ('', 1.0, null, null),
        ('-360-2x', 2.0, 360.0, 1400.0),
      ]) {
        for (final (name, count) in const [('', null), ('-count', '3')]) {
          screen(
            'redetect-sheet$name$suffix',
            const SettingsScreen(),
            overrides: [
              ..._app(),
              speakerModelSpecProvider.overrideWith(
                (ref) async => camPlusPlusZhEn,
              ),
            ],
            textScale: scale,
            width: width,
            height: height,
            act: (tester) async {
              unawaited(
                showRedetectSheet(
                  tester.element(find.byType(SettingsScreen)),
                  recording: _archive.first.recording,
                  voicesNow: 7,
                ),
              );
              await tester.pumpAndSettle();
              if (count != null) await tester.tap(find.text(count));
            },
          );
        }
      }
      // A rename: nothing is suggested.
      screen(
        'speaker-sheet-rename',
        transcript,
        overrides: _app(segments: _introduced, peopleIn: _named4),
        tap: find.text(_speakers.first.label).first,
      );
      screen(
        'recording',
        const RecordingScreen(),
        overrides: _app(capture: _capturing),
      );
      for (final (name, capture, segments) in const [
        ('starting', _starting, <TranscriptSegment>[]),
        ('quiet', _capturing, <TranscriptSegment>[]),
        ('paused', _paused, null),
        ('paused-quiet', _paused, <TranscriptSegment>[]),
        ('interrupted', _interrupted, null),
        ('deferred', _deferred, <TranscriptSegment>[]),
        ('deferred-paused', _deferredPaused, <TranscriptSegment>[]),
        ('deferred-memory', _deferredForMemory, <TranscriptSegment>[]),
      ]) {
        screen(
          'recording-$name',
          const RecordingScreen(),
          overrides: _app(capture: capture, segments: segments),
        );
      }
      for (final (suffix, scale, width) in const [
        ('-2x', 2.0, null),
        ('-360', 1.0, 360.0),
        ('-360-2x', 2.0, 360.0),
      ]) {
        screen(
          'recording-deferred$suffix',
          const RecordingScreen(),
          overrides: _app(capture: _deferredForMemory, segments: const []),
          textScale: scale,
          width: width,
        );
      }
      screen(
        'recording-discard',
        const RecordingScreen(),
        overrides: _app(capture: _capturing),
        tap: find.byTooltip('Discard recording'),
      );
      screen(
        'record-ended',
        shell,
        overrides: _app(
          capture: const RecordFailed(
            RecordingEnded(
              FailureKind.engineFailed,
              'The speech model stopped working, so the recording ended. The '
              'audio up to then is saved. Tap Record to start a new one.',
            ),
          ),
        ),
      );
      final toAsk = tab('Ask');
      screen('ask', shell, overrides: _app(), tap: toAsk);
      for (final (suffix, scale, width) in const [
        ('-2x', 2.0, null),
        ('-360', 1.0, 360.0),
        ('-360-2x', 2.0, 360.0),
      ]) {
        screen(
          'ask$suffix',
          shell,
          overrides: _app(),
          textScale: scale,
          width: width,
          height: scale == 1 ? null : 2100,
          tap: toAsk,
        );
        screen(
          'ask-answered$suffix',
          shell,
          overrides: _app(ask: _answeredNow()),
          textScale: scale,
          width: width,
          height: scale == 1 ? null : 2300,
          tap: toAsk,
        );
      }
      screen(
        'ask-one-thread',
        shell,
        overrides: _app(threads: [_threads.first]),
        tap: toAsk,
      );
      screen(
        'ask-no-threads',
        shell,
        overrides: _app(threads: const []),
        tap: toAsk,
      );
      screen(
        'ask-no-recordings',
        shell,
        overrides: _app(threads: const [], recordings: const []),
        tap: toAsk,
      );
      screen(
        'ask-unread',
        shell,
        overrides: _app(threadsUnread: true),
        tap: toAsk,
      );
      for (final readiness in LlmReadiness.values) {
        screen(
          'ask-unavailable-${readiness.name}',
          shell,
          overrides: _app(
            ask: const AskUnavailable(),
            askReadiness: readiness,
            threads: [_threads.first],
          ),
          tap: toAsk,
        );
      }
      screen(
        'ask-recording',
        shell,
        overrides: _app(capture: _capturing),
        tap: toAsk,
      );
      screen(
        'ask-paused',
        shell,
        overrides: _app(capture: _paused),
        tap: toAsk,
      );
      screen('archive-paused', shell, overrides: _app(capture: _paused));
      screen(
        'archive-recording',
        shell,
        overrides: _app(capture: _capturing),
      );
      // Under way: the list goes on past the header and past the control.
      screen(
        'archive-scrolled',
        shell,
        overrides: _app(),
        act: (tester) => tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -150),
        ),
      );
      screen(
        'ask-scrolled',
        shell,
        overrides: _app(threads: _manyThreads),
        act: (tester) async {
          await tester.tap(toAsk);
          await tester.pumpAndSettle();
          await tester.drag(
            find.byType(ListView).hitTestable().first,
            const Offset(0, -170),
          );
        },
      );
      screen(
        'ask-record-failed',
        shell,
        overrides: _app(
          capture: const RecordFailed(
            AppFailure(
              FailureKind.engineFailed,
              'The speech model stopped working, so the recording ended. The '
              'audio up to then is saved. Tap Record to start a new one.',
            ),
          ),
        ),
        tap: toAsk,
      );
      for (final (suffix, scale, width) in const [
        ('', 1.0, null),
        ('-360', 1.0, 360.0),
        ('-360-2x', 2.0, 360.0),
      ]) {
        screen(
          'ask-record-refused$suffix',
          shell,
          overrides: _app(
            capture: const RecordFailed(
              AppFailure(
                FailureKind.permissionDenied,
                "Minute isn't allowed to use the microphone. Allow it in "
                'Settings, then tap Record again. The audio stays on this '
                'phone.',
              ),
            ),
          ),
          textScale: scale,
          width: width,
          tap: toAsk,
        );
      }
      // An example in the field, over the keyboard.
      screen(
        'ask-typing',
        shell,
        overrides: _app(threads: const []),
        act: (tester) async {
          await tester.tap(toAsk);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Who said what about deadlines?'));
          tester.view.viewInsets = FakeViewPadding(
            bottom: 320 * tester.view.devicePixelRatio,
          );
        },
      );
      screen(
        'ask-typing-over-threads',
        shell,
        overrides: _app(threads: _manyThreads),
        act: (tester) async {
          await tester.tap(toAsk);
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(EditableText), 'Who');
          tester.view.viewInsets = FakeViewPadding(
            bottom: 320 * tester.view.devicePixelRatio,
          );
        },
      );
      screen(
        'ask-working',
        shell,
        overrides: _app(
          ask: AskWorking(
            question: _asked,
            title: _asked,
            trail: _trail(2),
          ),
        ),
        tap: toAsk,
      );
      screen(
        'ask-writing',
        shell,
        overrides: _app(
          ask: AskAnswering(
            question: _asked,
            title: _asked,
            trail: _trail(4),
          ),
          answer: _answer.substring(0, 136),
        ),
        tap: toAsk,
      );
      screen(
        'ask-answered',
        shell,
        overrides: _app(ask: _answeredNow()),
        tap: toAsk,
      );
      screen(
        'ask-answered-recording',
        shell,
        overrides: _app(ask: _answeredNow(), capture: _capturing),
        tap: toAsk,
      );
      screen(
        'ask-steps',
        shell,
        overrides: _app(ask: _answeredNow()),
        act: (tester) async {
          await tester.tap(toAsk);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Looked in 2 recordings'));
        },
      );
      screen(
        'ask-stopped',
        shell,
        overrides: _app(
          ask: _answeredNow(notice: 'Stopped'),
          answer: _answer.substring(0, 95),
        ),
        tap: toAsk,
      );
      screen(
        'ask-stopped-early',
        shell,
        overrides: _app(ask: _answeredNow(notice: 'Stopped'), answer: ''),
        tap: toAsk,
      );
      screen(
        'ask-failed',
        shell,
        overrides: _app(
          ask: const AskFailed(
            question: _asked,
            title: _asked,
            message:
                'The language model stopped before it finished. Close other '
                'apps to free some memory, then try again.',
          ),
        ),
        tap: toAsk,
      );
      screen(
        'ask-no-sources',
        shell,
        overrides: _app(
          ask: _answeredNow(),
          answer: 'Nothing in your recordings mentions a window order.',
        ),
        tap: toAsk,
      );
      screen(
        'ask-many-sources',
        shell,
        overrides: _app(ask: _answeredNow(), answer: _manySources),
        height: 1100,
        tap: toAsk,
      );
      screen(
        'ask-many-sources-open',
        shell,
        overrides: _app(ask: _answeredNow(), answer: _manySources),
        height: 1300,
        act: (tester) async {
          await tester.tap(toAsk);
          await tester.pumpAndSettle();
          await tester.tap(find.text('+ 3 more'));
        },
      );
      screen(
        'ask-long-answer',
        shell,
        overrides: _app(ask: _answeredNow(), answer: _longAnswer),
        height: 1560,
        tap: toAsk,
      );
      screen(
        'ask-long-answer-scrolled',
        shell,
        overrides: _app(ask: _answeredNow(), answer: _longAnswer),
        act: (tester) async {
          await tester.tap(toAsk);
          await tester.pumpAndSettle();
          await tester.drag(
            find.byType(CustomScrollView).last,
            const Offset(0, -240),
          );
        },
      );
      // A thread from the history: the newest question at the top, and what
      // was asked before it above.
      screen('ask-thread', shell, overrides: _app(ask: _thread), tap: toAsk);
      for (final (suffix, scale, width) in const [
        ('', 1.0, null),
        ('-360-2x', 2.0, 360.0),
      ]) {
        screen(
          'ask-thread-server$suffix',
          shell,
          overrides: _app(ask: _threadByServer),
          textScale: scale,
          width: width,
          height: width == null ? null : 1500,
          tap: toAsk,
        );
      }
      screen(
        'ask-long-question',
        shell,
        overrides: _app(ask: _askedAtLength),
        tap: toAsk,
      );
      screen(
        'ask-thread-earlier',
        shell,
        overrides: _app(ask: _thread),
        height: 1100,
        act: (tester) async {
          await tester.tap(toAsk);
          await tester.pumpAndSettle();
          await tester.drag(
            find.byType(CustomScrollView).last,
            const Offset(0, 900),
          );
        },
      );
      // From the button that leads to it, so with its way back.
      final toIndex = find.byTooltip('People and topics');
      for (final (suffix, scale, width) in const [
        ('', 1.0, null),
        ('-2x', 2.0, null),
        ('-360-2x', 2.0, 360.0),
      ]) {
        screen(
          'index$suffix',
          shell,
          overrides: _app(index: _Indexer()),
          textScale: scale,
          width: width,
          height: scale == 1 ? null : 1500,
          tap: toIndex,
        );
      }
      screen(
        'index-updating',
        shell,
        overrides: _app(
          index: _Indexer(),
          indexing: const IndexState(
            phase: IndexPhase.writing,
            done: 4,
            total: 11,
            unit: WikiKind.person,
          ),
        ),
        tap: toIndex,
      );
      for (final (suffix, scale, width) in const [
        ('', 1.0, null),
        ('-360-1.5x', 1.5, 360.0),
      ]) {
        screen(
          'index-catching-up$suffix',
          shell,
          overrides: _app(
            index: _Indexer(),
            indexing: const IndexState(
              phase: IndexPhase.reading,
              done: 3,
              total: 14,
              catchingUp: true,
            ),
          ),
          textScale: scale,
          width: width,
          tap: toIndex,
        );
      }
      screen(
        'index-update-failed',
        shell,
        overrides: _app(
          index: _Indexer(),
          indexing: const IndexState(
            phase: IndexPhase.failed,
            failure: AppFailure(
              FailureKind.outOfMemory,
              'There is not enough free memory for the model right now.',
            ),
          ),
        ),
        tap: toIndex,
      );
      for (final (name, readiness, wait) in const [
        ('empty', LlmReadiness.ready, null),
        ('empty-busy', LlmReadiness.ready, IndexWait.transcription),
        ('empty-no-model', LlmReadiness.notDownloaded, null),
        ('empty-no-room', LlmReadiness.unsupportedDevice, null),
      ]) {
        screen(
          'index-$name',
          const _Pushed(IndexScreen()),
          overrides: _app(
            people: const [],
            readiness: readiness,
            wait: wait,
            index: readiness == LlmReadiness.ready ? _Indexer() : null,
          ),
        );
      }

      const toDos = _Pushed(ToDoScreen());
      for (final (suffix, scale, width, height) in const [
        ('', 1.0, null, null),
        ('-2x', 2.0, null, 1900.0),
        ('-360', 1.0, 360.0, null),
        ('-360-2x', 2.0, 360.0, 2300.0),
      ]) {
        screen(
          'todo$suffix',
          toDos,
          overrides: _app(),
          textScale: scale,
          width: width,
          height: height,
        );
        screen(
          'todo-done-open$suffix',
          toDos,
          overrides: _app(),
          textScale: scale,
          width: width,
          height: (height ?? 1000) + 300,
          tap: find.text('Done'),
        );
        screen(
          'detail-to-dos$suffix',
          MinuteDetailScreen(recording: _shaped['meeting']!.of.recording),
          overrides: _app(
            recordings: [_shaped['meeting']!.of],
            notes: _shaped['meeting']!.notes,
          ),
          textScale: scale,
          width: width,
          height: height ?? 1100,
        );
      }
      screen(
        'todo-mark-all',
        toDos,
        overrides: _app(),
        tap: find.text('Mark all as done'),
      );
      screen('todo-empty', toDos, overrides: _app(toDos: const []));
      screen('todo-all-done', toDos, overrides: _app(doneToDos: _allTicked));
      screen('todo-unread', toDos, overrides: _app(toDosUnread: true));

      const entry = _Pushed(IndexEntryScreen(entryId: 1));
      for (final (suffix, scale, width) in const [
        ('', 1.0, null),
        ('-2x', 2.0, null),
        ('-360', 1.0, 360.0),
      ]) {
        screen(
          'index-entry$suffix',
          entry,
          overrides: _app(prose: const ProseSettled()),
          textScale: scale,
          width: width,
          height: scale == 1 ? null : 1900,
        );
      }
      for (final (name, detail, prose) in [
        ('rewriting', _amaranta, const ProseWriting(EntryStep.writing)),
        ('writing', _unwritten, const ProseWriting(EntryStep.writing)),
        ('waiting', _unwritten, const ProseWaiting(IndexWait.recording)),
        (
          'failed',
          _unwritten,
          const ProseFailed("The model didn't produce anything usable."),
        ),
        (
          'rewrite-failed',
          _amaranta,
          const ProseFailed("The model didn't produce anything usable."),
        ),
        ('by-hand', _byHand, const ProseSettled()),
      ]) {
        screen(
          'index-entry-$name',
          entry,
          overrides: _app(entry: detail, prose: prose),
        );
      }
      screen(
        'index-entry-no-model',
        entry,
        overrides: _app(
          entry: _unwritten,
          prose: const ProseSettled(),
          readiness: LlmReadiness.notDownloaded,
        ),
      );
      screen(
        'settings',
        const SettingsScreen(),
        overrides: _app(),
        height: 1680,
      );
      // The end of the page, where the last row leaves the app. More than one
      // drag: the list learns how long it is as it builds.
      Future<void> toTheEnd(WidgetTester tester) async {
        for (var i = 0; i < 3; i++) {
          await tester.drag(find.byType(ListView), const Offset(0, -4000));
          await tester.pump();
        }
      }

      screen(
        'settings-support-unopened',
        const SettingsScreen(),
        overrides: _app(),
        act: (tester) async {
          FakeBrowser.install().answer = () => false;
          await toTheEnd(tester);
          await tester.tap(find.text('Buy me a coffee'));
        },
      );
      screen(
        'settings-support-2x',
        const SettingsScreen(),
        overrides: _app(),
        textScale: 2,
        act: toTheEnd,
      );
      screen(
        'settings-shape-sheet',
        const SettingsScreen(),
        overrides: _app(),
        height: 1460,
        tap: find.byType(SummaryShapeRow),
      );
      // Every state of *Names from calendar*, on the phone's own height.
      for (final (suffix, scale, width) in const [
        ('', 1.0, null),
        ('-360-2x', 2.0, 360.0),
      ]) {
        Future<void> toCalendar(WidgetTester tester) async {
          await tester.scrollUntilVisible(
            find.byType(CalendarNamesRow, skipOffstage: false),
            120,
            scrollable: find.byType(Scrollable).first,
          );
          await Scrollable.ensureVisible(
            tester.element(find.byType(CalendarNamesRow)),
            alignment: 0.5,
          );
          await tester.pump();
        }

        for (final (state, on, access) in const [
          ('on', true, CalendarAccess.granted),
          ('refused', false, CalendarAccess.denied),
          ('blocked', false, CalendarAccess.blocked),
          ('withdrawn', true, CalendarAccess.denied),
        ]) {
          screen(
            'settings-calendar-$state$suffix',
            const SettingsScreen(),
            overrides: [
              ..._app(),
              calendarNamesProvider.overrideWith(
                () => _CalendarNames(CalendarNames(on: on, access: access)),
              ),
            ],
            textScale: scale,
            width: width,
            act: toCalendar,
          );
        }
        screen(
          'settings-calendar-sheet$suffix',
          const SettingsScreen(),
          overrides: _app(),
          textScale: scale,
          width: width,
          act: (tester) async {
            await toCalendar(tester);
            await tester.tap(find.byType(CalendarNamesRow));
          },
        );
        for (final (state, on) in const [('', false), ('-names', true)]) {
          screen(
            'privacy$state$suffix',
            const PrivacyScreen(),
            overrides: _app(namesFromCalendar: on),
            textScale: scale,
            width: width,
          );
        }
      }
      // Every state of the online model.
      for (final (suffix, scale, width) in const [
        ('', 1.0, null),
        ('-360-2x', 2.0, 360.0),
      ]) {
        const home = 'http://192.168.1.20:1234/v1';
        const model = 'qwen3-30b-a3b-instruct-2507';
        FakeModelServer up({
          List<String> models = const [
            'gemma-4-26b-it',
            'mistral-small-3.2-24b-instruct',
            model,
            'qwen3-4b-instruct',
          ],
          String? keyFor,
        }) {
          final server = FakeModelServer(models: models);
          if (keyFor != null) {
            unawaited(server.keyFor(keyFor).write('sk-test'));
          }
          return server;
        }

        /// Lists models in the shape the provider sends them in.
        FakeModelServer listing(
          String origin,
          List<Map<String, Object?>> models,
        ) => up(keyFor: origin)..listing = models;
        FakeModelServer claude() => listing(anthropicOrigin, [
          for (final (id, name, day) in const [
            ('claude-opus-5-6', 'Claude Opus 5.6', '2026-11-24'),
            ('claude-sonnet-5-6', 'Claude Sonnet 5.6', '2026-11-24'),
            ('claude-haiku-5-5', 'Claude Haiku 5.5', '2026-09-30'),
            ('claude-sonnet-5', 'Claude Sonnet 5', '2026-04-14'),
            ('claude-haiku-4-5-20251001', 'Claude Haiku 4.5', '2025-10-15'),
          ])
            {'id': id, 'display_name': name, 'created_at': '${day}T00:00:00Z'},
        ]);
        FakeModelServer router() => listing(openRouterOrigin, [
          for (var i = 0; i < 300; i++)
            {
              'id': switch (i) {
                4 => 'stark/tiny-writer-3b',
                21 => 'acme/large-5',
                70 => 'acme/large-4-mini',
                120 => 'acme/large-4',
                _ => 'maker-${i % 9}/model-$i-instruct',
              },
              'name': switch (i) {
                4 => 'Stark: Tiny Writer 3B',
                21 => 'Acme: Large 5',
                70 => 'Acme: Large 4 Mini',
                120 => 'Acme: Large 4',
                _ => 'Maker ${i % 9}: Model $i Instruct',
              },
              'created': 1797000000 - i * 200000,
              'supported_parameters': [if (i % 5 != 4) 'tools'],
            },
        ]);

        Future<void> tapOn(WidgetTester tester, Finder finder) async {
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        void online(
          String name,
          _AskOnline ask, {
          Future<void> Function(WidgetTester tester)? act,
          Widget screenShown = const OnlineModelScreen(),
          double? height,
          SummariesStopped? stopped,
          AppFailure? trouble,
        }) => screen(
          '$name$suffix',
          screenShown,
          overrides: [
            ..._app(askOnline: ask, namesFromCalendar: true),
            if (stopped != null)
              summariesStoppedProvider.overrideWith(() => _Stopped(stopped)),
            if (trouble != null)
              onlineSummaryTroubleProvider.overrideWith(
                () => _Trouble(trouble),
              ),
            preferencesStoreProvider.overrideWithValue(
              InMemoryPreferencesStore(),
            ),
          ],
          textScale: scale,
          width: width,
          height: width == null ? null : height,
          act: act,
        );

        _AskOnline own(FakeModelServer server, {String? address = home}) =>
            _AskOnline(server, address: address, model: model);
        _AskOnline named(
          OnlineProvider provider,
          FakeModelServer server, {
          String? model,
        }) => _AskOnline(server, provider: provider, model: model);
        const gpt = ['gpt-5.1', 'gpt-5.1-mini', 'o4-mini'];

        online(
          'online-anthropic-no-key',
          named(OnlineProvider.anthropic, up()),
          height: 1300,
        );
        online(
          'online-anthropic-reachable',
          named(OnlineProvider.anthropic, claude()),
          height: 1300,
        );
        // What the list says about the model that is chosen.
        for (final (name, setup) in [
          (
            'online-model-newer',
            named(
              OnlineProvider.anthropic,
              claude(),
              model: 'claude-sonnet-5',
            ),
          ),
          (
            'online-model-newer-openrouter',
            named(OnlineProvider.openRouter, router(), model: 'acme/large-4'),
          ),
          (
            'online-model-gone',
            named(
              OnlineProvider.anthropic,
              claude(),
              model: 'claude-opus-4-1',
            ),
          ),
          (
            'online-model-no-tools',
            named(
              OnlineProvider.openRouter,
              router(),
              model: 'stark/tiny-writer-3b',
            ),
          ),
        ]) {
          online(name, setup, height: 1500);
          online(
            '$name-sheet',
            setup,
            act: (tester) => tapOn(tester, find.byType(OnlineChoiceRow)),
          );
        }
        online(
          'online-anthropic-models',
          named(OnlineProvider.anthropic, claude()),
          act: (tester) => tapOn(tester, find.byType(OnlineChoiceRow)),
        );
        online(
          'online-models-loading',
          named(
            OnlineProvider.anthropic,
            claude()..hold = Completer<void>(),
            model: 'claude-sonnet-5',
          ),
          act: (tester) async {
            await tester.tap(find.byType(OnlineChoiceRow));
            // Not until it settles: the check it waits for does not end.
            await tester.pump();
            await tester.pump(const Duration(seconds: 1));
          },
        );
        online(
          'online-models-failed',
          named(
            OnlineProvider.openRouter,
            router()..wantedKey = 'sk-other',
            model: 'acme/large-4',
          ),
          act: (tester) => tapOn(tester, find.byType(OnlineChoiceRow)),
        );
        // At large text the keyboard leaves room for the field and little else.
        online(
          'online-models-keyboard',
          named(OnlineProvider.openRouter, router(), model: 'acme/large-4'),
          act: (tester) async {
            await tapOn(tester, find.byType(OnlineChoiceRow));
            await tester.enterText(find.byType(TextField), 'instruct 7');
            tester.view.viewInsets = FakeViewPadding(
              bottom: 300 * tester.view.devicePixelRatio,
            );
            addTearDown(tester.view.resetViewInsets);
            await tester.pumpAndSettle();
          },
        );
        for (final (name, typed) in [
          ('online-models-long', null),
          ('online-models-filtered', 'instruct 7'),
          ('online-models-no-match', 'nothing like it'),
        ]) {
          online(
            name,
            named(OnlineProvider.openRouter, router(), model: 'acme/large-4'),
            act: (tester) async {
              await tapOn(tester, find.byType(OnlineChoiceRow));
              if (typed == null) return;
              await tester.enterText(find.byType(TextField), typed);
              await tester.pumpAndSettle();
            },
          );
        }
        online(
          'online-openai-no-model',
          named(OnlineProvider.openAi, up(models: gpt, keyFor: openAiOrigin)),
          height: 1300,
        );
        online(
          'online-openrouter-wrong-key',
          named(
            OnlineProvider.openRouter,
            up(keyFor: openRouterOrigin)..wantedKey = 'sk-other',
            model: 'google/gemini-3-flash',
          ),
          height: 1500,
        );
        online(
          'online-provider-choice',
          _AskOnline(
            up(keyFor: anthropicOrigin),
            provider: OnlineProvider.openAi,
            address: home,
          ),
          act: (tester) => tapOn(tester, find.byType(OnlineProviderRow)),
        );
        online(
          'online-key-sheet',
          named(OnlineProvider.openAi, up()),
          act: (tester) => tapOn(tester, find.byType(OnlineKeyRow)),
        );
        online(
          'online-key-replace-sheet',
          named(OnlineProvider.openAi, up(keyFor: openAiOrigin)),
          act: (tester) async {
            await tapOn(tester, find.byType(OnlineKeyRow));
            await tester.enterText(find.byType(TextField), 'sk-something');
          },
        );
        online('online-server-unset', _AskOnline(up()), height: 1500);
        online(
          'online-server-checking',
          own(up()..hold = Completer<void>()),
          height: 1500,
        );
        online(
          'online-server-reachable',
          own(up()),
          height: 1500,
        );
        online(
          'online-server-unreachable',
          own(FakeModelServer(isDown: true)),
          height: 1700,
        );
        online(
          'online-server-refused',
          own(up(), address: 'http://api.example.com/v1'),
          height: 1700,
        );
        online(
          'online-server-refused-sheet',
          own(up(), address: 'http://api.example.com/v1'),
          act: (tester) => tapOn(tester, find.byType(ServerAddressRow)),
        );
        for (final (name, server) in [
          ('online-server-sheet', up()),
          ('online-server-sheet-failed', FakeModelServer(isDown: true)),
        ]) {
          online(
            name,
            own(server),
            act: (tester) async {
              await tapOn(tester, find.byType(ServerAddressRow));
              await tapOn(tester, find.text('Check').last);
            },
          );
        }
        online(
          'online-server-models',
          own(up()),
          act: (tester) => tapOn(tester, find.byType(OnlineChoiceRow)),
        );
        online(
          'online-server-model-typed',
          own(up()),
          act: (tester) async {
            await tapOn(tester, find.byType(OnlineChoiceRow));
            await tester.enterText(find.byType(TextField), 'qwen3-4b');
          },
        );
        online(
          'online-not-in-use',
          _AskOnline(up(), backend: AgentBackend.local),
          height: 1500,
        );

        // Where Settings leads here from.
        Future<void> toAsk(WidgetTester tester) async {
          await tester.scrollUntilVisible(
            find.byType(OnlineModelRow, skipOffstage: false),
            120,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump();
        }

        for (final (name, ask) in [
          ('settings-online-unset', named(OnlineProvider.openAi, up())),
          ('settings-online-set', own(up())),
          (
            'settings-online-automatic-small-phone',
            _AskOnline(
              up(),
              provider: OnlineProvider.anthropic,
              backend: AgentBackend.automatic,
              ram: 4 * gb,
            ),
          ),
        ]) {
          online(
            name,
            ask,
            screenShown: const SettingsScreen(),
            act: toAsk,
            height: 1900,
          );
        }
        online(
          'settings-online-choice',
          own(up()),
          screenShown: const SettingsScreen(),
          act: (tester) async {
            await toAsk(tester);
            await tapOn(tester, find.byType(AskBackendRow));
          },
        );

        for (final (name, ask) in [
          (
            'privacy-online-openrouter',
            named(
              OnlineProvider.openRouter,
              up(keyFor: openRouterOrigin),
              model: 'google/gemini-3-flash',
            ),
          ),
          ('privacy-online-server', own(up())),
          (
            'privacy-online-server-refused',
            own(up(), address: 'http://api.example.com/v1'),
          ),
          (
            'privacy-online-off',
            _AskOnline(
              up(keyFor: anthropicOrigin),
              provider: OnlineProvider.anthropic,
              backend: AgentBackend.local,
            ),
          ),
        ]) {
          online(
            name,
            ask,
            screenShown: const PrivacyScreen(),
            height: 2000,
          );
        }

        // The same model writing summaries, with Ask on the phone and not.
        _AskOnline writing(
          OnlineProvider provider, {
          String? keyFor,
          String? model,
          String? address,
          AgentBackend ask = AgentBackend.local,
          int ram = 8 * gb,
          bool on = true,
        }) => _AskOnline(
          up(models: gpt, keyFor: keyFor),
          provider: provider,
          backend: ask,
          address: address,
          model: model,
          ram: ram,
          summaries: on,
        );
        final openAi = writing(
          OnlineProvider.openAi,
          keyFor: openAiOrigin,
          model: 'gpt-5.1',
        );
        final both = writing(
          OnlineProvider.openRouter,
          keyFor: openRouterOrigin,
          model: 'google/gemini-3-flash',
          ask: AgentBackend.online,
        );
        final incomplete = writing(OnlineProvider.openAi, model: 'gpt-5.1');
        final offAndReady = writing(
          OnlineProvider.openAi,
          keyFor: openAiOrigin,
          model: 'gpt-5.1',
          on: false,
        );

        Future<void> toSummaries(WidgetTester tester) async {
          await tester.scrollUntilVisible(
            find.byType(OnlineSummariesRow, skipOffstage: false),
            120,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pump();
        }

        for (final (name, setup) in [
          ('settings-summaries-on', openAi),
          ('settings-summaries-incomplete', incomplete),
          ('settings-summaries-off', offAndReady),
        ]) {
          online(
            name,
            setup,
            screenShown: const SettingsScreen(),
            act: toSummaries,
            height: 2300,
          );
        }
        for (final (name, setup) in [
          ('settings-summaries-sheet', offAndReady),
          (
            'settings-summaries-sheet-server',
            writing(
              OnlineProvider.ownServer,
              address: home,
              model: model,
              ram: 4 * gb,
            ),
          ),
        ]) {
          online(
            name,
            setup,
            screenShown: const SettingsScreen(),
            act: (tester) async {
              await toSummaries(tester);
              await tapOn(tester, find.text('Online summaries'));
            },
          );
        }
        for (final (name, setup) in [
          ('online-summaries', openAi),
          ('online-summaries-and-ask', both),
          ('online-summaries-incomplete', incomplete),
        ]) {
          online(name, setup, height: 1700);
        }
        // The last one was refused, and written on the phone.
        for (final (name, shown, act) in [
          ('online-summaries-trouble', const OnlineModelScreen(), null),
          ('settings-summaries-trouble', const SettingsScreen(), toSummaries),
        ]) {
          online(
            name,
            openAi,
            screenShown: shown,
            act: act,
            height: 2300,
            trouble: const AppFailure(
              FailureKind.needsSetup,
              'api.openai.com did not accept the API key. Replace it in '
              'Settings, under Ask.',
            ),
          );
        }
        // Another recipient was chosen, and has to be agreed to again.
        for (final (name, setup, stopped) in [
          (
            'online-summaries-stopped',
            writing(OnlineProvider.openRouter, on: false),
            SummariesStopped.provider,
          ),
          (
            'online-summaries-stopped-server',
            writing(
              OnlineProvider.ownServer,
              address: home,
              model: model,
              on: false,
            ),
            SummariesStopped.server,
          ),
        ]) {
          online(name, setup, height: 1700, stopped: stopped);
        }
        for (final (name, setup, unread) in [
          ('index-update-online', openAi, 12),
          (
            'index-update-online-openrouter',
            writing(
              OnlineProvider.openRouter,
              keyFor: openRouterOrigin,
              model: 'google/gemini-3-flash',
            ),
            1,
          ),
        ]) {
          screen(
            '$name$suffix',
            const _Pushed(IndexScreen()),
            overrides: [
              ..._app(askOnline: setup, index: _Indexer()),
              indexRepositoryProvider.overrideWithValue(_Unread(unread)),
            ],
            textScale: scale,
            width: width,
            act: (tester) async {
              await tapOn(tester, find.text('Update'));
              await tester.pump(const Duration(milliseconds: 300));
            },
          );
        }
        for (final (name, setup) in [
          ('privacy-summaries', openAi),
          ('privacy-summaries-and-ask', both),
          ('privacy-summaries-incomplete', incomplete),
        ]) {
          online(name, setup, screenShown: const PrivacyScreen(), height: 2200);
        }

        online(
          'archive-online-menu',
          offAndReady,
          screenShown: shell,
          act: (tester) => hold(tester, 'Kitchen renovation'),
        );

        final talk = _shaped['talk']!;
        for (final (name, setup, notes, failure, menu) in [
          (
            'detail-online',
            openAi,
            [
              _note(
                NoteKind.summary,
                'The migration waits for the audit, which closes on the 23rd.',
                by: 'gpt-5.1',
                place: 'OpenAI',
              ),
            ],
            null,
            false,
          ),
          ('detail-online-menu', offAndReady, talk.notes, null, true),
          (
            'detail-online-refused',
            openAi,
            const <Note>[],
            'api.openai.com did not accept the API key. Replace it in Settings, '
                'under Ask.',
            false,
          ),
          ('detail-online-not-written', openAi, const <Note>[], null, false),
          (
            'detail-online-failed',
            openAi,
            const <Note>[],
            "api.openai.com did not answer. Check the phone's connection.",
            false,
          ),
        ]) {
          final of = switch ((notes, failure)) {
            ([], null) => talk.of.unwritten,
            ([], _) => talk.of.owed,
            _ => talk.of,
          };
          screen(
            '$name$suffix',
            MinuteDetailScreen(recording: of.recording),
            overrides: [
              ..._app(
                recordings: [of],
                notes: notes,
                segments: talk.segments,
                speakers: talk.speakers,
                askOnline: setup,
              ),
              if (failure != null)
                summaryStatusProvider.overrideWith(
                  (ref, id) => SummaryState(
                    recordingId: id,
                    status: SummaryStatus.failed,
                    failure: AppFailure(
                      FailureKind.networkUnavailable,
                      failure,
                    ),
                  ),
                ),
            ],
            textScale: scale,
            width: width,
            height: width == null ? null : 1500,
            tap: menu ? find.byTooltip('More') : null,
          );
        }
      }

      Future<void> tidy(WidgetTester tester, {bool confirm = false}) async {
        await tester.tap(find.byType(TidyVoicesRow));
        await tester.pump(const Duration(milliseconds: 300));
        if (confirm) await tester.tap(find.text('Remove'));
      }

      // At the phone's own height, because where the question and the bar sit
      // is part of what there is to look at.
      for (final (suffix, scale, width) in const [
        ('', 1.0, null),
        ('-2x', 2.0, null),
        ('-360-2x', 2.0, 360.0),
      ]) {
        Future<void> toRow(WidgetTester tester) async {
          final row = find.byType(TidyVoicesRow, skipOffstage: false);
          await tester.scrollUntilVisible(
            row,
            120,
            scrollable: find.byType(Scrollable).first,
          );
          // Mid-screen, with the rest of its panel in view.
          await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
          await tester.pump();
        }

        screen(
          'settings-tidy$suffix',
          const SettingsScreen(),
          overrides: _app(strays: 23),
          textScale: scale,
          width: width,
          act: toRow,
        );
        screen(
          'settings-tidy-confirm$suffix',
          const SettingsScreen(),
          overrides: _app(strays: 23),
          textScale: scale,
          width: width,
          height: width == null ? null : 700,
          act: (tester) async {
            await toRow(tester);
            await tidy(tester);
          },
        );
      }
      screen(
        'settings-tidy-undo',
        const SettingsScreen(),
        overrides: _app(strays: 23),
        act: (tester) => tidy(tester, confirm: true),
      );

      for (final (suffix, scale, width, height) in const [
        ('', 1.0, null, null),
        ('-360', 1.0, 360.0, 640.0),
        ('-360-2x', 2.0, 360.0, 640.0),
      ]) {
        /// The app under its lock, which is [on] unless it says otherwise.
        void locked(
          String name, {
          Widget child = shell,
          RecordUiState capture = const RecordIdle(),
          bool veiled = false,
          AuthResult? answer,
          Future<void> Function(WidgetTester tester)? act,
        }) {
          final fixture = LockFixture(veilsWhenInactive: veiled);
          fixture.lock.lifecycleChanged(AppLifecycleState.resumed);
          screen(
            'app-lock-$name$suffix',
            AppLockGate(child: child),
            overrides: [
              ..._app(capture: capture),
              appLockProvider.overrideWithValue(fixture.lock),
              preferencesStoreProvider.overrideWithValue(
                InMemoryPreferencesStore(_lockOn),
              ),
            ],
            textScale: scale,
            width: width,
            height: height,
            act: (tester) async {
              if (answer != null) fixture.phone.answer(answer);
              await tester.pump();
              if (veiled) {
                fixture.lock.lifecycleChanged(AppLifecycleState.inactive);
              }
              if (act != null) await act(tester);
            },
          );
        }

        locked('locked');
        for (final (name, capture, failure) in const [
          (
            'not-recording',
            RecordIdle(),
            AppFailure(FailureKind.permissionDenied, 'Not shown on the lock.'),
          ),
          (
            'ended',
            _capturing,
            RecordingEnded(FailureKind.storageFull, 'Not shown on the lock.'),
          ),
        ]) {
          locked(
            name,
            capture: capture,
            act: (tester) async {
              final container = ProviderScope.containerOf(
                tester.element(find.byType(AppLockGate)),
              );
              (container.read(captureControllerProvider.notifier) as _Capture)
                  .fails(failure);
            },
          );
        }
        locked('recording', capture: _capturing);
        locked('paused', capture: _paused);
        locked(
          'failed',
          capture: _capturing,
          answer: PlatformDeviceAuthenticator.resultOf(
            LocalAuthExceptionCode.temporaryLockout,
          ),
        );
        locked('veiled', veiled: true, answer: const AuthPassed());
        locked(
          'veiled-recording',
          capture: _capturing,
          veiled: true,
          answer: const AuthPassed(),
        );
        locked(
          'not-locked',
          answer: const AuthUnavailable(),
          act: (tester) async =>
              showNotLockedNotice(tester.element(find.byType(AppShell))),
        );

        void setting(
          String name, {
          bool on = false,
          bool screenLock = true,
          AuthResult? answer,
        }) {
          final fixture = LockFixture()..phone.screenLock = screenLock;
          fixture.lock
            ..lifecycleChanged(AppLifecycleState.resumed)
            ..follow(on: false);
          screen(
            'app-lock-setting-$name$suffix',
            const AppLockScreen(),
            overrides: [
              appLockProvider.overrideWithValue(fixture.lock),
              preferencesProvider.overrideWith(
                (ref) => Stream.value(Preferences(on ? _lockOn : const {})),
              ),
              preferencesStoreProvider.overrideWithValue(
                InMemoryPreferencesStore(),
              ),
            ],
            textScale: scale,
            width: width,
            height: scale == 1 ? height : 1700,
            act: (tester) async {
              if (answer == null) return;
              await tester.tap(find.text(on ? 'On' : 'Off'));
              await tester.pump();
              fixture.phone.answer(answer);
            },
          );
        }

        setting('off');
        setting('on', on: true);
        setting('no-screen-lock', screenLock: false);
        setting('on-no-screen-lock', on: true, screenLock: false);
        setting(
          'failed',
          answer: PlatformDeviceAuthenticator.resultOf(
            LocalAuthExceptionCode.temporaryLockout,
          ),
        );
      }

      for (final (suffix, scale, width, height) in const [
        ('', 1.0, null, null),
        ('-360-2x', 2.0, 360.0, 740.0),
      ]) {
        List<Override> backups({
          FakeBackupService? backup,
          FakeRestoreService? restore,
          DateTime? last,
          RecordUiState capture = const RecordIdle(),
          IndexWait? wait,
        }) => [
          ..._app(capture: capture, wait: wait, lastBackup: last),
          ...backupOverrides(backup: backup, restore: restore),
        ];
        void backup(
          String name,
          List<Override> overrides, {
          bool whole = false,
          Future<void> Function(WidgetTester tester)? act,
        }) => screen(
          'backup-$name$suffix',
          const BackupScreen(),
          overrides: overrides,
          textScale: scale,
          width: width,
          height: whole ? (width == null ? 1000 : 2300) : height,
          act: act,
        );
        Future<void> tap(WidgetTester tester, String label) async {
          if (find.text(label).evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              find.text(label),
              200,
              scrollable: find.byType(Scrollable).first,
            );
          }
          await tester.ensureVisible(find.text(label).last);
          await tester.pump();
          await tester.tap(find.text(label).last);
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump(const Duration(milliseconds: 400));
        }

        Future<void> make(WidgetTester tester) async {
          await tap(tester, 'Make a backup');
          await tester.enterText(find.byType(TextField).first, 'correct horse');
          await tester.enterText(find.byType(TextField).last, 'correct horse');
          await tap(tester, 'Make a backup');
        }

        Future<void> unlock(WidgetTester tester) async {
          await tap(tester, 'Restore from a backup');
          await tester.enterText(find.byType(TextField), 'correct horse');
          await tap(tester, 'Open the backup');
        }

        final december = DateTime(2025, 12, 12, 21, 40);
        backup('never', backups(), whole: true);
        backup(
          'recording',
          backups(
            last: december,
            capture: const RecordPreparing(),
            wait: IndexWait.recording,
          ),
          whole: true,
        );
        backup(
          'passphrase',
          backups(),
          act: (tester) async {
            await tap(tester, 'Make a backup');
            await tester.enterText(find.byType(TextField).first, 'short');
            await tap(tester, 'Make a backup');
          },
        );
        final making = FakeBackupService();
        backup(
          'making',
          backups(backup: making, last: december),
          whole: true,
          act: (tester) async {
            await make(tester);
            making.report?.call(BackupStep.encrypting, 172 * mb, 430 * mb);
          },
        );
        final saving = FakeBackupService();
        backup(
          'saving',
          backups(backup: saving, last: december),
          whole: true,
          act: (tester) async {
            await make(tester);
            saving.report?.call(BackupStep.handingOver, 344 * mb, 430 * mb);
          },
        );
        backup(
          'made',
          backups(
            backup: FakeBackupService(
              outcome: Ok(
                madeBackup(
                  name: 'Minute backup 2025-12-12.minutebackup',
                  onThisPhone: true,
                ),
              ),
            ),
            last: december,
          ),
          whole: true,
          act: make,
        );
        backup(
          'failed',
          backups(
            backup: FakeBackupService(
              outcome: const Err(
                AppFailure(
                  FailureKind.io,
                  'Making this backup needs 892 MB of free space while it '
                  'runs, and this phone has 120 MB. Free some space, or leave '
                  'the audio out, and try again.',
                ),
              ),
            ),
          ),
          whole: true,
          act: make,
        );
        backup(
          'unlock-wrong',
          backups(),
          act: (tester) async {
            await tap(tester, 'Restore from a backup');
            await tester.enterText(find.byType(TextField), 'wrong');
            await tap(tester, 'Open the backup');
          },
        );
        backup('confirm', backups(), act: unlock);
        // The first run: nothing here to lose.
        for (final (name, restore, act) in [
          ('refused', FakeRestoreService(
            picked: const Err(
              AppFailure(
                FailureKind.io,
                'That file is not a Minute backup. A backup ends in '
                '.minutebackup.',
              ),
            ),
          ), (WidgetTester tester) => tap(tester, 'I have a backup')),
          ('confirm', FakeRestoreService(), (WidgetTester tester) async {
            await tap(tester, 'I have a backup');
            await tester.enterText(find.byType(TextField), 'correct horse');
            await tap(tester, 'Open the backup');
          }),
        ]) {
          screen(
            'onboarding-backup-$name$suffix',
            const OnboardingScreen(),
            overrides: backups(
              backup: FakeBackupService(
                size: const ArchiveSize(
                  recordings: 0,
                  databaseBytes: mb,
                  audioBytes: 0,
                ),
              ),
              restore: restore,
            ),
            textScale: scale,
            width: width,
            height: height,
            act: act,
          );
        }
        final restoring = FakeRestoreService();
        backup(
          'restoring',
          backups(restore: restoring),
          act: (tester) async {
            await unlock(tester);
            await tap(tester, 'Replace with the backup');
            restoring.report?.call(100 * mb, 400 * mb);
          },
        );
        for (final (name, page) in [
          ('placing', const RestoreProgressScreen(progress: null)),
          ('restored', RestoreEndScreen.done(manifest, onContinue: () {})),
          ('undone', RestoreEndScreen.undone(onContinue: () {})),
          ('stuck', RestoreEndScreen.stuck(onContinue: () {})),
        ]) {
          screen(
            'backup-$name$suffix',
            page,
            textScale: scale,
            width: width,
            height: height,
          );
        }
      }
      screen(
        'corrections',
        const CorrectionsScreen(),
        overrides: _app(corrections: _corrections),
      );
      screen('corrections-empty', const CorrectionsScreen(), overrides: _app());
      screen('models', const ModelsScreen(), overrides: _app(), height: 1400);
      for (final (suffix, scale, width, height) in const [
        ('', 1.0, null, 3400.0),
        ('-1.5x', 1.5, null, 4800.0),
        ('-360-2x', 2.0, 360.0, 7200.0),
      ]) {
        screen(
          'licences$suffix',
          const LicencesScreen(),
          overrides: _app(),
          textScale: scale,
          width: width,
          height: height,
        );
        screen(
          'licence-text$suffix',
          const LicenceTextScreen(title: 'zlib', package: 'zlib'),
          overrides: _app(),
          textScale: scale,
          width: width,
        );
      }
      screen(
        'licences-loading',
        const LicencesScreen(),
        overrides: _app(licences: (ref) => Completer<Never>().future),
        height: 3400,
      );
      screen(
        'licences-failed',
        const LicencesScreen(),
        overrides: _app(
          licences: (ref) => throw StateError('Unable to load asset'),
        ),
        height: 3400,
      );

      // One tap per step, and none of them on a download.
      Future<void> goTo(WidgetTester tester, int step) async {
        for (var i = 1; i < step; i++) {
          final notNow = find.text('Not now');
          await tester.tap(
            notNow.evaluate().isEmpty ? find.byType(ActionButton) : notNow,
          );
          await tester.pump();
        }
      }

      const setUp = OnboardingScreen();
      // One lock for each: a prompt that was answered is not up any more.
      List<Override> settingUp(
        LockFixture fixture, {
        ModelBundle? speech,
        ModelBundle? summaries,
        ModelBundle? search,
      }) => [
        ..._app(speech: speech, summaries: summaries, search: search),
        appLockProvider.overrideWithValue(
          fixture.lock..lifecycleChanged(AppLifecycleState.resumed),
        ),
        preferencesStoreProvider.overrideWithValue(InMemoryPreferencesStore()),
      ];
      for (final (suffix, scale, width) in const [
        ('', 1.0, null),
        ('-360', 1.0, 360.0),
        ('-2x', 2.0, null),
        ('-360-2x', 2.0, 360.0),
      ]) {
        for (final (step, name) in const [
          (1, 'about'),
          (2, 'models'),
          (3, 'audio'),
        ]) {
          screen(
            'onboarding-$name$suffix',
            setUp,
            overrides: settingUp(
              LockFixture(),
              speech: _speechAbsent,
              summaries: _summaryAbsent,
              search: _searchAbsent,
            ),
            textScale: scale,
            width: width,
            // A small phone, where the action and what is above it compete.
            height: width == null ? null : 700,
            act: (tester) => goTo(tester, step),
          );
        }
        for (final (name, starts, answer) in [
          ('on', false, null),
          ('asking', true, null),
          ('cancelled', true, const AuthCancelled()),
          (
            'failed',
            true,
            PlatformDeviceAuthenticator.resultOf(
              LocalAuthExceptionCode.temporaryLockout,
            ),
          ),
          ('unavailable', false, null),
        ]) {
          final screenLock = name != 'unavailable';
          final fixture = LockFixture()..phone.screenLock = screenLock;
          screen(
            'onboarding-lock-$name$suffix',
            setUp,
            overrides: settingUp(fixture),
            textScale: scale,
            width: width,
            height: width == null ? null : 700,
            act: (tester) async {
              await goTo(tester, 3);
              await tester.pump();
              await tester.drag(
                find.byType(SingleChildScrollView),
                const Offset(0, -2000),
              );
              await tester.pump();
              if (!screenLock) return;
              await tester.tap(find.text('Off'));
              await tester.pump();
              if (starts) {
                await tester.tap(find.text('Start'));
                await tester.pump();
                await tester.pump();
              }
              if (answer != null) fixture.phone.answer(answer);
              await tester.pump();
              // What it says grew.
              await tester.drag(
                find.byType(SingleChildScrollView),
                const Offset(0, -2000),
              );
            },
          );
        }
      }
      for (final (suffix, scale, width) in const [
        ('', 1.0, null),
        ('-360', 1.0, 360.0),
        ('-360-1.5x', 1.5, 360.0),
      ]) {
        for (final (name, speech, summaries, search) in [
          ('loading', null, _summaryAbsent, _searchAbsent),
          (
            'downloading',
            _speechArriving,
            _summaryArriving,
            _searchArriving,
          ),
          ('speech-alone', _speechArriving, _summaryAbsent, _searchAbsent),
          ('failed', _speechReady, _summaryFailed, _searchReady),
          ('checking', _speechChecking, _summaryAbsent, _searchAbsent),
          ('speakers-failed', _speakersFailed, _summaryAbsent, _searchAbsent),
          ('all-here', _speechReady, _summaryReady, _searchReady),
          ('no-search', _speechAbsent, _summaryAbsent, null),
          ('no-summaries', _speechAbsent, null, null),
        ]) {
          screen(
            'onboarding-models-$name$suffix',
            setUp,
            overrides: settingUp(
              LockFixture(),
              speech: speech,
              summaries: summaries,
              search: search,
            ),
            textScale: scale,
            width: width,
            height: width == null ? null : 700,
            act: (tester) => goTo(tester, 2),
          );
        }
      }
      // The S23, with a gesture bar.
      screen(
        'onboarding-models-360x780',
        setUp,
        overrides: settingUp(
          LockFixture(),
          speech: _speechAbsent,
          summaries: _summaryAbsent,
          search: _searchAbsent,
        ),
        width: 360,
        height: 780,
        act: (tester) => goTo(tester, 2),
      );
      screen(
        'onboarding-models-downloading-360-2x',
        setUp,
        overrides: _app(
          speech: _speechArriving,
          summaries: _summaryFailed,
          search: _searchArriving,
        ),
        textScale: 2,
        width: 360,
        height: 1800,
        act: (tester) => goTo(tester, 2),
      );
      for (final (suffix, scale, width, height) in const [
        ('', 1.0, null, null),
        ('-360', 1.0, 360.0, 700.0),
        // All of it at once.
        ('-360-tall', 1.0, 360.0, 1100.0),
        ('-360-2x-tall', 2.0, 360.0, 2200.0),
      ]) {
        screen(
          'onboarding-audio-after$suffix',
          setUp,
          overrides: settingUp(LockFixture()),
          textScale: scale,
          width: width,
          height: height,
          act: (tester) async {
            await goTo(tester, 3);
            await tester.pump();
            await tester.ensureVisible(find.text('After recording'));
            await tester.pump();
            await tester.tap(find.text('After recording'));
            await tester.pump();
            await tester.drag(
              find.byType(SingleChildScrollView),
              const Offset(0, -2000),
            );
          },
        );
      }
      screen(
        'onboarding-audio-transcript-only',
        setUp,
        overrides: settingUp(LockFixture()),
        act: (tester) async {
          await goTo(tester, 3);
          await tester.tap(find.text('Transcript only'));
        },
      );
    });
  }
}

ModelBundle _bundle(
  List<ModelSpec> specs, {
  DownloadPhase? phase,
  double received = 0,
  String? message,
  bool here = false,
}) => ModelBundle([
  for (final spec in specs)
    ModelTile.overlay(
      ModelTile(status: here ? present(spec) : absent(spec)),
      phase == null
          ? null
          : ModelDownload(
              spec: spec,
              phase: phase,
              receivedBytes: (spec.totalBytes * received).round(),
              message: message,
            ),
    ),
]);

const _record = [sileroVad, parakeetTdt06bUltraInt8];
const _voices = [pyannoteSegmentation, camPlusPlusZhEn];
const _speech = [..._record, ..._voices];
final _speechReady = _bundle(_speech, here: true);
final _speechAbsent = _bundle(_speech);
final _speechArriving = _bundle(
  _speech,
  phase: DownloadPhase.downloading,
  received: 0.42,
);
final _speechChecking = _bundle(_speech, phase: DownloadPhase.verifying);
final _speakersFailed = ModelBundle([
  ..._bundle(_record, here: true).tiles,
  ..._bundle(
    _voices,
    phase: DownloadPhase.failed,
    message: 'No connection. Check it and try again.',
  ).tiles,
]);
final _summaryReady = _bundle([gemma4E2b], here: true);
final _summaryAbsent = _bundle([gemma4E2b]);
final _summaryArriving = _bundle(
  [gemma4E2b],
  phase: DownloadPhase.downloading,
  received: 0.08,
);
final _summaryFailed = _bundle(
  [gemma4E2b],
  phase: DownloadPhase.failed,
  message:
      "The download stopped and couldn't resume. Check your connection and "
      'try again.',
);
final _searchReady = _bundle([defaultSearchModel], here: true);
final _searchAbsent = _bundle([defaultSearchModel]);
final _searchArriving = _bundle(
  [defaultSearchModel],
  phase: DownloadPhase.downloading,
  received: 0.63,
);

/// The app with this archive in it, and nothing real underneath.
List<Override> _app({
  List<RecordingSummary>? recordings,
  bool loading = false,
  List<Note>? notes,
  List<TranscriptSegment>? segments,
  List<Speaker> speakers = _speakers,
  RecordUiState capture = const RecordIdle(),
  AskState ask = const AskIdle(),
  String answer = _answer,
  List<AskThreadSummary>? threads,
  bool threadsUnread = false,
  LlmReadiness askReadiness = LlmReadiness.ready,
  List<Correction> corrections = const [],
  List<FoundRecording> found = const [],
  List<FoundEntry> foundEntries = const [],
  List<WikiEntry>? people,

  /// Who the Index found in the recording that is open.
  List<EntryWithAliases> peopleIn = const [],
  PlaybackState? playback,
  IndexService? index,
  IndexState? indexing,
  IndexWait? wait,
  IndexEntryDetail? entry,
  EntryProse? prose,
  LlmReadiness readiness = LlmReadiness.ready,
  ModelBundle? speech,
  ModelBundle? summaries,
  ModelBundle? search,
  int strays = 0,
  List<ToDoNote>? toDos,
  Map<ToDoId, DateTime>? doneToDos,

  /// Whether the to-dos cannot be read.
  bool toDosUnread = false,
  Future<Map<String, List<LicenseEntry>>> Function(Ref ref)? licences,
  DateTime? lastBackup,
  bool namesFromCalendar = false,

  /// The online model Ask goes to, when it goes to one.
  _AskOnline? askOnline,

  /// The recording whose summary is being written.
  int? summarizing,
}) => [
  if (summarizing != null)
    summaryStatusProvider.overrideWith(
      (ref, id) => id == summarizing
          ? SummaryState(recordingId: id, status: SummaryStatus.running)
          : null,
    ),
  // Null is what the phone has not said yet for one, and no summaries on it for
  // the other, as in the app.
  speechSetupBundleProvider.overrideWith(
    (ref) => speech == null ? const Stream.empty() : Stream.value(speech),
  ),
  speechBundleProvider.overrideWith(
    (ref) => speech == null
        ? const Stream.empty()
        : Stream.value(
            ModelBundle([
              for (final tile in speech.tiles)
                if (_record.contains(tile.spec)) tile,
            ]),
          ),
  ),
  summaryBundleProvider.overrideWith((ref) => Stream.value(summaries)),
  searchBundleProvider.overrideWith((ref) => Stream.value(search)),
  modelTransfersProvider.overrideWithValue(_NoTransfers()),
  memoryProbeProvider.overrideWithValue(_Memory(askOnline?.ram ?? 8 * gb)),
  captureControllerProvider.overrideWith(() => _Capture(capture)),
  importControllerProvider.overrideWith(_NoImports.new),
  recordingRepositoryProvider.overrideWithValue(_Repository()),
  chunkDirectoryProvider.overrideWith((ref) async => Directory.systemTemp),
  embeddingQueueProvider.overrideWith((ref) async => null),
  llmReadinessProvider.overrideWithValue(readiness),
  askReadinessProvider.overrideWithValue(askReadiness),
  summaryServiceProvider.overrideWith((ref) async => null),
  cleanupServiceProvider.overrideWith((ref) async => null),

  recordingsProvider.overrideWith(
    (ref) => loading
        ? const Stream.empty()
        : Stream.value(recordings ?? _archive),
  ),
  archiveSearchProvider.overrideWithValue(_Search(found, foundEntries)),
  segmentsProvider.overrideWith((ref, id) => Stream.value(segments ?? _segments)),
  notesProvider.overrideWith((ref, id) => Stream.value(notes ?? _notes)),
  speakersInProvider.overrideWith((ref, id) => Stream.value(speakers)),
  allSpeakersProvider.overrideWith((ref) => Stream.value(_speakers)),
  utteranceBoundsProvider.overrideWith(
    (ref, id) => Stream.value(_boundsOf(id, recordings ?? _archive)),
  ),
  playbackControllerProvider.overrideWith2((id) => _Playback(id, playback)),

  askControllerProvider.overrideWith(() => _Ask(ask, answer)),
  askThreadsProvider.overrideWith(
    (ref) => threadsUnread
        ? Stream.error(StateError('not a database'))
        : Stream.value(threads ?? _threads),
  ),
  ...archiveOverrides(
    recordings: [for (final summary in _archive) summary.recording],
    entries: _people,
    notes: _notes,
    segments: _segments,
  ),

  ...indexOverrides(
    entries: people ?? _people,
    peopleIn: peopleIn,
    pendingSuggestions: people == null ? 1 : 0,
    state: indexing,
    service: index,
    wait: (ref) => wait,
  ),
  indexEntryDetailProvider.overrideWith(
    (ref, id) => Stream.value(entry ?? _amaranta),
  ),
  toDoNotesProvider.overrideWith(
    (ref) => toDosUnread
        ? Stream.error(StateError('not a database'))
        : Stream.value(toDos ?? _toDos),
  ),
  doneToDosProvider.overrideWith((ref) => Stream.value(doneToDos ?? _ticked)),
  if (prose != null)
    entryProseProvider.overrideWith2((id) => _Prose(id, prose)),

  settingsControllerProvider.overrideWith(() => StubController(_settings)),
  modelDownloadsProvider.overrideWith((ref) => Stream.value(const {})),
  preferencesProvider.overrideWith(
    (ref) => Stream.value(
      Preferences({
        ...backedUp(lastBackup).raw,
        if (namesFromCalendar) PreferenceKey.namesFromCalendar: 'true',
        if (askOnline != null) ...{
          PreferenceKey.agentBackend: askOnline.backend.stored,
          if (askOnline.summaries) PreferenceKey.onlineSummaries: 'true',
          PreferenceKey.onlineProvider: askOnline.provider.stored,
          PreferenceKey.serverAddress: ?askOnline.address,
          PreferenceKey.modelFor(askOnline.provider): ?askOnline.model,
          // Kept with the choice, as they are the first time a list has them.
          for (final entry
              in askOnline.server.listing ?? const <Map<String, Object?>>[])
            PreferenceKey.onlineModelName('${entry['id']}'):
                '${entry['display_name'] ?? entry['name']}',
        },
      }),
    ),
  ),
  ...(askOnline?.server ?? FakeModelServer()).overrides,
  embeddingCoverageProvider.overrideWith(
    (ref) => Stream.value(const EmbeddingCoverage(indexed: 4, total: 5)),
  ),
  searchIndexActionsProvider.overrideWith((ref) => FakeSearchIndex()),
  voiceCoverageProvider.overrideWith(
    (ref) => Stream.value(VoiceCoverage(total: 6 + strays, named: 4)),
  ),
  modelSelectionProvider.overrideWith(
    (ref, role) async => _settings.selections[role]!,
  ),
  speakerModelPathProvider.overrideWith((ref) async => null),
  voiceTidierProvider.overrideWithValue(FakeVoiceTidier(strays: strays)),
  voicesInUseProvider.overrideWith((ref) => false),
  correctionsProvider.overrideWith((ref) => Stream.value(corrections)),
  licencesProvider.overrideWith(licences ?? (ref) async => _licences),
];

const Map<String, List<LicenseEntry>> _licences = {
  'abseil-cpp': [LicenseEntryWithLineBreaks(['abseil-cpp'], _permissive)],
  'async': [LicenseEntryWithLineBreaks(['async'], _permissive)],
  'collection': [LicenseEntryWithLineBreaks(['collection'], _permissive)],
  'drift': [LicenseEntryWithLineBreaks(['drift'], _permissive)],
  'flutter_riverpod': [
    LicenseEntryWithLineBreaks(['flutter_riverpod'], _permissive),
  ],
  'LiteRT-LM third-party components': [
    LicenseEntryWithLineBreaks(['LiteRT-LM third-party components'], _permissive),
  ],
  'zlib': [
    LicenseEntryWithLineBreaks(['zlib'], _permissive),
    LicenseEntryWithLineBreaks(['zlib'], _permissive),
  ],
};

const String _permissive = '''
Copyright (c) 2026 The Example Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

   1. Redistributions of source code must retain the above copyright notice,
      this list of conditions and the following disclaimer.

   2. Redistributions in binary form must reproduce the above copyright
      notice in the documentation provided with the distribution.

      a. An app may show the notice on a screen of its own.

THIS SOFTWARE IS PROVIDED "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES ARE
DISCLAIMED.
''';

class _Capture extends CaptureController {
  _Capture(this._state);

  final RecordUiState _state;

  @override
  RecordUiState build() => _state;

  void fails(AppFailure failure) => state = RecordFailed(failure);

  @override
  ValueListenable<double> get level => const AlwaysStoppedAnimation(0.6);
}

class _Ask extends AskController {
  _Ask(this._state, String words) {
    answer.value = words;
  }

  final AskState _state;

  @override
  AskState build() => _state;
}

class _Playback extends PlaybackController {
  _Playback(super.recordingId, this._state);

  final PlaybackState? _state;

  @override
  PlaybackState build() =>
      _state ??
      const PlaybackReady(
        position: Duration(minutes: 3, seconds: 52),
        duration: Duration(minutes: 9, seconds: 30),
        playing: true,
      );
}

class _Search extends Fake implements ArchiveSearch {
  _Search(this._found, this._entries);

  final List<FoundRecording> _found;
  final List<FoundEntry> _entries;

  @override
  Future<ArchiveResults> search(
    String query, {
    required List<RecordingSummary> among,
  }) async => ArchiveResults(
    recordings: _found,
    total: _found.length,
    entries: _entries,
  );
}

/// Only that there is one.
class _Indexer extends Fake implements IndexService {}

/// The recordings nobody has read.
class _Unread extends Fake implements IndexRepository {
  _Unread(this.count);

  final int count;

  @override
  Future<List<int>> unindexedRecordingIds() async => [
    for (var id = 1; id <= count; id++) id,
  ];
}

class _Trouble extends OnlineSummaryTrouble {
  _Trouble(this._failure);

  final AppFailure _failure;

  @override
  AppFailure? build() => _failure;
}

class _Stopped extends SummariesStoppedNotifier {
  _Stopped(this._cause);

  final SummariesStopped _cause;

  @override
  SummariesStopped? build() => _cause;
}

class _Prose extends EntryProseController {
  _Prose(super.entryId, this._prose);

  final EntryProse _prose;

  @override
  EntryProse build() => _prose;
}

/// [page] over another, as it is in the app.
class _Pushed extends StatelessWidget {
  const _Pushed(this.page);

  final Widget page;

  @override
  Widget build(BuildContext context) => Navigator(
    onGenerateInitialRoutes: (_, _) => [
      for (final page in [const SizedBox(), page])
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => page),
    ],
  );
}

class _CalendarNames extends CalendarNamesController {
  _CalendarNames(this._names);

  final CalendarNames _names;

  @override
  CalendarNames build() => _names;
}

class _NoImports extends ImportController {
  @override
  Future<void> start() async {}
}

class _NoTransfers extends Fake implements ModelTransfers {
  @override
  Future<void> start() async {}
}

class _Memory extends Fake implements MemoryProbe {
  _Memory(this.total);

  final int total;

  @override
  Future<MemoryReading> read() async =>
      MemoryReading(totalBytes: total, availableBytes: total ~/ 2);
}

/// How far the online model is set up.
class _AskOnline {
  const _AskOnline(
    this.server, {
    this.provider = OnlineProvider.ownServer,
    this.backend = AgentBackend.online,
    this.address,
    this.model,
    this.ram = 8 * gb,
    this.summaries = false,
  });

  final FakeModelServer server;
  final OnlineProvider provider;
  final AgentBackend backend;
  final String? address;
  final String? model;
  final int ram;

  /// Whether it writes summaries too.
  final bool summaries;
}

class _Repository extends Fake implements RecordingRepository {
  @override
  Future<List<int>> recordingsInState(RecordingLifecycle state) async =>
      const [];

  @override
  Future<List<int>> pendingSummaries() async => const [];

  @override
  Future<void> purgeDeleted({
    required DateTime deletedBefore,
    required Directory audioHome,
  }) async {}
}

const _lockOn = {PreferenceKey.appLock: 'true'};

const _paused = RecordCapturing(
  CaptureState(
    status: CaptureStatus.paused,
    recordingId: 1,
    elapsed: Duration(minutes: 9, seconds: 30),
    heardAnything: true,
    inputRoute: InputRoute(InputKind.builtIn),
  ),
);

const _starting = RecordCapturing(
  CaptureState(status: CaptureStatus.starting, recordingId: 1),
);

const _interrupted = RecordCapturing(
  CaptureState(
    status: CaptureStatus.interrupted,
    recordingId: 1,
    elapsed: Duration(minutes: 9, seconds: 30),
    heardAnything: true,
    interruptionReason: 'Something else took the microphone.',
    inputRoute: InputRoute(InputKind.builtIn),
  ),
);

const _deferred = RecordCapturing(
  CaptureState(
    status: CaptureStatus.recording,
    mode: CaptureMode.deferred,
    recordingId: 1,
    elapsed: Duration(minutes: 9, seconds: 30),
    inputRoute: InputRoute(InputKind.builtIn),
  ),
);

const _deferredPaused = RecordCapturing(
  CaptureState(
    status: CaptureStatus.paused,
    mode: CaptureMode.deferred,
    recordingId: 1,
    elapsed: Duration(minutes: 9, seconds: 30),
    inputRoute: InputRoute(InputKind.builtIn),
  ),
);

/// Meant to be live, on a microphone at another rate than the one asked for.
const _deferredForMemory = RecordCapturing(
  CaptureState(
    status: CaptureStatus.recording,
    mode: CaptureMode.deferred,
    deferredForMemory: true,
    recordingId: 1,
    elapsed: Duration(minutes: 9, seconds: 30),
    effectiveSampleRate: 48000,
    resamplerEngaged: true,
    inputRoute: InputRoute(InputKind.bluetooth, name: 'Headset'),
  ),
);

const _capturing = RecordCapturing(
  CaptureState(
    status: CaptureStatus.recording,
    recordingId: 1,
    elapsed: Duration(minutes: 9, seconds: 30),
    heardAnything: true,
    inputRoute: InputRoute(InputKind.builtIn),
  ),
);

RecordingSummary _recording(
  int id,
  String title, {
  required DateTime at,
  required Duration length,
  required int turns,
  int speakers = 0,
  RecordingLifecycle state = RecordingLifecycle.ready,
  RecordingKind kind = RecordingKind.meeting,
  SummaryShape? shape,
  String? importedFrom,
  bool audioRetained = true,
  bool cleaned = true,
  int sampleRate = 16000,
  String? gist,
  bool owesSummary = false,
}) => RecordingSummary(
  segmentCount: turns,
  speakerCount: speakers,
  gist: gist,
  recording: Recording(
    id: id,
    uuid: 'screen-$id',
    title: title,
    // As in the archive, where nobody types one of these as a name.
    titleIsAuto: RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d$').hasMatch(title),
    startedAt: at,
    endedAt: at.add(length),
    duration: length,
    kind: kind,
    audioPath: '/recordings/screen-$id',
    audioRetained: audioRetained,
    audioBytes: length.inSeconds * 32000,
    asrModelId: parakeetTdt06bUltraInt8.id,
    effectiveSampleRate: sampleRate,
    state: state,
    errorMessage: null,
    importedFrom: importedFrom,
    llmModelId: cleaned ? gemma4E2b.id : null,
    summaryShape: shape,
    summaryPending: owesSummary,
  ),
);

final _archive = [
  _recording(
    1,
    'Kitchen renovation with the builder',
    at: DateTime(2026, 7, 21, 14, 5),
    length: const Duration(minutes: 9, seconds: 30),
    turns: 8,
    speakers: 2,
    gist: gistOf(_notes.first.body),
  ),
  _recording(
    2,
    'Standup',
    at: DateTime(2026, 7, 21, 9, 30),
    length: const Duration(minutes: 12),
    turns: 31,
    speakers: 2,
    state: RecordingLifecycle.transcribing,
  ),
  _recording(
    3,
    'Interview with Amaranta Villalobos about the harbour archive project',
    at: DateTime(2026, 7, 20, 16),
    length: const Duration(hours: 1, minutes: 14),
    turns: 96,
    speakers: 3,
    shape: SummaryShape.interview,
    importedFrom: 'harbour-interview.m4a',
    gist:
        'Amaranta explains how the harbour archive came to have four hundred '
        'photographs without dates, and which of the families who still live '
        'by the water might recognise the boats in them.',
  ),
  _recording(
    4,
    'Client call',
    at: DateTime(2026, 7, 20, 11, 15),
    length: const Duration(minutes: 31),
    turns: 4,
    state: RecordingLifecycle.failed,
  ),
  _recording(
    5,
    'Walk, pricing idea',
    at: DateTime(2026, 7, 20, 8, 40),
    length: const Duration(minutes: 6),
    turns: 3,
    speakers: 1,
    kind: RecordingKind.voiceNote,
    shape: SummaryShape.voiceNote,
    gist: 'Charge by the seat and not by the recording.',
  ),
];

/// An archive from before recordings were named and voices told apart: every
/// one called by its time, one voice at most, and the newest not summarised.
final _unnamed = [
  for (final (index, (minutes, gist)) in const [
    (1, null),
    (
      2,
      'The discussion focused on the order in which the kitchen is done, and '
          'whether the wall comes out before the new floor is laid.',
    ),
    (4, 'The conversation covered the price of the wide window.'),
    (
      18,
      'The speaker described how the harbour archive came to have four hundred '
          'photographs without dates, which of the families who still live by '
          'the water might recognise the boats in them, and who to call…',
    ),
    (3, 'Charge by the seat and not by the recording.'),
    (7, 'The discussion focused on who is on call over the holidays.'),
    (2, 'Buy screws, filler and a second tin of the grey paint.'),
    (5, 'The glazier needs the order by Friday to deliver in August.'),
  ].indexed)
    _recording(
      index + 1,
      timestampTitle(DateTime(2026, 7, 21, 15 - index, 6)),
      at: DateTime(2026, 7, 21, 15 - index, 6),
      length: Duration(minutes: minutes),
      turns: minutes * 4,
      speakers: index.isEven ? 1 : 0,
      gist: gist,
    ),
];

/// The same archive once its recordings have names, and kinds to filter by.
final _named = [
  for (final (index, (title, minutes, shape, gist)) in const [
    (
      'Order of work in the kitchen',
      2,
      SummaryShape.general,
      'The wall between the kitchen and the hall comes out before the new '
          'floor is laid, and the tiler comes last.',
    ),
    (
      'Price of the wide window',
      4,
      SummaryShape.general,
      'The wide window costs 400 more than the two narrow ones.',
    ),
    (
      'Harbour archive photographs',
      18,
      SummaryShape.interview,
      'Four hundred photographs came to the harbour archive without dates, '
          'and three families might recognise the boats in them.',
    ),
    (
      'Pricing by the seat',
      3,
      SummaryShape.voiceNote,
      'Charge by the seat and not by the recording.',
    ),
    (
      'On call over the holidays',
      7,
      SummaryShape.meeting,
      'Maya takes the first week and Devrim the second, and nobody is on call '
          'on the first of January.',
    ),
    (
      'Shopping for the hall',
      2,
      SummaryShape.voiceNote,
      'Buy screws, filler and a second tin of the grey paint.',
    ),
    (
      'Glazier',
      5,
      SummaryShape.general,
      'The glazier needs the order by Friday to deliver in August.',
    ),
  ].indexed)
    _recording(
      index + 1,
      title,
      at: DateTime(2026, 7, 21, 15 - index, 6),
      length: Duration(minutes: minutes),
      turns: minutes * 4,
      speakers: 1,
      shape: shape,
      gist: gist,
    ),
];

/// Named after their meetings from the start: one still going, one with nothing
/// to say under its name yet, one with its gist, and one cut at the longest.
final _fromCalendar = [
  _recording(
    1,
    'Kitchen renovation: weekly',
    at: DateTime(2026, 7, 21, 15),
    length: Duration.zero,
    turns: 12,
    state: RecordingLifecycle.recording,
  ),
  _recording(
    2,
    '1:1 Maya / Devrim',
    at: DateTime(2026, 7, 21, 13, 58),
    length: const Duration(minutes: 27),
    turns: 40,
    speakers: 2,
  ),
  _recording(
    3,
    'Harbour project',
    at: DateTime(2026, 7, 21, 11),
    length: const Duration(minutes: 48),
    turns: 61,
    speakers: 3,
    shape: SummaryShape.meeting,
    gist:
        'Four hundred photographs came to the harbour archive without dates, '
        'and three families might recognise the boats in them.',
  ),
  _recording(
    4,
    'Quarterly review of the harbour archive project with the families, the '
    'council',
    at: DateTime(2026, 7, 21, 9, 2),
    length: const Duration(hours: 1, minutes: 5),
    turns: 90,
    speakers: 1,
    shape: SummaryShape.meeting,
    gist: 'The council pays for the scanner, and the museum keeps the prints.',
  ),
];

/// Every state a row has beside the ones in [_archive] and [_working]: with a
/// name and without, with a strip and without.
final _rowStates = [
  _recording(
    1,
    timestampTitle(DateTime(2026, 7, 21, 14, 5)),
    at: DateTime(2026, 7, 21, 14, 5),
    length: const Duration(minutes: 9, seconds: 30),
    turns: 8,
    speakers: 2,
    gist: gistOf(_notes.first.body),
  ),
  _recording(
    2,
    timestampTitle(DateTime(2026, 7, 21, 13, 10)),
    at: DateTime(2026, 7, 21, 13, 10),
    length: const Duration(minutes: 12),
    turns: 31,
    speakers: 2,
  ),
  _recording(
    3,
    timestampTitle(DateTime(2026, 7, 21, 12, 20)),
    at: DateTime(2026, 7, 21, 12, 20),
    length: const Duration(minutes: 31),
    turns: 4,
    state: RecordingLifecycle.failed,
  ),
  // Its summary is being written.
  _recording(
    4,
    'Call with the plumber',
    at: DateTime(2026, 7, 21, 11, 5),
    length: const Duration(minutes: 27),
    turns: 9,
    speakers: 1,
    gist: 'The boiler can go where the washing machine is now.',
  ),
  _recording(
    5,
    'harbour-interview',
    at: DateTime(2026, 7, 21, 9, 40),
    length: const Duration(minutes: 6),
    turns: 3,
    speakers: 1,
    importedFrom: 'harbour-interview.m4a',
  ),
  _recording(
    6,
    'Client call',
    at: DateTime(2026, 7, 21, 8, 15),
    length: const Duration(minutes: 31),
    turns: 14,
    speakers: 2,
    state: RecordingLifecycle.failed,
  ),
];

/// Every way a row can be busy, and one that nobody has summarised.
final _working = [
  for (final (index, (title, state, turns)) in const [
    ('2026-07-21 14:05', RecordingLifecycle.recording, 12),
    ('2026-07-21 13:10', RecordingLifecycle.cleaning, 64),
    ('Standup', RecordingLifecycle.transcribing, 31),
    ('Call with the plumber', RecordingLifecycle.ready, 9),
    ('Client call', RecordingLifecycle.failed, 4),
  ].indexed)
    _recording(
      index + 1,
      title,
      at: DateTime(2026, 7, 21, 14 - index, 5),
      // None until it is stopped.
      length: Duration(minutes: index * 9),
      turns: turns,
      state: state,
      // Nor is any audio of its own, or a cleanup.
      audioRetained: state != RecordingLifecycle.recording,
      cleaned: state != RecordingLifecycle.recording,
    ),
];

/// What `window` finds: a title, what was said, and what was written.
final _found = [
  FoundRecording(
    summary: _recording(
      6,
      'Window measurements',
      at: DateTime(2025, 11, 3, 18, 20),
      length: const Duration(minutes: 2),
      turns: 2,
    ),
    excerpts: const [],
    more: 0,
  ),
  FoundRecording(
    summary: _archive.first,
    excerpts: [
      SaidExcerpt(
        _marked(
          'Sorry, I had to take that call. Where were we? The *windows*. I '
          'want the wide one over the sink, not the two narrow ones.',
        ),
        segmentId: 7,
        source: '5:52',
      ),
      WrittenExcerpt(
        _marked('Order the wide *window* by Friday'),
        source: 'to do',
      ),
      WrittenExcerpt(
        _marked(
          'The wall between the kitchen and the hall comes out before the new '
          'floor is laid. The wide *window* over the sink was chosen over the '
          'two narrow ones.',
        ),
        source: 'summary',
      ),
    ],
    more: 4,
  ),
  FoundRecording(
    summary: _archive[2],
    excerpts: [
      SaidExcerpt(
        _marked(
          'You can see the harbour office from that *window*, so it has to be '
          'after 1931.',
        ),
        segmentId: 70,
        source: '1:02:18',
      ),
    ],
    more: 0,
  ),
];

/// The same in an archive without names, one of them not summarised.
final _foundUnnamed = [
  FoundRecording(
    summary: _unnamed[2],
    excerpts: [
      WrittenExcerpt(
        _marked('The conversation covered the price of the wide *window*.'),
        source: 'summary',
      ),
    ],
    more: 2,
  ),
  FoundRecording(
    summary: _unnamed.first,
    excerpts: [
      SaidExcerpt(
        _marked('Remember to measure the *window* before the shop closes.'),
        segmentId: 3,
        source: '0:12',
      ),
    ],
    more: 0,
  ),
];

/// The excerpt the search would cut from this line, the matches in asterisks.
List<ExcerptSpan> _marked(String line) {
  var open = false;
  return excerptOf(
    line.replaceAllMapped(
      '*',
      (_) => (open = !open) ? matchStart : matchEnd,
    ),
  )!;
}

/// The first recording's own turns, and an invented rhythm for the rest: three
/// people in the interview, one on the walk, two elsewhere.
List<UtteranceBounds> _boundsOf(
  int recordingId,
  List<RecordingSummary> archive,
) {
  if (recordingId == 1) {
    return [
      for (final s in _segments)
        if (!s.isGap)
          UtteranceBounds(start: s.start, end: s.end, speakerId: s.speakerId),
    ];
  }
  final length = archive[recordingId - 1].recording.duration;
  final people = switch (recordingId) {
    3 => 3,
    5 => 1,
    _ => 2,
  };
  const rhythm = [7, 3, 11, 2, 5, 9, 4, 6, 13, 3];
  final unit = length ~/ 80;
  var at = unit;
  return [
    for (final (turn, units) in rhythm.indexed)
      UtteranceBounds(
        start: at,
        end: at += unit * units,
        speakerId: turn % people,
      ),
  ];
}

const _corrections = [
  Correction(wrong: 'amaranta villa lobos', right: 'Amaranta Villalobos'),
  Correction(wrong: 'load baring', right: 'load-bearing'),
  Correction(wrong: 'okonquo', right: 'Okonkwo'),
];

const _speakers = [
  Speaker(
    id: 1,
    uuid: 'speaker-1',
    displayName: 'Maya Okonkwo',
    isSelf: false,
    updateCount: 9,
    embeddingModelId: 'campplus-zh-en',
  ),
  Speaker(
    id: 2,
    uuid: 'speaker-2',
    displayName: 'Recognized Voice 2',
    isSelf: false,
    updateCount: 4,
    embeddingModelId: 'campplus-zh-en',
  ),
];

/// The same with one more voice that somebody named and one that nobody did.
final _splitSpeakers = [
  ..._speakers,
  for (final (id, name) in [(3, 'Tomasz Lindqvist-Oyelaran'), (4, 'Recognized Voice 5')])
    Speaker(
      id: id,
      uuid: 'speaker-$id',
      displayName: name,
      isSelf: false,
      updateCount: 2,
      embeddingModelId: 'campplus-zh-en',
    ),
];

final _segments = [
  for (final (i, (start, length, speaker, words)) in const [
    (
      4,
      38,
      1,
      'So the plan is to take the wall out first, before the new floor '
          'goes down, otherwise we are cutting into finished boards.',
    ),
    (
      46,
      62,
      2,
      'Right. The wall is not load-bearing, I checked the drawings, '
          'but there is a water pipe behind it that has to move.',
    ),
    (112, 22, 1, 'How long does moving the pipe take?'),
    (
      138,
      66,
      2,
      'Two days if the valve still closes. If it does not, we need '
          'the plumber for a third day and the water is off for the whole house.',
    ),
    (208, 14, 1, 'That is fine as long as we know the week before.'),
    (224, 124, null, ''),
    (
      352,
      84,
      1,
      'Sorry, I had to take that call. Where were we? The windows. '
          'I want the wide one over the sink, not the two narrow ones.',
    ),
    (
      440,
      76,
      2,
      'The wide one has an eight week lead time, so it has to be '
          'ordered by Friday to arrive before the plaster.',
    ),
    (520, 40, 1, 'Then order it. I will send you the measurements tonight.'),
  ].indexed)
    TranscriptSegment(
      id: i + 1,
      recordingId: 1,
      idx: i,
      start: Duration(seconds: start),
      end: Duration(seconds: start + length),
      text: words,
      cleanedText: null,
      confidence: null,
      isGap: speaker == null,
      source: SegmentSource.offline,
      speakerId: speaker,
    ),
];

/// The same conversation, where the second voice says who it is.
final _introduced = [
  _segments.first,
  TranscriptSegment(
    id: _segments[1].id,
    recordingId: 1,
    idx: 1,
    start: _segments[1].start,
    end: _segments[1].end,
    text:
        'Good to see you both. Hi, I’m Devrim from the building company, and '
        'I brought the drawings that Amaranta Villalobos-Okonkwo, Ines and '
        'Tomasz made of the wall and the pipe behind it.',
    cleanedText: null,
    confidence: null,
    isGap: false,
    source: SegmentSource.offline,
    speakerId: 2,
  ),
  ..._segments.skip(2),
];

/// The same conversation, with some of it under those two.
final _split = [
  for (final segment in _introduced)
    TranscriptSegment(
      id: segment.id,
      recordingId: segment.recordingId,
      idx: segment.idx,
      start: segment.start,
      end: segment.end,
      text: segment.text,
      cleanedText: null,
      confidence: null,
      isGap: segment.isGap,
      source: segment.source,
      speakerId: switch (segment.idx) {
        2 => 4,
        3 => 3,
        _ => segment.speakerId,
      },
    ),
];

final _named4 = [
  personOf('Devrim Aydin', aliases: ['Devrim']),
  personOf(
    'Amaranta Villalobos-Okonkwo of the harbour archive',
    aliases: ['Amaranta Villalobos-Okonkwo'],
  ),
  personOf('Ines'),
  personOf('Tomasz'),
];

Note _note(
  NoteKind kind,
  String body, {
  String? title,
  String? by,
  String? place,
}) => Note(
  id: kind.index,
  uuid: 'note-${kind.name}',
  recordingId: 1,
  title: title ?? kind.name,
  body: body,
  kind: kind,
  generatedBy: by ?? gemma4E2b.id,
  generatedOn: place,
  generatedAt: DateTime(2026, 7, 21, 14, 16),
  updatedAt: DateTime(2026, 7, 21, 14, 16),
);

final _notes = [
  _note(
    NoteKind.summary,
    'The wall between the kitchen and the hall comes out before the new floor '
    'is laid. It is not load-bearing, but a water pipe behind it has to move, '
    'which takes two or three days. The wide window over the sink was chosen '
    'over the two narrow ones.',
  ),
  _note(
    NoteKind.actionItems,
    'Order the wide window by Friday\n'
    'Maya sends the measurements tonight\n'
    'Give a week of notice before the water is turned off',
  ),
];

/// What several recordings asked for, the newest first: two meetings that name
/// people, one of them from before recordings were named, a voice note with a
/// dash in it that names nobody, and a line too long for a row.
final List<ToDoNote> _toDos = [
  for (final (recording, lines) in [
    (
      _shaped['meeting']!.of.recording,
      _shaped['meeting']!.notes.last.body,
    ),
    (
      _shaped['voice-note']!.of.recording,
      _shaped['voice-note']!.notes.last.body,
    ),
    (
      _recording(
        6,
        '2026-07-17 09:30',
        at: DateTime(2026, 7, 17, 9, 30),
        length: const Duration(minutes: 41),
        turns: 60,
      ).recording,
      'Maya — find out whether the photographs without dates can be shown to '
          'the families who still live by the water, and who has to agree to it '
          'first (before the summer holidays)\n'
          'Unassigned — book the small room for the next one\n'
          'Send the draft — by Friday\n'
          'Amaranta Villalobos — bring the two boxes from the harbour',
    ),
    (
      _recording(
        7,
        'Holiday cover',
        at: DateTime(2025, 12, 12, 15),
        length: const Duration(minutes: 18),
        turns: 22,
        shape: SummaryShape.meeting,
      ).recording,
      'Dev — write down who is on call\nMaya — return the spare keys',
    ),
  ])
    (
      recording: recording,
      note: _note(NoteKind.actionItems, lines),
    ),
];

final Map<ToDoId, DateTime> _ticked = {
  toDoId(1, 'Maya — send the measurements (tonight)'): DateTime(2026, 7, 21, 20),
  toDoId(7, 'Dev — write down who is on call'): DateTime(2026, 1, 3),
};

final _allTicked = {
  for (final toDo in ToDos.of(_toDos, done: const {}).all)
    toDo.id: DateTime(2026, 7, 22),
};

final _userNote = Note(
  id: 90,
  uuid: 'note-mine',
  recordingId: 1,
  title: 'My note',
  body:
      'He was not sure about the third day. Ask again on Thursday, before '
      'the plumber is booked.',
  kind: NoteKind.userNote,
  generatedBy: null,
  generatedAt: null,
  updatedAt: DateTime(2026, 7, 21, 15),
);

/// One with something to say on every line of its details.
final _imported = _recording(
  1,
  'Interview with Amaranta Villalobos',
  at: DateTime(2026, 7, 20, 16),
  length: const Duration(hours: 1, minutes: 14, seconds: 9),
  turns: 96,
  shape: SummaryShape.interview,
  importedFrom: 'harbour-archive-interview-final.m4a',
  sampleRate: 44100,
);

/// A summary in some of its shapes, each over a recording it suits.
final _shaped =
    <
      String,
      ({
        RecordingSummary of,
        List<Note> notes,
        List<TranscriptSegment> segments,
        List<Speaker> speakers,
      })
    >{
      'meeting': (
        of: _recording(
          1,
          'Moving the kitchen wall',
          at: DateTime(2026, 7, 21, 14, 5),
          length: const Duration(minutes: 9, seconds: 30),
          turns: 8,
          shape: SummaryShape.meeting,
        ),
        notes: [
          _notes.first,
          _note(
            NoteKind.keyPoints,
            'The wall comes out before the floor goes down\n'
            'One wide window over the sink, not two narrow ones',
            title: 'Decided',
          ),
          _note(
            NoteKind.actionItems,
            'Builder — order the wide window (by Friday)\n'
            'Maya — send the measurements (tonight)',
          ),
        ],
        segments: _segments,
        speakers: _speakers,
      ),
      'talk': (
        of: _recording(
          1,
          'How the Romans kept their roads dry',
          at: DateTime(2026, 7, 21, 10),
          length: const Duration(minutes: 48),
          turns: 2,
          shape: SummaryShape.talk,
        ),
        notes: [
          _note(
            NoteKind.summary,
            'A Roman road lasted because of what was under it. The lecture '
            'follows one road from the survey to the surface, and ends with '
            'why the parts that were repaired most often failed first.',
          ),
          _note(
            NoteKind.keyPoints,
            'Surveyors chose the driest line, not the shortest\n'
            'A raised bed let water run off to both sides\n'
            'Ditches mattered more than the paving above them\n'
            'Later repairs blocked the ditches, and the road sank',
            title: 'Key points',
          ),
        ],
        segments: _spoken(const [
          'Good morning. Today is about water, which is to say it is about '
              'roads.',
          'What you see on the surface is the least important part of it.',
        ]),
        speakers: [_speakers.first],
      ),
      'voice-note': (
        of: _recording(
          1,
          'Charging per seat instead of per project',
          at: DateTime(2026, 7, 20, 8, 40),
          length: const Duration(minutes: 2, seconds: 10),
          turns: 2,
          shape: SummaryShape.voiceNote,
        ),
        notes: [
          _note(
            NoteKind.summary,
            'Charging per seat would be easier to explain than charging per '
            'project, and small teams would pay less. The open question is '
            'what happens to the two clients on the old price.',
          ),
          _note(
            NoteKind.actionItems,
            'Work out the price for the two old clients\nAsk Marek on Friday',
          ),
        ],
        segments: _spoken(const [
          'Okay, thought about pricing again. What if it is per seat, not '
              'per project?',
          'I have to ask Marek on Friday what happens to the two old clients.',
        ]),
        speakers: [_speakers.first],
      ),
    };

extension on RecordingSummary {
  /// The same recording before anyone summarized it, still under the time it
  /// was made.
  RecordingSummary get unwritten => _unwrittenAs(owed: false);

  /// The same, with the summary still to be written.
  RecordingSummary get owed => _unwrittenAs(owed: true);

  RecordingSummary _unwrittenAs({required bool owed}) => _recording(
    recording.id,
    '2026-07-20 08:40',
    at: recording.startedAt,
    length: recording.duration,
    turns: segmentCount,
    owesSummary: owed,
  );
}

extension on TranscriptSegment {
  /// The same words as the [index]th thing said, [later] on.
  TranscriptSegment at(int index, Duration later) => TranscriptSegment(
    id: index + 1,
    recordingId: recordingId,
    idx: index,
    start: start + later,
    end: end + later,
    text: text,
    cleanedText: cleanedText,
    confidence: confidence,
    isGap: isGap,
    source: source,
    speakerId: speakerId,
  );
}

/// One voice, a sentence at a time.
List<TranscriptSegment> _spoken(List<String> lines, {int? by = 1}) => [
  for (final (i, line) in lines.indexed)
    TranscriptSegment(
      id: i + 1,
      recordingId: 1,
      idx: i,
      start: Duration(seconds: i * 50 + 2),
      end: Duration(seconds: i * 50 + 44),
      text: line,
      cleanedText: null,
      confidence: null,
      isGap: false,
      source: SegmentSource.offline,
      speakerId: by,
    ),
];

final _threads = [
  AskThreadSummary(
    id: 1,
    title: _asked,
    createdAt: DateTime(2026, 7, 21, 18, 2),
    updatedAt: DateTime(2026, 7, 21, 18, 6),
    turnCount: 2,
    firstAnswer: _answer,
    onlineWriters: const {OnlineProvider.anthropic},
  ),
  AskThreadSummary(
    id: 2,
    title: 'What did Amaranta say about the harbour photographs?',
    createdAt: DateTime(2026, 7, 20, 19, 40),
    updatedAt: DateTime(2026, 7, 20, 19, 41),
    turnCount: 1,
    firstAnswer:
        'That about four hundred of them have no date on the back '
        '($_interview:12), and that the families who still live by the water '
        'might recognise the boats. She wants to show the first in spring.',
  ),
  AskThreadSummary(
    id: 3,
    title: 'What did we agree on the price?',
    createdAt: DateTime(2026, 7, 20, 9, 12),
    updatedAt: DateTime(2026, 7, 20, 9, 14),
    turnCount: 3,
    firstAnswer: 'To charge by the seat and not by the recording, with',
    lastNotice: 'Stopped',
    onlineWriters: const {OnlineProvider.ownServer},
  ),
];

/// More than a screen of them.
final _manyThreads = [
  ..._threads,
  for (final (index, title) in const [
    'Who offered to look for the old floor plans?',
    'Has anybody said when the harbour office opens?',
    'What is still missing before the plaster?',
    'Which of the families had the boats?',
  ].indexed)
    AskThreadSummary(
      id: 10 + index,
      title: title,
      createdAt: DateTime(2026, 7, 18 - index, 10, 2),
      updatedAt: DateTime(2026, 7, 18 - index, 10, 4),
      turnCount: 1,
      firstAnswer: _answer,
    ),
];

const _asked = 'When does the wide window have to be ordered?';

/// The document of the kitchen recording: 4 is its summary, 7 a to-do, and the
/// talk starts at 10.
const _kitchen = 'recordings/2026-07-21/kitchen-renovation-with-the-builder.md';
const _interview =
    'recordings/2026-07-20/'
    'interview-with-amaranta-villalobos-about-the-harbour-archive.md';

const _answer =
    'By Friday. The wide window has an eight week lead time, and it has to '
    'arrive before the plaster is done ($_kitchen:17). Maya sends the '
    'measurements the same evening ($_kitchen:7).\n\n'
    '$_kitchen:17';

const _manySources =
    'Four people had something to order. The window goes first ($_kitchen:17), '
    'with the measurements for it ($_kitchen:18). The pipe comes before the '
    'floor ($_kitchen:11, $_kitchen:13). The rest is about photographs '
    '($_interview), about Maya (wiki/people/entry-3.md) and about a call '
    '(recordings/2026-07-19/call-with-the-glazier.md:4).';

const _longAnswer =
    'The wall between the kitchen and the hall comes out first, before the new '
    'floor is laid, so that nobody has to cut into finished boards '
    '($_kitchen:10). It is not load-bearing. The builder checked the drawings, '
    'but there is a water pipe behind it that has to move ($_kitchen:11).\n\n'
    'Moving the pipe takes two days if the valve still closes. If it does not, '
    'the plumber is needed for a third day and the water is off for the whole '
    'house ($_kitchen:13). Maya said that is fine as long as they know the '
    'week before.\n\n'
    'The wide window over the sink was chosen over the two narrow ones. It has '
    'an eight week lead time, so it has to be ordered by Friday to arrive '
    'before the plaster ($_kitchen:17). Maya sends the measurements the same '
    'evening.\n\n'
    'Nobody said what the window costs, or who pays for the third day if it is '
    'needed.';

List<TrailEntry> _trail(int steps) => [
  TrailEntry(id: '1', summary: 'most recent recordings', output: '5 results'),
  TrailEntry(id: '2', summary: 'search "window order"'),
  TrailEntry(
    id: '3',
    summary: 'read_file "/$_kitchen"',
    output: '18 lines',
  ),
  TrailEntry(id: '4', summary: 'read_file "/$_interview"', output: '96 lines'),
  TrailEntry(
    id: '5',
    summary: 'search "glazier"',
    output: 'No matches for "glazier".',
    isError: true,
  ),
].take(steps).toList();

AskAnswered _answeredNow({String? notice}) => AskAnswered(
  question: _asked,
  title: _asked,
  threadId: 1,
  trail: [
    for (final step in _trail(5))
      if (step.output == null)
        TrailEntry(id: step.id, summary: step.summary, output: '2 results')
      else
        step,
  ],
  answeredAt: DateTime(2026, 7, 21, 18, 2),
  notice: notice,
);

/// As long as a question can be and still be the title.
const _lengthy =
    'What did Amaranta say about the photographs with no date on the back, '
    'and who did she want to show them to?';

const _askedAtLength = AskFailed(
  question: _lengthy,
  title: _lengthy,
  message:
      'The language model stopped before it finished. Close other apps to '
      'free some memory, then try again.',
);

SavedAskTurn _keptTurn(
  int position,
  String question,
  String answer, {
  String provenance = defaultProvenance,
}) => SavedAskTurn(
  id: position + 1,
  threadId: 1,
  position: position,
  question: question,
  answer: answer,
  provenance: provenance,
  offDevice: provenance != defaultProvenance,
  askedAt: DateTime(2026, 7, 21, 18, 2 + position * 4),
  trail: const [
    AskStep(summary: 'search "window order"', output: '2 results'),
    AskStep(summary: 'read_file "/$_kitchen"', output: '18 lines'),
  ],
);

final _thread = AskViewing(
  threadId: 1,
  title: _asked,
  earlier: [
    _keptTurn(0, _asked, _answer),
    _keptTurn(
      1,
      'And who sends the measurements?',
      'Maya does, on the evening of the talk ($_kitchen:18).',
      provenance: 'ANSWER · WRITTEN BY ANTHROPIC',
    ),
  ],
);

final _threadByServer = AskViewing(
  threadId: 1,
  title: _asked,
  earlier: [
    _keptTurn(
      0,
      _asked,
      _answer,
      provenance:
          'ANSWER · WRITTEN BY '
          '${serverWriter(model: 'qwen3-30b-a3b-instruct-2507', host: '192.168.1.20:1234')}',
    ),
  ],
);

WikiEntry _person(int id, String name, [String? summary, String body = '']) => WikiEntry(
  id: id,
  uuid: 'entry-$id',
  kind: WikiKind.person,
  canonicalName: name,
  slug: 'entry-$id',
  summary: summary,
  body: body,
  speakerId: null,
  autoGenerated: true,
  generatedBy: summary == null ? null : gemma4E2b.id,
  sourceWatermark: 1,
  updatedAt: DateTime(2026, 7, 21),
);

final _people = [
  _person(
    1,
    'Amaranta Villalobos',
    'Runs the harbour archive. Looking for dates for about four hundred '
        'photographs.',
    '- Has about four hundred photographs with no date on the back.\n'
        '- Has the drawings from when the house was built.\n'
        '- Wants to show the first of them in the spring.',
  ),
  _person(2, 'Devrim Aydin'),
  _person(
    3,
    'Maya Okonkwo',
    'Renovating her kitchen this summer. Decides on the windows and the floor.',
  ),
];

final _foundEntries = [
  const FoundEntry(
    id: 3,
    kind: WikiKind.person,
    name: 'Maya Okonkwo',
    recordings: 6,
    alias: 'Maya from the window shop',
  ),
  const FoundEntry(
    id: 9,
    kind: WikiKind.topic,
    name: 'Windows for the kitchen',
    recordings: 1,
  ),
];

final _amaranta = _detailOf(_people.first);
final _unwritten = _detailOf(_person(1, 'Amaranta Villalobos'));
final _byHand = _detailOf(
  WikiEntry(
    id: 1,
    uuid: 'w1',
    kind: WikiKind.person,
    canonicalName: 'Amaranta Villalobos',
    slug: 'amaranta-villalobos',
    summary: 'My contact at the harbour archive.',
    body: '',
    speakerId: null,
    autoGenerated: false,
    generatedBy: null,
    sourceWatermark: null,
    updatedAt: DateTime(2026, 7, 21),
  ),
  newMentionCount: 1,
);

IndexEntryDetail _detailOf(WikiEntry entry, {int newMentionCount = 0}) =>
    IndexEntryDetail(
  entry: entry,
  aliases: const ['Ms Villalobos'],
  recordingCount: 2,
  mentions: [
    for (final (index, quote) in const [
      (2, 'About four hundred of them have no date on the back.'),
      (0, 'Amaranta has the drawings from when the house was built.'),
    ])
      WikiMention(
        entryId: 1,
        recordingId: _archive[index].recording.id,
        recordingTitle: _archive[index].recording.title,
        segmentId: null,
        startMs: null,
        excerpt: quote,
        occurredAt: _archive[index].recording.startedAt,
        relevance: 1,
      ),
  ],
  newMentionCount: newMentionCount,
  firstSeenAt: _archive[2].recording.startedAt,
);

final _settings = settingsState(
  statuses: [
    present(parakeetTdt06bUltraInt8),
    present(camPlusPlusZhEn),
    present(gemma4E2b),
    present(embeddingGemma300mQ8),
  ],
  audioBytes: 412 * (1 << 20),
);
