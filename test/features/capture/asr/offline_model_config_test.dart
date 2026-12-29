/// Building a sherpa config from a catalog entry.
///
/// This exists because `sherpa_offline_engine.dart` and `sherpa_asr_isolate.dart`
/// were 885 lines with no unit test between them — the app's single most
/// important integration, covered only by device gates that have been run on
/// one phone. `buildOfflineModelConfig` is the half of that which touches no
/// native code, so it is the half that can be pinned here.
///
/// What it must get right: **exactly one** of `OfflineModelConfig`'s family
/// sub-configs is filled. sherpa picks the one whose paths are non-empty, so
/// filling two is ambiguous and filling the wrong one fails deep inside native
/// code with nothing useful to say.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/asr/sherpa_offline_engine.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

AsrModelPaths _paths(
  AsrArchitecture architecture,
  Map<AsrAssetRole, String> assets, {
  bool itn = false,
  String? language,
}) => AsrModelPaths(
  modelId: 'test-${architecture.name}',
  architecture: architecture,
  assetPaths: assets,
  vadModelPath: '/models/silero_vad.onnx',
  useInverseTextNormalization: itn,
  forcedLanguage: language,
);

/// Which sub-configs carry a path. The invariant is that this has one entry.
List<String> _filled(sherpa.OfflineModelConfig config) => [
  if (config.senseVoice.model.isNotEmpty) 'senseVoice',
  if (config.transducer.encoder.isNotEmpty) 'transducer',
  if (config.whisper.encoder.isNotEmpty) 'whisper',
  if (config.moonshine.encoder.isNotEmpty) 'moonshine',
  if (config.nemoCtc.model.isNotEmpty) 'nemoCtc',
  if (config.paraformer.model.isNotEmpty) 'paraformer',
  if (config.dolphin.model.isNotEmpty) 'dolphin',
  if (config.qwen3Asr.encoder.isNotEmpty) 'qwen3Asr',
];

