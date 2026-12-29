/// What can be downloaded, and how to know it arrived intact.
///
/// **Model files never go in git.** They are fetched at runtime and verified by
/// size and SHA-256 (`docs/eng/06-ported-logic.md` §7).
///
/// Phase 1 hardcoded a single speech model. Phase 2 needs a set — the VAD is
/// required before any recording can be segmented, and the tiered speech models
/// in `docs/eng/03-ml-stack.md` §1.4 are what the settings screen offers. The
/// catalog is const data rather than a table: it describes what this binary
/// knows how to download, which is a property of the build, not of the user.
library;

import '../llm/local/llm_model_traits.dart';

/// How a recogniser's files fit together.
///
/// sherpa-onnx does not have *one* offline model — it has eighteen sub-configs,
/// and every family fills exactly one of them with a different number of files.
/// SenseVoice is a single graph, Parakeet is an encoder/decoder/joiner
/// transducer, Whisper is encoder plus decoder, Moonshine is four graphs.
/// Without this discriminator the catalog can only ever hold one shape, which
/// is why it held one model for four phases.
///
/// An enum rather than a sealed class specifically because it crosses the
/// isolate port: a sealed hierarchy makes every future subclass a send-time
/// hazard, and the payload here is only "which sub-config, filled from which
/// files".
enum AsrArchitecture {
  senseVoice,
  transducer,
  whisper,
  moonshine,
  nemoCtc,
  paraformer,
  streamingZipformerTransducer,
  streamingZipformerCtc,
  dolphin,

  /// Moonshine's 2026 export: one encoder and one merged decoder, where v1
  /// had a preprocessor and two decoder graphs. Same sherpa sub-config,
  /// different files, so it is its own shape here.
  moonshineV2,

  /// Qwen3-ASR: a conv front end, an encoder, and a 0.6B LLM decoder that
  /// reads a Hugging Face tokenizer directory instead of a `tokens.txt`.
  qwen3Asr,
}

/// Which onnxruntime memory settings the recogniser's sessions get.
///
/// Ordered from least to most aggressive, each adding to the one before, so a
/// measurement can change one thing at a time
/// (`docs/eng/12-native-asr-runtime-plan.md` §2, step 2).
enum OrtSessionProfile {
  /// sherpa's defaults. No file; the provider stays `cpu`.
  stock,

  /// The arena off: every run allocates from the system and frees afterwards.
  arenaOff,

  /// Also no memory-pattern planning, which pre-sizes buffers for the shapes
  /// it has seen — the same "grow to the largest input" behaviour as the arena.
  arenaOffNoPattern,

  /// Also weights allocated outside the arena, so loading them is not rounded
  /// up to the arena's growth steps.
  lean,

  /// Also no weight prepacking — the second, re-laid-out copy of matmul
  /// weights the CPU kernels keep. Saves the most and costs speed, because the
  /// kernels then re-pack at every run.
  leanest;

  /// The profile named by `--dart-define=MINUTE_ORT_PROFILE=…`, or [fallback].
  static OrtSessionProfile fromName(
    String name, {
    OrtSessionProfile fallback = OrtSessionProfile.stock,
  }) {
    for (final profile in values) {
      if (profile.name == name) return profile;
    }
    return fallback;
  }
}

/// What one file *is* within its model.
///
/// Named roles rather than positions: `assets.first` is fine when there are two
/// files and meaningless when there are five, and a transducer that loads its
/// joiner as an encoder fails deep inside native code with nothing useful to
/// say.
enum AsrAssetRole {
  /// The single graph, for architectures that have one.
  model,
  tokens,
  encoder,
  decoder,
  joiner,

  /// Moonshine's front end and its two decoder graphs.
  preprocessor,
  uncachedDecoder,
  cachedDecoder,

  /// Moonshine v2's single decoder, cached and uncached merged into one graph.
  mergedDecoder,

  /// Qwen3-ASR's audio front end, ahead of its encoder.
  convFrontend,

  /// Qwen3-ASR's tokenizer. sherpa takes the *directory* that holds these
  /// three, so they are downloaded side by side and the vocab's directory is
  /// what gets passed. Three roles rather than one because the catalog test
  /// holds every role to exactly one file.
  tokenizerVocab,
  tokenizerMerges,
  tokenizerConfig,
}

/// Which roles each architecture requires. Enforced by a test, not by types —
/// it stays plain data that a test can walk.
const Map<AsrArchitecture, Set<AsrAssetRole>> requiredAsrAssets = {
  AsrArchitecture.senseVoice: {AsrAssetRole.model, AsrAssetRole.tokens},
  AsrArchitecture.transducer: {
    AsrAssetRole.encoder,
    AsrAssetRole.decoder,
    AsrAssetRole.joiner,
    AsrAssetRole.tokens,
  },
  AsrArchitecture.whisper: {
    AsrAssetRole.encoder,
    AsrAssetRole.decoder,
    AsrAssetRole.tokens,
  },
  AsrArchitecture.moonshine: {
    AsrAssetRole.preprocessor,
    AsrAssetRole.encoder,
    AsrAssetRole.uncachedDecoder,
    AsrAssetRole.cachedDecoder,
    AsrAssetRole.tokens,
  },
  AsrArchitecture.nemoCtc: {AsrAssetRole.model, AsrAssetRole.tokens},
  AsrArchitecture.paraformer: {AsrAssetRole.model, AsrAssetRole.tokens},
  AsrArchitecture.streamingZipformerTransducer: {
    AsrAssetRole.encoder,
    AsrAssetRole.decoder,
    AsrAssetRole.joiner,
    AsrAssetRole.tokens,
  },
  AsrArchitecture.streamingZipformerCtc: {
    AsrAssetRole.model,
    AsrAssetRole.tokens,
  },
  AsrArchitecture.dolphin: {AsrAssetRole.model, AsrAssetRole.tokens},
  AsrArchitecture.moonshineV2: {
    AsrAssetRole.encoder,
    AsrAssetRole.mergedDecoder,
    AsrAssetRole.tokens,
  },
  // No `tokens`: the tokenizer directory replaces it.
  AsrArchitecture.qwen3Asr: {
    AsrAssetRole.convFrontend,
    AsrAssetRole.encoder,
    AsrAssetRole.decoder,
    AsrAssetRole.tokenizerVocab,
    AsrAssetRole.tokenizerMerges,
    AsrAssetRole.tokenizerConfig,
  },
};

/// One file that has to be on disk before a model can load.
class ModelAsset {
  const ModelAsset({
    required this.fileName,
    required this.url,
    required this.expectedBytes,
    required this.expectedSha256,
    this.role,
  });

  final String fileName;
  final String url;

  /// What this file is to its recogniser. Null for VAD, speaker and LLM
  /// assets, which have exactly one file and nothing to disambiguate.
  final AsrAssetRole? role;

  /// Exact byte count. The cheap verification tier is this and nothing else.
  final int expectedBytes;

  /// Lowercase hex. The expensive tier, run once before first load.
  final String expectedSha256;
}

/// What a model is for. Drives the settings grouping and the download order.
///
/// Persisted by name in the `models` table, so a value may be added but never
/// renamed. [asrStreaming] and [speakerEmbedding] have no catalog entry yet —
/// they are declared here so the live-preview tier and Phase 3b's CAM++ model
/// land as data rather than as a migration.
enum ModelKind {
  /// Offline speech recognition — the primary transcription path.
  asr,

  /// The live-preview recognizer. Its output is never persisted
  /// (`docs/eng/03-ml-stack.md` §1.3).
  asrStreaming,

  /// Voice activity detection. Small, required, downloaded first.
  vad,

  /// Speaker embeddings for identity resolution.
  speakerEmbedding,

  /// Speaker segmentation — who is talking when, before anyone asks who they
  /// are. Optional, and only useful alongside [speakerEmbedding].
  speakerSegmentation,

  /// Cleanup, summaries, and the archive agent.
  llm,

  /// Text embeddings: what lets Ask find a conversation that says the same
  /// thing in other words (`docs/eng/11-semantic-search-plan.md`).
  embedding,
}

/// How an embedding model wants its text, and what of its output is kept.
///
/// A property of the model, so it lives on the catalog entry and nowhere else.
/// The task prompts are the dangerous part: a query embedded with the document
/// prompt, or a document embedded with none, still produces a perfectly good
/// looking vector — recall just drops, and nothing says why. One definition,
/// read by both the indexer and the question path, is what keeps them paired.
class EmbeddingFormat {
  const EmbeddingFormat({
    required this.queryTemplate,
    required this.documentTemplate,
    required this.storedDim,
    required this.contextTokens,
    this.untitled = 'none',
    this.revision = 1,
  });

  /// `{text}` is replaced by the question.
  final String queryTemplate;

  /// `{title}` and `{text}` are replaced by a title and a passage.
  final String documentTemplate;

  /// What fills `{title}` when there is no title to give.
  final String untitled;

  /// How many of the model's dimensions are stored. Matryoshka models keep
  /// most of their quality in a prefix of the vector, so this is a truncation
  /// rather than a different model — and it is part of the vector space's
  /// identity: vectors stored at 256 cannot be compared with vectors at 768.
  final int storedDim;

  /// The context the engine is created with. Passages are far shorter; this
  /// bounds the batch, not the passage.
  final int contextTokens;

  /// Bumped whenever what is embedded changes — a task prompt, the title
  /// rule, the passage cutter. The vectors would all be different while the
  /// model and width stayed the same, so the revision is part of the vector
  /// space's identity ([ModelSpec.embeddingSpace]) and a bump re-embeds the
  /// archive. Without it a prompt fix would leave the old vectors searchable
  /// beside new questions, and nothing would say so.
  final int revision;

  String query(String text) => queryTemplate.replaceAll('{text}', text);

  String document(String text, {String? title}) {
    final heading = (title == null || title.trim().isEmpty)
        ? untitled
        : title.replaceAll(RegExp(r'\s+'), ' ').trim();
    return documentTemplate
        .replaceAll('{title}', heading)
        .replaceAll('{text}', text);
  }
}

/// The terms a model's weights come under, and the credit they ask for.
///
/// The one place a model's licence is recorded: Settings → Licences shows it,
/// and a test holds `THIRD_PARTY_NOTICES.md` to it. Read off the publisher's own
/// model card, never the conversion's, because most conversion repositories
/// state none.
class ModelLicence {
  const ModelLicence(this.name, {this.credit});

  static const ModelLicence apache2 = ModelLicence('Apache 2.0');
  static const ModelLicence mit = ModelLicence('MIT');

  /// Free for commercial use below US$10M annual revenue.
  static const ModelLicence lfmOpen = ModelLicence('LFM Open License v1.0');

  /// The credit is the notice the terms prescribe, word for word.
  static const ModelLicence gemmaTerms = ModelLicence(
    'Gemma Terms of Use',
    credit:
        'Gemma is provided under and subject to the Gemma Terms of Use found '
        'at gemma.ai/resources/terms',
  );

  final String name;

  /// Who has to be named, in the words to name them with. Null where the
  /// licence does not ask for it.
  final String? credit;
}

