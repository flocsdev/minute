/// Renders the images of both store listings.
///
///     flutter test tool/store_screenshots/render.dart
///
/// The screens are the app's own, laid out at the size of each device over an
/// invented archive, and written to `docs/store/screenshots/` at the exact
/// pixels each store takes. Not part of `flutter test`: it is outside `test/`.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/shell.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/features/agent/ui/ask_controller.dart';
import 'package:minute/features/agent/ui/ask_thread_view.dart';
import 'package:minute/features/capture/audio/audio_source.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/capture/capture_session.dart';
import 'package:minute/features/capture/ui/recording_screen.dart';
import 'package:minute/features/import/import_providers.dart';
import 'package:minute/features/library/minute_status.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/library/ui/minute_detail_screen.dart';
import 'package:minute/features/playback/playback_controller.dart';
import 'package:minute/features/settings/settings_controller.dart';
import 'package:minute/features/settings/ui/privacy_screen.dart';
import 'package:minute/features/todo/ui/to_do_screen.dart';
import 'package:minute/shared/motion.dart';

import '../../test/features/settings/settings_fixtures.dart';
import '../../test/support/ask.dart';
import '../../test/support/fake_model_server.dart';
import '../../test/support/index.dart';
import '../../test/support/render_screen.dart' show ThemedApp, loadAppFonts;
import 'invented_archive.dart';
import 'listing.dart';
import 'png.dart';
import 'poster.dart';

const _output = 'docs/store/screenshots';

/// One image of the set: what it says, and the screen that shows it.
typedef _Page = ({
  String slug,
  Copy Function(String owned) copy,
  Widget screen,
  RecordUiState capture,

  /// Gets to what the image is of, once the screen is up.
  Future<void> Function(WidgetTester tester)? act,
});

final List<_Page> _pages = [
  (
    slug: 'record',
    copy: (owned) => Copy(
      'Meeting notes\nthat stay on\nyour $owned.',
      'Recorded, transcribed and summarised right here.',
      stacked: 'Meeting\nnotes that\nstay on\nyour $owned.',
    ),
    screen: const RecordingScreen(),
    capture: RecordCapturing(
      CaptureState(
        status: CaptureStatus.recording,
        recordingId: kitchen.id,
        elapsed: kitchenTalkSoFar.last.end + const Duration(seconds: 1),
        heardAnything: true,
        inputRoute: const InputRoute(InputKind.builtIn),
      ),
    ),
    act: null,
  ),
  (
    slug: 'who-said-what',
    copy: (_) => const Copy(
      'Who said\nwhat.',
      'Every voice gets a colour. Name it once and Minute remembers.',
      stacked: 'Who\nsaid\nwhat.',
    ),
    screen: _Pushed(
      MinuteDetailScreen(
        recording: kitchen,
        initialView: DetailView.transcript,
      ),
    ),
    capture: const RecordIdle(),
    act: null,
  ),
  (
    slug: 'summary',
    copy: (_) => const Copy(
      'What was\ndecided.\nWhat you\npromised.',
      'A summary after every conversation.',
    ),
    screen: _Pushed(
      MinuteDetailScreen(recording: kitchen, initialView: DetailView.summary),
    ),
    capture: const RecordIdle(),
    act: _toTheSummary,
  ),
  (
    slug: 'ask',
    copy: (_) => const Copy(
      'Ask anything\nyou’ve ever\nrecorded.',
      'Answers point to the moment they came from.',
      stacked: 'Ask\nanything\nyou’ve ever\nrecorded.',
    ),
    screen: const AppShell(),
    capture: const RecordIdle(),
    act: _openAsk,
  ),
  (
    slug: 'to-do',
    copy: (_) => const Copy(
      'Every to-do,\nin one list.',
      'Collected from every conversation.',
      stacked: 'Every\nto-do, in\none list.',
    ),
    screen: const _Pushed(ToDoScreen()),
    capture: const RecordIdle(),
    act: null,
  ),
  (
    slug: 'private',
    copy: (_) => const Copy(
      'No account.\nNo server.\nNo audio sent.',
      'Speech recognition runs on the device.',
      stacked: 'No account.\nNo server.\nNo audio\nsent.',
    ),
    screen: const _Pushed(PrivacyScreen()),
    capture: const RecordIdle(),
    act: null,
  ),
];