void main() {
  group('exactly one family is configured', () {
    test('SenseVoice', () {
      final config = buildOfflineModelConfig(
        _paths(AsrArchitecture.senseVoice, {
          AsrAssetRole.model: '/m/model.int8.onnx',
          AsrAssetRole.tokens: '/m/tokens.txt',
        }, itn: true),
        numThreads: 2,
      );

      expect(_filled(config), ['senseVoice']);
      expect(config.senseVoice.model, '/m/model.int8.onnx');
      expect(config.tokens, '/m/tokens.txt');
      expect(config.numThreads, 2);
      // The one thing SenseVoice does that no other model here does: numerals
      // and punctuation, with no separate pass.
      expect(config.senseVoice.useInverseTextNormalization, isTrue);
    });

    test('Parakeet, as a transducer', () {
      final config = buildOfflineModelConfig(
        _paths(AsrArchitecture.transducer, {
          AsrAssetRole.encoder: '/m/encoder.int8.onnx',
          AsrAssetRole.decoder: '/m/decoder.int8.onnx',
          AsrAssetRole.joiner: '/m/joiner.int8.onnx',
          AsrAssetRole.tokens: '/m/tokens.txt',
        }),
        numThreads: 2,
      );

      expect(_filled(config), ['transducer']);
      expect(config.transducer.encoder, '/m/encoder.int8.onnx');
      expect(config.transducer.decoder, '/m/decoder.int8.onnx');
      expect(config.transducer.joiner, '/m/joiner.int8.onnx');
      // Without this sherpa reads it as a k2 transducer and decodes garbage.
      expect(config.modelType, 'nemo_transducer');
    });

    test('Whisper detects the language unless told otherwise', () {
      final detect = buildOfflineModelConfig(
        _paths(AsrArchitecture.whisper, {
          AsrAssetRole.encoder: '/m/base-encoder.int8.onnx',
          AsrAssetRole.decoder: '/m/base-decoder.int8.onnx',
          AsrAssetRole.tokens: '/m/base-tokens.txt',
        }),
        numThreads: 2,
      );

      expect(_filled(detect), ['whisper']);
      // Empty is sherpa's "detect it". An archive whose next recording may be
      // in a different language from the last wants exactly that.
      expect(detect.whisper.language, isEmpty);

      final forced = buildOfflineModelConfig(
        _paths(AsrArchitecture.whisper, {
          AsrAssetRole.encoder: '/m/base-encoder.int8.onnx',
          AsrAssetRole.decoder: '/m/base-decoder.int8.onnx',
          AsrAssetRole.tokens: '/m/base-tokens.txt',
        }, language: 'hu'),
        numThreads: 2,
      );
      expect(forced.whisper.language, 'hu');
    });

    test('Moonshine, with all four graphs', () {
      final config = buildOfflineModelConfig(
        _paths(AsrArchitecture.moonshine, {
          AsrAssetRole.preprocessor: '/m/preprocess.onnx',
          AsrAssetRole.encoder: '/m/encode.int8.onnx',
          AsrAssetRole.uncachedDecoder: '/m/uncached_decode.int8.onnx',
          AsrAssetRole.cachedDecoder: '/m/cached_decode.int8.onnx',
          AsrAssetRole.tokens: '/m/tokens.txt',
        }),
        numThreads: 2,
      );

      expect(_filled(config), ['moonshine']);
      expect(config.moonshine.preprocessor, '/m/preprocess.onnx');
      expect(config.moonshine.uncachedDecoder, '/m/uncached_decode.int8.onnx');
      expect(config.moonshine.cachedDecoder, '/m/cached_decode.int8.onnx');
    });

    test('Dolphin, a single CTC graph', () {
      final config = buildOfflineModelConfig(
        _paths(AsrArchitecture.dolphin, {
          AsrAssetRole.model: '/m/model.int8.onnx',
          AsrAssetRole.tokens: '/m/tokens.txt',
        }),
        numThreads: 2,
      );

      expect(_filled(config), ['dolphin']);
      expect(config.dolphin.model, '/m/model.int8.onnx');
      expect(config.tokens, '/m/tokens.txt');
    });

    test('Moonshine v2 fills the merged decoder and none of v1', () {
      final config = buildOfflineModelConfig(
        _paths(AsrArchitecture.moonshineV2, {
          AsrAssetRole.encoder: '/m/encoder_model.ort',
          AsrAssetRole.mergedDecoder: '/m/decoder_model_merged.ort',
          AsrAssetRole.tokens: '/m/tokens.txt',
        }),
        numThreads: 2,
      );

      expect(_filled(config), ['moonshine']);
      expect(config.moonshine.encoder, '/m/encoder_model.ort');
      expect(config.moonshine.mergedDecoder, '/m/decoder_model_merged.ort');
      // sherpa tells v1 from v2 by which fields are filled. A v1 field left
      // set here would make it try to load the wrong graph shape.
      expect(config.moonshine.preprocessor, isEmpty);
      expect(config.moonshine.uncachedDecoder, isEmpty);
      expect(config.moonshine.cachedDecoder, isEmpty);
      expect(config.tokens, '/m/tokens.txt');
    });

    test('Qwen3-ASR gets a tokenizer directory and no tokens file', () {
      final config = buildOfflineModelConfig(
        _paths(AsrArchitecture.qwen3Asr, {
          AsrAssetRole.convFrontend: '/m/conv_frontend.onnx',
          AsrAssetRole.encoder: '/m/encoder.int8.onnx',
          AsrAssetRole.decoder: '/m/decoder.int8.onnx',
          AsrAssetRole.tokenizerVocab: '/m/vocab.json',
          AsrAssetRole.tokenizerMerges: '/m/merges.txt',
          AsrAssetRole.tokenizerConfig: '/m/tokenizer_config.json',
        }),
        numThreads: 2,
      );

      expect(_filled(config), ['qwen3Asr']);
      expect(config.qwen3Asr.convFrontend, '/m/conv_frontend.onnx');
      expect(config.qwen3Asr.decoder, '/m/decoder.int8.onnx');
      // The directory the three tokenizer files were saved into.
      expect(config.qwen3Asr.tokenizer, '/m');
      expect(config.tokens, isEmpty);
    });

    test('the Qwen3-ASR entry saves its tokenizer files side by side', () {
      // The model directory is the tokenizer directory, so the three files
      // must land flat — a subpath in a file name would split them.
      for (final asset in qwen3Asr06bInt8.assets) {
        expect(asset.fileName, isNot(contains('/')), reason: asset.fileName);
      }
      expect(
        qwen3Asr06bInt8.assets.map((a) => a.fileName),
        containsAll(['vocab.json', 'merges.txt', 'tokenizer_config.json']),
      );
    });
  });

  group('a malformed entry fails by name', () {
    test('a transducer without a joiner says so', () {
      // The isolate turns this throw into a `RecordFailed` with the message
      // intact, so the user gets a sentence rather than a hang. Compare with
      // the alternative: an empty joiner path reaches native code and crashes
      // somewhere with no Dart frame to blame.
      expect(
        () => buildOfflineModelConfig(
          _paths(AsrArchitecture.transducer, {
            AsrAssetRole.encoder: '/m/encoder.int8.onnx',
            AsrAssetRole.decoder: '/m/decoder.int8.onnx',
            AsrAssetRole.tokens: '/m/tokens.txt',
          }),
          numThreads: 2,
        ),
        throwsA(
          isA<AsrConfigException>().having(
            (e) => e.message,
            'message',
            allOf(contains('joiner'), contains('transducer')),
          ),
        ),
      );
    });

    test('a family that reads tokens.txt fails by name without one', () {
      expect(
        () => buildOfflineModelConfig(
          _paths(AsrArchitecture.senseVoice, {
            AsrAssetRole.model: '/m/model.int8.onnx',
          }),
          numThreads: 2,
        ),
        throwsA(
          isA<AsrConfigException>().having(
            (e) => e.message,
            'message',
            contains('tokens'),
          ),
        ),
      );
    });

    test('a streaming architecture is refused by the offline engine', () {
      expect(
        () => buildOfflineModelConfig(
          _paths(AsrArchitecture.streamingZipformerTransducer, {
            AsrAssetRole.encoder: '/m/encoder.onnx',
            AsrAssetRole.decoder: '/m/decoder.onnx',
            AsrAssetRole.joiner: '/m/joiner.onnx',
            AsrAssetRole.tokens: '/m/tokens.txt',
          }),
          numThreads: 2,
        ),
        throwsA(
          isA<AsrConfigException>().having(
            (e) => e.message,
            'message',
            contains('streaming'),
          ),
        ),
      );
    });
  });

  group('the provider reaches every family', () {
    // The onnxruntime settings file travels in the provider string. A family
    // arm that forgot it would load with the arena on and nothing would say
    // so — the memory curve would just not move.
    final offline = [
      for (final spec in asrCatalog)
        if (spec.architecture case final architecture?
            when architecture != AsrArchitecture.streamingZipformerTransducer &&
                architecture != AsrArchitecture.streamingZipformerCtc)
          spec,
    ];

    test('the catalog has offline recognisers to check', () {
      expect(offline, isNotEmpty);
    });

    for (final spec in offline) {
      test(spec.id, () {
        final paths = AsrModelPaths(
          modelId: spec.id,
          architecture: spec.architecture!,
          assetPaths: {
            for (final asset in spec.assets) ?asset.role: '/m/${asset.fileName}',
          },
          vadModelPath: '/models/silero_vad.onnx',
        );

        expect(
          buildOfflineModelConfig(paths, numThreads: 2).provider,
          'cpu',
        );
        expect(
          buildOfflineModelConfig(
            paths,
            numThreads: 2,
            provider: 'cpu:/data/asr/ort-cpu-lean.config',
          ).provider,
          'cpu:/data/asr/ort-cpu-lean.config',
        );
      });
    }
  });

  group('the senseVoice constructor still means what it meant', () {
    test('it produces the same config the two-path shape used to', () {
      // The four device gates and `capture_session_test` were written against
      // the old two-argument shape. If this drifts, the thing that proves
      // SenseVoice is unchanged has itself changed.
      final paths = AsrModelPaths.senseVoice(
        modelId: 'sensevoice-small-int8-2024-07-17',
        modelPath: '/models/model.int8.onnx',
        tokensPath: '/models/tokens.txt',
        vadModelPath: '/models/silero_vad.onnx',
      );

      expect(paths.architecture, AsrArchitecture.senseVoice);
      expect(paths.useInverseTextNormalization, isTrue);

      final config = buildOfflineModelConfig(paths, numThreads: 2);
      expect(_filled(config), ['senseVoice']);
      expect(config.senseVoice.model, '/models/model.int8.onnx');
      expect(config.senseVoice.useInverseTextNormalization, isTrue);
      expect(config.tokens, '/models/tokens.txt');
    });
  });

  group('the spoken language', () {
    test('reaches SenseVoice, and is empty — auto — otherwise', () {
      AsrModelPaths sense({String? language}) => _paths(
        AsrArchitecture.senseVoice,
        {
          AsrAssetRole.model: '/m/model.int8.onnx',
          AsrAssetRole.tokens: '/m/tokens.txt',
        },
        language: language,
      );

      expect(
        buildOfflineModelConfig(sense(), numThreads: 2).senseVoice.language,
        isEmpty,
      );
      expect(
        buildOfflineModelConfig(
          sense(language: 'ja'),
          numThreads: 2,
        ).senseVoice.language,
        'ja',
      );
    });

    test('is part of what identifies a loaded recogniser', () {
      // The language is fixed when the recogniser is built. Compared on the
      // model id alone, a language changed in Settings would be skipped as
      // "already loaded" and never apply.
      final auto = _paths(AsrArchitecture.whisper, const {});
      final german = _paths(AsrArchitecture.whisper, const {}, language: 'de');
      expect(auto.loadKey, auto.modelId);
      expect(german.loadKey, isNot(auto.loadKey));
      expect(german.loadKey, contains('de'));
    });

    test('and so are the voice models loaded beside it', () {
      // Two speaker models can share a width, so a recogniser kept with the
      // old one would file its vectors under the new one's name. And a
      // segmentation model that arrived since the load would go unused.
      AsrModelPaths voices(String? speaker, {String? segmentation}) =>
          AsrModelPaths(
            modelId: 'some-asr',
            architecture: AsrArchitecture.whisper,
            assetPaths: const {},
            vadModelPath: '/m/vad.onnx',
            forcedLanguage: 'de',
            speakerModelPath: speaker,
            segmentationModelPath: segmentation,
            turnSplitThreshold: 0.5,
          );
      final keys = {
        voices(null).loadKey,
        voices('/m/a.onnx').loadKey,
        voices('/m/b.onnx').loadKey,
        voices('/m/b.onnx', segmentation: '/m/seg.onnx').loadKey,
      };
      expect(keys, hasLength(4));
      // `removeModel` reads the recogniser's id back out of it.
      for (final key in keys) {
        expect(key.split('@').first, 'some-asr');
      }
      // Segmentation alone cuts nothing, so it is not a different load.
      expect(
        voices(null, segmentation: '/m/seg.onnx').loadKey,
        voices(null).loadKey,
      );
    });
  });
}