/// A downloadable model and everything it needs on disk.
class ModelSpec {
  const ModelSpec({
    required this.id,
    required this.kind,
    required this.displayName,
    required this.subtitle,
    required this.licence,
    required this.assets,
    this.languages = const [],
    this.minRamBytes,
    this.matchDistanceThreshold,
    this.minimumEnrollEvidence,
    this.minimumEnrollShare,
    this.ignoresMixedPieces = false,
    this.clusterThreshold,
    this.turnSplitThreshold,
    this.turnSplitResidentBytes,
    this.retiredBecause,
    this.architecture,
    this.useInverseTextNormalization = false,
    this.forcedLanguage,
    this.llmBackend,
    this.llmFamily,
    this.llmFootprint,
    this.embeddingDim,
    this.offeredByDefault = true,
    this.asrResidentBytes,
    this.ortProfile,
    this.embeddingFormat,
  });

  final String id;
  final ModelKind kind;

  /// Shown in settings. A name, not a filename.
  final String displayName;

  /// The one-line honest description: what it is good and bad at.
  final String subtitle;

  /// The terms its weights come under.
  final ModelLicence licence;

  final List<ModelAsset> assets;
  final List<String> languages;

  /// Below this, the model is offered but marked unavailable on this device.
  /// Stated as a fact about *this* phone, never as a generic warning.
  final int? minRamBytes;

  /// Cosine distance at or below which two embeddings are the same person.
  ///
  /// Speaker models only. It lives here rather than as a global constant
  /// because it is a property of the **embedding space**, not of the app: a
  /// threshold carried across a model swap is worse than no threshold, since
  /// it looks calibrated and is not (`docs/eng/03-ml-stack.md` §1.5).
  final double? matchDistanceThreshold;

  /// How much speech has to agree on a new voice before it is enrolled.
  ///
  /// Speaker models only, and measured per model like
  /// [matchDistanceThreshold]: a model whose short pieces miss their own
  /// speaker more often needs more of them
  /// (`docs/eng/15-speaker-models-plan.md` §8,
  /// `tool/voice_evidence_eval.dart`). Null means the model was not measured
  /// for this, or no floor passed, and one piece of speech long enough to
  /// describe a voice enrols it at once.
  final Duration? minimumEnrollEvidence;

  /// The part of the speech heard so far that a new voice has to be, where
  /// that is more than [minimumEnrollEvidence].
  ///
  /// Speaker models only, and measured per model with the same tool
  /// (`docs/eng/15-speaker-models-plan.md` §9). Null means it was not measured
  /// for this, and the floor stays the same however long the recording runs.
  ///
  /// Also the part of a recording that every voice has to hold for Re-detect
  /// speakers to leave it there, known or new. Measured for that too (§10).
  final double? minimumEnrollShare;

  /// Whether a piece whose two halves are further apart than
  /// [matchDistanceThreshold] counts for nothing when a new voice is founded.
  ///
  /// Speaker models only, and on where that was measured and passed
  /// (`docs/eng/15-speaker-models-plan.md` §9). It costs one more pass of the
  /// model over every piece of four seconds or more.
  final bool ignoresMixedPieces;

  /// Where sherpa's clustering stops merging turns into one voice, when
  /// Re-detect speakers is not told how many people spoke.
  ///
  /// Speaker models only, and per model for the same reason as
  /// [matchDistanceThreshold]: it is a distance in this model's space. Null
  /// is sherpa's own default (0.5), which was tuned for none of them.
  final double? clusterThreshold;

  /// The same distance for one utterance at a time, where it decides whether
  /// the voice changed and the utterance is cut
  /// (`lib/features/capture/asr/turn_splitter.dart`).
  ///
  /// Not [clusterThreshold]: that one is measured over whole recordings, and
  /// on twenty seconds of speech it hears one voice. Speaker models only.
  /// Null means the model was not measured for this, or did not pass, and its
  /// utterances are never cut.
  final double? turnSplitThreshold;

  /// What cutting utterances adds to a loaded recogniser: the segmentation
  /// model, a second copy of this one, which sherpa's diarizer loads for
  /// itself, and what both allocate while they work.
  ///
  /// Measured on a Mac, after twenty spans of up to 20 s
  /// (`docs/eng/15-speaker-models-plan.md` §6.4). Null without
  /// [turnSplitThreshold].
  final int? turnSplitResidentBytes;

  /// Why this model is no longer offered, or null while it is.
  ///
  /// A retired model stays in the catalog so a file already on a phone is
  /// still recognised, counted and deletable. It is never offered for
  /// download, never chosen by Automatic, and a pin to it falls back with the
  /// reason said out loud — retiring a model must not quietly keep using it.
  final String? retiredBecause;

  bool get isRetired => retiredBecause != null;

  /// How this recogniser's files fit together. Null for anything but ASR.
  final AsrArchitecture? architecture;

  /// SenseVoice writes "2026" and punctuation for free when this is on. Other
  /// families either do it themselves or not at all, so it is per-model rather
  /// than a global.
  final bool useInverseTextNormalization;

  /// Whisper only. Null lets it detect, which is what a multilingual archive
  /// wants; naming a language is faster and stops it guessing wrong on a
  /// short utterance.
  final String? forcedLanguage;

  /// What the engine tries first. Language models only, and null on a retired
  /// one: nothing in this build can load it. The same goes for the next two.
  final LlmBackend? llmBackend;

  /// How the engine must treat the file.
  final LlmFamily? llmFamily;

  /// What it costs once loaded.
  final LlmFootprint? llmFootprint;

  /// Whether Automatic may *suggest* this model for download.
  ///
  /// False keeps a model listed, downloadable and usable once present, but
  /// out of [defaultLlmFor]'s ladder. For a model nobody has measured on a
  /// phone: "largest file under the floor" would otherwise suggest it to every
  /// phone big enough to hold it.
  final bool offeredByDefault;

  /// Embedding width, so `speaker_samples.embeddingDim` is validated rather
  /// than trusted. Speaker models only.
  final int? embeddingDim;

  /// Peak memory a recogniser holds while transcribing — process PSS +
  /// SwapPss at its highest over a long replay, with the shipping onnxruntime
  /// settings. ASR only, and only where it has been measured; see
  /// [asrFootprintEstimateBytes] for everything else.
  final int? asrResidentBytes;

  /// What `InferenceScheduler` is told a recogniser will need.
  ///
  /// The measured figure where there is one. Otherwise **2.2× the files**, and
  /// that is an estimate, not a fact: onnxruntime reads ONNX weights into heap
  /// rather than mapping them, and a sherpa-onnx user reports about 2× the file
  /// size resident (k2-fsa/sherpa-onnx#3032); the extra 0.2 is margin for the
  /// activations a long segment adds.
  /// The onnxruntime memory settings this recogniser loads with. Null is
  /// sherpa's defaults.
  ///
  /// Per model, not global, because what the arena costs depends on the
  /// model: an autoregressive decoder that sizes it up to the longest segment
  /// pays a gigabyte for it, and a recogniser that barely grows would only pay
  /// the slowdown (decision M16, `docs/eng/12-native-asr-runtime-plan.md` §7).
  final OrtSessionProfile? ortProfile;

  /// Prompts and stored width. Embedding models only.
  final EmbeddingFormat? embeddingFormat;

  /// The vector space this model's passages live in: the model and the
  /// revision of what is fed to it. Stored on every vector as its model id.
  String? get embeddingSpace {
    final format = embeddingFormat;
    return format == null ? null : '$id~r${format.revision}';
  }

  /// [embeddingSpace] and the width: everything that must match for two
  /// vectors to be comparable. Two widths of one model are two spaces as far
  /// as a dot product is concerned (decision D3).
  String? get embeddingKey {
    final format = embeddingFormat;
    return format == null ? null : '$embeddingSpace@${format.storedDim}';
  }

  int get asrFootprintEstimateBytes =>
      asrResidentBytes ?? (totalBytes * 2.2).round();

  int get totalBytes => assets.fold(0, (sum, a) => sum + a.expectedBytes);

  /// Whether this recogniser transcribes [languageCode].
  ///
  /// Whisper lists no languages because it knows nearly all of them; the one
  /// the app offers that it does not know is Cantonese, which arrived in
  /// large-v3. ASR only.
  bool covers(String languageCode) => languages.isEmpty
      ? languageCode != 'yue'
      : languages.contains(languageCode);

  /// Whether a phone reporting [totalRamBytes] clears [minRamBytes].
  bool fitsFloor(int totalRamBytes) {
    final floor = minRamBytes;
    return floor == null || totalRamBytes >= floor;
  }

  /// The asset a loader points at, by convention the first one.
  ModelAsset get primary => assets.first;

  ModelAsset assetNamed(String fileName) =>
      assets.firstWhere((a) => a.fileName == fileName);

  /// The file filling [role].
  ///
  /// Throws when the catalog entry is malformed, which is a programming error
  /// caught by `asr_architecture_test.dart` rather than something a user can
  /// reach.
  ModelAsset assetFor(AsrAssetRole role) =>
      assets.firstWhere((a) => a.role == role);

  ModelAsset? maybeAssetFor(AsrAssetRole role) {
    for (final asset in assets) {
      if (asset.role == role) return asset;
    }
    return null;
  }
}

// Every URL here names a commit, never `main`: an upstream re-upload changes
// the bytes behind `main`, and the download then fails its checksum for good.
const String _senseVoiceBase =
    'https://huggingface.co/csukuangfj/'
    'sherpa-onnx-sense-voice-zh-en-ja-ko-yue-2024-07-17/'
    'resolve/2365baeacb507f821a0c8120fcee3d484dba7a07';

/// SenseVoice Small int8, the 2024-07-17 export.
///
/// The default for Chinese, Cantonese, Japanese and Korean, and for English on
/// a phone below Parakeet's memory floor ([defaultAsrFor]). Inverse text
/// normalization and punctuation are built in, which is why the main path needs
/// no separate punctuation pass.
///
/// **The older export, on purpose.** Same architecture and vocabulary as
/// [senseVoiceSmallInt8Sept2025], which this replaced: over the 15-minute
/// LibriSpeech set this one scored 4.5% WER and that one 15.6%
/// (`docs/eng/07-testing.md` §8, decision M28). A later date on an export is
/// not a better model.
///
/// The two assets are fetched individually rather than as the `.tar.bz2` the
/// sherpa-onnx release page offers: unpacking that would mean adding
/// `package:archive` and decompressing 228 MiB on a phone, to obtain two files
/// that are already served unpacked and answer HTTP range requests — which is
/// what makes the download resumable.
const ModelSpec senseVoiceSmallInt8 = ModelSpec(
  id: 'sensevoice-small-int8-2024-07-17',
  kind: ModelKind.asr,
  architecture: AsrArchitecture.senseVoice,
  useInverseTextNormalization: true,
  displayName: 'SenseVoice',
  subtitle: 'Small and fast, for Chinese, Japanese, Korean and English',
  languages: ['zh', 'en', 'ja', 'ko', 'yue'],
  licence: ModelLicence(
    'FunASR Model License v1.1',
    credit:
        'SenseVoiceSmall by FunAudioLLM / FunASR, Alibaba Group. '
        'Converted to ONNX by the sherpa-onnx project. '
        'huggingface.co/FunAudioLLM/SenseVoiceSmall',
  ),
  assets: [
    ModelAsset(
      fileName: 'model.int8.onnx',
      role: AsrAssetRole.model,
      url: '$_senseVoiceBase/model.int8.onnx',
      expectedBytes: 239233841,
      expectedSha256:
          'c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51',
    ),
    ModelAsset(
      fileName: 'tokens.txt',
      role: AsrAssetRole.tokens,
      url: '$_senseVoiceBase/tokens.txt',
      expectedBytes: 315894,
      expectedSha256:
          'f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc',
    ),
  ],
);

