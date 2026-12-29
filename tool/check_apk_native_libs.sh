#!/usr/bin/env bash
# Fails unless every native library the app dlopens at runtime is in the APK.
#
# A missing .so compiles fine and fails as a dlopen error inside a worker
# isolate, long after the build went green. llama_cpp_dart's build hook only
# warns when it skips an ABI, so the APK is the one place to check.
#
# Usage: tool/check_apk_native_libs.sh path/to/app.apk
set -euo pipefail

apk="${1:?usage: $0 path/to/app.apk}"
abi="arm64-v8a"
required=(libllama.so libonnxruntime.so)

listing="$(unzip -l "$apk")"
missing=0
for lib in "${required[@]}"; do
  if grep -q "lib/$abi/$lib\$" <<<"$listing"; then
    echo "ok       lib/$abi/$lib"
  else
    echo "MISSING  lib/$abi/$lib" >&2
    missing=1
  fi
done
exit "$missing"
