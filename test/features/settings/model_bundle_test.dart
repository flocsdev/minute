import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_registry.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/features/settings/model_bundle.dart';
import 'package:minute/features/settings/model_state_line.dart';
import 'package:minute/features/settings/settings_controller.dart';

import 'settings_fixtures.dart';

const _speech = [sileroVad, parakeetTdt06bUltraInt8];

ModelDownload _at(
  ModelSpec spec,
  DownloadPhase phase, {
  int received = 0,
  String? message,
}) => ModelDownload(
  spec: spec,
  phase: phase,
  receivedBytes: received,
  message: message,
);

ModelTile _tile(ModelStatus status, [ModelDownload? live]) =>
    ModelTile.overlay(ModelTile(status: status), live);

/// Files that are on the phone when a test puts them there.
class _Registry extends Fake implements ModelRegistry {
  final Set<String> here = {};

  @override
  Stream<void> get changes => const Stream.empty();

  @override
  Future<ModelStatus> statusOf(ModelSpec spec, {int? deviceRamBytes}) async =>
      here.contains(spec.id) ? present(spec) : absent(spec);

  @override
  Future<List<ModelStatus>> statuses({int? deviceRamBytes}) async => [
    for (final spec in modelCatalog) await statusOf(spec),
  ];
}

/// Nothing under way until a test says so.
class _Transfers extends Fake implements ModelTransfers {
  _Transfers([Stream<Map<String, ModelDownload>>? downloads])
    : _downloads = downloads ?? Stream.value(const {});

  final Stream<Map<String, ModelDownload>> _downloads;

  @override
  Stream<Map<String, ModelDownload>> watch() => _downloads;
}

