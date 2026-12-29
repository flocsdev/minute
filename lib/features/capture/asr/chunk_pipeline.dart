/// Thirty-second chunking.
///
/// Ported from the parent app's meeting pipeline (`docs/eng/04-audio-capture.md`
/// §5). The motivation there was bounded memory; on a phone it matters more,
/// not less — a two-hour meeting is 240 chunks, and holding it in RAM instead
/// is how the OS kills the process and loses the recording.
///
/// This half is pure: it cuts the stream and hands out chunks. Writing them to
/// disk needs sherpa's `writeWave`, which is blocking FFI and therefore lives
/// in the ASR isolate.
library;

import 'dart:typed_data';

/// One cut of audio, positioned on the recording's timeline.
class AudioChunk {
  const AudioChunk({
    required this.index,
    required this.startSample,
    required this.samples,
    required this.sampleRate,
  });

  /// Monotonic from zero.
  final int index;

  /// Offset of [samples]`[0]` from the start of the recording.
  ///
  /// For every chunk but the last this is `index * samplesPerChunk` — the
  /// relationship that lets the pipeline reconstruct a timeline-aligned buffer
  /// for post-hoc speaker attribution without keeping the recording in memory.
  final int startSample;

  final Float32List samples;
  final int sampleRate;

  Duration get start =>
      Duration(microseconds: startSample * 1000000 ~/ sampleRate);

  Duration get duration =>
      Duration(microseconds: samples.length * 1000000 ~/ sampleRate);

  Duration get end => start + duration;

  /// Zero-padded so a directory listing sorts in timeline order.
  String get fileName => 'chunk_${index.toString().padLeft(5, '0')}.wav';

  /// Bytes this chunk occupies on disk once written as 16-bit PCM WAV.
  int get expectedWavBytes => 44 + samples.length * 2;
}

/// Cuts a replayed chunk into pieces the size a microphone would have
/// delivered.
///
/// Deferred transcription reads 30-second WAVs back off disk, but the recogniser
/// path was built around the buffers `record` hands over — roughly 2,048 samples,
/// with the detector drained after each one. Feeding it a whole file instead
/// overruns both the pre-roll ring and the detector's own buffer, and both
/// failures are silent (see `SherpaOfflineEngine._replayFeedSamples`).
///
/// Pure, and here rather than in the engine, so the slicing can be checked
/// without a model: it is the one thing standing between a replay and the live
/// path being genuinely the same operation.
///
/// Views, not copies — `sublistView` shares the buffer, so a two-hour replay
/// allocates nothing per slice.
Iterable<Float32List> replaySlices(Float32List samples, int sliceSamples) sync* {
  if (samples.isEmpty) return;
  final size = sliceSamples < 1 ? 1 : sliceSamples;
  for (var offset = 0; offset < samples.length; offset += size) {
    final end = offset + size;
    yield Float32List.sublistView(
      samples,
      offset,
      end > samples.length ? samples.length : end,
    );
  }
}

/// Cuts a continuous 16 kHz float32 stream into fixed-length chunks.
class ChunkPipeline {
  ChunkPipeline({this.sampleRate = 16000, this.chunkSeconds = 30});

  final int sampleRate;
  final int chunkSeconds;

  int get samplesPerChunk => sampleRate * chunkSeconds;

  Float32List _buffer = Float32List(0);
  int _length = 0;
  int _nextIndex = 0;
  int _consumedSamples = 0;

  /// Chunks emitted so far, including any trailing partial from [finish].
  int get chunksEmitted => _nextIndex;

  /// Samples buffered but not yet emitted.
  int get bufferedSamples => _length;

  /// Appends [samples] and cuts every complete chunk it makes available.
  List<AudioChunk> add(Float32List samples) {
    if (samples.isEmpty) return const [];
    _ensureCapacity(_length + samples.length);
    _buffer.setRange(_length, _length + samples.length, samples);
    _length += samples.length;

    final chunks = <AudioChunk>[];
    while (_length >= samplesPerChunk) {
      chunks.add(
        AudioChunk(
          index: _nextIndex++,
          startSample: _consumedSamples,
          samples: _buffer.sublist(0, samplesPerChunk),
          sampleRate: sampleRate,
        ),
      );
      _buffer.setRange(0, _length - samplesPerChunk, _buffer, samplesPerChunk);
      _length -= samplesPerChunk;
      _consumedSamples += samplesPerChunk;
    }
    return chunks;
  }

  /// The trailing partial chunk, or null when the stream ended on a boundary.
  ///
  /// Resets, so the same pipeline can serve the next recording.
  AudioChunk? finish() {
    final chunk = flush();
    _reset();
    return chunk;
  }

  /// Cuts a short chunk here and keeps going.
  ///
  /// For deferred capture, where an interruption has to land exactly on a chunk
  /// boundary. The gap is recorded as "after chunk *n*", and that is only true
  /// if nothing straddles it — otherwise the hole sits somewhere inside a file
  /// and replaying it in the right place means sample arithmetic nobody can
  /// check. Costs one undersized WAV per interruption, which is nothing.
  ///
  /// Unlike [finish] the numbering continues, so the directory still sorts into
  /// timeline order.
  AudioChunk? flush() {
    if (_length == 0) return null;
    final chunk = AudioChunk(
      index: _nextIndex++,
      startSample: _consumedSamples,
      samples: _buffer.sublist(0, _length),
      sampleRate: sampleRate,
    );
    _consumedSamples += _length;
    _length = 0;
    return chunk;
  }

  void _reset() {
    _buffer = Float32List(0);
    _length = 0;
    _nextIndex = 0;
    _consumedSamples = 0;
  }

  void _ensureCapacity(int needed) {
    if (needed <= _buffer.length) return;
    var capacity = _buffer.isEmpty ? samplesPerChunk : _buffer.length;
    while (capacity < needed) {
      capacity *= 2;
    }
    _buffer = Float32List(capacity)..setRange(0, _length, _buffer);
  }
}
