#!/usr/bin/env bash
# Checks that the resolved sherpa_onnx still reads the onnxruntime settings file
# the recogniser is pointed at (lib/features/capture/asr/ort_session_profile.dart).
#
# Why: the provider string `cpu:/path/to/file.config` is parsed by sherpa's
# GetSessionOptionsImpl. A version that dropped that parser would see a provider
# called "cpu:/…" it does not know, and a version that kept it but moved a key
# would silently ignore the setting — the arena back on, and nothing logged.
# Run on every sherpa_onnx bump, before the device test.
#
# Usage: tool/check_sherpa_config_support.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version="$(awk '/^  sherpa_onnx:$/{f=1} f && /version:/{gsub(/"/,"",$2); print $2; exit}' "$root/pubspec.lock")"
[[ -n "$version" ]] || { echo "sherpa_onnx not found in pubspec.lock" >&2; exit 1; }

cache="${PUB_CACHE:-$HOME/.pub-cache}/hosted/pub.dev"
lib="$cache/sherpa_onnx_android_arm64-$version/android/src/main/jniLibs/arm64-v8a/libsherpa-onnx-c-api.so"
[[ -f "$lib" ]] || { echo "missing $lib — run flutter pub get" >&2; exit 1; }

# Read once into a variable: `strings | grep -q` under pipefail reports a
# match as a failure, because grep exits early and strings dies of SIGPIPE.
symbols="$(strings "$lib")"

status=0
for needle in \
  "Failed to open provider config file" \
  "EnableCpuMemArena" \
  "EnableMemPattern" \
  "SessionConfig."; do
  if grep -qF -- "$needle" <<<"$symbols"; then
    echo "ok       $needle"
  else
    echo "MISSING  $needle" >&2
    status=1
  fi
done

if [[ $status -eq 0 ]]; then
  echo "sherpa_onnx $version reads the provider settings file."
else
  echo "sherpa_onnx $version may not read the settings file. Set the shipping" >&2
  echo "profile to stock (bootstrap.dart) until this is understood." >&2
fi
exit $status
