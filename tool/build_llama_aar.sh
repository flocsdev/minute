#!/usr/bin/env bash
# Builds a drop-in replacement for llama_cpp_dart's Android CPU AAR, compiled
# for ARMv8.2 + dotprod instead of baseline ARMv8.
#
# Why: the bundled AAR's libggml-cpu.so has no `sdot` instruction at all, so
# every quantized matmul takes the widening-multiply fallback. Measured with
# tool/bench_llama_android.sh on the same llama.cpp commit (Qwen3.5 0.8B
# Q4_K_M, 4 threads, ARM cores): prefill 149 → 383 tok/s, decode 63 → 81.
#
# Drop-in means the same five libraries under the same names, linked the same
# way (libllama.so NEEDS libggml-cpu.so directly — no GGML_BACKEND_DL), built
# from the exact commit the package's FFI bindings were generated against. A
# different commit is a struct-layout mismatch that crashes inside the worker
# isolate.
#
# The cost: a CPU without dotprod (Cortex-A73/A53 era, ~2017) would die with
# SIGILL on the first matmul. `cpuSupportsNativeLlama()` refuses the local
# model on such a phone instead, and that guard must ship with this AAR.
#
# Runtime selection across CPU generations (GGML_CPU_ALL_VARIANTS, which would
# also pick up i8mm on Snapdragon 8 Gen 1+) needs GGML_BACKEND_DL, extracted
# native libs (useLegacyPackaging) and an absolute library path passed to
# LlamaEngine.spawn so ggml scans the right directory. A follow-up, not this.
#
# Usage: tool/build_llama_aar.sh            → native/android/llama-cpp-dart-dotprod.aar
#        tool/build_llama_aar.sh --verify   also runs the built libraries on the
#                                           connected device with llama-bench
set -euo pipefail

LLAMA_TAG="b10182"   # = LlamaVersion.llamaCppCommit afeebe103 in llama_cpp_dart 0.9.0-dev.12
ARCH="armv8.2-a+dotprod"
verify=false
[[ "${1:-}" == "--verify" ]] && verify=true

sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
ndk="${ANDROID_NDK_ROOT:-$(ls -d "$sdk"/ndk/* | sort -V | tail -1)}"
cmake_bin="$(ls -d "$sdk"/cmake/*/bin | sort -V | tail -1)"
export PATH="$cmake_bin:$PATH"
llvm="$ndk/toolchains/llvm/prebuilt/$(ls "$ndk/toolchains/llvm/prebuilt" | head -1)/bin"

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$root/build/llama-aar"
src="$root/build/llama-bench/llama.cpp"   # shared with bench_llama_android.sh
out_aar="$root/native/android/llama-cpp-dart-dotprod.aar"
bundled="$(ls -d "${PUB_CACHE:-$HOME/.pub-cache}"/hosted/pub.dev/llama_cpp_dart-0.9.0-dev.12)/native/android/llama-cpp-dart.aar"

mkdir -p "$work" "$(dirname "$out_aar")"
if [[ ! -d "$src/.git" ]]; then
  git clone --depth 1 --branch "$LLAMA_TAG" https://github.com/ggml-org/llama.cpp "$src"
fi
git -C "$src" checkout -q "$LLAMA_TAG"

build="$work/build"
# ggml's asserts put __FILE__ in the libraries, and CMake passes absolute paths,
# so an unmapped build ships the builder's home directory in this repository and
# in the app. The toolchain file puts its own flags in front of these.
prefix_map="-ffile-prefix-map=$src=llama.cpp -ffile-prefix-map=$build=build"
cmake -S "$src" -B "$build" -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI=arm64-v8a \
  -DANDROID_PLATFORM=android-26 \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_FLAGS="$prefix_map" \
  -DCMAKE_CXX_FLAGS="$prefix_map" \
  -DBUILD_SHARED_LIBS=ON \
  -DGGML_NATIVE=OFF \
  -DGGML_OPENMP=OFF \
  -DGGML_CPU_ARM_ARCH="$ARCH" \
  -DLLAMA_CURL=OFF \
  -DLLAMA_BUILD_TESTS=OFF \
  -DLLAMA_BUILD_EXAMPLES=OFF \
  -DLLAMA_BUILD_SERVER=OFF \
  -DLLAMA_BUILD_TOOLS=ON \
  -DCMAKE_SHARED_LINKER_FLAGS="-Wl,-z,max-page-size=16384" >/dev/null
