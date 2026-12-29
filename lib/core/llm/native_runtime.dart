/// What the llama.cpp inside this build can load, and on which processors.
///
/// Only search by meaning still runs on it. A GGUF is not universally loadable:
/// llama.cpp learns model formats over time, and the binary shipped inside this
/// app is pinned to one commit. [classifyLlamaLoadError] runs when a load
/// fails, and turns llama.cpp's own message into something a user can act on.
library;

import 'dart:io';

import '../result.dart';

/// The llama.cpp tag inside the AAR and the xcframework.
///
/// `llama_cpp_dart` pins llama.cpp per release as a git submodule; this is the
/// tag that pin resolves to for the exact version in `pubspec.yaml` (its
/// CHANGELOG states it per release). Re-check it on every bump: the package
/// version moving does not mean the engine did, and the reverse.
const String pinnedLlamaTag = 'b10182';

/// Must match the exact `llama_cpp_dart` pin in `pubspec.yaml`.
///
/// The binaries now arrive with the package itself — the Android build hook and
/// the SwiftPM binary target — so the pubspec is the thing that puts bytes on
/// disk, and a test asserts the two agree.
const String pinnedLlamaCppDartVersion = '0.9.0-dev.12';

/// The fragments llama.cpp puts in the message when it does not know a model.
///
/// Matched case-insensitively on the exception's string. Deliberately narrow:
/// misclassifying a genuine engine failure as "unsupported" would tell the user
/// to wait for an update that will not help them.
const List<String> _unsupportedMarkers = [
  'unknown model architecture',
  'unknown architecture',
  'unsupported model',
  'unsupported architecture',
  'unknown ftype',
  'unsupported quantization',
  'unknown quantization',
  'unsupported file type',
];

/// Turns a load failure into something the user can act on.
///
/// Pure and unit-tested, because the alternative is discovering which branch
/// fires by installing a 4 GB model on a phone.
AppFailure classifyLlamaLoadError(Object error, {required String displayName}) {
  final text = error.toString().toLowerCase();

  for (final marker in _unsupportedMarkers) {
    if (!text.contains(marker)) continue;
    return AppFailure(
      FailureKind.unsupportedModel,
      "This version of Minute can't run $displayName yet — its format needs a "
      'newer version of the engine than this build ships. The file is kept, so '
      'a later update will use it.',
      cause: error.toString(),
    );
  }

  return AppFailure(
    FailureKind.engineFailed,
    'The $displayName model could not be loaded.',
    cause: error.toString(),
  );
}

/// Whether this CPU can execute the llama.cpp build this app ships.
///
/// The Android CPU library is built for ARMv8.2 with the dot-product extension
/// (`tool/build_llama_aar.sh`) — 2.6× the prefill speed of the baseline build
/// on the same cores. A CPU without it does not run slowly; it dies with
/// SIGILL on the first matrix multiply, inside a worker isolate, taking a
/// recording in progress with it. So the search model is refused on such a
/// phone before anything is loaded. That is the Cortex-A73/A53 generation
/// (2017) and earlier.
///
/// Android reports the extension as `asimddp` in `/proc/cpuinfo`. Every Apple
/// chip that runs this app has it, and iOS links its own build anyway.
bool cpuSupportsNativeLlama({String? cpuInfo}) {
  if (cpuInfo == null && !Platform.isAndroid) return true;
  final String info;
  try {
    info = cpuInfo ?? File('/proc/cpuinfo').readAsStringSync();
  } on FileSystemException {
    // Unreadable is not evidence of an old CPU. Refusing every phone whose
    // vendor hides cpuinfo would be the worse mistake.
    return true;
  }
  final features = RegExp(
    r'^Features\s*:(.*)$',
    multiLine: true,
  ).allMatches(info).map((m) => m.group(1)!).toList();
  if (features.isEmpty) return true;
  // Every core must have it: the scheduler may run a thread on any of them.
  return features.every((line) => line.split(RegExp(r'\s+')).contains('asimddp'));
}

/// The failure for a phone [cpuSupportsNativeLlama] refuses.
const AppFailure cpuTooOldForLlama = AppFailure(
  FailureKind.unsupportedModel,
  "This phone's processor is too old for search by meaning. Ask still "
  'searches by the words that were said.',
);

