#!/usr/bin/env python3
"""Builds the speaker eval set from LibriSpeech test-clean.

Run by tool/fetch_speaker_eval.sh; standard library plus ffmpeg, nothing else.
Scored by tool/speaker_eval.dart.

Two halves, one per question the app asks of a speaker model:

* **Verification** -- "is this the same voice?", which is what the match
  threshold in `ModelSpec.matchDistanceThreshold` answers. Up to 12 utterances
  per speaker, 2-15 s, from as many different chapters as the speaker has, so
  same-speaker pairs are not all one sitting.

* **Meetings** -- "who spoke when?", which is what Re-detect speakers answers.
  Synthetic conversations of 2, 3, 4 and 6 voices, about four minutes each:
  turns alternate between random speakers, a quarter of them cut to a 0.8-2 s
  reply, one in ten starts while the previous one is still talking (mixed, so
  there is real overlap for the segmentation model to find), and the pauses
  are 0.2-1.2 s. The reference says who is talking for every span, overlap
  included.

LibriSpeech is read audiobook speech recorded at home: cleaner than a phone on
a meeting table, and every voice is a stranger to every model. The numbers it
produces rank the models and set the thresholds; they do not promise an error
rate in a real room. tool/speaker_eval.dart can add noise (--snr) to narrow
that gap a little.

Everything is deterministic (sorted inputs, fixed seed), so two runs build
byte-identical sets.

Output, in <out>/:
  utterances/<utt>.wav   16 kHz mono 16-bit PCM
  utterances.tsv         utt id, speaker, gender, seconds
  meetings/<name>.wav    16 kHz mono 16-bit PCM
  meetings/<name>.tsv    start s, end s, speaker -- one row per turn

Usage: build_speaker_eval.py <LibriSpeech dir> <out dir>
"""

import array
import os
import random
import subprocess
import sys
import wave

RATE = 16000
SEED = 20261021
PER_SPEAKER = 12
MEETINGS = [(2, 1), (2, 2), (3, 1), (3, 2), (4, 1), (4, 2), (6, 1), (6, 2)]
MEETING_SECONDS = 240


def genders(root):
    """{speaker: 'F' | 'M'} from SPEAKERS.TXT."""
    out = {}
    with open(os.path.join(root, "SPEAKERS.TXT"), encoding="utf-8") as f:
        for line in f:
            if line.startswith(";"):
                continue
            parts = [p.strip() for p in line.split("|")]
            if len(parts) >= 2:
                out[parts[0]] = parts[1]
    return out


def utterances(test_clean):
    """{speaker: [(utt_id, chapter, flac_path)]}, sorted by id."""
    by_speaker = {}
    for speaker in sorted(os.listdir(test_clean)):
        speaker_dir = os.path.join(test_clean, speaker)
        if not os.path.isdir(speaker_dir):
            continue
        rows = []
        for chapter in sorted(os.listdir(speaker_dir)):
            chapter_dir = os.path.join(speaker_dir, chapter)
            if not os.path.isdir(chapter_dir):
                continue
            for name in sorted(os.listdir(chapter_dir)):
                if name.endswith(".flac"):
                    rows.append((name[:-5], chapter, os.path.join(chapter_dir, name)))
        if rows:
            by_speaker[speaker] = rows
    return by_speaker


def decode(path):
    """16 kHz mono int16 samples, via ffmpeg."""
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(RATE),
         "-f", "s16le", "-"],
        check=True, stdout=subprocess.PIPE,
    ).stdout
    samples = array.array("h")
    samples.frombytes(raw)
    if sys.byteorder != "little":
        samples.byteswap()
    return samples


def write_wav(path, samples):
    data = array.array("h", samples)
    if sys.byteorder != "little":
        data.byteswap()
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data.tobytes())


def pick_verification(rows, rng):
    """Up to PER_SPEAKER utterances, spread across chapters round-robin."""
    by_chapter = {}
    for row in rows:
        by_chapter.setdefault(row[1], []).append(row)
    for chapter_rows in by_chapter.values():
        rng.shuffle(chapter_rows)
    picked = []
    chapters = sorted(by_chapter)
    while len(picked) < PER_SPEAKER * 3 and any(by_chapter.values()):
        for chapter in chapters:
            if by_chapter[chapter]:
                picked.append(by_chapter[chapter].pop())
    return picked


