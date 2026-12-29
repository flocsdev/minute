/// PCM conversion.
///
/// The canonical format everywhere downstream is 16 kHz · mono · float32.
/// `record` streams `pcm16bits` because no Flutter package offers a float32
/// stream, so the conversion happens here — it is trivial and cheap, and it
/// runs on the root isolate inside a ~1 ms per 128 ms budget
/// (`docs/eng/02-architecture.md` §4).
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// Converts interleaved little-endian signed 16-bit PCM to normalized float32.
///
/// Reads through a [ByteData] view rather than `buffer.asInt16List`, which
/// `docs/eng/04-audio-capture.md` §1 shows. That form requires the byte list to
/// start at an even offset and throws `RangeError` when it does not — the same
/// alignment trap as the embedding codec, and a platform channel is under no
/// obligation to hand back an aligned view. Naming the endianness explicitly
/// costs nothing and removes an assumption about the host.
///
/// A trailing odd byte is dropped: half a sample is not a sample.
Float32List pcm16ToFloat32(Uint8List bytes) {
  final n = bytes.lengthInBytes >> 1;
  final view = ByteData.view(bytes.buffer, bytes.offsetInBytes, n << 1);
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = view.getInt16(i << 1, Endian.little) / 32768.0;
  }
  return out;
}

/// Interleaved little-endian PCM16 with [channels] channels, averaged to mono
/// float32.
///
/// For imported files, which arrive in whatever layout they were made in. An
/// average rather than taking the first channel: a stereo interview recorded
/// with one microphone per person has each voice on one side only, and taking
/// a side would transcribe half the conversation. Averaging costs at most 6 dB
/// on a mono source duplicated to two channels, which the recogniser's own
/// normalisation absorbs.
///
/// A trailing partial frame is dropped, as [pcm16ToFloat32] drops an odd byte.
Float32List downmixPcm16ToFloat32(Uint8List bytes, int channels) {
  if (channels <= 1) return pcm16ToFloat32(bytes);
  final frames = bytes.lengthInBytes ~/ (2 * channels);
  final view = ByteData.view(
    bytes.buffer,
    bytes.offsetInBytes,
    frames * channels * 2,
  );
  final out = Float32List(frames);
  final scale = 1 / (32768.0 * channels);
  for (var f = 0; f < frames; f++) {
    var sum = 0;
    final base = f * channels * 2;
    for (var c = 0; c < channels; c++) {
      sum += view.getInt16(base + c * 2, Endian.little);
    }
    out[f] = sum * scale;
  }
  return out;
}

/// The level-trace value for one buffer: RMS, log-mapped into `[0, 1]`.
///
/// RMS rather than peak because the trace is meant to read as *how loud is the
/// room*, and a single clipped sample should not spike a bar that represents
/// 128 ms. The log curve is what keeps quiet speech visible — linear RMS of
/// conversational speech at arm's length sits around 0.02 and would draw as a
/// flat line (`docs/design/00-system.md`).
///
/// Clamped, never floored to zero: a flat trace has to mean *silence*, not
/// *broken*.
double rmsLevel(Float32List samples) {
  if (samples.isEmpty) return 0;

  var sum = 0.0;
  for (final s in samples) {
    sum += s * s;
  }
  final rms = math.sqrt(sum / samples.length);

  // −60 dBFS is the floor; everything below reads as silence.
  const floorDb = -60.0;
  if (rms <= 0) return 0;
  final db = 20 * math.log(rms) / math.ln10;
  if (db <= floorDb) return 0;
  return (db - floorDb) / -floorDb;
}

/// Peak absolute amplitude in `[0, 1]`, for clipping checks and for proving a
/// recording is not silence.
double peakAmplitude(Float32List samples) {
  var peak = 0.0;
  for (final s in samples) {
    final a = s.abs();
    if (a > peak) peak = a;
  }
  return peak;
}
