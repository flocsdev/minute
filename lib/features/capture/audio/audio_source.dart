/// The microphone, behind an interface.
///
/// `record` cannot run in a unit test — it is a platform channel — so the
/// capture pipeline talks to this instead and a fake stands in. That is the
/// same seam that keeps the pipeline isolate-location-agnostic
/// (`docs/eng/02-architecture.md` §4 rule 7).
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart' as session;
import 'package:record/record.dart';

import '../../../core/logging.dart';
import 'input_route.dart';

export 'input_route.dart' show InputKind, InputRoute;

/// The Android microphone mode recordings are made with.
///
/// `--dart-define=MINUTE_ANDROID_SOURCE=camcorder|unprocessed|mic` replaces the
/// default for one build. It exists to measure the sources against each other
/// on a phone lying on a table (`docs/eng/13-capture-quality-plan.md` §6). Once
/// they are measured, the best one becomes the default and this goes.
final AndroidAudioSource androidAudioSource = androidAudioSourceFrom(
  const String.fromEnvironment('MINUTE_ANDROID_SOURCE'),
);

const AndroidAudioSource _defaultAndroidAudioSource =
    AndroidAudioSource.voiceRecognition;

/// The source called [name], or the default for an empty or unknown one.
AndroidAudioSource androidAudioSourceFrom(String name) {
  if (name.isEmpty) return _defaultAndroidAudioSource;
  for (final source in const [
    AndroidAudioSource.camcorder,
    AndroidAudioSource.unprocessed,
    AndroidAudioSource.mic,
    AndroidAudioSource.voiceRecognition,
  ]) {
    if (source.name == name) return source;
  }
  logWarning(
    'capture',
    'MINUTE_ANDROID_SOURCE "$name" is not a source; '
        'using ${_defaultAndroidAudioSource.name}',
  );
  return _defaultAndroidAudioSource;
}

/// What the `input:` log line adds about [source]: nothing for the default.
String androidAudioSourceNote(AndroidAudioSource source) =>
    source == _defaultAndroidAudioSource ? '' : ' (source ${source.name})';

/// Something took the microphone away, or gave it back.
enum CaptureInterruption {
  /// A phone call, another app, or the OS. Audio has stopped.
  began,

  /// The interrupting event finished. **This is not permission to resume** —
  /// the user presses Resume (`docs/eng/04-audio-capture.md` §4 rule 2).
  ended,

  /// Headphones unplugged or Bluetooth dropped. Recording continues on the new
  /// route, but the sample rate may have just changed underneath us.
  routeChanged,
}

/// A live stream of little-endian 16-bit PCM.
abstract interface class AudioSource {
  /// Asks for the microphone. False means refused; the caller explains and
  /// routes to Settings rather than dead-ending.
  Future<bool> ensurePermission();

  /// Interruptions and route changes, observed only.
  ///
  /// `record` 7 owns the `AVAudioSession`; configuring the category through
  /// `audio_session` would fight it for ownership. This stream exists so the
  /// UI can say *why* recording paused.
  Stream<CaptureInterruption> get interruptions;

  /// Starts streaming.
  ///
  /// [onEffectiveSampleRate] fires **only when the platform disagreed** with
  /// [sampleRate], and may fire after audio is already flowing — see
  /// `docs/eng/04-audio-capture.md` §2. Silence means the request was honored.
  Future<Stream<Uint8List>> start({
    required int sampleRate,
    required void Function(int effectiveSampleRate) onEffectiveSampleRate,
  });

  /// Stops delivering audio without releasing the microphone session.
  Future<void> pause();

  /// Resumes after [pause]. Only ever called from an explicit user action.
  Future<void> resume();

  /// The microphone in use, or null when the platform cannot say.
  ///
  /// Read-only, like [interruptions]: it asks, it never selects a device.
  Future<InputRoute?> currentInput();

  Future<void> stop();

  Future<void> dispose();
}

/// [AudioSource] over the `record` plugin.
class RecordAudioSource implements AudioSource {
  RecordAudioSource({AudioRecorder? recorder})
    : _recorder = recorder ?? AudioRecorder();

  final AudioRecorder _recorder;
  final _interruptions = StreamController<CaptureInterruption>.broadcast();
  StreamSubscription<session.AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _noisySub;

  @override
  Stream<CaptureInterruption> get interruptions => _interruptions.stream;

  @override
  Future<bool> ensurePermission() => _recorder.hasPermission();

