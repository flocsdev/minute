#!/usr/bin/env bash
# Fetches what the speaker eval needs and builds the set.
#
# The audio is LibriSpeech test-clean (CC BY 4.0) — the same archive as the
# ASR eval, fetched and checked by tool/fetch_asr_eval.sh, so it is reused when
# it is already there. The speaker models are the catalog's own files plus the
# candidates tool/speaker_eval.dart compares them with, each checked by
# SHA-256. Nothing goes in git (CLAUDE.md: no audio, no model files); it all
# lives under build/speaker-eval, which is ignored.
#
# For cutting speech where the voice changes (tool/turn_split_eval.dart) read
# speech stitched together is not enough, so it also fetches twelve real
# meetings from the AMI corpus (CC BY 4.0,
# https://groups.inf.ed.ac.uk/ami/corpus/), about 1.2 GB, and uses the first
# fifteen minutes of each: the first table microphone and the headset mix, with
# BUT's reference turns made from the manual word annotations. Four meetings
# are from the corpus' own development set (`dev`), eight from its test set:
# `test`, and `fresh`, which nothing had been tuned on when it was scored.
#
# This is the only network use the eval needs, and it happens on the dev
# machine. Then:
#
#   dart run tool/speaker_eval.dart
#   dart run tool/turn_split_eval.dart --set ami-dev-far
#   dart run tool/voice_evidence_eval.dart
#
# Usage: tool/fetch_speaker_eval.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$root/build/speaker-eval"
models="$work/models"
librispeech="$root/build/asr-eval/LibriSpeech"

command -v ffmpeg >/dev/null || { echo "needs ffmpeg" >&2; exit 1; }

if [[ ! -d "$librispeech/test-clean" ]]; then
  # Fetches and verifies the archive; the 15-minute meeting it also builds is
  # cheap and the ASR eval wants it anyway.
  "$root/tool/fetch_asr_eval.sh"
fi

mkdir -p "$models"
hf="https://huggingface.co/csukuangfj"
# Commits, never `main`: the embedding repository re-uploaded five of these six
# files on 2026-11-19 with different bytes, and every threshold in the catalog
# was measured on the ones below.
embeddings_rev=0743f301363dec56491a490f6d6cbc9d67f9a3bf
segmentation_rev=9403a6902bb58e3d5ae8c7e77c3422de279db2e0
# file  sha256  url — hashes taken from downloads on 2026-10-21; the CAM++ one
# is the catalog's (lib/core/models/model_catalog.dart).
while read -r file sha url; do
  [[ -z "$file" ]] && continue
  if [[ ! -f "$models/$file" ]]; then
    curl -fL --retry 3 -o "$models/$file.part" "$url"
    mv "$models/$file.part" "$models/$file"
  fi
  echo "$sha  $models/$file" | shasum -a 256 -c - >/dev/null \
    || { echo "checksum mismatch: $models/$file" >&2; exit 1; }
