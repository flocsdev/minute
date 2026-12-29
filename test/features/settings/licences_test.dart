/// The licences Minute states, held to each other and to the files they name.
///
/// A licence is written down in three places a person can look: the catalog
/// entry, the Licences screen and `THIRD_PARTY_NOTICES.md`. The screen reads the
/// first; nothing but these tests holds the third to either.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/settings/licences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('THIRD_PARTY_NOTICES.md', () {
    final rows = [
      for (final line in File('THIRD_PARTY_NOTICES.md').readAsLinesSync())
        if (line.startsWith('| '))
          [for (final cell in line.split('|')) cell.trim()],
    ];

    /// The table row for [name], which is the text of the link that opens it.
    List<String> rowFor(String name) => rows.singleWhere(
      (cells) => cells[1].startsWith('[$name]('),
      orElse: () => fail('$name is not in THIRD_PARTY_NOTICES.md'),
    );

    for (final spec in modelCatalog.where((spec) => !spec.isRetired)) {
      test('states the licence of ${spec.displayName}', () {
        final cells = rowFor(spec.displayName);
        expect(cells[3], spec.licence.name);
        expect(cells[4], spec.licence.credit ?? '');
      });
    }

    test('lists no model the app no longer offers', () {
      final offered = {
        for (final spec in modelCatalog)
          if (!spec.isRetired) spec.displayName,
      };
      final header = rows.indexWhere((cells) => cells[1] == 'Model');
      final listed = [
        for (final cells in rows.skip(header + 1))
          RegExp(r'^\[(.+?)\]').firstMatch(cells[1])?.group(1),
      ];
      expect(listed.toSet(), offered);
      expect(listed, hasLength(offered.length));
    });

    for (final software in bundledSoftware.where(
      (software) => software.name != 'Ghost Pepper',
    )) {
      test('states the licence of ${software.name}', () {
        expect(rowFor(software.name)[3], software.licence);
      });
    }
  });

  test('a credit is given wherever the licence asks for one', () {
    for (final spec in modelCatalog) {
      final owed = const [
        'CC BY 4.0',
        'FunASR Model License v1.1',
        'Gemma Terms of Use',
      ].contains(spec.licence.name);
      expect(spec.licence.credit != null, owed, reason: spec.id);
    }
  });

  test('a list item with a hanging indent stays in one piece', () {
    const entry = LicenseEntryWithLineBreaks(['x'], '''
Conditions are met:

   1. Redistributions must retain the above notice,
      this list and the disclaimer.

      a. a clause of its own; or

      b. another.

   (b) A third.
''');

    expect([for (final p in licenceParagraphs(entry)) p.text], [
      'Conditions are met:',
      '1. Redistributions must retain the above notice, this list and the '
          'disclaimer.',
      'a. a clause of its own; or',
      'b. another.',
      '(b) A third.',
    ]);
  });

  group('the registry', () {
    setUp(LicenseRegistry.reset);
    tearDown(LicenseRegistry.reset);

    /// What Flutter itself files: the LICENSE of every package in the build.
    /// A test binding leaves it out, so it is read from the built asset.
    Future<Set<String>> flutterFiles() async {
      final bytes = await rootBundle.load('NOTICES.Z');
      final notices = utf8.decode(
        gzip.decode(Uint8List.sublistView(bytes)),
      );
      return {
        for (final entry in notices.split('\n${'-' * 80}\n'))
          ...entry.split('\n\n').first.split('\n'),
      };
    }

    test('has a text for everything the screen opens', () async {
      final texts = await flutterFiles();
      registerBundledLicences();
      await for (final entry in LicenseRegistry.licenses) {
        texts.addAll(entry.packages);
        expect(entry.paragraphs, isNotEmpty);
      }

      expect(texts, contains(minutePackage));
      for (final software in bundledSoftware) {
        expect(texts, contains(software.package), reason: software.name);
      }
    });

    test('groups by package, by name, with ours left out of the rest', () async {
      LicenseRegistry.addLicense(
        () => Stream.fromIterable(const [
          LicenseEntryWithLineBreaks(['zlib', 'Abseil'], 'shared'),
          LicenseEntryWithLineBreaks(['abacus'], 'one'),
          LicenseEntryWithLineBreaks(['zlib'], 'two'),
          LicenseEntryWithLineBreaks([minutePackage], 'ours'),
        ]),
      );
      registerBundledLicences();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.listen(licencesProvider, (_, _) {});

      final licences = await container.read(licencesProvider.future);

      expect(otherPackages(licences), ['abacus', 'Abseil', 'zlib']);
      expect(licences['zlib'], hasLength(2));
      expect(licences['Ghost Pepper'], hasLength(1));
    });
  });
}