const String _senseVoiceSept2025Base =
    'https://huggingface.co/csukuangfj/'
    'sherpa-onnx-sense-voice-zh-en-ja-ko-yue-int8-2025-09-09/'
    'resolve/355f4d4884d8afd08aef04b9007a8556d7b463b2';

/// SenseVoice Small int8, the 2025-09-09 export. **Retired.**
///
/// The default speech model until it was measured (decision M28). It reports
/// Cantonese as the language of every English chunk, even when told English,
/// and writes upper-case text with letters missing and Chinese numerals for
/// spoken numbers: it behaves as a model tuned for Cantonese.
///
/// Kept so a copy already on a phone is recognised and can be deleted, and so
/// the recordings it transcribed still name it.
const ModelSpec senseVoiceSmallInt8Sept2025 = ModelSpec(
  id: 'sensevoice-small-int8-2025-09-09',
  kind: ModelKind.asr,
  architecture: AsrArchitecture.senseVoice,
  useInverseTextNormalization: true,
  displayName: 'SenseVoice (2025-09)',
  subtitle: 'The old speech model',
  retiredBecause: 'Garbled English, so a better version replaced it',
  languages: ['zh', 'en', 'ja', 'ko', 'yue'],
  licence: ModelLicence(
    'FunASR Model License v1.1',
    credit:
        'SenseVoiceSmall by FunAudioLLM / FunASR, Alibaba Group, tuned for '
        'Cantonese by ASLP-lab. Converted to ONNX by the sherpa-onnx project. '
        'huggingface.co/FunAudioLLM/SenseVoiceSmall',
  ),
  assets: [
    ModelAsset(
      fileName: 'model.int8.onnx',
      role: AsrAssetRole.model,
      url: '$_senseVoiceSept2025Base/model.int8.onnx',
      expectedBytes: 237115547,
      expectedSha256:
          '12ca1a2ae7ecf3e0019ef2822307ee0b5cadc9196569e379b4c4026f8205276d',
    ),
    ModelAsset(
      fileName: 'tokens.txt',
      role: AsrAssetRole.tokens,
      url: '$_senseVoiceSept2025Base/tokens.txt',
      expectedBytes: 315894,
      expectedSha256:
          'f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc',
    ),
  ],
);

/// What both Parakeets were trained on.
const List<String> _parakeetLanguages = [
  'bg', 'hr', 'cs', 'da', 'nl', 'en', 'et', 'fi', 'fr', 'de', 'el', 'hu',
  'it', 'lv', 'lt', 'mt', 'pl', 'pt', 'ro', 'sk', 'sl', 'es', 'sv', 'ru',
  'uk',
];

const String _parakeetUltraBase =
    'https://huggingface.co/csukuangfj/'
    'sherpa-onnx-nemo-parakeet-tdt-0.6b-ultra-int8/'
    'resolve/4b0343cafa24552cee726dedd0c36d7aaf97d87d';

/// Parakeet Ultra: NVIDIA's Parakeet TDT 0.6B v3, trained further by Moondream,
/// int8.
///
/// The default for the 25 European languages it covers, English included, on a
/// phone that clears its floor ([defaultAsrFor], decision M30). Chosen by a rule
/// written before anything was measured, on English, Polish and Hungarian
/// speech made to sound like a phone lying on a table: 41.4 % word error rate
/// against 57.1 % for [parakeetTdt06bV3Int8] through the voice detector as it
/// then was, and 24.7 % once the detector's copy was raised
/// (`docs/eng/07-testing.md` §8). Its other 22 languages have not been measured
/// here, and it has not run on a phone.
///
/// 640 MiB is a real cost and it is stated rather than smoothed over: nearly
/// three times SenseVoice, and the first download of a phone set to a European
/// language. The `minRamBytes` floor is about the encoder's activation working
/// set rather than the file, which is why it is 5 GB and not 1.
///
/// A transducer, so four files and no single "model" graph. It writes case,
/// punctuation and digits itself, so there is no normalisation switch to turn
/// on.
const ModelSpec parakeetTdt06bUltraInt8 = ModelSpec(
  id: 'parakeet-tdt-0.6b-ultra-int8',
  kind: ModelKind.asr,
  architecture: AsrArchitecture.transducer,
  displayName: 'Parakeet',
  subtitle: '25 European languages, accurate and quick for its size',
  languages: _parakeetLanguages,
  minRamBytes: 5 * _gb,
  licence: ModelLicence(
    'CC BY 4.0',
    credit:
        'Parakeet Ultra by Moondream, trained further from Parakeet TDT 0.6B '
        'v3 by NVIDIA. Converted to ONNX by the sherpa-onnx project. '
        'creativecommons.org/licenses/by/4.0',
  ),
  assets: [
    ModelAsset(
      fileName: 'encoder.int8.onnx',
      role: AsrAssetRole.encoder,
      url: '$_parakeetUltraBase/encoder.int8.onnx',
      expectedBytes: 653312951,
      expectedSha256:
          '11c856ea0e80397aeff33bdb14ff80e7adf67d331da1797626a9c57b16aa1250',
    ),
    ModelAsset(
      fileName: 'decoder.int8.onnx',
      role: AsrAssetRole.decoder,
      url: '$_parakeetUltraBase/decoder.int8.onnx',
      expectedBytes: 11845274,
      expectedSha256:
          '1fab98fe6c12aded87d2da66272cc9e148d0a0044ce3850a12fe56302ec4a922',
    ),
    ModelAsset(
      fileName: 'joiner.int8.onnx',
      role: AsrAssetRole.joiner,
      url: '$_parakeetUltraBase/joiner.int8.onnx',
      expectedBytes: 6355277,
      expectedSha256:
          '8a71aaccfdba3d451775507a889afd2257d2e754463fd81095a8c8f290f924c2',
    ),
    ModelAsset(
      fileName: 'tokens.txt',
      role: AsrAssetRole.tokens,
      url: '$_parakeetUltraBase/tokens.txt',
      expectedBytes: 93939,
      expectedSha256:
          'd58544679ea4bc6ac563d1f545eb7d474bd6cfa467f0a6e2c1dc1c7d37e3c35d',
    ),
  ],
);

const String _parakeetV3Base =
    'https://huggingface.co/csukuangfj/'
    'sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/'
    'resolve/2bda32ec70b097a55adaa07d9a7173915b43cc78';

/// NVIDIA Parakeet TDT 0.6B v3, int8. **Retired.**
///
/// The default for European languages until it was measured on more than clean
/// English (decision M30). The fault is in this file and not in the model: its
/// encoder was quantised badly. The same v3 quantised again got 9.7 % of the
/// words in clean English, Polish and Hungarian wrong, and this file 17.5 %.
/// Over quiet audio it writes English that nobody said, in 32 of 230 stretches
/// of mixed table speech, where [parakeetTdt06bUltraInt8], which replaced it,
/// did so in none.
///
/// Kept so a copy already on a phone is recognised and can be deleted, and so
/// the recordings it transcribed still name it.
const ModelSpec parakeetTdt06bV3Int8 = ModelSpec(
  id: 'parakeet-tdt-0.6b-v3-int8',
  kind: ModelKind.asr,
  architecture: AsrArchitecture.transducer,
  displayName: 'Parakeet (v3)',
  subtitle: 'The old speech model',
  retiredBecause: 'Invented English, so a better version replaced it',
  languages: _parakeetLanguages,
  minRamBytes: 5 * _gb,
  licence: ModelLicence(
    'CC BY 4.0',
    credit:
        'Parakeet TDT 0.6B v3 by NVIDIA. Converted to ONNX by the sherpa-onnx '
        'project. creativecommons.org/licenses/by/4.0',
  ),
  assets: [
    ModelAsset(
      fileName: 'encoder.int8.onnx',
      role: AsrAssetRole.encoder,
      url: '$_parakeetV3Base/encoder.int8.onnx',
      expectedBytes: 652184281,
      expectedSha256:
          'acfc2b4456377e15d04f0243af540b7fe7c992f8d898d751cf134c3a55fd2247',
    ),
    ModelAsset(
      fileName: 'decoder.int8.onnx',
      role: AsrAssetRole.decoder,
      url: '$_parakeetV3Base/decoder.int8.onnx',
      expectedBytes: 11845275,
      expectedSha256:
          '179e50c43d1a9de79c8a24149a2f9bac6eb5981823f2a2ed88d655b24248db4e',
    ),
    ModelAsset(
      fileName: 'joiner.int8.onnx',
      role: AsrAssetRole.joiner,
      url: '$_parakeetV3Base/joiner.int8.onnx',
      expectedBytes: 6355277,
      expectedSha256:
          '3164c13fc2821009440d20fcb5fdc78bff28b4db2f8d0f0b329101719c0948b3',
    ),
    ModelAsset(
      fileName: 'tokens.txt',
      role: AsrAssetRole.tokens,
      url: '$_parakeetV3Base/tokens.txt',
      expectedBytes: 93939,
      expectedSha256:
          'd58544679ea4bc6ac563d1f545eb7d474bd6cfa467f0a6e2c1dc1c7d37e3c35d',
    ),
  ],
);

const String _whisperBase =
    'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-base/'
    'resolve/bb53ee204431c90d314c1cc08d28d23e5b7927cc';

/// Whisper base, multilingual, int8.
///
/// The catch-all. Neither of the other two covers everything — SenseVoice is
/// five languages and Parakeet is European — and this one recognises around
/// ninety-nine at 153 MiB. It is slower than SenseVoice and less accurate than
/// Parakeet on the languages they each cover, and that is the honest trade: it
/// is here for the recording in a language the other two do not have. The
/// default for such a language on a phone Whisper small does not fit.
///
/// [forcedLanguage] stays null. Detection costs one extra decoder pass and is
/// the right default for an archive whose next recording may be in a different
/// language from the last.
const ModelSpec whisperBaseInt8 = ModelSpec(
  id: 'whisper-base-int8',
  kind: ModelKind.asr,
  architecture: AsrArchitecture.whisper,
  displayName: 'Whisper base',
  subtitle: 'Almost any language, but slower and less exact than the others',
  minRamBytes: 4 * _gb,
  licence: ModelLicence.mit,
  assets: [
    ModelAsset(
      fileName: 'base-encoder.int8.onnx',
      role: AsrAssetRole.encoder,
      url: '$_whisperBase/base-encoder.int8.onnx',
      expectedBytes: 29120534,
      expectedSha256:
          '0b8fb1304b6109976038efff5ace81720e00386f3ff6b54ee8c75291ca0a1e11',
    ),
    ModelAsset(
      fileName: 'base-decoder.int8.onnx',
      role: AsrAssetRole.decoder,
      url: '$_whisperBase/base-decoder.int8.onnx',
      expectedBytes: 130672026,
      expectedSha256:
          '9759d217388a01b3a4c7c15533201067b48ae819c4daafc8624e64b9409dc02d',
    ),
    ModelAsset(
      fileName: 'base-tokens.txt',
      role: AsrAssetRole.tokens,
      url: '$_whisperBase/base-tokens.txt',
      expectedBytes: 816730,
      expectedSha256:
          'b34b360dbb493e781e479794586d661700670d65564001f23024971d1f2fa126',
    ),
  ],
);

