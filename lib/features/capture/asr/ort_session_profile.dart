/// onnxruntime session settings for the recogniser, through sherpa's provider
/// string.
///
/// **Why this exists.** onnxruntime's CPU memory arena is on by default. It
/// grows in large steps to fit the biggest activations it has seen and never
/// hands memory back, and Qwen3-ASR replays on the S23 grew to ~3.6 GB and were
/// killed in the foreground (`docs/eng/12-native-asr-runtime.md` §1). sherpa's
/// model configs have no field for it, but `GetSessionOptionsImpl`
/// (`sherpa-onnx/csrc/session.cc`, present since 1.13.8, checked again at 2.0.4) accepts a
/// provider of the form `cpu:/path/to/file.config` and reads `key=value` lines
/// from that file. That is the whole mechanism — no build of our own.
///
/// **The trap.** If that path does not open, sherpa calls `exit(-1)`. Not an
/// exception: the process ends, and a recording in progress with it. So the
/// file is written once, atomically, and [resolveAsrProvider] checks it exists
/// in the ASR isolate immediately before the native call — a file deleted in
/// between costs the setting, never the process.
///
/// Pure apart from [writeOrtConfig]; nothing here touches the FFI.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/models/model_catalog.dart' show OrtSessionProfile;

// The enum lives in the catalog, beside `AsrArchitecture`, because it is a
// property of a recogniser the catalog chooses per model. Re-exported so the
// code that writes and resolves the file needs one import.
export '../../../core/models/model_catalog.dart' show OrtSessionProfile;

/// The lines sherpa reads, or null for [OrtSessionProfile.stock].
///
/// [debug] adds sherpa's own `DEBUG=1`, which logs every key it read — the
/// one way to see on a device that the file was actually honoured, rather than
/// concluding from an unchanged memory curve that the arena saves nothing.
String? renderOrtConfig(OrtSessionProfile profile, {bool debug = false}) {
  if (profile == OrtSessionProfile.stock) return null;

  final level = profile.index;
  final lines = <String>[
    '# Written by Minute. See lib/features/capture/asr/ort_session_profile.dart.',
    'EnableCpuMemArena=0',
    if (level >= OrtSessionProfile.arenaOffNoPattern.index)
      'EnableMemPattern=0',
    // Keys from onnxruntime_session_options_config_keys.h; sherpa strips the
    // `SessionConfig.` prefix and passes the rest to AddConfigEntry.
    if (level >= OrtSessionProfile.lean.index)
      'SessionConfig.session.use_device_allocator_for_initializers=1',
    if (level >= OrtSessionProfile.leanest.index)
      'SessionConfig.session.disable_prepacking=1',
    if (debug) 'DEBUG=1',
  ];
  return '${lines.join('\n')}\n';
}

/// True when sherpa will read [path] as the path we meant.
///
/// `SplitProviderAndConfig` splits on the **first** `:` and trims both
/// halves, so a path containing a colon, or starting or ending in whitespace,
/// would be opened as a different file — and a file that does not open is an
/// `exit(-1)`. Inner spaces are fine: iOS's `Application Support` has one.
bool isUsableOrtConfigPath(String path) =>
    path.isNotEmpty &&
    p.isAbsolute(path) &&
    !path.contains(':') &&
    path.trim() == path;

/// The provider string for the recogniser's sessions.
///
/// Called in the ASR isolate, right before the recogniser is built. Anything
/// short of a file that exists at a usable path falls back to plain `cpu`:
/// the setting is an optimisation, and the alternative is sherpa ending the
/// process. [exists] is injectable so this is testable without a filesystem.
String resolveAsrProvider(
  String? configPath, {
  bool Function(String path)? exists,
}) {
  if (configPath == null) return 'cpu';
  if (!isUsableOrtConfigPath(configPath)) return 'cpu';
  final present = (exists ?? (path) => File(path).existsSync())(configPath);
  return present ? 'cpu:$configPath' : 'cpu';
}

/// Writes [profile]'s file into [directory] and returns its path, or null for
/// [OrtSessionProfile.stock].
///
/// One file per profile and debug flag, written to a temporary name and
/// renamed, so a reader never sees a half-written file and switching profiles
/// never edits a file a load might be reading.
Future<String?> writeOrtConfig(
  Directory directory,
  OrtSessionProfile profile, {
  bool debug = false,
}) async {
  final contents = renderOrtConfig(profile, debug: debug);
  if (contents == null) return null;

  await directory.create(recursive: true);
  final name = 'ort-cpu-${profile.name}${debug ? '-debug' : ''}.config';
  final target = File(p.join(directory.path, name));
  if (target.existsSync() && await target.readAsString() == contents) {
    return target.path;
  }

  final temp = File('${target.path}.tmp');
  await temp.writeAsString(contents, flush: true);
  await temp.rename(target.path);
  return target.path;
}
