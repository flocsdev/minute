/// The WAV codec import writes with and export reads with.
///
/// Its whole job is to agree with sherpa's own writer and reader, which the
/// recogniser uses on the far side of these files. A header that is one field
/// off produces a transcript of confident nonsense and no error anywhere.
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/audio/pcm.dart';
import 'package:minute/features/capture/audio/wav.dart';

void main() {
  group('writing', () {
    test('a mono 16 kHz file has the canonical 44-byte layout', () {
      final wav = encodeWavPcm16(
        Float32List.fromList([0, 0.5, -0.5, 1]),
        sampleRate: 16000,
      );
      final view = ByteData.sublistView(wav);

      expect(wav.length, 44 + 8);
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(view.getUint32(4, Endian.little), 36 + 8);
      expect(String.fromCharCodes(wav.sublist(8, 16)), 'WAVEfmt ');
      expect(view.getUint16(20, Endian.little), 1, reason: 'PCM');
      expect(view.getUint16(22, Endian.little), 1, reason: 'mono');
      expect(view.getUint32(24, Endian.little), 16000);
      expect(view.getUint32(28, Endian.little), 32000, reason: 'byte rate');
      expect(view.getUint16(32, Endian.little), 2, reason: 'block align');
      expect(view.getUint16(34, Endian.little), 16);
      expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');
      expect(view.getUint32(40, Endian.little), 8);
    });

    test('samples round-trip through PCM16 within two steps', () {
      // Two, not one: writing scales by 32767 so +1.0 cannot overflow, and
      // reading divides by 32768 as sherpa's reader does. The difference is
      // below anything a recogniser hears.
      final samples = Float32List.fromList([0, 0.25, -0.25, 0.999, -0.999]);
      final wav = encodeWavPcm16(samples, sampleRate: 16000);
      final back = pcm16ToFloat32(wav.sublist(44));
      for (var i = 0; i < samples.length; i++) {
        expect(back[i], closeTo(samples[i], 2 / 32767));
      }
    });

    test('overshoot clamps rather than wrapping into a full-scale click', () {
      final wav = encodeWavPcm16(
        Float32List.fromList([1.7, -3]),
        sampleRate: 16000,
      );
      final view = ByteData.sublistView(wav);
      expect(view.getInt16(44, Endian.little), 32767);
      expect(view.getInt16(46, Endian.little), -32767);
    });
  });

  group('reading', () {
    test(
      'finds the data after a metadata chunk instead of assuming byte 44',
      () {
        // Recorders put LIST/INFO before data. A reader that seeks to 44 plays
        // the metadata as audio.
        final pcm = Uint8List(10);
        final list = Uint8List.fromList([
          ...'LIST'.codeUnits, 5, 0, 0, 0, 1, 2, 3, 4, 5, 0, // odd size, padded
        ]);
        final header = encodeWavHeader(
          dataBytes: pcm.length,
          sampleRate: 48000,
          channels: 2,
        );
        final file = Uint8List.fromList([
          ...header.sublist(0, 36),
          ...list,
          ...header.sublist(36),
          ...pcm,
        ]);

        final layout = parseWavLayout(file, fileLength: file.length);
        expect(layout.dataOffset, 36 + list.length + 8);
        expect(layout.sampleRate, 48000);
        expect(layout.channels, 2);
        expect(layout.dataBytes, 10);
        expect(layout.isMonoPcm16, isFalse);
      },
    );

    test('a size a stream never patched is bounded by the file', () {
      final header = encodeWavHeader(dataBytes: 0, sampleRate: 16000);
      final file = Uint8List.fromList([...header, ...Uint8List(320)]);
      final layout = parseWavLayout(file, fileLength: file.length);
      expect(layout.dataBytes, 320);
      expect(layout.duration, const Duration(milliseconds: 10));
    });

    test('anything that is not RIFF/WAVE is refused', () {
      expect(
        () =>
            parseWavLayout(Uint8List.fromList('ID3\u0004xxxxxxxxxx'.codeUnits)),
        throwsFormatException,
      );
    });
  });

  group('downmix', () {
    Uint8List pcm(List<int> values) {
      final data = ByteData(values.length * 2);
      for (var i = 0; i < values.length; i++) {
        data.setInt16(i * 2, values[i], Endian.little);
      }
      return data.buffer.asUint8List();
    }

    test('averages the channels, so a voice on one side is not lost', () {
      // A two-microphone interview: one person per channel. Taking the left
      // channel would transcribe half the conversation.
      final mono = downmixPcm16ToFloat32(pcm([16384, 0, 0, -16384]), 2);
      expect(mono, hasLength(2));
      expect(mono[0], closeTo(0.25, 1e-6));
      expect(mono[1], closeTo(-0.25, 1e-6));
    });

    test('mono passes through, and a partial frame is dropped', () {
      expect(downmixPcm16ToFloat32(pcm([16384, -16384]), 1), [0.5, -0.5]);
      expect(downmixPcm16ToFloat32(pcm([1, 2, 3]), 2), hasLength(1));
    });
  });

  test('an hour of kept audio is what an hour of chunks weighs', () {
    final second = encodeWavPcm16(Float32List(16000), sampleRate: 16000);
    expect(
      keptAudioBytesPerHour,
      (second.length - wavHeaderBytes) * Duration.secondsPerHour,
    );
  });
}
