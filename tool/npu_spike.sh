#!/usr/bin/env bash
# The Qualcomm NPU spike (docs/eng/12-native-asr-runtime-plan.md §3, results in
# §7): Parakeet TDT v3 on the Hexagon against the same model on the CPU, through
# the same sherpa-onnx command-line tool, on the same audio.
#
# Kept so the spike can be re-run when sherpa or Qualcomm's runtime changes —
# the 2026-10-07 run was a no-go on accuracy (the NPU decoder returned empty
# text for ~10% of utterances) and on speed (1.3×, against a 3× bar).
#
# Nothing here touches the app or its data: the tool, the runtime and the
# models go to /data/local/tmp/npu on the phone, and `--clean` removes them.
# Qualcomm's runtime libraries and headers come from sherpa-onnx's release
# assets; neither tarball carries a licence, so this is for local measurement
# only and nothing from it may ship.
#
# Needs: Android NDK + SDK cmake (as tool/build_llama_aar.sh does), ffmpeg,
# the eval set (tool/fetch_asr_eval.sh), a Qualcomm phone on adb.
#
# Usage: tool/npu_spike.sh [-s <serial>] [--length 10] [--clean]
set -euo pipefail

serial=""; length=10; clean=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    -s) serial="$2"; shift 2 ;;
    --length) length="$2"; shift 2 ;;
    --clean) clean=true; shift ;;
    *) echo "unknown argument $1" >&2; exit 64 ;;
  esac
done
adb=(adb ${serial:+-s "$serial"})
remote=/data/local/tmp/npu

if $clean; then "${adb[@]}" shell rm -rf "$remote"; echo "removed $remote"; exit 0; fi

SHERPA_TAG="v1.13.8"       # = the sherpa_onnx version in pubspec.lock
QNN="2.40.0.251030"        # sherpa's published QNN headers + runtime
rel="https://github.com/k2-fsa/sherpa-onnx/releases/download"

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$root/build/npu-spike"
eval_dir="$root/build/asr-eval/librispeech-clean-15min"
[[ -f "$eval_dir/reference.txt" ]] || { echo "run tool/fetch_asr_eval.sh first" >&2; exit 1; }
mkdir -p "$work"

soc="$("${adb[@]}" shell getprop ro.soc.manufacturer | tr -d '\r')"
model="$("${adb[@]}" shell getprop ro.soc.model | tr -d '\r')"
[[ "$soc" == "QTI" ]] || { echo "not a Qualcomm phone ($soc)" >&2; exit 1; }
# SM8550 (Snapdragon 8 Gen 2) is Hexagon V73. Other chips need their own pair.
hexagon="${HEXAGON:-V73}"
echo "phone: $model, Hexagon $hexagon"

fetch() { [[ -f "$2" ]] || { mkdir -p "$(dirname "$2")"; curl -fL --retry 3 -o "$2.part" "$1"; mv "$2.part" "$2"; }; }

# ── sources, headers, runtime ────────────────────────────────────────────────
src="$work/sherpa-onnx"
[[ -d "$src/.git" ]] || git clone -q --depth 1 --branch "$SHERPA_TAG" https://github.com/k2-fsa/sherpa-onnx.git "$src"
for part in include libs; do
  if [[ ! -d "$work/qnn-$part-$QNN" ]]; then
    fetch "$rel/asr-models-qnn/qnn-$part-$QNN.tar.bz2" "$work/dl/qnn-$part.tar.bz2"
    tar -xjf "$work/dl/qnn-$part.tar.bz2" -C "$work"
  fi
done

# ── the command-line tool, with QNN ─────────────────────────────────────────
tool="$src/build-android-arm64-v8a/install/bin/sherpa-onnx-vad-with-offline-asr"
if [[ ! -x "$tool" ]]; then
  sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
  ort="$(grep -oE 'SHERPA_ONNX_ONNXRUNTIME_VERSION:-[0-9.]+' "$src/build-android-arm64-v8a.sh" | cut -d- -f2)"
  ortdir="$src/build-android-arm64-v8a/$ort"
  if [[ ! -f "$ortdir/jni/arm64-v8a/libonnxruntime.so" ]]; then
    # The script fetches this with wget, which macOS does not have.
    mkdir -p "$ortdir"
    fetch "https://github.com/csukuangfj/onnxruntime-libs/releases/download/v$ort/onnxruntime-android-$ort.zip" "$ortdir/ort.zip"
    (cd "$ortdir" && unzip -q ort.zip && rm ort.zip)
  fi
  (
    cd "$src"
    export ANDROID_NDK="${ANDROID_NDK_ROOT:-$(ls -d "$sdk"/ndk/27.* | sort -V | tail -1)}"
    export PATH="$(ls -d "$sdk"/cmake/*/bin | sort -V | tail -1):$PATH"
    export QNN_SDK_ROOT="$work/qnn-include-$QNN"
    export SHERPA_ONNX_ENABLE_QNN=ON SHERPA_ONNX_ENABLE_BINARY=ON SHERPA_ONNX_ENABLE_TTS=OFF \
      SHERPA_ONNX_ENABLE_SPEAKER_DIARIZATION=OFF SHERPA_ONNX_ENABLE_JNI=OFF \
      SHERPA_ONNX_ENABLE_C_API=OFF SHERPA_ONNX_ANDROID_PLATFORM=android-26
    ./build-android-arm64-v8a.sh > "$work/build.log" 2>&1
  )
