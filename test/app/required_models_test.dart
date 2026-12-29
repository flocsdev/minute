import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/memory_probe.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_downloader.dart';
import 'package:minute/core/models/model_registry.dart';
import 'package:path/path.dart' as p;

const _gb = 1 << 30;

/// Tells when a role has a model, without asking: reading a selection is what
/// would bring it up to date.
final class _Selected extends ProviderObserver {
  final Map<ModelRole, Completer<void>> _roles = {
    for (final role in ModelRole.values) role: Completer<void>(),
  };

  /// What is built on a selection hears of it microtasks later, hence the pump.
  Future<void> modelFor(ModelRole role) async {
    await _roles[role]?.future;
    await pumpEventQueue();
  }

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) {
    if (newValue case AsyncData(value: ModelSelection(:final role, spec: _?))) {
      if (_roles[role] case final waiting? when !waiting.isCompleted) {
        waiting.complete();
      }
    }
  }
}

/// What Record asks for, and which recogniser it uses.
///
/// The bug this pins: with SenseVoice deleted and another recogniser chosen,
/// pressing Record downloaded SenseVoice again — the required set was a
/// constant — and Automatic then preferred it, being the larger file, so the
/// recording was transcribed by the model the user had just thrown away.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support;
  late AppDatabase db;
  late ModelRegistry registry;

  /// The files at their exact sizes, sparse: the cheap check counts bytes, and
  /// the real thing is hundreds of megabytes.
  Future<void> place(ModelSpec spec) async {
    for (final asset in spec.assets) {
      final file = File(
        p.join(support.path, 'models', spec.id, asset.fileName),
      );
      await file.parent.create(recursive: true);
      final handle = await file.open(mode: FileMode.write);
      await handle.truncate(asset.expectedBytes);
      await handle.close();
    }
    await registry.markDownloaded(spec);
  }

  ProviderContainer container({
    Map<String, String> prefs = const {},
    Stream<Preferences>? prefsStream,
    String? deviceLanguage = 'en',
    List<ProviderObserver> observers = const [],
  }) {
    final c = ProviderContainer(
      observers: observers,
      overrides: [
        modelRegistryProvider.overrideWithValue(registry),
        memoryReadingProvider.overrideWith(
          (ref) async =>
              const MemoryReading(totalBytes: 8 * _gb, availableBytes: 4 * _gb),
        ),
        preferencesProvider.overrideWith(
          (ref) => prefsStream ?? Stream.value(Preferences(prefs)),
        ),
        deviceLanguageProvider.overrideWithValue(deviceLanguage),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// Lets the registry's change stream reach the providers.
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  /// Reads the preferences before anything asks, as the app has by the time
  /// anyone can press Record, and keeps them live as the shell does.
  Future<void> preferencesRead(ProviderContainer c) async {
    addTearDown(c.listen(preferencesProvider, (_, _) {}).close);
    await settle();
  }

  setUp(() async {
    support = await Directory.systemTemp.createTemp('minute_required');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => support.path,
        );
    db = AppDatabase.memory();
    registry = ModelRegistry(database: db, downloader: ModelDownloader());
  });

  tearDown(() async {
    await registry.dispose();
    await db.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await support.delete(recursive: true);
  });

  test('a chosen recogniser on disk is what Record asks for — not SenseVoice',
      () async {
    await place(moonshineTinyEnInt8);
    final c = container();

    final required = await c.read(requiredModelsProvider.future);

    expect(required, [sileroVad, moonshineTinyEnInt8]);
    expect(required, isNot(contains(senseVoiceSmallInt8)));
    // Deleted speaker models stay deleted.
    expect(required, isNot(contains(camPlusPlusZhEn)));
  });

  test('with nothing on disk and nothing chosen, the default', () async {
    // Two models, and neither writes text: cleanup is layered over the record,
    // so nobody fetches gigabytes before their first recording.
    expect(await container().read(requiredModelsProvider.future), [
      sileroVad,
      parakeetTdt06bUltraInt8,
    ]);
  });

  test('the default follows the phone, and the setting over it', () async {
    final japanese = container(deviceLanguage: 'ja');
    expect(await japanese.read(requiredModelsProvider.future), [
      sileroVad,
      senseVoiceSmallInt8,
    ]);

    final c = container(prefs: {PreferenceKey.spokenLanguage: 'ja'});
    await preferencesRead(c);
    expect(await c.read(requiredModelsProvider.future), [
      sileroVad,
      senseVoiceSmallInt8,
    ]);
  });

  test('a new Spoken language moves Automatic to the model for it', () async {
    await place(senseVoiceSmallInt8);
    await place(parakeetTdt06bUltraInt8);
    final prefs = StreamController<Preferences>();
    addTearDown(prefs.close);
    final c = container(prefsStream: prefs.stream);
    final keepAlive = c.listen(asrModelSpecProvider, (_, _) {});
    addTearDown(keepAlive.close);

    prefs.add(const Preferences.empty());
    await settle();
    expect(await c.read(asrModelSpecProvider.future), parakeetTdt06bUltraInt8);

    prefs.add(const Preferences({PreferenceKey.spokenLanguage: 'ko'}));
    await settle();
    expect(await c.read(asrModelSpecProvider.future), senseVoiceSmallInt8);
  });

  test('Record does not use the retired SenseVoice, pinned or not', () async {
    // Pinned was the bad case: selection refused the retired file, and the
    // fallback for "nothing selected" then handed the same pin straight back.
    await place(senseVoiceSmallInt8Sept2025);
    for (final prefs in <Map<String, String>>[
      const {},
      {ModelRole.asr.preferenceKey: senseVoiceSmallInt8Sept2025.id},
    ]) {
      final c = container(prefs: prefs);
      await preferencesRead(c);
      expect(await c.read(requiredModelsProvider.future), [
        sileroVad,
        parakeetTdt06bUltraInt8,
      ], reason: '$prefs');
    }
  });

  test('with nothing on disk, a pinned recogniser is the one fetched', () async {
    final c = container(
      prefs: {ModelRole.asr.preferenceKey: moonshineBaseEnInt8.id},
    );
    expect(await c.read(requiredModelsProvider.future), [
      sileroVad,
      moonshineBaseEnInt8,
    ]);
  });

  test('selection follows a delete and a download without a restart',
      () async {
    await place(senseVoiceSmallInt8);
    final c = container();
    final keepAlive = c.listen(asrModelSpecProvider, (_, _) {});
    addTearDown(keepAlive.close);
    expect(await c.read(asrModelSpecProvider.future), senseVoiceSmallInt8);

    await registry.remove(senseVoiceSmallInt8);
    await place(moonshineTinyEnInt8);
    await settle();

    expect(await c.read(asrModelSpecProvider.future), moonshineTinyEnInt8);
    expect(await c.read(requiredModelsProvider.future), [
      sileroVad,
      moonshineTinyEnInt8,
    ]);
  });

  test('Record reads fresh requirements with nothing listening in between',
      () async {
    // How the app reads it: `ref.read` at the tap, no listener in between.
    // A provider nobody listens to is paused, and a cached answer from the
    // first recording re-downloaded a model the user had since deleted.
    await place(sileroVad);
    await place(moonshineTinyEnInt8);
    final c = container();
    expect(await c.read(requiredModelsProvider.future), [
      sileroVad,
      moonshineTinyEnInt8,
    ]);

    await registry.remove(moonshineTinyEnInt8);
    await place(moonshineBaseEnInt8);
    await settle();

    expect(await c.read(requiredModelsProvider.future), [
      sileroVad,
      moonshineBaseEnInt8,
    ]);
    expect(
      (await c.read(asrModelPathsProvider.future))?.modelId,
      moonshineBaseEnInt8.id,
    );
  });

  test('a deleted speaker model is not handed to the recogniser', () async {
    await place(sileroVad);
    await place(moonshineTinyEnInt8);
    await place(camPlusPlusZhEn);
    final c = container();
    expect(
      (await c.read(asrModelPathsProvider.future))?.speakerModelPath,
      isNotNull,
    );

    await registry.remove(camPlusPlusZhEn);
    await settle();

    final paths = await c.read(asrModelPathsProvider.future);
    expect(paths?.modelId, moonshineTinyEnInt8.id);
    expect(paths?.speakerModelPath, isNull);
  });

  test('turn splitting is offered the files that are here, and its memory is '
      'asked for', () async {
    await place(sileroVad);
    await place(moonshineTinyEnInt8);
    await place(camPlusPlusZhEn);
    final c = container();

    final without = await c.read(asrModelPathsProvider.future);
    expect(without?.splitsTurns, isFalse);
    expect(
      without?.residentEstimateBytes,
      moonshineTinyEnInt8.asrFootprintEstimateBytes,
    );
    expect(await c.read(segmentationModelPathProvider.future), isNull);

    await place(pyannoteSegmentation);
    await settle();

    final withIt = await c.read(asrModelPathsProvider.future);
    expect(withIt?.splitsTurns, isTrue);
    expect(withIt?.turnSplitThreshold, camPlusPlusZhEn.turnSplitThreshold);
    expect(
      withIt?.residentEstimateBytes,
      moonshineTinyEnInt8.asrFootprintEstimateBytes +
          camPlusPlusZhEn.turnSplitResidentBytes!,
    );
    // Re-detect hears about it too, without a restart.
    expect(await c.read(segmentationModelPathProvider.future), isNotNull);

    // Deleted again: back to whole utterances, and still a recogniser.
    await registry.remove(pyannoteSegmentation);
    await settle();
    final after = await c.read(asrModelPathsProvider.future);
    expect(after?.splitsTurns, isFalse);
    expect(after?.speakerModelPath, isNotNull);
  });

  test('an unrelated download does not rebuild what is built on a selection',
      () async {
    await place(moonshineTinyEnInt8);
    final c = container();
    var notified = 0;
    final sub = c.listen(selectedModel(ModelRole.asr), (_, _) => notified++);
    addTearDown(sub.close);
    await c.read(selectedModel(ModelRole.asr));
    await settle();
    notified = 0;

    // A speaker model arriving re-runs every selection. The recogniser's
    // answer is the same, so nothing built on it — the cleanup service a live
    // recording holds, in the cleanup role's case — is torn down.
    await place(camPlusPlusZhEn);
    await settle();

    expect(notified, 0);
    expect(
      (await c.read(selectedModel(ModelRole.speakerEmbedding))).spec,
      camPlusPlusZhEn,
    );
  });

  group('models that arrive while the app runs are used by the first thing '
      'that asks', () {
    // As in the first run: the shell has already asked, there was nothing, and
    // nobody has listened since.
    late _Selected selected;
    ProviderContainer running() {
      selected = _Selected();
      final c = container(observers: [selected]);
      addTearDown(c.listen(currentSelectionsProvider, (_, _) {}).close);
      return c;
    }

    test('the speaker models: Record tells speakers apart', () async {
      final c = running();
      await preferencesRead(c);
      expect(await c.read(speakerAttributorProvider.future), isNull);

      await place(sileroVad);
      await place(pyannoteSegmentation);
      await place(camPlusPlusZhEn);
      await place(parakeetTdt06bUltraInt8);
      await selected.modelFor(ModelRole.speakerEmbedding);

      final speakers = await c.read(speakerAttributorProvider.future);
      expect(speakers?.embeddingModelId, camPlusPlusZhEn.id);
      // As measured for it, down to what makes a voice new.
      expect(
        speakers?.tuning.minimumEnrollShare,
        camPlusPlusZhEn.minimumEnrollShare,
      );
      expect(speakers?.tuning.ignoresMixedPieces, isTrue);
      final paths = await c.read(asrModelPathsProvider.future);
      expect(paths?.speakerModelPath, isNotNull);
      expect(paths?.splitsTurns, isTrue);
      expect(paths?.comparesHalves, isTrue);
      expect(paths?.withForcedLanguage('de').comparesHalves, isTrue);
      // Not something Record waits for or fetches.
      expect(await c.read(requiredModelsProvider.future), [
        sileroVad,
        parakeetTdt06bUltraInt8,
      ]);
    });

    test('the language model: the first recording is summarized', () async {
      final c = running();
      await preferencesRead(c);
      final path = modelPathProvider(ModelRole.summary);
      expect(await c.read(path.future), isNull);

      await place(gemma4E2b);
      await selected.modelFor(ModelRole.summary);
      expect(await c.read(path.future), isNotNull);
    });
  });
}
