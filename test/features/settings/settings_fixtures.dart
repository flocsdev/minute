/// Shared set-up for the Settings widget tests.
///
/// The controller is replaced wholesale: the real one reaches for
/// `path_provider` and the filesystem, neither of which exists in a widget
/// test. Selections are resolved with the real `selectModel`, so what a row
/// says is what the app would actually do with these files.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/app/theme/theme.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_registry.dart';
import 'package:minute/core/models/model_selection.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/core/settings/preferences_store.dart';
import 'package:minute/features/calendar/calendar_port.dart';
import 'package:minute/features/library/recording_repository.dart';
import 'package:minute/features/library/voice_tidier.dart';
import 'package:minute/features/settings/licences.dart';
import 'package:minute/features/settings/settings_controller.dart';
import 'package:minute/features/settings/ui/settings_screen.dart';
import 'package:minute/features/speakers/stray_voices.dart';
import 'package:minute/features/speakers/voice_tidy_controller.dart';

import '../../support/fake_model_server.dart';
import '../../support/fakes.dart';

const int gb = 1 << 30;

ModelStatus present(ModelSpec spec, {bool available = true}) => ModelStatus(
  spec: spec,
  state: ModelState.verified,
  bytesOnDisk: spec.totalBytes,
  availableOnThisDevice: available,
);

ModelStatus absent(
  ModelSpec spec, {
  bool available = true,
  ModelState state = ModelState.absent,
  int bytesOnDisk = 0,
}) => ModelStatus(
  spec: spec,
  state: state,
  bytesOnDisk: bytesOnDisk,
  availableOnThisDevice: available,
);

/// A settings state for [statuses] on a phone with [totalRamBytes], every
/// selection resolved the way the app resolves it.
SettingsState settingsState({
  List<ModelStatus> statuses = const [],
  List<ModelTile>? tiles,
  int totalRamBytes = 8 * gb,
  Map<ModelRole, ModelChoice> choices = const {},
  int audioBytes = 0,
  String? languageCode = 'en',
}) {
  final allTiles = tiles ?? [for (final s in statuses) ModelTile(status: s)];
  final resolved = {
    for (final role in ModelRole.values)
      role: choices[role] ?? const AutomaticChoice(),
  };
  return SettingsState(
    tiles: allTiles,
    choices: resolved,
    selections: {
      for (final role in ModelRole.values)
        role: selectModel(
          role: role,
          choice: resolved[role]!,
          statuses: [for (final t in allTiles) t.status],
          totalRamBytes: totalRamBytes,
          languageCode: languageCode,
        ),
    },
    languageCode: languageCode,
    reading: MemoryReading(
      totalBytes: totalRamBytes,
      availableBytes: totalRamBytes ~/ 2,
    ),
    audioBytes: audioBytes,
    loading: false,
  );
}

/// Records what the screen asked for instead of touching disk or database.
class StubController extends SettingsController {
  StubController(this._state);

  final SettingsState _state;
  final List<(ModelRole, ModelChoice)> chosen = [];
  final List<String> downloaded = [];
  final List<String> removed = [];

  @override
  Future<SettingsState> build() async => _state;

  @override
  Future<void> choose(ModelRole role, ModelChoice choice) async {
    chosen.add((role, choice));
  }

  @override
  Future<void> download(ModelSpec spec) async => downloaded.add(spec.id);

  @override
  Future<void> remove(ModelSpec spec) async => removed.add(spec.id);
}

/// A controller that never answers, for the loading state.
class PendingController extends SettingsController {
  @override
  Future<SettingsState> build() => Completer<SettingsState>().future;
}