  @override
  Future<Stream<Uint8List>> start({
    required int sampleRate,
    required void Function(int effectiveSampleRate) onEffectiveSampleRate,
  }) async {
    await _observeInterruptions();

    // Registered before startStream: the callback can fire as soon as the
    // platform settles on a configuration, and missing it means resampling the
    // wrong way for the first buffers.
    await _recorder.setOnConfigChanged((config) {
      logInfo(
        'capture',
        'platform adjusted config to ${config.sampleRate} Hz '
            '/ ${config.numChannels} ch',
      );
      onEffectiveSampleRate(config.sampleRate);
    });

    return _recorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: sampleRate,
        numChannels: 1,
        // Off, both, since decision M21. On iOS echo cancellation switches on
        // the voice-processing I/O unit: the phone-call path, tuned for a mouth
        // at the microphone, which suppresses a voice across the table. On
        // Android it attaches an AcousticEchoCanceler with nothing playing to
        // cancel, and noise suppression puts back exactly what the
        // VOICE_RECOGNITION source is required to arrive without. The
        // recognisers are trained on noisy speech; they are not trained on
        // suppression artefacts.
        echoCancel: false,
        noiseSuppress: false,
        // AGC continuously rescales the signal. Fine for intelligibility,
        // actively harmful for speaker embeddings — the embedder starts
        // describing the AGC's behaviour instead of the voice. Quiet speech
        // is raised in the engine, by one constant per utterance
        // (`speech_gain.dart`, decision M30).
        autoGain: false,
        streamBufferSize: 4096,
        audioInterruption: AudioInterruptionMode.pauseResume,
        // A microphone that is unplugged mid-recording must not end the
        // capture: the phone's own microphone takes over. The plugin's default
        // (pause) would stop the audio while the screen still says Recording,
        // because nothing here listens for a pause the plugin decides on.
        audioRouteChange: AudioRouteChangeMode.follow,
        androidConfig: AndroidRecordConfig(
          audioSource: androidAudioSource,
          // Starting SCO makes a connected headset the microphone: its 8–16
          // kHz call mic, which hears the person wearing it and nobody else at
          // the table. The phone's own microphone is what a meeting needs
          // (M21). A wired or USB microphone still takes over, as Android
          // routes those without being asked.
          manageBluetooth: false,
        ),
        iosConfig: const IosRecordConfig(
          categoryOptions: [
            // Required alongside pauseResume.
            IosAudioCategoryOption.mixWithOthers,
            // No `allowBluetooth`: that is the HFP input, which makes a
            // connected headset the microphone — see manageBluetooth above.
            IosAudioCategoryOption.allowBluetoothA2DP,
            IosAudioCategoryOption.overrideMutedMicrophoneInterruption,
          ],
          // A ring is not an interruption; answering is.
          allowHapticsAndSystemSoundsDuringRecording: true,
        ),
      ),
    );
  }

  /// Observes only. Never configures the session — `record` owns that.
  Future<void> _observeInterruptions() async {
    if (_interruptionSub != null) return;
    final audio = await session.AudioSession.instance;

    _interruptionSub = audio.interruptionEventStream.listen((event) {
      // A duck is not an interruption of a recording — nothing is being played
      // that could be lowered — so it is ignored rather than surfaced.
      if (event.type == session.AudioInterruptionType.duck) return;
      _interruptions.add(
        event.begin ? CaptureInterruption.began : CaptureInterruption.ended,
      );
    });

    _noisySub = audio.becomingNoisyEventStream.listen(
      (_) => _interruptions.add(CaptureInterruption.routeChanged),
    );
  }

  @override
  Future<InputRoute?> currentInput() async {
    if (Platform.isIOS) {
      final route = await session.AVAudioSession().currentRoute;
      if (route.inputs.isEmpty) return null;
      final input = route.inputs.first;
      final kind = iosInputKind(input.portType);
      return InputRoute(
        kind,
        // The built-in microphone's name is "iPhone Microphone", which says
        // nothing the label does not.
        name: kind == InputKind.builtIn ? null : input.portName,
      );
    }
    if (Platform.isAndroid) {
      final devices = await session.AndroidAudioManager().getDevices(
        session.AndroidGetAudioDevicesFlags.inputs,
      );
      return androidRouteFrom([
        for (final device in devices)
          if (androidInputKind(device.type) case final kind?)
            (kind: kind, name: device.productName),
      ]);
    }
    return null;
  }

  @override
  Future<void> pause() => _recorder.pause();

  @override
  Future<void> resume() => _recorder.resume();

  @override
  Future<void> stop() async {
    await _recorder.setOnConfigChanged(null);
    await _recorder.stop();
  }

  @override
  Future<void> dispose() async {
    await _interruptionSub?.cancel();
    await _noisySub?.cancel();
    _interruptionSub = null;
    _noisySub = null;
    await _interruptions.close();
    await _recorder.dispose();
  }
}
