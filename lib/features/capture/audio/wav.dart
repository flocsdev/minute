/// 16-bit PCM WAV, written and read without sherpa.
///
/// Live and deferred capture write their chunks with sherpa's own `writeWave`,
/// in the ASR isolate where the bindings are already loaded. Two paths have no
/// reason to load them: import writes chunks from its transcode isolate, and
/// audio export reads them back to stitch one file. Both need exactly the
/// format sherpa writes — canonical RIFF, `fmt ` then `data`, PCM16 — and
/// nothing more, so this is that format and nothing more.
///
/// The reader does not assume the 44-byte layout. It walks the chunk list,
/// because a WAV is allowed to carry `LIST` and other chunks before `data`, and
/// a reader that seeks to byte 44 reads a metadata block as audio.
library;

import 'dart:typed_data';

/// Bytes in the header [encodeWavHeader] writes.
const int wavHeaderBytes = 44;

/// What an hour of kept audio takes on disk: 16 kHz mono PCM16, whatever the
/// microphone delivered. The chunks' headers are too small to show.
const int keptAudioBytesPerHour = 16000 * 2 * 3600;

/// The canonical 44-byte header for [dataBytes] of mono or multi-channel PCM16.
Uint8List encodeWavHeader({
  required int dataBytes,
  required int sampleRate,
  int channels = 1,
}) {
  const bitsPerSample = 16;
  final blockAlign = channels * bitsPerSample ~/ 8;
  final header = ByteData(wavHeaderBytes)
    ..setUint32(0, 0x52494646) // RIFF
    ..setUint32(4, 36 + dataBytes, Endian.little)
    ..setUint32(8, 0x57415645) // WAVE
    ..setUint32(12, 0x666d7420) // 'fmt '
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little) // PCM
    ..setUint16(22, channels, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, sampleRate * blockAlign, Endian.little)
    ..setUint16(32, blockAlign, Endian.little)
    ..setUint16(34, bitsPerSample, Endian.little)
    ..setUint32(36, 0x64617461) // data
    ..setUint32(40, dataBytes, Endian.little);
  return header.buffer.asUint8List();
}

/// Float samples in `[-1, 1]` as little-endian PCM16. Out-of-range input is
/// clamped rather than wrapped: a wrapped overshoot is a full-scale click.
Uint8List float32ToPcm16(Float32List samples) {
  final out = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    final clamped = samples[i].clamp(-1.0, 1.0);
    out.setInt16(i * 2, (clamped * 32767).round(), Endian.little);
  }
  return out.buffer.asUint8List();
}

/// A complete mono PCM16 WAV file for [samples].
Uint8List encodeWavPcm16(Float32List samples, {required int sampleRate}) {
  final pcm = float32ToPcm16(samples);
  return Uint8List(wavHeaderBytes + pcm.length)
    ..setRange(
      0,
      wavHeaderBytes,
      encodeWavHeader(dataBytes: pcm.length, sampleRate: sampleRate),
    )
    ..setRange(wavHeaderBytes, wavHeaderBytes + pcm.length, pcm);
}

/// Where the samples are in a WAV file, and what they are.
class WavLayout {
  const WavLayout({
    required this.sampleRate,
    required this.channels,
    required this.bitsPerSample,
    required this.dataOffset,
    required this.dataBytes,
  });

  final int sampleRate;
  final int channels;
  final int bitsPerSample;

  /// Byte offset of the first sample.
  final int dataOffset;
  final int dataBytes;

  int get frames => dataBytes ~/ (channels * bitsPerSample ~/ 8);

  Duration get duration =>
      Duration(microseconds: frames * 1000000 ~/ sampleRate);

  bool get isMonoPcm16 => channels == 1 && bitsPerSample == 16;
}

/// Reads the layout from the start of a WAV file.
///
/// [head] must cover every chunk before `data`; the first 4 KB of a file is
/// far more than any writer this app meets puts there. Throws [FormatException]
/// for anything that is not RIFF/WAVE PCM.
WavLayout parseWavLayout(Uint8List head, {int? fileLength}) {
  final view = ByteData.sublistView(head);
  if (head.length < 12 ||
      view.getUint32(0) != 0x52494646 ||
      view.getUint32(8) != 0x57415645) {
    throw const FormatException('Not a RIFF/WAVE file');
  }

  int? sampleRate;
  int? channels;
  int? bits;
  var offset = 12;
  while (offset + 8 <= head.length) {
    final id = view.getUint32(offset);
    final size = view.getUint32(offset + 4, Endian.little);
    final body = offset + 8;
    if (id == 0x666d7420) {
      // 'fmt '
      if (body + 16 > head.length) break;
      final format = view.getUint16(body, Endian.little);
      // 1 is PCM; 0xFFFE is WAVE_FORMAT_EXTENSIBLE, which PCM16 writers use
      // for anything beyond stereo. The bit depth below is what matters.
      if (format != 1 && format != 0xFFFE) {
        throw FormatException('Unsupported WAV format $format');
      }
      channels = view.getUint16(body + 2, Endian.little);
      sampleRate = view.getUint32(body + 4, Endian.little);
      bits = view.getUint16(body + 14, Endian.little);
    } else if (id == 0x64617461) {
      // 'data'
      if (sampleRate == null || channels == null || bits == null) {
        throw const FormatException('WAV data before fmt');
      }
      // A writer that never patched its size (a stream cut short) leaves 0 or
      // 0xFFFFFFFF here. The file's length is then the only honest bound.
      var dataBytes = size;
      if (fileLength != null &&
          (size == 0 || size == 0xFFFFFFFF || body + size > fileLength)) {
        dataBytes = fileLength - body;
      }
      return WavLayout(
        sampleRate: sampleRate,
        channels: channels,
        bitsPerSample: bits,
        dataOffset: body,
        dataBytes: dataBytes,
      );
    }
    // Chunks are word-aligned: an odd size carries a pad byte.
    offset = body + size + (size.isOdd ? 1 : 0);
  }
  throw const FormatException('No WAV data chunk in the header');
}
