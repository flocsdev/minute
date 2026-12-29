/// What the llama.cpp in this build can load, and what it says when it cannot.
///
/// It runs the search model only. A failed load has several causes and only one
/// of them, a format this binary has never heard of, is fixed by an update.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/native_runtime.dart';
import 'package:minute/core/result.dart';

void main() {
  group('classifyLlamaLoadError', () {
    test('names the model and keeps the file, on an unknown architecture', () {
      final failure = classifyLlamaLoadError(
        Exception(
          'llama_model_load: error loading model: '
          'unknown model architecture: \'mamba9\'',
        ),
        displayName: 'EmbeddingGemma',
      );

      expect(failure.kind, FailureKind.unsupportedModel);
      expect(failure.message, contains('EmbeddingGemma'));
      // The two things a user needs: that an update fixes it, and that they do
      // not have to download the file again.
      expect(failure.message, contains('newer version of the engine'));
      expect(failure.message, contains('file is kept'));
    });

    test('catches an unknown quantization too', () {
      // Same architecture, a weight format the pinned build does not have.
      for (final message in const [
        'unknown ftype 39',
        'unsupported quantization type Q2_0',
        'llama_model_loader: unknown quantization',
      ]) {
        expect(
          classifyLlamaLoadError(
            Exception(message),
            displayName: 'EmbeddingGemma',
          ).kind,
          FailureKind.unsupportedModel,
          reason: message,
        );
      }
    });

    test('matches regardless of case', () {
      expect(
        classifyLlamaLoadError(
          Exception('UNKNOWN MODEL ARCHITECTURE'),
          displayName: 'X',
        ).kind,
        FailureKind.unsupportedModel,
      );
    });

    test('an ordinary failure stays an ordinary failure', () {
      // Narrow on purpose. Telling a user to wait for an update when their
      // problem is a full disk sends them away from the fix.
      for (final message in const [
        'failed to allocate buffer',
        'ggml_backend_metal_init failed',
        'no such file or directory',
        'out of memory',
      ]) {
        final failure = classifyLlamaLoadError(
          Exception(message),
          displayName: 'EmbeddingGemma',
        );
        expect(failure.kind, FailureKind.engineFailed, reason: message);
        expect(failure.message, contains('EmbeddingGemma'));
      }
    });

    test('keeps the original text as the cause, for the log', () {
      final failure = classifyLlamaLoadError(
        Exception('unknown model architecture: \'zzz\''),
        displayName: 'X',
      );
      expect(failure.cause.toString(), contains('zzz'));
    });
  });

  group('the pinned engine', () {
    test('the version here matches the one the pubspec pins', () {
      // Two copies of one fact, and them drifting apart is exactly what
      // produces "why does this model fail on my build". The pubspec is the
      // thing that actually puts bytes on disk, so it is the authority.
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(
        pubspec,
        contains('llama_cpp_dart: $pinnedLlamaCppDartVersion '),
        reason: 'pinnedLlamaCppDartVersion disagrees with pubspec.yaml',
      );
    });
  });

  group('cpuSupportsNativeLlama', () {
    // Abbreviated /proc/cpuinfo, one block per core as Android prints it.
    String cpuinfo(List<String> featureLines) => [
      for (final (i, features) in featureLines.indexed)
        'processor\t: $i\nFeatures\t: $features\nCPU part\t: 0xd44\n',
    ].join('\n');

    test('a dotprod CPU runs the shipped build', () {
      expect(
        cpuSupportsNativeLlama(
          cpuInfo: cpuinfo([
            'fp asimd evtstrm aes pmull asimddp i8mm',
            'fp asimd evtstrm aes pmull asimddp',
          ]),
        ),
        isTrue,
      );
    });

    test('a CPU without it is refused, not crashed', () {
      // Cortex-A73/A53: the build would SIGILL on its first matmul.
      expect(
        cpuSupportsNativeLlama(
          cpuInfo: cpuinfo(['fp asimd evtstrm aes pmull sha1 sha2 crc32']),
        ),
        isFalse,
      );
    });

    test('one core without it is enough to refuse', () {
      // A thread can be scheduled on any core.
      expect(
        cpuSupportsNativeLlama(
          cpuInfo: cpuinfo(['fp asimd asimddp', 'fp asimd']),
        ),
        isFalse,
      );
    });

    test('a cpuinfo with no Features line is not evidence of an old CPU', () {
      expect(cpuSupportsNativeLlama(cpuInfo: 'Hardware : Qualcomm\n'), isTrue);
    });

    test('a substring is not the feature', () {
      expect(cpuSupportsNativeLlama(cpuInfo: cpuinfo(['fp asimddpx'])), isFalse);
    });
  });
}

