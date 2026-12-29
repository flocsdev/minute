"""Checks the app's embedding vectors against the reference implementation.

Step 0's gate (docs/eng/11-semantic-search-plan.md §0.2): a GGUF that loads is
not a GGUF that is right. A missing projection layer, the wrong pooling or a
swapped task prompt all produce vectors of the right width that are simply
wrong, and nothing raises an error. So the vectors llama.cpp produces through
the app's own code (`embed_fixture_test.dart`, which writes
build/embedding_reference_llama.json) are compared with sentence-transformers
on the original safetensors, with the same document prompt.

Gate: cosine >= 0.99 for every sentence, at full width and at every stored
width the eval considers (truncated, then re-normalised — as the app does).

Dev machine only. Needs `pip install sentence-transformers torch`, and reads
the ungated `unsloth/embeddinggemma-300m` mirror of Google's weights.

Usage: python3 -I tool/embedding_reference.py build/embedding_reference_llama.json [model-dir]

model-dir is a local copy of the safetensors repo, for when the hub client
will not download (it defaults to fetching unsloth/embeddinggemma-300m).
"""

import json
import sys

import numpy as np
from sentence_transformers import SentenceTransformer

DOCUMENT_PROMPT = "title: none | text: "
WIDTHS = (768, 512, 256, 128)
GATE = 0.99


def stored(v, dim):
    v = np.asarray(v[:dim], dtype=np.float64)
    return v / np.linalg.norm(v)


def main(path, model="unsloth/embeddinggemma-300m"):
    with open(path, encoding="utf-8") as f:
        ours = json.load(f)
    sentences = list(ours)

    encoder = SentenceTransformer(model, device="cpu")
    reference = encoder.encode(
        sentences, prompt=DOCUMENT_PROMPT, normalize_embeddings=True
    )

    worst = {dim: 1.0 for dim in WIDTHS}
    for sentence, ref in zip(sentences, reference):
        row = []
        for dim in WIDTHS:
            cos = float(stored(ours[sentence], dim) @ stored(ref, dim))
            worst[dim] = min(worst[dim], cos)
            row.append(f"{cos:.4f}")
        print(" ".join(row), sentence[:60])

    print("worst:", {dim: round(c, 4) for dim, c in worst.items()})
    failed = [dim for dim, c in worst.items() if c < GATE]
    if failed:
        print(f"FAIL: below {GATE} at {failed}")
        return 1
    print(f"PASS: every sentence >= {GATE} at every width")
    return 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:3]))