const String _whisperSmallBase =
    'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-small/'
    'resolve/8f3c18b358db4d1f2fc1eae49d75cd20989e4309';

/// Whisper small, multilingual, int8.
///
/// The accuracy tier above Whisper base, same ~99 languages and the same
/// reason to exist: neither SenseVoice nor Parakeet covers everything.
/// 358 MiB against base's 153 — more than double — for a real drop in word
/// error rate on accented and noisy audio, which is the trade a capable phone
/// can afford and a 4 GB one cannot. The default for a language neither of them
/// covers ([defaultAsrFor]).
///
/// Shares base's tokenizer (`small-tokens.txt` hashes identically to
/// `base-tokens.txt`) — Whisper's vocabulary does not change across sizes.
const ModelSpec whisperSmallInt8 = ModelSpec(
  id: 'whisper-small-int8',
  kind: ModelKind.asr,
  architecture: AsrArchitecture.whisper,
  displayName: 'Whisper small',
  subtitle: 'Almost any language, larger and more accurate than base',
  minRamBytes: 5 * _gb,
  licence: ModelLicence.mit,
  assets: [
    ModelAsset(
      fileName: 'small-encoder.int8.onnx',
      role: AsrAssetRole.encoder,
      url: '$_whisperSmallBase/small-encoder.int8.onnx',
      expectedBytes: 112442483,
      expectedSha256:
          '4cbe7b22fa9026b843b60a68640c747de05bafb1a11b57edc0e66c232d9f33a9',
    ),
    ModelAsset(
      fileName: 'small-decoder.int8.onnx',
      role: AsrAssetRole.decoder,
      url: '$_whisperSmallBase/small-decoder.int8.onnx',
      expectedBytes: 262226114,
      expectedSha256:
          'acad50b5c782696e91b55914cc5ab4f756f1532f76e22aa6fc615f39fb69a8ee',
    ),
    ModelAsset(
      fileName: 'small-tokens.txt',
      role: AsrAssetRole.tokens,
      url: '$_whisperSmallBase/small-tokens.txt',
      expectedBytes: 816730,
      expectedSha256:
          'b34b360dbb493e781e479794586d661700670d65564001f23024971d1f2fa126',
    ),
  ],
);

const String _moonshineBase =
    'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-tiny-en-int8/'
    'resolve/bf2b762c076d8ea61e2af0b3851c9564fb77552e';

/// Moonshine Tiny, English, int8.
///
/// The original bottom of the range, now undercut by Moonshine v2 Tiny at a
/// third of the size. English only, and less accurate than the larger models —
/// but 118 MiB and fast enough that a cheap device stops being a device that
/// cannot transcribe. Kept so an existing download is not declared wasted.
const ModelSpec moonshineTinyEnInt8 = ModelSpec(
  id: 'moonshine-tiny-en-int8',
  kind: ModelKind.asr,
  architecture: AsrArchitecture.moonshine,
  displayName: 'Moonshine Tiny',
  subtitle: 'English only, the fastest and the least exact',
  languages: ['en'],
  licence: ModelLicence.mit,
  assets: [
    ModelAsset(
      fileName: 'preprocess.onnx',
      role: AsrAssetRole.preprocessor,
      url: '$_moonshineBase/preprocess.onnx',
      expectedBytes: 6800738,
      expectedSha256:
          'f33addce61a143460fe753b5ee5b7db255e5140b5b779c065b94f6c83ff0bf4e',
    ),
    ModelAsset(
      fileName: 'encode.int8.onnx',
      role: AsrAssetRole.encoder,
      url: '$_moonshineBase/encode.int8.onnx',
      expectedBytes: 18249187,
      expectedSha256:
          '8774dfba578de027ec6595c2c654a0836434489bc963a0db124a7f181f571acb',
    ),
    ModelAsset(
      fileName: 'uncached_decode.int8.onnx',
      role: AsrAssetRole.uncachedDecoder,
      url: '$_moonshineBase/uncached_decode.int8.onnx',
      expectedBytes: 53216096,
      expectedSha256:
          '216737000dd5881a17aa043f6bbd286add33e4c3b0ae257153e2ec15438bdc41',
    ),
    ModelAsset(
      fileName: 'cached_decode.int8.onnx',
      role: AsrAssetRole.cachedDecoder,
      url: '$_moonshineBase/cached_decode.int8.onnx',
      expectedBytes: 45264830,
      expectedSha256:
          '2aff28bba6a03d8dcf5c9feac45462629bae37317442299f28115ad09da773f6',
    ),
    ModelAsset(
      fileName: 'tokens.txt',
      role: AsrAssetRole.tokens,
      url: '$_moonshineBase/tokens.txt',
      expectedBytes: 436688,
      expectedSha256:
          '1165c2aeb9f72f457a83be2d459a09054f27490acd9b41bd43794dfd25e296ea',
    ),
  ],
);

const String _moonshineBaseModelBase =
    'https://huggingface.co/csukuangfj/sherpa-onnx-moonshine-base-en-int8/'
    'resolve/052b0798ad1bf046a140fdd4efcd9426530fa3f5';

/// Moonshine Base, English, int8.
///
/// The accuracy step up from Moonshine Tiny, same four-graph shape and same
/// tokenizer (`tokens.txt` hashes identically to Tiny's), at roughly 2.4×
/// the size — 274 MiB against 118. Still English only, and still no RAM
/// floor: the encoder's activation footprint scales gently enough that this
/// stays a size cost rather than a memory-tier one.
const ModelSpec moonshineBaseEnInt8 = ModelSpec(
  id: 'moonshine-base-en-int8',
  kind: ModelKind.asr,
  architecture: AsrArchitecture.moonshine,
  displayName: 'Moonshine Base',
  subtitle: 'English only, more accurate than Tiny and still fast',
  languages: ['en'],
  licence: ModelLicence.mit,
  assets: [
    ModelAsset(
      fileName: 'preprocess.onnx',
      role: AsrAssetRole.preprocessor,
      url: '$_moonshineBaseModelBase/preprocess.onnx',
      expectedBytes: 14077290,
      expectedSha256:
          'ffa630d395c5ccf76f5d4954be5b882df76aaf6491519ec01fd82ea7a3819fb2',
    ),
    ModelAsset(
      fileName: 'encode.int8.onnx',
      role: AsrAssetRole.encoder,
      url: '$_moonshineBaseModelBase/encode.int8.onnx',
      expectedBytes: 50311494,
      expectedSha256:
          '7e38770f776f2e5583a53b052936005df2ba5c833d7e09c2a5fd796b94bf73e2',
    ),
    ModelAsset(
      fileName: 'uncached_decode.int8.onnx',
      role: AsrAssetRole.uncachedDecoder,
      url: '$_moonshineBaseModelBase/uncached_decode.int8.onnx',
      expectedBytes: 122120451,
      expectedSha256:
          'c01f4b35093bcac20d352d23a75a539e772964579f9d024a90e5e6f09cae9987',
    ),
    ModelAsset(
      fileName: 'cached_decode.int8.onnx',
      role: AsrAssetRole.cachedDecoder,
      url: '$_moonshineBaseModelBase/cached_decode.int8.onnx',
      expectedBytes: 99983837,
      expectedSha256:
          '2db74e51cedf64a8b1be3c8192e0bb5e4923af0e90bd9e87f8e8771873f8ea03',
    ),
    ModelAsset(
      fileName: 'tokens.txt',
      role: AsrAssetRole.tokens,
      url: '$_moonshineBaseModelBase/tokens.txt',
      expectedBytes: 436688,
      expectedSha256:
          '1165c2aeb9f72f457a83be2d459a09054f27490acd9b41bd43794dfd25e296ea',
    ),
  ],
);

const String _dolphinSmallCtcBase =
    'https://huggingface.co/csukuangfj/'
    'sherpa-onnx-dolphin-small-ctc-multi-lang-int8-2025-04-02/'
    'resolve/c8b6689509acfcd744c04e5e169164f9ac4cae32';

/// Dolphin small, CTC branch, multilingual, int8.
///
/// The language-coverage entry: 40 Eastern languages across East, South and
/// Southeast Asia and the Middle East, plus 22 Chinese dialects — Vietnamese,
/// Thai, Indonesian, Bengali and Urdu among them, none of which SenseVoice,
/// Parakeet or Whisper's auto-detect handle well. Converted from
/// DataoceanAI/Tsinghua's Dolphin using only its CTC branch, which is why
/// this is a single graph rather than an encoder/decoder pair: no
/// autoregressive decoding, so no RAM floor either.
///
/// The small tier, not base: base's word error rate (33.3%) is materially
/// worse than small's (25.2%) for 132 MiB more, and a model chosen for reach
/// into languages the app cannot otherwise transcribe at all should not also
/// be the least accurate one in the catalog.
const ModelSpec dolphinSmallCtcMultiLangInt8 = ModelSpec(
  id: 'dolphin-small-ctc-multi-lang-int8-2025-04-02',
  kind: ModelKind.asr,
  architecture: AsrArchitecture.dolphin,
  displayName: 'Dolphin',
  subtitle: 'Covers 40 Asian and Middle Eastern languages',
  languages: [
    'zh', 'ja', 'th', 'ru', 'ko', 'id', 'vi', 'yue', 'hi', 'ur', 'ms', 'uz',
    'ar', 'fa', 'bn', 'ta', 'te', 'ug', 'gu', 'my', 'tl', 'kk', 'or', 'ne',
    'mn', 'km', 'jv', 'lo', 'si', 'fil', 'ps', 'pa', 'kab', 'ba', 'ks', 'tg',
    'su', 'mr', 'ky', 'az',
  ],
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'model.int8.onnx',
      role: AsrAssetRole.model,
      url: '$_dolphinSmallCtcBase/model.int8.onnx',
      expectedBytes: 249658954,
      expectedSha256:
          'c1afcb9265de0ebd853eb8f570b371f399a6f9b2b9af9a3cb17c2e509171e697',
    ),
    ModelAsset(
      fileName: 'tokens.txt',
      role: AsrAssetRole.tokens,
      url: '$_dolphinSmallCtcBase/tokens.txt',
      expectedBytes: 504662,
      expectedSha256:
          'c3788261a51df1899ea4b210b552cd42139204de72c0ad60f6cebb199078872e',
    ),
  ],
);

const String _moonshineV2TinyBase =
    'https://huggingface.co/csukuangfj2/'
    'sherpa-onnx-moonshine-tiny-en-quantized-2026-02-27/'
    'resolve/d1e6c30921780b8508d04b492dfb3ce8a51605d4';

