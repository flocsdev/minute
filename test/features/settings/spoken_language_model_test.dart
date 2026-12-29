/// Settings names the speech model for the language set on the same screen.
///
/// The language row writes a preference and the model row reads a list; if the
/// list is not read again, the screen goes on offering the model for the
/// language the user has just changed away from.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/model_transfers.dart';
import 'package:minute/features/settings/settings_controller.dart';
import 'package:minute/features/settings/ui/spoken_language_row.dart';

import '../../support/fakes.dart';
import '../../support/llm_fakes.dart';
import 'settings_fixtures.dart';

void main() {
  test('a new Spoken language changes the model Settings suggests', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final support = await Directory.systemTemp.createTemp('minute_language');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(paths, (_) async => support.path);
    final db = AppDatabase.memory();
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        memoryProbeProvider.overrideWithValue(FakeMemoryProbe()),
        modelTransfersProvider.overrideWith((ref) {
          final transfers = ModelTransfers(
            engine: FakeTransferEngine(),
            registry: ref.watch(modelRegistryProvider),
            sweepLegacyPartials: () async {},
          );
          ref.onDispose(transfers.dispose);
          return transfers;
        }),
        deviceLanguageProvider.overrideWithValue('en'),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
      messenger.setMockMethodCallHandler(paths, null);
      await support.delete(recursive: true);
    });

    String? suggested() => container
        .read(settingsControllerProvider)
        .value
        ?.obtainableFor(ModelRole.asr)
        .firstOrNull
        ?.spec
        .id;

    addTearDown(container.listen(settingsControllerProvider, (_, _) {}).close);
    await container.read(settingsControllerProvider.future);
    expect(suggested(), parakeetTdt06bUltraInt8.id);

    await container
        .read(preferencesStoreProvider)
        .put(PreferenceKey.spokenLanguage, 'ja');
    for (var i = 0; i < 100 && suggested() != senseVoiceSmallInt8.id; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(suggested(), senseVoiceSmallInt8.id);
  });

  testWidgets('the Settings row says the language also picks the model', (
    tester,
  ) async {
    await pumpSettings(
      tester,
      settingsState(statuses: [present(parakeetTdt06bUltraInt8)]),
    );
    await tester.tap(find.byType(SpokenLanguageRow));
    await tester.pumpAndSettle();
    expect(
      inSheet(find.textContaining('the language also decides which model')),
      findsOneWidget,
    );
  });
}
