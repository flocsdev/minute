/// Whose work Minute is built on, and the terms it comes under.
///
/// Flutter's [LicenseRegistry] is the one source of licence *texts*. Flutter
/// fills it from the LICENSE file of every package in the build, Minute's own
/// included; [registerBundledLicences] adds the few the app bundles that no
/// package declares. What a model's weights are licensed under is on the catalog
/// entry (`ModelSpec.licence`), because a model is downloaded and not shipped.
///
/// `THIRD_PARTY_NOTICES.md` says the same for a reader of the repository, and
/// `licences_test.dart` holds it to both.
library;

import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Minute's own entry: its name in `pubspec.yaml`, which is where Flutter gets
/// it from.
const String minutePackage = 'minute';

/// Something the app is built with that is worth naming, because a person would
/// not find it under its own name in a list of Dart packages.
class BundledSoftware {
  const BundledSoftware({
    required this.name,
    required this.licence,
    required this.purpose,
    required this.package,
    this.asset,
  });

  final String name;

  /// The licence's name. Its text is in the registry, under [package].
  final String licence;

  /// What it does in Minute.
  final String purpose;

  /// What its licence is filed under in the registry.
  final String package;

  /// Its text, for what no package in the build declares.
  final String? asset;
}

const List<BundledSoftware> bundledSoftware = [
  BundledSoftware(
    name: 'sherpa-onnx',
    licence: 'Apache 2.0',
    purpose: 'Runs speech recognition and tells speakers apart',
    package: 'sherpa_onnx',
  ),
  BundledSoftware(
    name: 'ONNX Runtime',
    licence: 'MIT',
    purpose: 'Runs the models sherpa-onnx loads',
    package: 'ONNX Runtime',
    asset: 'assets/licenses/onnxruntime.txt',
  ),
  BundledSoftware(
    name: 'LiteRT-LM',
    licence: 'Apache 2.0',
    purpose: 'Runs the language model that writes summaries and answers',
    package: 'LiteRT-LM',
  ),
  BundledSoftware(
    name: 'llama.cpp',
    licence: 'MIT',
    purpose: 'Runs search by meaning',
    package: 'llama.cpp',
    asset: 'assets/licenses/llama.cpp.txt',
  ),
  BundledSoftware(
    name: 'SQLite',
    licence: 'Public domain',
    purpose: 'Keeps the archive',
    package: 'sqlite',
  ),
  BundledSoftware(
    name: 'Instrument Sans',
    licence: 'SIL Open Font License 1.1',
    purpose: 'The typeface you are reading',
    package: 'Instrument Sans',
    asset: 'assets/licenses/instrument-sans.txt',
  ),
  BundledSoftware(
    name: 'JetBrains Mono',
    licence: 'SIL Open Font License 1.1',
    purpose: 'The typeface of times, sizes and labels',
    package: 'JetBrains Mono',
    asset: 'assets/licenses/jetbrains-mono.txt',
  ),
  BundledSoftware(
    name: 'Ghost Pepper',
    licence: 'MIT',
    purpose:
        "A Mac app by Matt Hartman. Several of Minute's algorithms were "
        'translated from it.',
    package: 'Ghost Pepper',
    asset: 'assets/licenses/ghost-pepper.txt',
  ),
];

/// Files the bundled texts in the registry. Called once, before `runApp`; no
/// text is read until somebody asks for the list.
void registerBundledLicences() => LicenseRegistry.addLicense(() async* {
  for (final software in bundledSoftware) {
    if (software.asset case final asset?) {
      yield LicenseEntryWithLineBreaks([
        software.package,
      ], await rootBundle.loadString(asset, cache: false));
    }
  }
});

/// Every licence text in the app, by the package it covers, in the order a
/// person looks a name up in.
///
/// Dropped when the last screen showing it closes: the texts are megabytes.
final licencesProvider =
    FutureProvider.autoDispose<Map<String, List<LicenseEntry>>>((ref) async {
      final byPackage = SplayTreeMap<String, List<LicenseEntry>>((a, b) {
        final byName = a.toLowerCase().compareTo(b.toLowerCase());
        return byName != 0 ? byName : a.compareTo(b);
      });
      await for (final entry in LicenseRegistry.licenses) {
        for (final package in entry.packages) {
          (byPackage[package] ??= []).add(entry);
        }
      }
      return byPackage;
    }, retry: (_, _) => null);

/// The names in [licences] that have no row of their own.
List<String> otherPackages(Map<String, List<LicenseEntry>> licences) {
  final named = {
    minutePackage,
    for (final software in bundledSoftware) software.package,
  };
  return [
    for (final package in licences.keys)
      if (!named.contains(package)) package,
  ];
}

/// [entry] as paragraphs, with a list item kept in one piece.
///
/// Flutter starts a new paragraph wherever the indent changes, so an item whose
/// second line hangs under its first word comes out as two, cut in the middle
/// of a sentence. A piece that begins in lower case after one that has not ended
/// is the rest of it, unless it is the next item: `b.`, `ii)`.
List<LicenseParagraph> licenceParagraphs(LicenseEntry entry) {
  final paragraphs = <LicenseParagraph>[];
  for (final next in entry.paragraphs) {
    final last = paragraphs.lastOrNull;
    if (last != null &&
        !last.text.endsWith('.') &&
        !last.text.endsWith(':') &&
        _continuation.hasMatch(next.text)) {
      paragraphs.last = LicenseParagraph(
        '${last.text} ${next.text}',
        last.indent,
      );
    } else {
      paragraphs.add(next);
    }
  }
  return paragraphs;
}

final RegExp _continuation = RegExp(r'^(?![a-z]{1,3}[.)])[a-z]');