/// Moonshine v2 Tiny, English, quantized (2026-02-27).
///
/// The new floor of the speech catalog: 42 MiB, a third of Moonshine Tiny v1,
/// in two graphs instead of four. For the phone that has nothing to spare and
/// the user who wants a first recording to work before anything large has
/// downloaded. English only, and the least exact model here — the v2 Tiny
/// trades accuracy for size even harder than v1 did.
///
/// Needs sherpa-onnx 1.13.8 or later, which fixed v2 hallucinating text over
/// silence, which is one reason the pubspec floor never goes below it.
const ModelSpec moonshineV2TinyEn = ModelSpec(
  id: 'moonshine-v2-tiny-en-2026-02-27',
  kind: ModelKind.asr,
  architecture: AsrArchitecture.moonshineV2,
  displayName: 'Moonshine v2 Tiny',
  subtitle: 'The smallest speech model, English only, for phones with no room',
  languages: ['en'],
  licence: ModelLicence.mit,
  assets: [
    ModelAsset(
      fileName: 'encoder_model.ort',
      role: AsrAssetRole.encoder,
      url: '$_moonshineV2TinyBase/encoder_model.ort',
      expectedBytes: 13281600,
      expectedSha256:
          '94e90a4654fc45cdfedb77c4c08e1739f48862998e58fada384b25118134f221',
    ),
    ModelAsset(
      fileName: 'decoder_model_merged.ort',
      role: AsrAssetRole.mergedDecoder,
      url: '$_moonshineV2TinyBase/decoder_model_merged.ort',
      expectedBytes: 30412256,
      expectedSha256:
          'cf524c4862d36e9e5ab032eddc73637efd822d70e868ac575cf1a46e1e4708a0',
    ),
    ModelAsset(
      fileName: 'tokens.txt',
      role: AsrAssetRole.tokens,
      url: '$_moonshineV2TinyBase/tokens.txt',
      expectedBytes: 549350,
      expectedSha256:
          '2870d843e14c1e187bf1913a521562a63b53933814bd7f2145120468f494a049',
    ),
  ],
);

const String _moonshineV2BaseBase =
    'https://huggingface.co/csukuangfj2/'
    'sherpa-onnx-moonshine-base-en-quantized-2026-02-27/'
    'resolve/8f4d6c58c03d40bcea40043bb7120a878f2bbef6';

/// Moonshine v2 Base, English, quantized (2026-02-27).
///
/// Half the size of Moonshine Base v1 (135 MiB against 274) for the same job,
/// and the same tokenizer as v2 Tiny — `tokens.txt` hashes identically. Both
/// v1 entries stay so that nobody's existing download is declared wasted.
const ModelSpec moonshineV2BaseEn = ModelSpec(
  id: 'moonshine-v2-base-en-2026-02-27',
  kind: ModelKind.asr,
  architecture: AsrArchitecture.moonshineV2,
  displayName: 'Moonshine v2 Base',
  subtitle: 'English only, accurate for its size and quick',
  languages: ['en'],
  licence: ModelLicence.mit,
  assets: [
    ModelAsset(
      fileName: 'encoder_model.ort',
      role: AsrAssetRole.encoder,
      url: '$_moonshineV2BaseBase/encoder_model.ort',
      expectedBytes: 31326816,
      expectedSha256:
          '7c66495948d0d08ec1af454cd4b5514862ae6511e94712a60e6d83eaec8dc8cf',
    ),
    ModelAsset(
      fileName: 'decoder_model_merged.ort',
      role: AsrAssetRole.mergedDecoder,
      url: '$_moonshineV2BaseBase/decoder_model_merged.ort',
      expectedBytes: 109424400,
      expectedSha256:
          'd9d7b333af34bc552580576ddcf248a1c6c839e0d3b43b09afb9376ed009899d',
    ),
    ModelAsset(
      fileName: 'tokens.txt',
      role: AsrAssetRole.tokens,
      url: '$_moonshineV2BaseBase/tokens.txt',
      expectedBytes: 549350,
      expectedSha256:
          '2870d843e14c1e187bf1913a521562a63b53933814bd7f2145120468f494a049',
    ),
  ],
);

const String _qwen3AsrBase =
    'https://huggingface.co/csukuangfj2/'
    'sherpa-onnx-qwen3-asr-0.6B-int8-2026-03-25/'
    'resolve/68818b2313fe77bd06f6a7c5068ff3ef59d02b8a';

/// Qwen3-ASR 0.6B, int8 (2026-03-25).
///
/// The widest single model in the catalog: 28 languages and 22 Chinese
/// dialects, with automatic language identification — so, unlike Cohere
/// Transcribe, it needs no language setting the app does not have.
///
/// Its makers claim 30. Polish and Hungarian are left out: over speech as a
/// phone on a table hears it, it got 82 % and 97 % of their words wrong
/// (`docs/eng/07-testing.md` §8). The rest is the makers' word, unmeasured here
/// except for English.
///
/// The decoder is a 0.6B language model, which is where the cost is: 941 MiB
/// on disk, read into ordinary heap by ONNX Runtime rather than mapped, and
/// decoded autoregressively. The floor is set at the 8 GB class.
///
/// **Loads with onnxruntime's memory arena off** (decision M16). Measured on
/// the S23, profile build, over a 15-minute LibriSpeech set: the arena grew the
/// process from 1.5 GB at load to a 2.5 GB plateau, sizing itself to the
/// longest segment it had seen — the growth behind the field kills in
/// `docs/eng/12-native-asr-runtime.md`. Off, it stays flat at ~1.5 GB, the
/// transcript is byte-identical, and the real-time factor goes from 0.35 to
/// 0.40.
///
/// sherpa-onnx 1.13.8 fixed a data race in this recogniser and a
/// hallucination with hotwords on; both are in the locked version.
const ModelSpec qwen3Asr06bInt8 = ModelSpec(
  id: 'qwen3-asr-0.6b-int8-2026-03-25',
  kind: ModelKind.asr,
  architecture: AsrArchitecture.qwen3Asr,
  ortProfile: OrtSessionProfile.arenaOff,
  // Peak PSS + SwapPss with the arena off, measured as above.
  asrResidentBytes: 1540 << 20,
  displayName: 'Qwen3-ASR',
  subtitle: '28 languages and 22 Chinese dialects, and detects which is spoken',
  minRamBytes: _floorNominal8Gb,
  languages: [
    'zh',
    'en',
    'yue',
    'ar',
    'de',
    'fr',
    'es',
    'pt',
    'id',
    'it',
    'ko',
    'ru',
    'th',
    'vi',
    'ja',
    'tr',
    'hi',
    'ms',
    'nl',
    'sv',
    'da',
    'fi',
    'cs',
    'fil',
    'fa',
    'el',
    'mk',
    'ro',
  ],
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'conv_frontend.onnx',
      role: AsrAssetRole.convFrontend,
      url: '$_qwen3AsrBase/conv_frontend.onnx',
      expectedBytes: 44148281,
      expectedSha256:
          'd22dc4423e0940e49884e903d2ea2f7e5567c14fc1aed97e4e26d6b8f208ef9e',
    ),
    ModelAsset(
      fileName: 'encoder.int8.onnx',
      role: AsrAssetRole.encoder,
      url: '$_qwen3AsrBase/encoder.int8.onnx',
      expectedBytes: 182491662,
      expectedSha256:
          '60748d3e6744a57c9c91e1b17424a6c2990567e8adceb0783940c03ed98fa9d9',
    ),
    ModelAsset(
      fileName: 'decoder.int8.onnx',
      role: AsrAssetRole.decoder,
      url: '$_qwen3AsrBase/decoder.int8.onnx',
      expectedBytes: 755914231,
      expectedSha256:
          '4f6885be5959ae26af3089d38ee7972c5fafbeeb1cf8d5e76eab6d8b61ca5771',
    ),
    // Saved flat beside the graphs: the model directory *is* the tokenizer
    // directory, and the names below are the ones sherpa looks for in it.
    ModelAsset(
      fileName: 'vocab.json',
      role: AsrAssetRole.tokenizerVocab,
      url: '$_qwen3AsrBase/tokenizer/vocab.json',
      expectedBytes: 2776833,
      expectedSha256:
          'ca10d7e9fb3ed18575dd1e277a2579c16d108e32f27439684afa0e10b1440910',
    ),
    ModelAsset(
      fileName: 'merges.txt',
      role: AsrAssetRole.tokenizerMerges,
      url: '$_qwen3AsrBase/tokenizer/merges.txt',
      expectedBytes: 1671853,
      expectedSha256:
          '8831e4f1a044471340f7c0a83d7bd71306a5b867e95fd870f74d0c5308a904d5',
    ),
    ModelAsset(
      fileName: 'tokenizer_config.json',
      role: AsrAssetRole.tokenizerConfig,
      url: '$_qwen3AsrBase/tokenizer/tokenizer_config.json',
      expectedBytes: 12487,
      expectedSha256:
          '4942d005604266809309cabc9f4e9cb89ce855d59b14681fdc0e1cc62ea26c4c',
    ),
  ],
);

/// Silero VAD.
///
/// Required before any recording can be segmented — VAD is what produces
/// natural, punctuation-aligned boundaries with real start times, which is
/// exactly the shape `transcript_segments` and speaker attribution want
/// (`docs/eng/03-ml-stack.md` §1.2). At 1.7 MiB it downloads in a second, so it
/// is fetched first and without ceremony.
const ModelSpec sileroVad = ModelSpec(
  id: 'silero-vad-v4',
  kind: ModelKind.vad,
  displayName: 'Voice activity detection',
  subtitle: 'Finds where speech starts and stops',
  licence: ModelLicence.mit,
  assets: [
    ModelAsset(
      fileName: 'silero_vad.onnx',
      url:
          'https://huggingface.co/csukuangfj/vad/'
          'resolve/fba88cd2e921609e7675c3aaf51e0b9b295da4bc/'
          'silero_vad.onnx',
      expectedBytes: 1807522,
      expectedSha256:
          'a35ebf52fd3ce5f1469b2a36158dba761bc47b973ea3382b3186ca15b1f5af28',
    ),
  ],
);