done <<EOF
3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx 357a834f702b80161e5b981182c038e18553c1f2ca752ed6cec2052365d4129b $hf/speaker-embedding-models/resolve/$embeddings_rev/3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx
3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx aa3cfc16963a10586a9393f5035d6d6b57e98d358b347f80c2a30bf4f00ceba2 $hf/speaker-embedding-models/resolve/$embeddings_rev/3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx
3dspeaker_speech_eres2netv2_sv_zh-cn_16k-common.onnx bf1a75b9930474cf3389ef415e6e5d38ca96fea4a3a00f7e301d080a58ee2239 $hf/speaker-embedding-models/resolve/$embeddings_rev/3dspeaker_speech_eres2netv2_sv_zh-cn_16k-common.onnx
nemo_en_titanet_small.onnx ad4a1802485d8b34c722d2a9d04249662f2ece5d28a7a039063ca22f515a789e $hf/speaker-embedding-models/resolve/$embeddings_rev/nemo_en_titanet_small.onnx
wespeaker_en_voxceleb_CAM++_LM.onnx e197af7e9d473030cf486b3124149a19bf37014d0e4485e4c70c483b0ec10cb2 $hf/speaker-embedding-models/resolve/$embeddings_rev/wespeaker_en_voxceleb_CAM++_LM.onnx
wespeaker_en_voxceleb_resnet34_LM.onnx e9848563da86f263117134dfd7ad63c92355b37de492b55e325400c9d9c39012 $hf/speaker-embedding-models/resolve/$embeddings_rev/wespeaker_en_voxceleb_resnet34_LM.onnx
pyannote-segmentation-3-0.int8.onnx d582f4b4c6b48205de7e0643c57df0df5615a3c176189be3fc461e9d18827b5d $hf/sherpa-onnx-pyannote-segmentation-3-0/resolve/$segmentation_rev/model.int8.onnx
pyannote-segmentation-3-0.fp32.onnx 220ad67ca923bef2fa91f2390c786097bf305bceb5e261d4af67b38e938e1079 $hf/sherpa-onnx-pyannote-segmentation-3-0/resolve/$segmentation_rev/model.onnx
silero_vad.onnx a35ebf52fd3ce5f1469b2a36158dba761bc47b973ea3382b3186ca15b1f5af28 $hf/vad/resolve/fba88cd2e921609e7675c3aaf51e0b9b295da4bc/silero_vad.onnx
EOF

if [[ ! -f "$work/set/utterances.tsv" ]]; then
  python3 -I "$root/tool/build_speaker_eval.py" "$librispeech" "$work/set"
fi

ami="$work/ami"
ami_mirror="https://groups.inf.ed.ac.uk/ami/AMICorpusMirror/amicorpus"
ami_references="https://raw.githubusercontent.com/BUTSpeechFIT/AMI-diarization-setup/2509d8933721023fab4def2618aabd5c28eb82e9/only_words/rttms"
mkdir -p "$ami/raw"

# file  sha256  url — the mirror answers 503 when asked too fast, hence the
# patience.
ami_fetch() {
  if [[ ! -f "$ami/raw/$1" ]]; then
    curl -fL --retry 20 --retry-delay 5 --retry-all-errors \
      -o "$ami/raw/$1.part" "$3"
    mv "$ami/raw/$1.part" "$ami/raw/$1"
  fi
  echo "$2  $ami/raw/$1" | shasum -a 256 -c - >/dev/null \
    || { echo "checksum mismatch: $ami/raw/$1" >&2; exit 1; }
}

# split  meeting  table-microphone sha  headset-mix sha  reference sha
while read -r split meeting far close reference; do
  corpus_split=$split
  [[ $split == fresh ]] && corpus_split=test
  ami_fetch "$meeting.rttm" "$reference" \
    "$ami_references/$corpus_split/$meeting.rttm"
  ami_fetch "$meeting.Array1-01.wav" "$far" \
    "$ami_mirror/$meeting/audio/$meeting.Array1-01.wav"
  ami_fetch "$meeting.Mix-Headset.wav" "$close" \
    "$ami_mirror/$meeting/audio/$meeting.Mix-Headset.wav"
  for kind in far:Array1-01 close:Mix-Headset; do
    out="$ami/ami-$split-${kind%%:*}"
    mkdir -p "$out"
    [[ -f "$out/$meeting.wav" ]] || ffmpeg -nostdin -v error -t 900 \
      -i "$ami/raw/$meeting.${kind##*:}.wav" -ac 1 -ar 16000 \
      -c:a pcm_s16le "$out/$meeting.wav"
    awk -v OFS='\t' '$4 < 900 {
      end = $4 + $5; if (end > 900) end = 900
      printf "%.3f\t%.3f\t%s\n", $4, end, $8
    }' "$ami/raw/$meeting.rttm" > "$out/$meeting.tsv"
  done