/// Past the title and the strip, which the image before this one is of. A phone
/// is cut off by the edge of the image, and what was decided and promised would
/// be under it. A screen with room for all of it has nowhere to scroll.
Future<void> _toTheSummary(WidgetTester tester) async {
  final tab = find.text('Summary');
  final page = Scrollable.of(tester.element(tab)).position;
  final top = RenderAbstractViewport.of(
    tester.renderObject(tab),
  ).getOffsetToReveal(tester.renderObject(tab), 0).offset;
  const air = 20.0;
  if (page.maxScrollExtent >= top - air) page.jumpTo(top - air);
}

/// To the Ask tab, at the top of the thread. It opens at the latest question,
/// which leaves the one before it just out of sight.
Future<void> _openAsk(WidgetTester tester) async {
  // Not a tap: the tabs are below the edge of most images.
  tester
      .widget<Pressable>(
        find.ancestor(
          of: find.text('Ask').last,
          matching: find.byType(Pressable),
        ),
      )
      .onTap
      ?.call();
  await _settle(tester);
  final thread = tester.state<ScrollableState>(
    find
        .descendant(
          of: find.byType(AskThreadView),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  thread.position.jumpTo(thread.position.minScrollExtent);
}

void main() {
  setUpAll(loadAppFonts);

  for (final slot in slots) {
    final files = [
      for (final (index, page) in _pages.indexed)
        '${slot.folder}/${'${index + 1}'.padLeft(2, '0')}-${page.slug}.png',
    ];
    for (final (index, page) in _pages.indexed) {
      testWidgets(files[index], (tester) async {
        final shot = slot.shotFor(index);
        final app = _App(
          device: shot.device,
          overrides: _overrides(page.capture),
          home: page.screen,
        );
        await _write(
          tester,
          files[index],
          shot.pixels,
          slot.poster
              ? Poster(
                  layout: Layout(slot, index),
                  copy: page.copy(slot.owned),
                  app: app,
                )
              : FittedBox(
                  fit: BoxFit.fill,
                  child: SizedBox.fromSize(
                    size: shot.device.screen,
                    child: app,
                  ),
                ),
          act: () async => page.act?.call(tester),
        );
      });
    }
    testWidgets('${slot.folder}/_contact-sheet.png', (tester) async {
      final images = [for (final file in files) await _read(tester, file)];
      await _write(
        tester,
        '${slot.folder}/_contact-sheet.png',
        ContactSheet.sizeOf(images),
        ContactSheet(images),
      );
    });
  }

  testWidgets('google-play/feature-graphic.png', (tester) async {
    await _write(
      tester,
      'google-play/feature-graphic.png',
      FeatureGraphic.pixels,
      FeatureGraphic(
        icon: await _decode(tester, 'assets/brand/app-store-1024.png'),
      ),
    );
  });
}

Future<ui.Image> _read(WidgetTester tester, String name) =>
    _decode(tester, '$_output/$name');

Future<ui.Image> _decode(WidgetTester tester, String path) async {
  final image = await tester.runAsync(
    () async => decodeImageFromList(await File(path).readAsBytes()),
  );
  addTearDown(image!.dispose);
  return image;
}

/// Pumps [image] at one logical pixel to one of the file's, and writes it.
Future<void> _write(
  WidgetTester tester,
  String name,
  Size pixels,
  Widget image, {
  Future<void> Function()? act,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = pixels;
  addTearDown(tester.view.reset);

  final page = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: page,
      child: Directionality(textDirection: TextDirection.ltr, child: image),
    ),
  );
  await _settle(tester);
  if (act != null) {
    await act();
    await _settle(tester);
  }
  // An overflow or a missing provider is an image nobody may upload.
  expect(tester.takeException(), isNull);

  final boundary =
      page.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  // Rasterising is real work on another thread, which a test's fake clock
  // never lets finish.
  await tester.runAsync(() async {
    final raster = await boundary.toImage();
    expect(Size(raster.width.toDouble(), raster.height.toDouble()), pixels);
    final rgba = await raster.toByteData(format: ui.ImageByteFormat.rawRgba);
    final png = encodeOpaquePng(
      rgba!,
      width: raster.width,
      height: raster.height,
    );
    raster.dispose();
    final file = File('$_output/$name');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(png);
  });
}

/// Long enough for data to arrive and entrances to finish.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// The app at the size of its device, whatever the size of the image.
class _App extends StatelessWidget {
  const _App({
    required this.device,
    required this.overrides,
    required this.home,
  });

  /// No status bar is drawn. This is what the page needs under round corners.
  static const EdgeInsets _insets = EdgeInsets.symmetric(vertical: 14);

  final Device device;
  final List<Override> overrides;
  final Widget home;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQueryData(
      size: device.screen,
      padding: _insets,
      viewPadding: _insets,
      platformBrightness: Brightness.dark,
      // A still has no motion in it: the live block is drawn whole, and not
      // wherever its pulse happened to be.
      disableAnimations: true,
    ),
    child: ProviderScope(
      overrides: overrides,
      child: ThemedApp(brightness: Brightness.dark, home: home),
    ),
  );
}

