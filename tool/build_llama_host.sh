#!/usr/bin/env bash
# Builds llama.cpp as macOS shared libraries, at the commit llama_cpp_dart's
# FFI bindings were generated against, so `flutter test` can load a real
# embedding model through the same Dart package the app ships.
#
# Used by the semantic-search eval (docs/eng/11-semantic-search-plan.md §2,
# step 1): the corpus vectors are computed on the dev machine by the code path
# the phone runs, then committed as a fixture so CI needs no model.
#
# The tag is read from tool/build_llama_aar.sh, so the two cannot disagree.
#
# Usage: tool/build_llama_host.sh   → build/llama-host/bin/libllama.dylib
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tag="$(sed -n 's/^LLAMA_TAG="\([^"]*\)".*/\1/p' "$root/tool/build_llama_aar.sh")"
[[ -n "$tag" ]] || { echo "could not read LLAMA_TAG" >&2; exit 1; }

sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
if ! command -v cmake >/dev/null; then
  export PATH="$(ls -d "$sdk"/cmake/*/bin | sort -V | tail -1):$PATH"
fi

src="$root/build/llama-bench/llama.cpp"   # shared with build_llama_aar.sh
build="$root/build/llama-host"
if [[ ! -d "$src/.git" ]]; then
  git clone --depth 1 --branch "$tag" https://github.com/ggml-org/llama.cpp "$src"
fi
git -C "$src" checkout -q "$tag"

cmake -S "$src" -B "$build" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release \
  -DBUILD_SHARED_LIBS=ON \
  -DGGML_METAL=OFF \
  -DGGML_BLAS=OFF \
  -DLLAMA_CURL=OFF \
  -DLLAMA_BUILD_TESTS=OFF \
  -DLLAMA_BUILD_EXAMPLES=OFF \
  -DLLAMA_BUILD_SERVER=OFF \
  -DLLAMA_BUILD_TOOLS=OFF >/dev/null
cmake --build "$build" --target llama -j >/dev/null

lib="$(find "$build" -name libllama.dylib -type f -o -name libllama.dylib -type l | head -1)"
[[ -n "$lib" ]] || { echo "libllama.dylib not built" >&2; exit 1; }
echo "$lib"