cmake --build "$build" --target llama mtmd llama-bench -j >/dev/null

stage="$work/aar"
rm -rf "$stage"
mkdir -p "$stage/jni/arm64-v8a"
# Manifest, empty classes.jar and R.txt from the bundled AAR, so the only
# difference between the two archives is the machine code.
unzip -q -o "$bundled" AndroidManifest.xml classes.jar R.txt -d "$stage"
for lib in libllama.so libggml.so libggml-base.so libggml-cpu.so libmtmd.so; do
  found="$(find "$build" -name "$lib" -type f | head -1)"
  [[ -n "$found" ]] || { echo "missing $lib" >&2; exit 1; }
  "$llvm/llvm-strip" --strip-unneeded -o "$stage/jni/arm64-v8a/$lib" "$found"
done

# The two properties that make this a drop-in, checked rather than assumed.
sdot="$("$llvm/llvm-objdump" -d --mattr=+dotprod "$stage/jni/arm64-v8a/libggml-cpu.so" | grep -c sdot || true)"
[[ "$sdot" -gt 0 ]] || { echo "libggml-cpu.so has no sdot — wrong arch flags" >&2; exit 1; }
for lib in "$stage"/jni/arm64-v8a/*.so; do
  align="$("$llvm/llvm-readelf" -lW "$lib" | awk '/LOAD/ {print $NF; exit}')"
  [[ "$align" == "0x4000" ]] || { echo "$(basename "$lib") is aligned $align, Play needs 16 KB" >&2; exit 1; }
done

# Fixed timestamps, so the same commit and NDK give the same archive.
find "$stage" -exec touch -t 198001010000 {} +
new_aar="$work/$(basename "$out_aar")"
rm -f "$new_aar"
(cd "$stage" && zip -q -r -X "$new_aar" AndroidManifest.xml classes.jar R.txt jni)

# The archive is compressed, so a text search of the repository cannot see a
# path in it. Looked for here instead, before the committed file is replaced.
leaks="$(unzip -p "$new_aar" | { LC_ALL=C grep -aoF "$HOME" || true; } | wc -l | tr -d ' ')"
[[ "$leaks" -eq 0 ]] || { echo "the AAR holds this machine's home directory $leaks times" >&2; exit 1; }
mv "$new_aar" "$out_aar"
echo "built $out_aar ($sdot sdot instructions in libggml-cpu.so)"
shasum -a 256 "$out_aar"

if $verify; then
  remote=/data/local/tmp/minute-aar
  adb shell mkdir -p "$remote"
  # The bench's own helper libraries first (libllama-common, the bench impl),
  # then the AAR's five on top — so the libraries the bench loads by name are
  # the exact stripped files the AAR carries.
  find "$build" -name '*.so' -type f -exec adb push {} "$remote/" \; >/dev/null
  for lib in "$stage"/jni/arm64-v8a/*.so; do adb push "$lib" "$remote/" >/dev/null; done
  adb push "$build/bin/llama-bench" "$remote/" >/dev/null
  model="${MODEL:-$root/build/llama-bench/qwen35-0.8b.gguf}"
  adb push "$model" "$remote/model.gguf" >/dev/null
  # The shipping libraries, loaded by name from the same directory — the
  # exact .so files the AAR carries, not the static bench build.
  adb shell "cd $remote && LD_LIBRARY_PATH=$remote ./llama-bench -m model.gguf -p 512 -n 128 -t 4 -r 2 -o md"
fi