done <<EOF
dev ES2011a eef59d96abe292a2b421b39d8ea8fea250210a9028bfe92758d58e51d18f9f7a 130bc4218891a5b4cdbedcd716c94cd062f6ea13b2c19b77fe9d82e4023e1c78 2372b3775e1093a128cc30852f2119affacb2f44c7e815413bd3a84df2bb414b
dev IS1008a a76f820b0af6adb274f94454521cd82d446a69dace3075a7e623c720d3e19c01 75ae8796ca2177fa0c77055de2fe2f95325b412dc7152a9b32c76c9884a3d382 e709c5fd669e3d0b787780f7e425e2ca4674b509ef53da3622251362b459ebb1
dev TS3004a dc8157fd7379e1c7b6a9b69fd5fad6a6bebbc359f914e906a82119d0613e2593 ca3bc00d6c85451918290b0a3dd137e322ad8b063fd26f71fe3bdaa42ad66719 44fdf4bf57d1168027c31f1e8312e66550e1d789d4c34332dbad372b9852b2af
dev IB4001 b826877e3b2bbf8dc172c578017a06e6fbace086834f3ee9dfd73ccf6f212a8e 11e395326e9d8922801c736822a91477aa8bb2a65ce353585e3b19724e294c5d 6bb16b067661c7a6b2c9d7ceb54917a647bccec7b7ef4fb1479e3fd5e49f08bb
test ES2004a 6936edac5d0904fc5c4ab175546c5cc5366601fdc1b1e5183a6ea2c10f05d150 3e2560b19bee6952c7c7ce041b0f1ea8a7ea9468044c4eea79d2a2c67e24ab0f 9869c6146c2fd9595403edb36c2caeda65c12ffa2c0af4ce48d6814b673fd5a9
test IS1009a 23fd54fd6dbe23870f10317b256f7c648fe0fd587e56d2f940840309f1578b60 6eb5a0ede0d9e72794f976ce7bea5b78133eae969f99b4c5418b43c2468d25b1 ba38d35ca567f3f1e061d90fdc33579ce60d2060fc8664eaeb77d2e0fcd88b01
test TS3003a 46f81fb403e40a98c1b694c842404c0db24f3a6c67397b247faf0d3f42cf9163 b6ce59ff735c234afdd94b13744aa26f6785af746170543fd03b33160e920a6d 57137f098ee3be9b8d77c9faa4b16e9155e821bdbf21b974dd8771d7e646d185
test EN2002a 6c0644431679e59adc70129f2ba6c2fb737fa731cf1ffe8a033cd7f0c441170e a15017d0d3c871866971ee178052a0ce3a7e44d6fbf89fc23dcab326511b65f5 a93919ae5f18e476614b7e5a2713c4dc6bba23e95149fba18dbe68602b13ee40
fresh ES2004b 8a58a53413f7a47a29f8bd4d1b49e42cd4874eecc0c3f023c28a4702ecb50d88 ad0cf07c42b1694ccf7bea8f1a37348d9cfab194787abc7d050b29ba56e365c8 97a04fa14a37249b09581969939e5024324bbe3fc9c7a77e19976af41147ad7d
fresh IS1009b d4f4556adb90eac335d3a50e5cfcd36b3186e8de0ba1b3f0b07a3d21088e7ba3 07c2891ae6ad7c507b2a4f15b2dcd0a2343491df9e4e6a58f9db0d0b2c5e1382 5cb6ae3948c09ce8356991cc79bb593abc1f0d23f1dbadeeb88e17e055283e67
fresh TS3003b dea4276863ba77b49d304e28638ae354bcd815e4ebeecf98902ce30782f8ba5a 0c94f3a09ab747caa7714efe8852f5ff37d36cf272b75709344991df1aa266ca c728c1b1305a977a5adc32830c8299f1ee6084dee113a7e56f6d9cce540e5b3a
fresh EN2002b e3650cc84250caa0992ac0398f4a3127a8c14ed2c93edc10535245335cc41077 50e2c8e4737850c4bf3cc24e7087c755e1c733cd91822106afd0df485ba64893 c4e6ef3f9f493d82d14664a9669479aca378de05639e4640f02f8398e2ef714a
EOF
echo "speaker eval sets: $work/set, $ami"
