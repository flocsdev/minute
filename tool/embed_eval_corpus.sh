#!/usr/bin/env bash
# Regenerates the semantic eval's vector fixture with the real model, through
# the app's own runtime, and optionally checks those vectors against the
# reference implementation.
#
# Steps (docs/eng/11-semantic-search-plan.md §2, steps 0 and 1):
#   1. llama.cpp built for this Mac at the app's pinned commit
#      (tool/build_llama_host.sh), so `flutter test` can load it.
#   2. The catalog's GGUF, downloaded once and checked by size and SHA-256 —
#      the same two checks the app makes. Kept under build/, never in git.
#   3. test/features/agent/eval/embed_fixture_test.dart, which embeds every
#      passage, question and reference sentence the eval needs and rewrites
#      test/support/agent_eval/vectors/<model>.f16. Commit that file.
#   4. With --verify: tool/embedding_reference.py compares the vectors with
#      sentence-transformers. Needs a Python with sentence-transformers and
#      torch; pass it as PYTHON=... and, if the hub client will not download,
#      a local copy of the safetensors repo as REFERENCE_MODEL=...
#
# Usage: tool/embed_eval_corpus.sh [--verify]
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

url="https://huggingface.co/ggml-org/embeddinggemma-300M-GGUF/resolve/main/embeddinggemma-300M-Q8_0.gguf"
bytes=333590944
sha="b5ce9d77a3fc4b3b39ccb5643c36777911cc4eb46a66962eadfa3f5f60490d63"
dir="build/models/embeddinggemma-300m"
gguf="$dir/embeddinggemma-300M-Q8_0.gguf"

dylib="$(tool/build_llama_host.sh)"

mkdir -p "$dir"
if [[ ! -f "$gguf" || "$(stat -f%z "$gguf")" != "$bytes" ]]; then
  curl -L --fail -C - -o "$gguf" "$url"
fi
[[ "$(stat -f%z "$gguf")" == "$bytes" ]] || { echo "size mismatch: $gguf" >&2; exit 1; }
echo "$sha  $gguf" | shasum -a 256 -c - >/dev/null || { echo "hash mismatch: $gguf" >&2; exit 1; }

MINUTE_LLAMA_DYLIB="$dylib" MINUTE_EMBED_GGUF="$root/$gguf" \
  flutter test test/features/agent/eval/embed_fixture_test.dart

if [[ "${1:-}" == "--verify" ]]; then
  "${PYTHON:-python3}" -I tool/embedding_reference.py \
    build/embedding_reference_llama.json ${REFERENCE_MODEL:+"$REFERENCE_MODEL"}
fi