/// Pumps [home] over [state] into a viewport tall enough to hold all of it.
///
/// A `ListView` does not build what it cannot show, so `find.text` stops
/// finding content that is really there in the default 800px test viewport.
///
/// [hasKey] is a key for Anthropic; [server] holds those for the others.
Future<StubController> pumpSettings(
  WidgetTester tester,
  SettingsState state, {
  Widget home = const SettingsScreen(),
  double textScale = 1.0,
  Map<String, ModelDownload> downloads = const {},
  Preferences preferences = const Preferences.empty(),
  PreferencesStore? store,
  bool hasKey = false,
  SettingsController Function()? controller,
  EmbeddingCoverage coverage = const EmbeddingCoverage(indexed: 0, total: 0),
  SearchIndexActions? searchIndex,
  VoiceCoverage? voices,
  RecordingRepository? archive,
  ModelSpec speakerModel = camPlusPlusZhEn,
  FakeVoiceTidier? tidier,
  bool Function(Ref ref)? voicesInUse,
  Future<Map<String, List<LicenseEntry>>> Function(Ref ref)? licences,
  FakeCalendarPort? calendar,
  FakeModelServer? server,
}) async {
  final stub = StubController(state);
  final online = server ?? FakeModelServer();
  if (hasKey) await online.keyFor(anthropicOrigin).write('sk-ant-test');
  tester.view.physicalSize = const Size(400, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fakeModelTransfers(),
        modelDownloadsProvider.overrideWith((ref) => Stream.value(downloads)),
        settingsControllerProvider.overrideWith(controller ?? () => stub),
        // Both reach for the real database or the real keychain otherwise.
        preferencesProvider.overrideWith(
          (ref) => store?.watch() ?? Stream.value(preferences),
        ),
        if (store != null) preferencesStoreProvider.overrideWithValue(store),
        ...online.overrides,
        // Asks the platform otherwise.
        memoryReadingProvider.overrideWith((ref) async => state.reading!),
        // Looks for the files on disk otherwise.
        modelSelectionProvider.overrideWith(
          (ref, role) async =>
              state.selections[role] ?? ModelSelection.none(role),
        ),
        // Both read the database otherwise.
        embeddingCoverageProvider.overrideWith((ref) => Stream.value(coverage)),
        searchIndexActionsProvider.overrideWith(
          (ref) => searchIndex ?? FakeSearchIndex(),
        ),
        // Null is "no speaker model on the phone": the Voices row hides.
        voiceCoverageProvider.overrideWith((ref) => Stream.value(voices)),
        speakerModelSpecProvider.overrideWith((ref) async => speakerModel),
        voiceTidierProvider.overrideWithValue(tidier ?? FakeVoiceTidier()),
        voicesInUseProvider.overrideWith(voicesInUse ?? (ref) => false),
        // Asks the platform otherwise.
        calendarPortProvider.overrideWithValue(calendar ?? FakeCalendarPort()),
        licencesProvider.overrideWith(licences ?? (ref) async => const {}),
        // Read from [archive] when a test is about them.
        if (archive != null)
          recordingRepositoryProvider.overrideWithValue(archive)
        else
          correctionsProvider.overrideWith((ref) => Stream.value(const [])),
      ],
      child: MediaQuery(
        data: MediaQueryData.fromView(
          tester.view,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: MaterialApp(theme: MinuteTheme.light(), home: home),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return stub;
}

/// Scopes a finder to the open sheet.
///
/// The screen behind it names the same models, so an unscoped `find.text` is
/// ambiguous by design rather than by accident.
Finder inSheet(Finder finder) =>
    find.descendant(of: find.byType(BottomSheet).last, matching: finder);

/// The search index, as the delete confirm sees it.
class FakeSearchIndex implements SearchIndexActions {
  FakeSearchIndex({this.bytes = 0});

  final int bytes;
  final List<bool> released = [];

  @override
  Future<int> indexBytes() async => bytes;

  @override
  Future<void> releaseModel({required bool deleteIndex}) async =>
      released.add(deleteIndex);
}

/// An archive with [strays] in it, and what was asked of it.
class FakeVoiceTidier implements VoiceTidier {
  FakeVoiceTidier({
    int strays = 0,
    this.floor = const Duration(seconds: 8),
    this.tidyFails = false,
    this.undoFails = false,
  }) : _left = strays;

  final Duration? floor;
  final bool tidyFails;
  final bool undoFails;

  int _left;
  int tidied = 0;
  final List<TidiedVoices> undone = [];
  final _changes = StreamController<void>.broadcast(sync: true);

  StrayVoices get _strays => StrayVoices(
    ids: {for (var id = 1; id <= _left; id++) id},
    floor: floor,
  );

  @override
  Map<String, Duration> get floors => const {};

  @override
  Stream<StrayVoices> watch() async* {
    yield _strays;
    yield* _changes.stream.map((_) => _strays);
  }

  @override
  Future<TidiedVoices> tidy() async {
    if (tidyFails) throw StateError('disk full');
    tidied++;
    final removed = TidiedVoices(
      speakers: [
        for (final id in _strays.ids)
          SpeakerRow(
            id: id,
            uuid: 'spk-$id',
            displayName: 'Recognized Voice $id',
            isSelf: false,
            updateCount: 1,
            embedding: Uint8List(0),
            embeddingDim: 0,
            embeddingModelId: camPlusPlusZhEn.id,
            createdAt: 0,
            lastSeenAt: 0,
          ),
      ],
      samples: const [],
      lines: const {},
    );
    _left = 0;
    _changes.add(null);
    return removed;
  }

  @override
  Future<void> undo(TidiedVoices tidied) async {
    if (undoFails) throw StateError('disk full');
    undone.add(tidied);
    _left = tidied.count;
    _changes.add(null);
  }
}
