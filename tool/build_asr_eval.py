#!/usr/bin/env python3
"""Assembles a ~15-minute "meeting" from LibriSpeech, as the app's chunk WAVs.

Run by tool/fetch_asr_eval.sh; standard library plus ffmpeg, nothing else.

Utterances are taken round-robin across speakers, so voices alternate the way
they do in a conversation, with 1-4 s of silence between them so the VAD cuts
and segment lengths behave as they do in real use. Everything is deterministic
(sorted inputs, fixed seed): two runs build byte-identical sets, so profiles
measured on different days replay the same audio.

Output, in <out>/<name>/:
  chunk_00000.wav ...   30 s, 16 kHz mono 16-bit PCM — the app's chunk format
  reference.txt         the reference transcript, utterances in order
  manifest.tsv          utterance id, start s, end s, speaker

Usage: build_asr_eval.py <LibriSpeech/test-clean dir> <out dir> [minutes] [name]
"""

import os
import random
import subprocess
import sys
import wave

RATE = 16000
CHUNK_SAMPLES = 30 * RATE  # ChunkPipeline's chunk length
SEED = 20261006


def utterances(root):
    """{speaker: [(utt_id, flac_path, text)]}, every list sorted by id."""
    by_speaker = {}
    for speaker in sorted(os.listdir(root)):
        speaker_dir = os.path.join(root, speaker)
        if not os.path.isdir(speaker_dir):
            continue
        rows = []
        for chapter in sorted(os.listdir(speaker_dir)):
            chapter_dir = os.path.join(speaker_dir, chapter)
            trans = os.path.join(chapter_dir, f"{speaker}-{chapter}.trans.txt")
            if not os.path.isfile(trans):
                continue
            with open(trans, encoding="utf-8") as f:
                for line in f:
                    utt, _, text = line.strip().partition(" ")
                    rows.append((utt, os.path.join(chapter_dir, utt + ".flac"), text))
        if rows:
            by_speaker[speaker] = sorted(rows)
    return by_speaker


def decode(path):
    """16 kHz mono s16le bytes, via ffmpeg."""
    return subprocess.run(
        ["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(RATE),
         "-f", "s16le", "-"],
        check=True, stdout=subprocess.PIPE,
    ).stdout


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    root, out = sys.argv[1], sys.argv[2]
    minutes = float(sys.argv[3]) if len(sys.argv) > 3 else 15.0
    name = sys.argv[4] if len(sys.argv) > 4 else f"librispeech-clean-{int(minutes)}min"
    target = int(minutes * 60 * RATE)

    rng = random.Random(SEED)
    speakers = utterances(root)
    queues = {s: list(rows) for s, rows in speakers.items()}
    order = sorted(queues)

    audio = bytearray()
    references, manifest = [], []
    turn = 0
    while len(audio) // 2 < target and any(queues.values()):
        speaker = order[turn % len(order)]
        turn += 1
        if not queues[speaker]:
            continue
        utt, path, text = queues[speaker].pop(0)
        if audio:
            silence = rng.uniform(1.0, 4.0)
            audio += b"\x00\x00" * int(silence * RATE)
        start = len(audio) // 2 / RATE
        audio += decode(path)
        end = len(audio) // 2 / RATE
        references.append(text)
        manifest.append(f"{utt}\t{start:.2f}\t{end:.2f}\t{speaker}")

    dest = os.path.join(out, name)
    os.makedirs(dest, exist_ok=True)
    samples = len(audio) // 2
    for index, offset in enumerate(range(0, samples, CHUNK_SAMPLES)):
        piece = audio[offset * 2:(offset + CHUNK_SAMPLES) * 2]
        with wave.open(os.path.join(dest, f"chunk_{index:05d}.wav"), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(bytes(piece))
    with open(os.path.join(dest, "reference.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(references) + "\n")
    with open(os.path.join(dest, "manifest.tsv"), "w", encoding="utf-8") as f:
        f.write("\n".join(manifest) + "\n")

    print(f"{dest}: {len(references)} utterances, "
          f"{samples / RATE / 60:.1f} min, "
          f"{(samples + CHUNK_SAMPLES - 1) // CHUNK_SAMPLES} chunks, "
          f"{sum(len(r.split()) for r in references)} words")


if __name__ == "__main__":
    main()