/// Speaker embeddings — CAM++ from 3D-Speaker, trained on Chinese and English
/// speech from about 200,000 speakers, 192-dim. The default.
///
/// **Both thresholds are measured** (`docs/eng/15-speaker-models-plan.md` §3,
/// `tool/speaker_eval.dart`): 480 LibriSpeech utterances from 40 speakers,
/// every pair, clean and with noise at 15 dB, full length and cut to 3 s and
/// 1.5 s. The match threshold is the distance at which different people are
/// judged the same voice about one time in a thousand *with noise* — noise
/// moves different people closer together, so the clean figure would merge
/// more of them in a real room. Wrong in the cheaper direction. When it errs it produces two `Recognized Voice` entries for one
/// person, which is visible in the transcript and one tap to merge. The
/// opposite error — one entry for two people — puts words in the wrong
/// person's mouth and nothing on screen says so.
///
/// LibriSpeech is read speech recorded at home, cleaner than a phone on a
/// table. The numbers chose the model and set the thresholds; they are not a
/// promise about a real room. `speaker_samples` keeps every embedding so the
/// archive can be re-clustered when a room is measured.
const ModelSpec camPlusPlusZhEn = ModelSpec(
  id: 'campplus-sv-zh-en-16k-common-advanced',
  kind: ModelKind.speakerEmbedding,
  displayName: 'CAM++',
  subtitle: 'Tells voices apart the most exactly of those we measured',
  // FMR 0.1% at 15 dB SNR, full-length utterances: 0.473 (clean: 0.521).
  matchDistanceThreshold: 0.48,
  // Twelve real meetings from a table microphone, one archive through all of
  // them (15-speaker-models-plan.md §8): somebody already known is given a new
  // voice in 5% of the meetings they come back to, against 14% at 6 s and 55%
  // when one piece enrols. 10 and 12 s gain nothing.
  minimumEnrollEvidence: Duration(seconds: 8),
  // The same meetings (§9): with both of these, 49 voices for 46 people
  // instead of 56, nobody more lost and less speech under the wrong name. The
  // share was chosen from 2, 3 and 5%; 5% loses people.
  minimumEnrollShare: 0.03,
  ignoresMixedPieces: true,
  // Separation DER (fp32 segmentation) 16.2% at 0.9 and 15.9% at 1.0, then a
  // cliff: 22.7% at 1.1 (worst meeting 43.7%), where voices merge. Noise
  // moves voices together, toward the cliff, so one step back from it.
  // Sherpa's 0.5 scored 42.6%.
  clusterThreshold: 0.9,
  // Real meetings from a table microphone (15-speaker-models-plan.md §6.3):
  // 55% of the changes that can be cut, 0.35 cuts a minute off target. 0.9
  // misses a fifth more of them, 0.7 puts half as many again off target.
  turnSplitThreshold: 0.8,
  turnSplitResidentBytes: 117 * 1024 * 1024,
  embeddingDim: 192,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: '3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx',
      url:
          'https://huggingface.co/csukuangfj/speaker-embedding-models/'
          // Pinned: `main` was re-uploaded on 2026-11-19 with different bytes,
          // and the thresholds above were measured on this file.
          'resolve/0743f301363dec56491a490f6d6cbc9d67f9a3bf/'
          '3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx',
      expectedBytes: 28281164,
      expectedSha256:
          'aa3cfc16963a10586a9393f5035d6d6b57e98d358b347f80c2a30bf4f00ceba2',
    ),
  ],
);

/// Speaker embeddings — NVIDIA's TitaNet small, trained on English, 192-dim.
///
/// The alternative: a different family from CAM++, about a third faster per
/// utterance on the eval machine and a little less exact. Measured the same
/// way as [camPlusPlusZhEn], and its thresholds are its own.
const ModelSpec titaNetSmall = ModelSpec(
  id: 'nemo-titanet-small-en',
  kind: ModelKind.speakerEmbedding,
  displayName: 'TitaNet small',
  subtitle: 'Tells voices apart faster, and a little less exactly',
  // FMR 0.1% at 15 dB SNR, full-length utterances: 0.438 (clean: 0.543).
  matchDistanceThreshold: 0.44,
  // No [ModelSpec.minimumEnrollEvidence]: measured, and no floor passed the
  // rule written for it (15-speaker-models-plan.md §8.3). Up to 12 s, somebody
  // already known is still given a new voice in 30% of the meetings they come
  // back to, where the rule allows 10%. So one piece still enrols.
  // Nor [ModelSpec.ignoresMixedPieces]: without a floor nobody ever waits, so
  // a mixed piece could not get its name later either, and speech without one
  // goes from 2.3 to 9.1% (§9.4).
  // Separation DER (fp32 segmentation) 14.1% at 0.9 and 13.4% at 1.0, then
  // the same cliff as CAM++: 19.0% at 1.1, worst meeting 43.7%. One step
  // back. Sherpa's 0.5 scored 38.4%.
  clusterThreshold: 0.9,
  // Measured as CAM++'s was, on its own: 55% of the changes, 0.35 a minute
  // off target, against 0.57 at 0.7.
  turnSplitThreshold: 0.8,
  turnSplitResidentBytes: 223 * 1024 * 1024,
  embeddingDim: 192,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'nemo_en_titanet_small.onnx',
      url:
          'https://huggingface.co/csukuangfj/speaker-embedding-models/'
          'resolve/7829dca2f727a909e19d85983779c16db91a8f98/'
          'nemo_en_titanet_small.onnx',
      expectedBytes: 40257283,
      expectedSha256:
          'ad4a1802485d8b34c722d2a9d04249662f2ece5d28a7a039063ca22f515a789e',
    ),
  ],
);

/// What Automatic uses for speakers, and what the empty Speakers row offers.
const ModelSpec defaultSpeakerModel = camPlusPlusZhEn;

/// Speaker embeddings — CAM++ trained on VoxCeleb, 512-dim. **Retired.**
///
/// This was the speaker model until it was measured, and it could not tell
/// voices apart: on the eval set its equal-error rate was 39% at full length,
/// and on sherpa-onnx's own speaker test recordings two different people came
/// out closer (0.034) than one person's two takes (0.923). At the 0.35 it
/// shipped with it merged different people — the expensive error. The catalog
/// also said 192-dim; the file says 512. CAM++ zh-en, through the same code on
/// the same audio, scored 0.8% (`docs/eng/15-speaker-models-plan.md` §3).
///
/// Kept so a copy already on a phone is recognised and can be deleted, and so
/// voices it enrolled keep their model id. No threshold: nothing may attribute
/// with it.
const ModelSpec camPlusPlusVoxCeleb = ModelSpec(
  id: 'campplus-sv-en-voxceleb-16k',
  kind: ModelKind.speakerEmbedding,
  displayName: 'CAM++ VoxCeleb',
  subtitle: 'The old speaker model',
  retiredBecause: 'Measured unable to tell voices apart reliably',
  embeddingDim: 512,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: '3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx',
      url:
          'https://huggingface.co/csukuangfj/speaker-embedding-models/'
          'resolve/0743f301363dec56491a490f6d6cbc9d67f9a3bf/'
          '3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx',
      expectedBytes: 29596978,
      expectedSha256:
          '357a834f702b80161e5b981182c038e18553c1f2ca752ed6cec2052365d4129b',
    ),
  ],
);

/// Pyannote segmentation 3.0, full precision — what separates turns, for
/// Re-detect speakers and for cutting an utterance where the voice changes
/// ([ModelSpec.turnSplitThreshold]).
///
/// Finds the turn boundaries before anything is embedded, so each embedding
/// describes one voice even when people talk over each other. It arrives with
/// a speaker model ([companionsOf]) and does nothing without one. Deleting it
/// costs both features and nothing else.
///
/// **fp32, not int8, and that was measured on a real recording** (`docs/eng/
/// 15-speaker-models-plan.md` §3.4). On a phone memo of a conversation under
/// steady background noise, the int8 file found speech in 19% of the
/// transcribed lines — none at all in whole thirty-second chunks the voice
/// detector heard as 99% speech — and Re-detect attributed 4 lines of 33.
/// This file found speech in 97% of them. The 4.5 MB is the price; the rule
/// that picked SenseVoice int8 (quantise before size) is right for a
/// recogniser measured by WER and wrong for a detector nobody had measured.
const ModelSpec pyannoteSegmentation = ModelSpec(
  id: 'pyannote-segmentation-3-0',
  kind: ModelKind.speakerSegmentation,
  displayName: 'Speaker separation',
  subtitle: 'Finds who spoke when in group meetings',
  licence: ModelLicence.mit,
  assets: [
    ModelAsset(
      fileName: 'sherpa-onnx-pyannote-segmentation-3-0.onnx',
      url:
          'https://huggingface.co/csukuangfj/'
          'sherpa-onnx-pyannote-segmentation-3-0/'
          'resolve/9403a6902bb58e3d5ae8c7e77c3422de279db2e0/'
          'model.onnx',
      expectedBytes: 5992913,
      expectedSha256:
          '220ad67ca923bef2fa91f2390c786097bf305bceb5e261d4af67b38e938e1079',
    ),
  ],
);

/// Pyannote segmentation 3.0, int8. **Retired** — see [pyannoteSegmentation].
const ModelSpec pyannoteSegmentationInt8 = ModelSpec(
  id: 'pyannote-segmentation-3-0-int8',
  kind: ModelKind.speakerSegmentation,
  displayName: 'Speaker separation (int8)',
  subtitle: 'The old separation model',
  retiredBecause: 'Missed most speech in noisy recordings',
  licence: ModelLicence.mit,
  assets: [
    ModelAsset(
      fileName: 'sherpa-onnx-pyannote-segmentation-3-0.int8.onnx',
      url:
          'https://huggingface.co/csukuangfj/'
          'sherpa-onnx-pyannote-segmentation-3-0/'
          'resolve/9403a6902bb58e3d5ae8c7e77c3422de279db2e0/'
          'model.int8.onnx',
      expectedBytes: 1540506,
      expectedSha256:
          'd582f4b4c6b48205de7e0643c57df0df5615a3c176189be3fc461e9d18827b5d',
    ),
  ],
);

const int _gb = 1 << 30;

// RAM floors, in the bytes a device actually *reports*.
//
// The units here were a real bug and a subtle one. `minRamBytes` is compared
// against the probe's reading, and a phone sold as "8 GB" reports about 7.3
// once the kernel and the GPU have taken their carve-outs — which the rest of
// the codebase already knows, in `supportedDeviceFloorGb` and in `tierFor`.
// A floor written as a flat `8 * _gb` is satisfied by no 8 GB device that
// exists: it silently means "12 GB and up".
//
// Gemma 4 E2B shipped with exactly that. Google's on-device model, gated off
// every device it was built for, on a Galaxy S23 with room to spare.
//
// So the floors are named after the hardware class they admit, and the ~0.8 GB
// carve-out is applied once, here, rather than remembered at each use. Integer
// division keeps them const, which `ModelSpec` requires.

/// Admits a device sold as 6 GB. The same number as the sequential tier's
/// boundary in `tierFor`: below it no language model runs at all.
const int _floorNominal6Gb = 48 * _gb ~/ 10;

/// Admits a device sold as 8 GB — this app's supported floor. Deliberately the
/// same number as `supportedDeviceFloorGb`, which is the co-resident boundary:
/// the supported device and the model floor are one decision, and letting them
/// drift means shipping a model no supported device can select.
const int _floorNominal8Gb = 68 * _gb ~/ 10;

/// Admits a 12 GB flagship and nothing smaller. For models that genuinely do
/// not fit the supported device.
const int _floorNominal12Gb = 108 * _gb ~/ 10;