fi

# ── models: Parakeet TDT v3, NPU at the chosen length, and int8 for the CPU ─
npu="sherpa-onnx-qnn-parakeet-tdt-0.6b-v3-${length}s-android-aarch64"
if [[ ! -d "$work/$npu" ]]; then
  fetch "$rel/asr-models-qnn-2/$npu.tar.bz2" "$work/dl/$npu.tar.bz2"
  tar -xjf "$work/dl/$npu.tar.bz2" -C "$work"
fi
hf="https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8/resolve/main"
for f in encoder.int8.onnx decoder.int8.onnx joiner.int8.onnx tokens.txt; do fetch "$hf/$f" "$work/cpu/$f"; done
fetch "https://huggingface.co/csukuangfj/vad/resolve/main/silero_vad.onnx" "$work/silero_vad.onnx"
if [[ ! -f "$work/eval.wav" ]]; then
  ls "$eval_dir"/chunk_*.wav | sed "s|^|file '|; s|$|'|" > "$work/concat.txt"
  ffmpeg -v error -f concat -safe 0 -i "$work/concat.txt" -c copy -y "$work/eval.wav"
fi

# ── push ────────────────────────────────────────────────────────────────────
"${adb[@]}" shell mkdir -p "$remote/cpu" "$remote/npu$length"
"${adb[@]}" push -q "$tool" "$src/build-android-arm64-v8a/install/lib/libonnxruntime.so" \
  "$work/qnn-libs-$QNN/libQnnHtp.so" "$work/qnn-libs-$QNN/libQnnHtpPrepare.so" \
  "$work/qnn-libs-$QNN/libQnnSystem.so" "$work/qnn-libs-$QNN/libQnnHtp${hexagon}Stub.so" \
  "$work/qnn-libs-$QNN/libQnnHtp${hexagon}Skel.so" "$work/eval.wav" "$work/silero_vad.onnx" "$remote/"
"${adb[@]}" push -q "$work/cpu/." "$remote/cpu/"
"${adb[@]}" push -q "$work/$npu/." "$remote/npu$length/"

# ── run: CPU, NPU first start (compiles), NPU cached ────────────────────────
run() { # tag, args...
  local tag="$1"; shift
  # `;`, not `&&`, before the tool: `a && b && tool &` backgrounds the whole
  # chain in a subshell, and the sampler then watches the wrong process from
  # the wrong directory.
  "${adb[@]}" shell "cd $remote; export LD_LIBRARY_PATH=\$PWD ADSP_LIBRARY_PATH=\"\$PWD;/vendor/lib/rfsa/adsp;/vendor/dsp/cdsp\"; \
    ./sherpa-onnx-vad-with-offline-asr --silero-vad-model=./silero_vad.onnx \
      --silero-vad-threshold=0.5 --silero-vad-min-silence-duration=0.5 \
      --silero-vad-min-speech-duration=0.25 --silero-vad-max-speech-duration=$length \
      --model-type=nemo_transducer --num-threads=2 $* ./eval.wav > out-$tag.txt 2> err-$tag.txt & \
    pid=\$!; peak=0; while kill -0 \$pid 2>/dev/null; do \
      h=\$(grep VmHWM /proc/\$pid/status 2>/dev/null | awk '{print \$2}'); \
      [ -n \"\$h\" ] && [ \"\$h\" -gt \"\$peak\" ] && peak=\$h; sleep 0.5; done; \
    echo \"$tag peakRSS=\$((peak/1024))MB \$(grep 'Real time factor' err-$tag.txt)\""
  "${adb[@]}" pull -q "$remote/out-$tag.txt" "$work/out-$tag.txt"
  grep -E '^[0-9.]+ -- [0-9.]+: ' "$work/out-$tag.txt" | sed -E 's/^[0-9.]+ -- [0-9.]+: //' > "$work/$tag.hyp.txt"
}
cpu="--encoder=cpu/encoder.int8.onnx --decoder=cpu/decoder.int8.onnx --joiner=cpu/joiner.int8.onnx --tokens=cpu/tokens.txt"
d="npu$length"
qnn="--provider=qnn --encoder=$d/libencoder.so --decoder=$d/libdecoder.so --joiner=$d/libjoiner.so \
  --tokens=$d/tokens.txt --transducer.qnn-backend-lib=./libQnnHtp.so --transducer.qnn-system-lib=./libQnnSystem.so \
  --transducer.qnn-context-binary=$d/encoder.bin,$d/decoder.bin,$d/joiner.bin"
"${adb[@]}" shell rm -f "$remote/$d/"*.bin
run "cpu$length" "$cpu"
run "npu$length-first" "$qnn"
run "npu$length" "$qnn"

(cd "$root" && dart run tool/score_wer.dart "$eval_dir/reference.txt" \
  "$work/cpu$length.hyp.txt" "$work/npu$length.hyp.txt")
echo "Done. tool/npu_spike.sh --clean removes $remote from the phone."
