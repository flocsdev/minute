# Third-party notices

Minute is licensed under the [Apache License 2.0](LICENSE). It is built on work by others, and this
file lists that work: what is inside the app, what Minute's own code was translated from, and what
the app downloads after it is installed.

The app shows the same under **Settings → Licences**. The licence texts that no package brings with
it are in [assets/licenses/](assets/licenses/).

## Bundled in the app

| Component | What it does | Licence | Text |
|---|---|---|---|
| [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) | Speech recognition, voice detection, speaker recognition | Apache 2.0 | In the `sherpa_onnx` package |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) | Runs the models sherpa-onnx loads | MIT | [onnxruntime.txt](assets/licenses/onnxruntime.txt) |
| [LiteRT-LM](https://github.com/google-ai-edge/LiteRT-LM) | Runs the language model, through `flutter_edge_ai` and `flutter_edge_ai_litertlm` (both MIT) | Apache 2.0 | In the `flutter_edge_ai` packages, with the notices of what it links |
| [llama.cpp](https://github.com/ggml-org/llama.cpp) | Search by meaning, through `llama_cpp_dart` (MIT) | MIT | [llama.cpp.txt](assets/licenses/llama.cpp.txt) |
| [SQLite](https://sqlite.org/copyright.html) | The database, through `sqlite3` (MIT) | Public domain | In the `sqlite3` package |
| [Instrument Sans](https://github.com/Instrument/instrument-sans) | Typeface | SIL Open Font License 1.1 | [instrument-sans.txt](assets/licenses/instrument-sans.txt) |
| [JetBrains Mono](https://github.com/JetBrains/JetBrainsMono) | Typeface | SIL Open Font License 1.1 | [jetbrains-mono.txt](assets/licenses/jetbrains-mono.txt) |
| [Material Icons](https://github.com/google/material-design-icons) | Icons, bundled by Flutter | Apache 2.0 | The same text as [LICENSE](LICENSE) |

`native/android/llama-cpp-dart-dotprod.aar` is a build of llama.cpp, tag `b10182`, made from
unmodified source by [tool/build_llama_aar.sh](tool/build_llama_aar.sh).

ONNX Runtime contains third-party code of its own, listed in its
[ThirdPartyNotices.txt](https://github.com/microsoft/onnxruntime/blob/main/ThirdPartyNotices.txt).
That file is not reproduced here or in the app.

### Dart and Flutter packages

The packages in [pubspec.yaml](pubspec.yaml), and the ones they depend on, each carry their own
licence. The app lists all of them with their full texts under **Settings → Licences → Packages**.
That list is made by Flutter from the packages in the build, so it cannot fall behind this file.

On Android the build also includes Java and Kotlin libraries that those packages ask for: AndroidX
with Media3, the Kotlin libraries, Guava, Gson, Tink, OkHttp and Okio (all Apache 2.0) and Protocol
Buffers (BSD 3-Clause). They are not in Flutter's list, so the app does not show them.

## Ghost Pepper

[Ghost Pepper](https://github.com/matthartman/ghost-pepper), by Matt Hartman. MIT License, per its
README.

Minute began as an inspired fork of Ghost Pepper, a dictation and meeting app for the Mac. It has
since been rebuilt in Flutter, but several algorithms were translated from the Swift source and are
still in the code:

- the path sandbox (`lib/features/agent/tools/path_sandbox.dart`)
- matching a voice to a person (`lib/features/speakers/speaker_resolver.dart`)
- the agent loop, and the format of the search results it reads
- checking a downloaded model by size and then by hash
- how a transcript is cleaned with a language model: instructions once, the user's corrections after them,
  and the raw text kept when the reply is unusable. The prompt itself is Minute's own

[docs/eng/06-ported-logic.md](docs/eng/06-ported-logic.md) specifies each of them.

**The upstream repository has no licence file.** Its README says MIT and links to a `LICENSE` that is
not there, so there is no copyright line to copy. This was checked on 2026-12-27. The standard text
of the MIT License is in [ghost-pepper.txt](assets/licenses/ghost-pepper.txt).

## Models downloaded at runtime

No model is in this repository or in the app. The app downloads them from Hugging Face, and each one
comes to the user under its publisher's own licence. Most of the files are conversions by the
sherpa-onnx project or the LiteRT community; the licence below is the one the original publisher
states.

| Model | Publisher | Licence | Credit owed |
|---|---|---|---|
| [Voice activity detection](https://github.com/snakers4/silero-vad) (Silero VAD) | Silero Team | MIT | |
| [Moonshine Tiny](https://huggingface.co/UsefulSensors/moonshine) | Useful Sensors | MIT | |
| [Moonshine Base](https://huggingface.co/UsefulSensors/moonshine) | Useful Sensors | MIT | |
| [Moonshine v2 Tiny](https://github.com/moonshine-ai/moonshine) | Moonshine AI | MIT | |
| [Moonshine v2 Base](https://github.com/moonshine-ai/moonshine) | Moonshine AI | MIT | |
| [Whisper base](https://github.com/openai/whisper) | OpenAI | MIT | |
| [Whisper small](https://github.com/openai/whisper) | OpenAI | MIT | |
| [SenseVoice](https://huggingface.co/FunAudioLLM/SenseVoiceSmall) | FunAudioLLM, Alibaba Group | FunASR Model License v1.1 | SenseVoiceSmall by FunAudioLLM / FunASR, Alibaba Group. Converted to ONNX by the sherpa-onnx project. huggingface.co/FunAudioLLM/SenseVoiceSmall |
| [Parakeet](https://huggingface.co/moondream/parakeet-ultra) | Moondream, from NVIDIA's [Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) | CC BY 4.0 | Parakeet Ultra by Moondream, trained further from Parakeet TDT 0.6B v3 by NVIDIA. Converted to ONNX by the sherpa-onnx project. creativecommons.org/licenses/by/4.0 |
| [Dolphin](https://huggingface.co/DataoceanAI/dolphin-small) | DataoceanAI | Apache 2.0 | |
| [Qwen3-ASR](https://huggingface.co/Qwen/Qwen3-ASR-0.6B) | Qwen, Alibaba Cloud | Apache 2.0 | |
| [CAM++](https://modelscope.cn/models/iic/speech_campplus_sv_zh_en_16k-common_advanced) | 3D-Speaker, Alibaba Group | Apache 2.0 | |
| [TitaNet small](https://catalog.ngc.nvidia.com/orgs/nvidia/teams/nemo/models/titanet_small) | NVIDIA | Apache 2.0 | |
| [Speaker separation](https://huggingface.co/pyannote/segmentation-3.0) (pyannote segmentation 3.0) | pyannote, CNRS | MIT | |
| [LFM2.5 1.2B](https://huggingface.co/LiquidAI/LFM2.5-1.2B-Instruct) | Liquid AI | LFM Open License v1.0 | |
| [Gemma 4 E2B](https://huggingface.co/google/gemma-4-E2B-it) | Google | Apache 2.0 | |
| [Gemma 4 E4B](https://huggingface.co/google/gemma-4-E4B-it) | Google | Apache 2.0 | |
| [EmbeddingGemma](https://huggingface.co/google/embeddinggemma-300m) | Google | Gemma Terms of Use | Gemma is provided under and subject to the Gemma Terms of Use found at gemma.ai/resources/terms |

Three of these need more than a name:

- **LFM2.5 1.2B** may be used commercially only by a legal entity with less than US$10 million in
  annual revenue ([licence, section 5](https://huggingface.co/LiquidAI/LFM2.5-1.2B-Instruct/blob/main/LICENSE)).
- **EmbeddingGemma** comes with Google's
  [prohibited use policy](https://ai.google.dev/gemma/prohibited_use_policy), which binds whoever uses it.
- **TitaNet small** names no licence of its own. NVIDIA's page says it is covered by the licence of
  the NeMo Toolkit, and that is [Apache 2.0](https://github.com/NVIDIA/NeMo/blob/main/LICENSE).

The app can still name and delete older models that an earlier version downloaded. It no longer
offers them. Their licences are in `lib/core/models/model_catalog.dart`, and the app shows them while
such a file is on the phone.
