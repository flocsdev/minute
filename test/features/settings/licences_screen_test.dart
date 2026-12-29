/// Settings → Licences.
///
/// What is under test is that nobody owed a mention is left out: every model
/// the app offers, a retired one while its file is here, and the credit where
/// the licence asks for one. And that the part read from the app's files can be
/// slow, or fail, without taking the rest with it.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/settings/licences.dart';
import 'package:minute/features/settings/settings_controller.dart';
import 'package:minute/features/settings/ui/licences_screen.dart';
import 'package:minute/features/settings/ui/settings_parts.dart';

import '../../support/readings.dart';
import 'settings_fixtures.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    SettingsState? state,
    Future<Map<String, List<LicenseEntry>>> Function(Ref ref)? licences,
    double textScale = 1,
  }) async {
    await pumpSettings(
      tester,
      state ?? settingsState(),
      home: const LicencesScreen(),
      licences: licences ?? (ref) async => _licences,
      textScale: textScale,
    );
    // Taller than the shared helper's page: the packages come last.
    tester.view.physicalSize = const Size(400, 12000);
    await tester.pumpAndSettle();
  }

  testWidgets('opens from Settings, which already says which licence', (
    tester,
  ) async {
    await pumpSettings(tester, settingsState());

    expect(find.text('Apache 2.0, open source'), findsOneWidget);
    await tester.tap(find.text('Licences'));
    await tester.pumpAndSettle();

    expect(find.byType(LicencesScreen), findsOneWidget);
  });

  testWidgets('says what Minute is licensed under, and opens the text', (
    tester,
  ) async {
    await pump(tester);

    expect(
      find.textContaining('open source under the Apache License 2.0'),
      findsOneWidget,
    );
    await tester.tap(find.text('Read the licence'));
    await tester.pumpAndSettle();

    expect(find.text('Apache License 2.0'), findsOneWidget);
    expect(find.textContaining('Grant of Copyright License'), findsOneWidget);
  });

  testWidgets('names every model it offers, with its licence and credit', (
    tester,
  ) async {
    await pump(tester);

    for (final spec in modelCatalog.where((spec) => !spec.isRetired)) {
      expect(find.text(spec.displayName), findsOneWidget);
      expect(find.text(spec.licence.name), findsWidgets);
      if (spec.licence.credit case final credit?) {
        expect(find.text(credit), findsOneWidget);
      }
    }
    expect(find.text(parakeetTdt06bV3Int8.displayName), findsNothing);
  });

  testWidgets('leads with the models on this phone, retired ones included', (
    tester,
  ) async {
    await pump(
      tester,
      state: settingsState(
        statuses: [
          present(parakeetTdt06bV3Int8),
          present(gemma4E2b),
          absent(whisperBaseInt8),
        ],
      ),
    );

    double top(Finder finder) => tester.getTopLeft(finder).dy;
    final others = top(find.text('OTHER MODELS'));
    expect(findReadings(['MODELS ON THIS PHONE', '2']), findsOneWidget);
    expect(top(find.text(parakeetTdt06bV3Int8.displayName)), lessThan(others));
    expect(top(find.text(gemma4E2b.displayName)), lessThan(others));
    expect(top(find.text(whisperBaseInt8.displayName)), greaterThan(others));
  });

  testWidgets('names the software it is built with, and opens its text', (
    tester,
  ) async {
    await pump(tester);

    for (final software in bundledSoftware) {
      expect(find.text(software.name), findsOneWidget);
      expect(find.text(software.purpose), findsOneWidget);
    }
    await tester.tap(find.text('Ghost Pepper'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Translated from Swift.'), findsOneWidget);
  });

  testWidgets('a package opens every text it has, to select and copy', (
    tester,
  ) async {
    await pump(tester);

    expect(findReadings(['PACKAGES', '2']), findsOneWidget);
    await tester.tap(find.text('zlib'));
    await tester.pumpAndSettle();

    expect(find.byType(LicenceTextScreen), findsOneWidget);
    expect(find.text('LICENCE 1 OF 2'), findsOneWidget);
    expect(find.textContaining('The first notice.'), findsOneWidget);
    expect(find.textContaining('The second notice.'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.textContaining('The first notice.'),
        matching: find.byType(SelectableRegion),
      ),
      findsOneWidget,
    );
  });

  testWidgets('waits for the packages with the rest already there', (
    tester,
  ) async {
    await pump(tester, licences: (ref) => Completer<Never>().future);

    expect(find.byType(SkeletonBar), findsWidgets);
    expect(find.text('Parakeet'), findsOneWidget);
    expect(find.text('llama.cpp'), findsOneWidget);
  });

  testWidgets('a skeleton row is as tall as the row it stands for', (
    tester,
  ) async {
    for (final scale in const [1.0, 2.0]) {
      await pump(
        tester,
        licences: (ref) => Completer<Never>().future,
        textScale: scale,
      );
      final waiting = tester
          .getSize(
            find
                .ancestor(
                  of: find.byType(SkeletonBar).first,
                  matching: find.byType(Container),
                )
                .first,
          )
          .height;
      await tester.pumpWidget(const SizedBox());
      await pump(tester, textScale: scale);

      expect(
        waiting,
        tester
            .getSize(find.widgetWithText(SettingsNavRow, 'async'))
            .height,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('says so when the texts cannot be read, and keeps the rest', (
    tester,
  ) async {
    await pump(
      tester,
      licences: (ref) => throw StateError('Unable to load asset'),
    );

    expect(
      find.textContaining("Couldn't read the licence texts"),
      findsOneWidget,
    );
    expect(find.textContaining('Unable to load asset'), findsOneWidget);
    expect(find.text('Parakeet'), findsOneWidget);

    await tester.tap(find.text('llama.cpp'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining("Couldn't read the licence texts"),
      findsOneWidget,
    );
  });
}

const Map<String, List<LicenseEntry>> _licences = {
  'async': [
    LicenseEntryWithLineBreaks(['async'], 'A notice.'),
  ],
  'Ghost Pepper': [
    LicenseEntryWithLineBreaks(['Ghost Pepper'], 'Translated from Swift.'),
  ],
  minutePackage: [
    LicenseEntryWithLineBreaks([minutePackage], 'Grant of Copyright License.'),
  ],
  'zlib': [
    LicenseEntryWithLineBreaks(['zlib'], 'The first notice.'),
    LicenseEntryWithLineBreaks(['zlib'], 'The second notice.'),
  ],
};