/// Gemma 4 E2B instruct, LiteRT build. The default on an 8 GB phone.
///
/// Google's on-device line, built for a phone rather than shrunk onto one.
/// Measured on a Galaxy S23 on 2026-12-24 with the benchmark's prompt: on the
/// GPU 312–317 tok/s prefill and 24–25.5 tok/s decode, 17.7 s for the first
/// load ever and 7.2 s after it, 2.6 GB in total of which 2.0 GB is graphics
/// memory. On the CPU, its fallback, 124 and 16.4 tok/s in 1.5 GB.
///
/// Pinned to a revision, like every language model here. The file on `main` has
/// changed since the one that was measured.
const ModelSpec gemma4E2b = ModelSpec(
  id: 'gemma-4-e2b-it-litert',
  kind: ModelKind.llm,
  displayName: 'Gemma 4 E2B',
  subtitle: "Google's on-device model, for cleanup, summaries and Ask",
  llmBackend: LlmBackend.gpu,
  llmFamily: LlmFamily.gemma4,
  llmFootprint: LlmFootprint(
    residentBytes: 672 << 20,
    outsideBytes: 2000 << 20,
    measuredOn: 'Galaxy S23, 2026-12-24',
  ),
  minRamBytes: _floorNominal8Gb,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'gemma-4-E2B-it.litertlm',
      url:
          'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/'
          'resolve/b3ca0d2f076785a8f4b2219ddbd2bdb99954eae1/'
          'gemma-4-E2B-it.litertlm',
      expectedBytes: 2588147712,
      expectedSha256:
          '181938105e0eefd105961417e8da75903eacda102c4fce9ce90f50b97139a63c',
    ),
  ],
);

/// LFM2.5 1.2B Instruct, int4 LiteRT build. The option for a 6 GB phone.
///
/// Liquid AI's hybrid convolution-attention model, built for decode speed on a
/// CPU. The CPU is where it runs: the Galaxy S23's GPU refuses it. Measured
/// there on 2026-12-24 at 121–128 tok/s prefill and 30–32 tok/s decode, 1.5 GB
/// in total of which about 720 MB is a weight cache backed by a file.
///
/// **Licence: LFM Open License v1.0, not Apache.** Free for commercial use
/// below US$10M annual revenue. The entry to re-check before a commercial
/// release.
const ModelSpec lfm25_1_2b = ModelSpec(
  id: 'lfm2.5-1.2b-instruct-int4-litert',
  kind: ModelKind.llm,
  displayName: 'LFM2.5 1.2B',
  subtitle:
      'Small and quick, for cleanup and summaries, under the LFM Open License',
  llmBackend: LlmBackend.cpu,
  llmFamily: LlmFamily.general,
  llmFootprint: LlmFootprint(
    residentBytes: 600 << 20,
    outsideBytes: 750 << 20,
    measuredOn: 'Galaxy S23, 2026-12-24',
  ),
  minRamBytes: _floorNominal6Gb,
  licence: ModelLicence.lfmOpen,
  assets: [
    ModelAsset(
      fileName: 'LFM2.5-1.2B-Instruct_int4.litertlm',
      url:
          'https://huggingface.co/litert-community/LFM2.5-1.2B-Instruct/'
          'resolve/9d37139c974f98730f275e9e35a5a9c3674c8702/'
          'LFM2.5-1.2B-Instruct_int4.litertlm',
      expectedBytes: 736015744,
      expectedSha256:
          'e904729a8a8a0160658cb7cd22992e270a0547c05cc45b08c47ece5c0e29425b',
    ),
  ],
);

/// Gemma 4 E4B instruct, LiteRT build. For a 12 GB phone.
///
/// The larger of Google's two on-device Gemma 4 models. Nobody has measured it
/// for this app: the footprint is an estimate from the file and from what E2B
/// costs, so it is listed and never suggested.
const ModelSpec gemma4E4b = ModelSpec(
  id: 'gemma-4-e4b-it-litert',
  kind: ModelKind.llm,
  displayName: 'Gemma 4 E4B',
  subtitle: "Google's larger on-device model, for better summaries",
  llmBackend: LlmBackend.gpu,
  llmFamily: LlmFamily.gemma4,
  llmFootprint: LlmFootprint(
    residentBytes: 900 << 20,
    outsideBytes: 3000 << 20,
  ),
  minRamBytes: _floorNominal12Gb,
  offeredByDefault: false,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'gemma-4-E4B-it.litertlm',
      url:
          'https://huggingface.co/litert-community/gemma-4-E4B-it-litert-lm/'
          'resolve/2eee7ac325f20eb8c9ac1d0e972f7c84663062da/'
          'gemma-4-E4B-it.litertlm',
      expectedBytes: 3659530240,
      expectedSha256:
          '0b2a8980ce155fd97673d8e820b4d29d9c7d99b8fa6806f425d969b145bd52e0',
    ),
  ],
);

// ── Retired language models ─────────────────────────────────────────────────
//
// GGUF files, which the engine this app now ships cannot read. They stay here
// so that a file already on a phone is still named, counted and deletable, and
// so that a recording that names one still resolves (decision M26).

const String _engineRemoved = 'Ran on the engine this version replaced';

const String _retiredLlmSubtitle = 'An older language model';

const ModelSpec qwen35_08bQ4 = ModelSpec(
  id: 'qwen3.5-0.8b-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'Qwen3.5 0.8B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'Qwen3.5-0.8B-Q4_K_M.gguf',
      url:
          'https://huggingface.co/unsloth/Qwen3.5-0.8B-GGUF/'
          'resolve/6ab461498e2023f6e3c1baea90a8f0fe38ab64d0/'
          'Qwen3.5-0.8B-Q4_K_M.gguf',
      expectedBytes: 532517120,
      expectedSha256:
          'bd258782e35f7f458f8aced1adc053e6e92e89bc735ba3be89d38a06121dc517',
    ),
  ],
);

const ModelSpec miniCpm5_1bQ4 = ModelSpec(
  id: 'minicpm5-1b-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'MiniCPM5 1B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'MiniCPM5-1B-Q4_K_M.gguf',
      url:
          'https://huggingface.co/openbmb/MiniCPM5-1B-GGUF/'
          'resolve/5385560dd3e232bcc3577fd9442c332cad2facbd/'
          'MiniCPM5-1B-Q4_K_M.gguf',
      expectedBytes: 688065920,
      expectedSha256:
          '81b64d05a23b17b34c475f42b3e72fbde62d4b92cc34541f7a8031d0752deafa',
    ),
  ],
);

const ModelSpec lfm25_1_2bQ4 = ModelSpec(
  id: 'lfm2.5-1.2b-instruct-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'LFM2.5 1.2B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.lfmOpen,
  assets: [
    ModelAsset(
      fileName: 'LFM2.5-1.2B-Instruct-Q4_K_M.gguf',
      url:
          'https://huggingface.co/LiquidAI/LFM2.5-1.2B-Instruct-GGUF/'
          'resolve/8ed288026e23958ad9dfa92d53ed773a8eee7125/'
          'LFM2.5-1.2B-Instruct-Q4_K_M.gguf',
      expectedBytes: 730895168,
      expectedSha256:
          'b1b3de114215d9507409a662a501a631095a479a419584e8a2ded6304b19b4f5',
    ),
  ],
);

const ModelSpec gemma3_1bQ4 = ModelSpec(
  id: 'gemma-3-1b-it-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'Gemma 3 1B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.gemmaTerms,
  assets: [
    ModelAsset(
      fileName: 'gemma-3-1b-it-Q4_K_M.gguf',
      url:
          'https://huggingface.co/unsloth/gemma-3-1b-it-GGUF/'
          'resolve/f0b45be0aac41bd6a100a4b5734cad5f67255bfb/'
          'gemma-3-1b-it-Q4_K_M.gguf',
      expectedBytes: 806058272,
      expectedSha256:
          '8270790f3ab69fdfe860b7b64008d9a19986d8df7e407bb018184caa08798ebd',
    ),
  ],
);

const ModelSpec qwen3_1_7bQ4 = ModelSpec(
  id: 'qwen3-1.7b-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'Qwen3 1.7B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'Qwen3-1.7B-Q4_K_M.gguf',
      url:
          'https://huggingface.co/unsloth/Qwen3-1.7B-GGUF/'
          'resolve/d7f544eead698dbd1f15126ef60b45a1e1933222/'
          'Qwen3-1.7B-Q4_K_M.gguf',
      expectedBytes: 1107409472,
      expectedSha256:
          'b139949c5bd74937ad8ed8c8cf3d9ffb1e99c866c823204dc42c0d91fa181897',
    ),
  ],
);

const ModelSpec qwen35_2bQ4 = ModelSpec(
  id: 'qwen3.5-2b-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'Qwen3.5 2B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'Qwen3.5-2B-Q4_K_M.gguf',
      url:
          'https://huggingface.co/unsloth/Qwen3.5-2B-GGUF/'
          'resolve/f6d5376be1edb4d416d56da11e5397a961aca8ae/'
          'Qwen3.5-2B-Q4_K_M.gguf',
      expectedBytes: 1280835840,
      expectedSha256:
          'aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223',
    ),
  ],
);

const ModelSpec miniCpm5_2bQ4 = ModelSpec(
  id: 'minicpm5-2b-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'MiniCPM5 2B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'MiniCPM5-2B-Q4_K_M.gguf',
      url:
          'https://huggingface.co/openbmb/MiniCPM5-2B-GGUF/'
          'resolve/8ad02b786ab81e33d465e1c80562640c55ab2877/'
          'MiniCPM5-2B-Q4_K_M.gguf',
      expectedBytes: 1561318368,
      expectedSha256:
          'ec2d5801640099e97d8d7e8003ad4d81f336e757811f03a26173dddf386602fd',
    ),
  ],
);

const ModelSpec ministral3_3bQ4 = ModelSpec(
  id: 'ministral-3-3b-instruct-2512-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'Ministral 3 3B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'Ministral-3-3B-Instruct-2512-Q4_K_M.gguf',
      url:
          'https://huggingface.co/mistralai/Ministral-3-3B-Instruct-2512-GGUF/'
          'resolve/eb599d408350ea2bb60452cb86be7c7b2fc28227/'
          'Ministral-3-3B-Instruct-2512-Q4_K_M.gguf',
      expectedBytes: 2147023008,
      expectedSha256:
          '9ed150d4367e68df0ac8e1540f6ddc65b42d0ee26378329d1ecbca60f93fc5f8',
    ),
  ],
);

const ModelSpec qwen3_4bQ4 = ModelSpec(
  id: 'qwen3-4b-instruct-2507-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'Qwen3 4B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'Qwen3-4B-Instruct-2507-Q4_K_M.gguf',
      url:
          'https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/'
          'resolve/a06e946bb6b655725eafa393f4a9745d460374c9/'
          'Qwen3-4B-Instruct-2507-Q4_K_M.gguf',
      expectedBytes: 2497281120,
      expectedSha256:
          '3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597',
    ),
  ],
);

const ModelSpec qwen35_4bQ4 = ModelSpec(
  id: 'qwen3.5-4b-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'Qwen3.5 4B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'Qwen3.5-4B-Q4_K_M.gguf',
      url:
          'https://huggingface.co/unsloth/Qwen3.5-4B-GGUF/'
          'resolve/e87f176479d0855a907a41277aca2f8ee7a09523/'
          'Qwen3.5-4B-Q4_K_M.gguf',
      expectedBytes: 2740937888,
      expectedSha256:
          '00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4',
    ),
  ],
);

const ModelSpec gemma4E2bQ4 = ModelSpec(
  id: 'gemma-4-e2b-it-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'Gemma 4 E2B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'gemma-4-E2B-it-Q4_K_M.gguf',
      url:
          'https://huggingface.co/unsloth/gemma-4-E2B-it-GGUF/'
          'resolve/0314792d7f1f7e229411f620751375812bb9faf2/'
          'gemma-4-E2B-it-Q4_K_M.gguf',
      expectedBytes: 3106738272,
      expectedSha256:
          '740185b21d22ceb83a11c3aa62ad5842ef32c70f6096d756bbee85a1e4ec34b8',
    ),
  ],
);

