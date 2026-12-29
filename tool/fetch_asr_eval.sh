#!/usr/bin/env bash
# Fetches the ASR eval audio and assembles it into the app's chunk format.
#
# LibriSpeech test-clean (CC BY 4.0, openslr.org/12), verified by SHA-256, then
# built into a deterministic ~15-minute multi-speaker "meeting" by
# tool/build_asr_eval.py. The audio never goes in git (CLAUDE.md: no audio in
# the repo); it lives under build/asr-eval, which is ignored.
#
# This is the only network use the eval needs, and it happens on the dev
# machine. To put the set on a phone for integration_test/asr_memory_device_test.dart:
#
#   adb push build/asr-eval/librispeech-clean-15min \
#     /sdcard/Android/data/dev.flocs.minute/files/asr_eval/
#
# Usage: tool/fetch_asr_eval.sh [minutes]
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$root/build/asr-eval"
minutes="${1:-15}"

url="https://www.openslr.org/resources/12/test-clean.tar.gz"
# openslr publishes MD5 32fa31d27d2e1cad72775fee3f4849a9 for this archive;
# this SHA-256 was taken from a download that matched it, on 2026-10-07.
sha256="39fde525e59672dc6d1551919b1478f724438a95aa55f874b576be21967e6c23"

command -v ffmpeg >/dev/null || { echo "needs ffmpeg" >&2; exit 1; }
mkdir -p "$work"

archive="$work/test-clean.tar.gz"
if [[ ! -f "$archive" ]]; then
  curl -fL --retry 3 -o "$archive.part" "$url"
  mv "$archive.part" "$archive"
fi
echo "$sha256  $archive" | shasum -a 256 -c - >/dev/null \
  || { echo "checksum mismatch: $archive" >&2; exit 1; }

if [[ ! -d "$work/LibriSpeech/test-clean" ]]; then
  tar -xzf "$archive" -C "$work"
fi

python3 -I "$root/tool/build_asr_eval.py" \
  "$work/LibriSpeech/test-clean" "$work" "$minutes"