/// [page] over another, so that it has the way back it has in the app.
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

/// The app with the invented archive in it, and nothing real underneath.
List<Override> _overrides(RecordUiState capture) {
  final live = capture is RecordCapturing;
  final settings = settingsState(
    statuses: [
      for (final model in [
        parakeetTdt06bUltraInt8,
        camPlusPlusZhEn,
        gemma4E2b,
        embeddingGemma300mQ8,
      ])
        present(model),
    ],
  );
  return [
    modelTransfersProvider.overrideWithValue(_NoTransfers()),
    memoryProbeProvider.overrideWithValue(_Memory()),
    captureControllerProvider.overrideWith(() => _Capture(capture)),
    importControllerProvider.overrideWith(_NoImports.new),
    recordingRepositoryProvider.overrideWithValue(_Repository()),
    chunkDirectoryProvider.overrideWith((ref) async => Directory.systemTemp),
    embeddingQueueProvider.overrideWith((ref) async => null),
    llmReadinessProvider.overrideWithValue(LlmReadiness.ready),
    askReadinessProvider.overrideWithValue(LlmReadiness.ready),
    summaryServiceProvider.overrideWith((ref) async => null),
    cleanupServiceProvider.overrideWith((ref) async => null),
    settingsControllerProvider.overrideWith(() => StubController(settings)),
    modelSelectionProvider.overrideWith(
      (ref, role) async => settings.selections[role]!,
    ),
    speakerModelPathProvider.overrideWith((ref) async => null),
    preferencesProvider.overrideWith(
      (ref) => Stream.value(const Preferences({})),
    ),
    // Refuses to be asked anything: no image is of an online model.
    ...FakeModelServer().overrides,

    recordingsProvider.overrideWith((ref) => Stream.value(const [])),
    segmentsProvider.overrideWith(
      (ref, id) => Stream.value(live ? kitchenTalkSoFar : kitchenTalk),
    ),
    notesProvider.overrideWith((ref, id) => Stream.value(kitchenNotes)),
    speakersInProvider.overrideWith((ref, id) => Stream.value(speakers)),
    allSpeakersProvider.overrideWith((ref) => Stream.value(speakers)),
    playbackControllerProvider.overrideWith2(_Playback.new),
    toDoNotesProvider.overrideWith((ref) => Stream.value(toDos)),
    doneToDosProvider.overrideWith((ref) => Stream.value(doneToDos)),
    ...indexOverrides(),

    askControllerProvider.overrideWith(_Ask.new),
    askThreadsProvider.overrideWith((ref) => Stream.value(const [])),
    // The names the sources are looked up under, and then each document whole:
    // the fixture gives every recording the same one.
    archiveOverrides(recordings: recordings).first,
    recordingDocumentProvider.overrideWith((ref, id) async => documentOf(id)),
  ];
}

class _Capture extends CaptureController {
  _Capture(this._state);

  final RecordUiState _state;

  @override
  RecordUiState build() => _state;

  @override
  ValueListenable<double> get level => const AlwaysStoppedAnimation(0.6);
}

class _Ask extends AskController {
  @override
  AskState build() {
    answer.value = latestAnswer;
    return asked;
  }
}

class _Playback extends PlaybackController {
  _Playback(super.recordingId);

  @override
  PlaybackState build() => PlaybackReady(
    position: const Duration(minutes: 2, seconds: 30),
    duration: kitchen.duration,
    playing: false,
  );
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
  @override
  Future<MemoryReading> read() async =>
      const MemoryReading(totalBytes: 8 * gb, availableBytes: 4 * gb);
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