void main() {
  group('two files are one download', () {
    test('named after the recogniser, and priced for both', () {
      final bundle = ModelBundle([for (final s in _speech) _tile(absent(s))]);
      expect(bundle.phase, BundlePhase.absent);
      expect(bundle.main, parakeetTdt06bUltraInt8);
      expect(bundle.line.detail, 'Parakeet is a 642 MB download');
      expect(bundle.actionLabel, 'Download');
    });

    test('ready only when both are here', () {
      final one = ModelBundle([
        _tile(present(sileroVad)),
        _tile(absent(parakeetTdt06bUltraInt8)),
      ]);
      expect(one.phase, BundlePhase.absent);
      expect(one.needsDownload, isTrue);

      final both = ModelBundle([for (final s in _speech) _tile(present(s))]);
      expect(both.phase, BundlePhase.ready);
      expect(both.needsDownload, isFalse);
      expect(both.line.tag, 'READY');
    });

    test('progress counts the one that is already here', () {
      final half = parakeetTdt06bUltraInt8.totalBytes ~/ 2;
      final bundle = ModelBundle([
        _tile(present(sileroVad)),
        _tile(
          absent(parakeetTdt06bUltraInt8),
          _at(
            parakeetTdt06bUltraInt8,
            DownloadPhase.downloading,
            received: half,
          ),
        ),
      ]);
      expect(bundle.phase, BundlePhase.downloading);
      expect(bundle.progress.receivedBytes, sileroVad.totalBytes + half);
      expect(bundle.progress.totalBytes, bundle.totalBytes);
    });

    test('one that failed is said once the other has stopped arriving', () {
      final failed = _tile(
        absent(sileroVad),
        _at(sileroVad, DownloadPhase.failed, message: 'No connection.'),
      );
      expect(
        ModelBundle([
          failed,
          _tile(
            absent(parakeetTdt06bUltraInt8),
            _at(parakeetTdt06bUltraInt8, DownloadPhase.downloading),
          ),
        ]).phase,
        BundlePhase.downloading,
      );

      final stopped = ModelBundle([
        failed,
        _tile(present(parakeetTdt06bUltraInt8)),
      ]);
      expect(stopped.phase, BundlePhase.failed);
      expect(stopped.line.tag, 'FAILED');
      expect(stopped.line.tone, ModelTone.failed);
      expect(stopped.line.detail, 'No connection.');
      expect(stopped.actionLabel, 'Try again');
    });

    test('a connection that dropped is waited for, not failed', () {
      final bundle = ModelBundle([
        _tile(absent(gemma4E2bQ4), _at(gemma4E2bQ4, DownloadPhase.waiting)),
      ]);
      expect(bundle.phase, BundlePhase.downloading);
      expect(bundle.line.tag, 'WAITING');
    });

    test('with one part missing it is named and priced for that part', () {
      final bundle = ModelBundle([
        for (final spec in _speech) _tile(present(spec)),
        _tile(absent(pyannoteSegmentation)),
        _tile(absent(camPlusPlusZhEn)),
      ]);
      expect(bundle.phase, BundlePhase.absent);
      expect(bundle.line.detail, 'CAM++ is a 33 MB download');
    });

    test('one kept in part resumes, and a damaged one starts over', () {
      expect(
        ModelBundle([
          _tile(absent(gemma4E2bQ4, bytesOnDisk: 1 << 20)),
        ]).actionLabel,
        'Resume',
      );
      final damaged = ModelBundle([
        _tile(absent(gemma4E2bQ4, state: ModelState.corrupt)),
      ]);
      expect(damaged.phase, BundlePhase.failed);
      expect(damaged.actionLabel, 'Download again');
    });
  });

  test('a download that has just finished is never offered again', () async {
    final registry = _Registry();
    final downloads = StreamController<Map<String, ModelDownload>>();
    final seen = <BundlePhase>[];
    final subscription = watchBundle(
      const [gemma4E2bQ4],
      registry: registry,
      transfers: _Transfers(downloads.stream),
    ).listen((bundle) => seen.add(bundle.phase));

    Map<String, ModelDownload> at(DownloadPhase phase) => {
      gemma4E2bQ4.id: _at(gemma4E2bQ4, phase),
    };
    downloads.add(const {});
    await pumpEventQueue();
    downloads.add(at(DownloadPhase.downloading));
    await pumpEventQueue();
    downloads.add(at(DownloadPhase.verifying));
    await pumpEventQueue();
    registry.here.add(gemma4E2bQ4.id);
    downloads.add(const {});
    await pumpEventQueue();

    expect(seen, [
      BundlePhase.absent,
      BundlePhase.downloading,
      BundlePhase.verifying,
      BundlePhase.ready,
    ]);
    // At once, not when the next download reports.
    await subscription.cancel();
    expect(downloads.hasListener, isFalse);
    await downloads.close();
  });

  group('which models', () {
    ProviderContainer phone(int gigabytes, {bool runsSearch = true}) {
      final container = ProviderContainer(
        overrides: [
          modelRegistryProvider.overrideWithValue(_Registry()),
          modelTransfersProvider.overrideWithValue(_Transfers()),
          preferencesProvider.overrideWith(
            (ref) => Stream.value(const Preferences.empty()),
          ),
          deviceLanguageProvider.overrideWithValue('en'),
          searchModelRunsHereProvider.overrideWithValue(runsSearch),
          memoryReadingProvider.overrideWith(
            (ref) async => MemoryReading(
              totalBytes: gigabytes * gb,
              availableBytes: 2 * gb,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('summaries: the one this phone is offered by default', () async {
      final container = phone(8);
      container.listen(summaryBundleProvider, (_, _) {});
      final bundle = await container.read(summaryBundleProvider.future);
      expect(bundle?.main, defaultLlmFor(8 * gb));
      expect(bundle?.main.offeredByDefault, isTrue);
    });

    test('none on a phone too small for any', () async {
      final container = phone(4);
      container.listen(summaryBundleProvider, (_, _) {});
      expect(await container.read(summaryBundleProvider.future), isNull);
    });

    test('search: the one Settings suggests', () async {
      final container = phone(8);
      container.listen(searchBundleProvider, (_, _) {});
      final bundle = await container.read(searchBundleProvider.future);
      expect(bundle?.tiles.map((t) => t.spec), [defaultSearchModel]);
      expect(
        SettingsState(
          tiles: [ModelTile(status: absent(defaultSearchModel))],
        ).obtainableFor(ModelRole.search).first.spec,
        defaultSearchModel,
      );
    });

    test('no search on a processor that cannot run it, nor where nothing is '
        'answered on the phone', () async {
      for (final container in [phone(8, runsSearch: false), phone(4)]) {
        container.listen(searchBundleProvider, (_, _) {});
        expect(await container.read(searchBundleProvider.future), isNull);
      }
    });

    test('the first run: what Record needs, and the speaker models', () async {
      final container = phone(4);
      container.listen(speechSetupBundleProvider, (_, _) {});
      final setUp = await container.read(speechSetupBundleProvider.future);
      final required = await container.read(requiredModelsProvider.future);
      expect(setUp.tiles.map((t) => t.spec), {
        sileroVad,
        pyannoteSegmentation,
        defaultSpeakerModel,
        required.last,
      }, reason: 'smallest first, on the smallest phone too');
      expect(required.map((s) => s.kind), [ModelKind.vad, ModelKind.asr]);
    });

    test('speech: exactly what Record would fetch', () async {
      final container = ProviderContainer(
        overrides: [
          modelRegistryProvider.overrideWithValue(_Registry()),
          modelTransfersProvider.overrideWithValue(_Transfers()),
          requiredModelsProvider.overrideWith(
            (ref) async => const [sileroVad, senseVoiceSmallInt8],
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(speechBundleProvider, (_, _) {});
      final bundle = await container.read(speechBundleProvider.future);
      expect(bundle.tiles.map((t) => t.spec), const [
        sileroVad,
        senseVoiceSmallInt8,
      ]);
    });
  });
}