const ModelSpec bonsai27bQ1 = ModelSpec(
  id: 'bonsai-27b-q1-0',
  kind: ModelKind.llm,
  displayName: 'Bonsai 27B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'Bonsai-27B-Q1_0.gguf',
      url:
          'https://huggingface.co/prism-ml/Bonsai-27B-gguf/'
          'resolve/f10afb355f104535e3e3e98cf7ab7795c72bd292/'
          'Bonsai-27B-Q1_0.gguf',
      expectedBytes: 3803452480,
      expectedSha256:
          '17ef842e47450caeb8eaa3ebfbbab5d2f2278b62b79be107985fb69a2f819aa0',
    ),
  ],
);

const ModelSpec gemma4E4bQ4 = ModelSpec(
  id: 'gemma-4-e4b-it-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'Gemma 4 E4B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'gemma-4-E4B-it-Q4_K_M.gguf',
      url:
          'https://huggingface.co/unsloth/gemma-4-E4B-it-GGUF/'
          'resolve/bfc15c382204943c3a8fff0c750b94ae2364d7a3/'
          'gemma-4-E4B-it-Q4_K_M.gguf',
      expectedBytes: 4977171584,
      expectedSha256:
          '85a896a047553e842f25297ee5b031d64ff30147d9c4af17b1e4b394cd1fab87',
    ),
  ],
);

const ModelSpec qwen35_9bQ4 = ModelSpec(
  id: 'qwen3.5-9b-q4-k-m',
  kind: ModelKind.llm,
  displayName: 'Qwen3.5 9B',
  subtitle: _retiredLlmSubtitle,
  retiredBecause: _engineRemoved,
  licence: ModelLicence.apache2,
  assets: [
    ModelAsset(
      fileName: 'Qwen3.5-9B-Q4_K_M.gguf',
      url:
          'https://huggingface.co/unsloth/Qwen3.5-9B-GGUF/'
          'resolve/3885219b6810b007914f3a7950a8d1b469d598a5/'
          'Qwen3.5-9B-Q4_K_M.gguf',
      expectedBytes: 5680522464,
      expectedSha256:
          '03b74727a860a56338e042c4420bb3f04b2fec5734175f4cb9fa853daf52b7e8',
    ),
  ],
);

/// EmbeddingGemma 300M, Q8_0 — the search-by-meaning model.
///
/// **v1, not EmbeddingGemma 2, and that is a fact about llama.cpp rather than
/// a preference.** v2's GGUF declares the `gemma-embedding2` architecture,
/// which upstream added on 2026-10-06 — two hundred builds past the b10182 this
/// app pins, and past two measured S23 regressions (`pubspec.yaml`). v1's
/// `gemma-embedding` is in the shipped library, and b10182 applies its two
/// dense projection layers, which is the difference between correct vectors and
/// plausible-looking wrong ones (`docs/eng/11-semantic-search-plan.md` §0.2,
/// §0.8). When the llama.cpp this app ships is new enough to know v2,
/// v2 becomes a second entry and the archive re-embeds itself on the switch.
///
/// The official `ggml-org` conversion. 768 dimensions, Matryoshka-trained down
/// to 128; 100+ languages; 2K context. The task prompts are its
/// sentence-transformers `query` and `document` prompts, verbatim.
///
/// **Licence: Gemma Terms of Use, not Apache.** Commercial use is permitted
/// under Google's prohibited-use policy. Like LFM2.5, the entry to re-check
/// before a commercial release — and one more reason to move to v2, which is
/// Apache 2.0.
const ModelSpec embeddingGemma300mQ8 = ModelSpec(
  id: 'embeddinggemma-300m-q8-0',
  kind: ModelKind.embedding,
  displayName: 'EmbeddingGemma',
  subtitle: 'Finds by its meaning what was said in other words',
  embeddingDim: 768,
  embeddingFormat: EmbeddingFormat(
    queryTemplate: 'task: search result | query: {text}',
    documentTemplate: 'title: {title} | text: {text}',
    storedDim: _embeddingStoredDim,
    // Not the model's 2,048: see `EmbedderConfig.contextTokens`.
    contextTokens: 1024,
  ),
  licence: ModelLicence.gemmaTerms,
  assets: [
    ModelAsset(
      fileName: 'embeddinggemma-300M-Q8_0.gguf',
      url:
          'https://huggingface.co/ggml-org/embeddinggemma-300M-GGUF/'
          'resolve/0f741b5a6585bd53aeb15cd1372c56f2a0f65e12/'
          'embeddinggemma-300M-Q8_0.gguf',
      expectedBytes: 333590944,
      expectedSha256:
          'b5ce9d77a3fc4b3b39ccb5643c36777911cc4eb46a66962eadfa3f5f60490d63',
    ),
  ],
);

/// The width search vectors are stored at. Chosen by the retrieval eval
/// (`test/features/agent/eval/semantic_retrieval_test.dart`).
const int _embeddingStoredDim = 256;

/// The embedding models, smallest first. One for now — see
/// [embeddingGemma300mQ8] on why it is not EmbeddingGemma 2.
const List<ModelSpec> embeddingCatalog = [embeddingGemma300mQ8];

/// The search model a phone without one is offered.
const ModelSpec defaultSearchModel = embeddingGemma300mQ8;

/// The speaker models, in the order Automatic prefers them — the default
/// first, never by size.
///
/// Speakers are the one role where Automatic must not move to a bigger file
/// because one arrived. Every voice is learned in one model's space, so a
/// switch nobody asked for is the archive forgetting who everyone is. The
/// retired model is last, and is never chosen at all.
const List<ModelSpec> speakerCatalog = [
  camPlusPlusZhEn,
  titaNetSmall,
  camPlusPlusVoxCeleb,
];

/// Everything this binary knows how to fetch.
const List<ModelSpec> modelCatalog = [
  sileroVad,
  moonshineTinyEnInt8,
  moonshineBaseEnInt8,
  whisperBaseInt8,
  whisperSmallInt8,
  senseVoiceSmallInt8Sept2025,
  senseVoiceSmallInt8,
  parakeetTdt06bV3Int8,
  parakeetTdt06bUltraInt8,
  dolphinSmallCtcMultiLangInt8,
  moonshineV2TinyEn,
  moonshineV2BaseEn,
  qwen3Asr06bInt8,
  ...speakerCatalog,
  pyannoteSegmentation,
  pyannoteSegmentationInt8,
  ...llmCatalog,
  ...retiredLlmCatalog,
  ...embeddingCatalog,
];

/// The speech models, smallest first, the retired ones included.
///
/// Six families rather than one, because no single model covers what this
/// app records: SenseVoice is the CJK path, Parakeet is European, Whisper is
/// the catch-all, Moonshine is what a 4 GB phone can run, Dolphin is the
/// reach into Southeast and South Asian languages none of the others have,
/// and Qwen3-ASR is the widest single model, at the top of the range. Several
/// also have a second, larger tier (Moonshine Base, Whisper small) for a
/// phone that can afford the accuracy. They differ in size by more than two
/// orders of magnitude, and the settings picker states that rather than
/// ranking them.
///
/// Cohere Transcribe (2B, 14 languages, top of the Open ASR leaderboard in
/// March 2026) is deliberately absent. It has no language identification and
/// sherpa refuses every segment without one; this app has no spoken-language
/// setting to give it. Add the setting first, then the model.
const List<ModelSpec> asrCatalog = [
  moonshineV2TinyEn,
  moonshineTinyEnInt8,
  moonshineV2BaseEn,
  whisperBaseInt8,
  senseVoiceSmallInt8Sept2025,
  senseVoiceSmallInt8,
  dolphinSmallCtcMultiLangInt8,
  moonshineBaseEnInt8,
  whisperSmallInt8,
  parakeetTdt06bV3Int8,
  parakeetTdt06bUltraInt8,
  qwen3Asr06bInt8,
];

/// The language models, smallest first.
const List<ModelSpec> llmCatalog = [lfm25_1_2b, gemma4E2b, gemma4E4b];

/// The language models an earlier version offered. See [ModelSpec.retiredBecause].
const List<ModelSpec> retiredLlmCatalog = [
  qwen35_08bQ4,
  miniCpm5_1bQ4,
  lfm25_1_2bQ4,
  gemma3_1bQ4,
  qwen3_1_7bQ4,
  qwen35_2bQ4,
  miniCpm5_2bQ4,
  ministral3_3bQ4,
  qwen3_4bQ4,
  qwen35_4bQ4,
  gemma4E2bQ4,
  bonsai27bQ1,
  gemma4E4bQ4,
  qwen35_9bQ4,
];

/// The language model to suggest for a device with [totalRamBytes] of memory,
/// or null when it has too little to run one at all.
///
/// Stated as a fact about *this* phone rather than a generic warning — that is
/// the whole tone of the models section (`docs/design/00-system.md`).
ModelSpec? defaultLlmFor(int totalRamBytes) {
  for (final spec in llmCatalog.reversed) {
    if (spec.offeredByDefault && spec.fitsFloor(totalRamBytes)) return spec;
  }
  return null;
}

/// The language assumed when neither the user nor the phone names one.
const String fallbackSpeechLanguage = 'en';

/// The speech model for recordings in [languageCode] on a phone with
/// [totalRamBytes] of memory (decisions M28 and M30).
///
/// The one definition of "the default speech model": what Record and import
/// fetch when nothing is downloaded, what Settings suggests first, and what
/// Automatic prefers among the files on the phone. Which model is best depends
/// on the language, so there is no constant to name instead.
///
/// In order: Parakeet, SenseVoice, Whisper small, Whisper base, Dolphin — the
/// first that covers the language and fits the phone. Dolphin has no floor, so
/// a small phone gets a model that knows Arabic or Hindi. SenseVoice, which has
/// no floor either, when none covers the language.
ModelSpec defaultAsrFor({
  required String? languageCode,
  required int totalRamBytes,
}) {
  final language = languageCode ?? fallbackSpeechLanguage;
  for (final spec in const [
    parakeetTdt06bUltraInt8,
    senseVoiceSmallInt8,
    whisperSmallInt8,
    whisperBaseInt8,
    dolphinSmallCtcMultiLangInt8,
  ]) {
    if (spec.covers(language) && spec.fitsFloor(totalRamBytes)) return spec;
  }
  return senseVoiceSmallInt8;
}

/// What is downloaded along with [spec].
///
/// A speaker model brings the segmentation model: it is 6 MB, and without it an
/// utterance with two people in it keeps one name
/// (`docs/eng/15-speaker-models-plan.md` §6).
List<ModelSpec> companionsOf(ModelSpec spec) =>
    spec.kind == ModelKind.speakerEmbedding
    ? const [pyannoteSegmentation]
    : const [];

/// The catalog entry for [id], or null for a model this build no longer
/// ships — an old recording can name one.
ModelSpec? catalogSpecFor(String id) {
  for (final spec in modelCatalog) {
    if (spec.id == id) return spec;
  }
  return null;
}