def build_verification(speakers, gender, out, rng):
    dest = os.path.join(out, "utterances")
    os.makedirs(dest, exist_ok=True)
    rows = []
    used = set()
    for speaker, candidates in speakers.items():
        kept = 0
        for utt, _, path in pick_verification(candidates, rng):
            if kept == PER_SPEAKER:
                break
            samples = decode(path)
            seconds = len(samples) / RATE
            # The app embeds VAD segments of 1 s and up, and enrols at 2 s.
            if seconds < 2.0 or seconds > 15.0:
                continue
            write_wav(os.path.join(dest, utt + ".wav"), samples)
            rows.append(f"{utt}\t{speaker}\t{gender.get(speaker, '?')}\t{seconds:.2f}")
            used.add(utt)
            kept += 1
    with open(os.path.join(out, "utterances.tsv"), "w", encoding="utf-8") as f:
        f.write("\n".join(rows) + "\n")
    return used


def build_meeting(name, voices, speakers, gender, used, out, rng):
    # Mixed gender where the pool allows it: an all-male six is the harder
    # case, but not the common one.
    women = [s for s in sorted(speakers) if gender.get(s) == "F"]
    men = [s for s in sorted(speakers) if gender.get(s) == "M"]
    rng.shuffle(women)
    rng.shuffle(men)
    cast = []
    while len(cast) < voices and (women or men):
        pool = women if (len(cast) % 2 == 0 and women) or not men else men
        cast.append(pool.pop())

    queues = {
        s: [r for r in speakers[s] if r[0] not in used] for s in cast
    }
    for rows in queues.values():
        rng.shuffle(rows)

    audio = array.array("h")
    turns = []
    previous = None
    target = MEETING_SECONDS * RATE
    while len(audio) < target:
        choices = [s for s in cast if s != previous and queues[s]]
        if not choices:
            break
        speaker = rng.choice(choices)
        _, _, path = queues[speaker].pop()
        samples = decode(path)

        if rng.random() < 0.25 and len(samples) > 2 * RATE:
            # A short reply: "yes, Thursday", "I'd agree with that".
            length = int(rng.uniform(0.8, 2.0) * RATE)
            offset = rng.randrange(0, len(samples) - length)
            samples = samples[offset:offset + length]

        if turns and rng.random() < 0.1:
            # Starts before the last turn is over.
            overlap = int(rng.uniform(0.5, 1.5) * RATE)
            start = max(turns[-1][0], len(audio) - overlap)
        else:
            start = len(audio) + int(rng.uniform(0.2, 1.2) * RATE)

        end = start + len(samples)
        if end > len(audio):
            audio.extend([0] * (end - len(audio)))
        for i, sample in enumerate(samples):
            mixed = audio[start + i] + sample
            audio[start + i] = max(-32768, min(32767, mixed))
        turns.append((start, end, speaker))
        previous = speaker

    dest = os.path.join(out, "meetings")
    os.makedirs(dest, exist_ok=True)
    write_wav(os.path.join(dest, name + ".wav"), audio)
    with open(os.path.join(dest, name + ".tsv"), "w", encoding="utf-8") as f:
        for start, end, speaker in turns:
            f.write(f"{start / RATE:.3f}\t{end / RATE:.3f}\t{speaker}\n")
    return len(turns), len(audio) / RATE


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    root, out = sys.argv[1], sys.argv[2]
    rng = random.Random(SEED)
    gender = genders(root)
    speakers = utterances(os.path.join(root, "test-clean"))

    used = build_verification(speakers, gender, out, rng)
    print(f"{out}/utterances: {len(used)} utterances, {len(speakers)} speakers")

    for voices, take in MEETINGS:
        name = f"meeting-{voices}v-{take}"
        count, seconds = build_meeting(
            name, voices, speakers, gender, used, out, rng)
        print(f"{out}/meetings/{name}: {voices} voices, {count} turns, "
              f"{seconds / 60:.1f} min")


if __name__ == "__main__":
    main()
