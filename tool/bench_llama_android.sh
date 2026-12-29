#!/usr/bin/env bash
# Measures what the CPU build of llama.cpp costs on a real phone.
#
# The bundled llama_cpp_dart AAR's libggml-cpu.so contains no `sdot` and no
# `smmla` instruction: it is built for baseline ARMv8, so every quantized
# matmul takes the slow widening-multiply fallback and the Q4_K repack kernels
# never engage. This builds `llama-bench` from the *same* llama.cpp commit the
# package's FFI bindings were generated from, three ways, and runs all three
# against a model on the connected phone:
#
#   baseline  armv8-a                    what ships today
#   dotprod   armv8.2-a+dotprod          every 64-bit phone since ~2019
#   i8mm      armv8.6-a+dotprod+i8mm     Snapdragon 8 Gen 1 / Cortex-A510+ on
#
# The i8mm build is skipped on a CPU that does not report `i8mm` — it would die
# with SIGILL, which is also exactly why the app must not ship a fixed armv8.6
# baseline (see docs/eng/03-ml-stack.md). The numbers decide whether building
# our own AAR (GGML_CPU_ALL_VARIANTS, set via the package's `android_aar` hook
# setting) is worth it. Profile-mode app timings are the second check.
#
# Usage:
#   tool/bench_llama_android.sh --model path/to/model.gguf
#   tool/bench_llama_android.sh --from-app qwen3.5-2b-q4-k-m/Qwen3.5-2B-Q4_K_M.gguf
#
# --from-app copies a model the app already downloaded (debug builds only,
# via run-as), relative to files/models/. Extra flags after `--` go to
# llama-bench, e.g. `-- -t 4,6 -p 256`.
set -euo pipefail

LLAMA_TAG="b10182"            # = LlamaVersion.llamaCppCommit afeebe103
APP_ID="dev.flocs.minute"
REMOTE_DIR="/data/local/tmp/minute-bench"

model=""
from_app=""
extra=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --model) model="$2"; shift 2 ;;
    --from-app) from_app="$2"; shift 2 ;;
    --) shift; extra=("$@"); break ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
if [[ -z "$model" && -z "$from_app" ]]; then
  echo "usage: $0 --model file.gguf | --from-app <spec-id>/<file>.gguf [-- llama-bench flags]" >&2
  exit 2
fi

sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
ndk="${ANDROID_NDK_ROOT:-$(ls -d "$sdk"/ndk/* | sort -V | tail -1)}"
cmake_bin="$(ls -d "$sdk"/cmake/*/bin | sort -V | tail -1)"
export PATH="$cmake_bin:$PATH"

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$root/build/llama-bench"
src="$work/llama.cpp"
mkdir -p "$work"

if [[ ! -d "$src/.git" ]]; then
  git clone --depth 1 --branch "$LLAMA_TAG" https://github.com/ggml-org/llama.cpp "$src"
fi
git -C "$src" fetch --depth 1 origin tag "$LLAMA_TAG" >/dev/null 2>&1 || true
git -C "$src" checkout -q "$LLAMA_TAG"

build() {
  local name="$1" arch="$2"
  local out="$work/build-$name"
  if [[ ! -x "$out/bin/llama-bench" ]]; then
    cmake -S "$src" -B "$out" -G Ninja \
      -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
      -DANDROID_ABI=arm64-v8a \
      -DANDROID_PLATFORM=android-28 \
      -DCMAKE_BUILD_TYPE=Release \
      -DBUILD_SHARED_LIBS=OFF \
      -DGGML_NATIVE=OFF \
      -DGGML_OPENMP=OFF \
      -DGGML_CPU_ARM_ARCH="$arch" \
      -DLLAMA_CURL=OFF \
      -DLLAMA_BUILD_TESTS=OFF \
      -DLLAMA_BUILD_EXAMPLES=OFF \
      -DLLAMA_BUILD_SERVER=OFF \
      -DLLAMA_BUILD_TOOLS=ON >/dev/null
    cmake --build "$out" --target llama-bench -j >/dev/null
  fi
  echo "$out/bin/llama-bench"
}

echo "== building llama-bench @ $LLAMA_TAG"
# Plain variables rather than an associative array: macOS ships bash 3.2.
bin_baseline="$(build baseline armv8-a)"
bin_dotprod="$(build dotprod armv8.2-a+dotprod)"
bin_i8mm="$(build i8mm armv8.6-a+dotprod+i8mm)"

adb get-state >/dev/null
echo "== device: $(adb shell getprop ro.product.model | tr -d '\r') ($(adb shell getprop ro.soc.model | tr -d '\r'))"
features="$(adb shell cat /proc/cpuinfo | grep -m1 -i '^Features' | tr -d '\r')"
adb shell mkdir -p "$REMOTE_DIR"

remote_model="$REMOTE_DIR/model.gguf"
if [[ -n "$model" ]]; then
  adb push "$model" "$remote_model" >/dev/null
else
  # run-as can read the app's files but cannot write /data/local/tmp, so the
  # bytes go through the host.
  adb exec-out run-as "$APP_ID" cat "files/models/$from_app" \
    | adb shell "cat > $remote_model"
fi

for name in baseline dotprod i8mm; do
  if [[ "$name" == i8mm && "$features" != *i8mm* ]]; then
    echo "== $name: skipped — this CPU does not report i8mm"
    continue
  fi
  binary_var="bin_$name"
  adb push "${!binary_var}" "$REMOTE_DIR/llama-bench-$name" >/dev/null
  adb shell chmod 755 "$REMOTE_DIR/llama-bench-$name"
  echo "== $name"
  # pp512 is what a summary's prefill costs; tg128 is what every answer and
  # every cleaned segment costs per token. Four threads matches the app.
  adb shell "$REMOTE_DIR/llama-bench-$name" -m "$remote_model" \
    -p 512 -n 128 -t 4 -r 3 -o md ${extra[@]+"${extra[@]}"}
done

echo "== done. Leave the phone to cool between runs if you repeat this —"
echo "   thermal throttling measures temperature, not the build."
