<img src="assets/brand/icon.svg" width="96" alt="Minute's icon: three blocks of speech in two speakers' colours">

# Minute

Record a conversation. Get it back as a faithful, searchable record — transcribed, cleaned, and
summarized on your phone.

*Meeting minutes. And minute: small, exact.*

## Get it

<a href="https://play.google.com/store/apps/details?id=dev.flocs.minute"><img src="https://play.google.com/intl/en_us/badges/static/images/badges/en_badge_web_generic.png" alt="Get it on Google Play" height="72"></a>

- **Android** (11 or later): on [Google Play](https://play.google.com/store/apps/details?id=dev.flocs.minute).
- **iPhone and iPad** (iOS 16 or later): not in the App Store yet. Until it is, build it from source
  as described under [Running it](#running-it).

## What it does

- **Capture** — meetings and voice notes, with a live transcript forming as you speak. Keeps
  recording with the screen locked. Audio files recorded elsewhere can be imported. It also starts
  from a long press on the app's icon; on Android from a home-screen widget or a Quick Settings
  tile, and on iOS from Shortcuts, Siri or the Action button. If you allow it, a recording is named
  after the meeting in your phone's calendar.
- **Transcribe** — on-device speech recognition with voice-activity segmentation, timestamps, and
  speaker attribution, while you record or after it.
- **Clean up** — simple rules take out hesitations and apply your own corrections on every
  recording. A local language model can rewrite a transcript as well; that is off until you ask for
  it. What the recognizer heard is kept beside the cleaned text.
- **Summarize** — on phones with enough memory for one, a local language model writes a summary
  shaped to the conversation. The online model you set up for Ask can write them instead; that is off
  until you turn it on. A summary always says who wrote it.
- **Ask** — put a question to the whole archive and get an answer with citations that open the
  place they came from. Search works by words and by meaning, and by default the answer is written
  on the phone.
- **To do** — the action items of every summary in one list, each under the recording it came from.
  Tick them off as they are done.
- **Index** — people, projects, and topics are collected into pages that link back to every
  conversation they came from.
- **Back up** — the whole archive in one file, encrypted with your passphrase and kept wherever you
  put it. Restore it on this phone or the next one.

## Privacy

Speech recognition, cleanup, summaries, speaker identification, the index, and search all run on the
device. No account, no server, no telemetry. Recordings and transcripts are kept in the app's
private storage, and no text from them leaves the phone unless you set up an online model and have
Ask or summaries use it, below. Audio is never sent, and is deleted once it is transcribed, unless
you choose to keep it. If you turn on names from the calendar, Minute reads the events around the
start of a recording on the phone and keeps one title, as the recording's name.

The app uses the network for these things only:

- **Model files** are downloaded from Hugging Face the first time they are needed, and checked by
  size and SHA-256. Hugging Face sees an ordinary download request; nothing from your recordings is
  in it. After that, everything above works offline.
- **An online model for Ask** is optional, and off until you set one up under Settings. You choose one
  provider, Anthropic, OpenAI, OpenRouter or a server of your own, enter your own key, and choose one of
  the models it lists. Minute has no list of its own: it asks the provider when you open that screen, with
  your key and nothing else, so a new model is there the day the provider has it. Ask uses it
  when you set it to *Online*. On *Automatic* it answers on the phone, and goes online only when the
  phone has too little memory for a model of its own. The provider is sent your question, up to two
  earlier questions from the thread with the start of their answers, and what the model looks up to
  answer: file names, search results, and the parts of transcripts, summaries and index pages it opens.
  Audio is never sent. OpenRouter passes all that on to a company that runs the model you chose.

  A server of your own is LM Studio, Ollama or llama.cpp on your computer, or any service that speaks
  the OpenAI API. You enter its address, a key if it needs one, and pick a model that supports tool
  calling. Minute cannot know who runs that server or what it keeps. Plain `http` is accepted only for
  an address on your own network, Tailscale included. Minute does not encrypt that connection, so
  others on the network could read along unless a VPN such as Tailscale does. Anywhere else it has to
  be `https`.

- **Online summaries** are a separate choice, off until you turn them on, and Ask going online does not
  turn them on. While they are on, the same provider is sent **the whole transcript of every recording**
  when it is finished, with its name and date, its summary, your note and the names you gave its
  speakers, to summarize it and to find the people, projects and topics in it. Recordings that were
  still waiting for either are sent too, and *Update* under People and topics asks before it sends all
  the rest. If the provider cannot be reached, the phone writes the summary when it can. Choosing
  another provider, or another address for your own server, turns this off until you turn it on again.
  Whatever the setting, a recording's menu can have the phone write its summary, or send its transcript
  to be summarized.

App lock, under Settings, asks for the phone's own unlock before it shows anything. It keeps someone
holding your unlocked phone out of Minute; it does not encrypt what is stored.

Device backups are separate. On Android, Minute is excluded from them. On an iPhone with iCloud
Backup turned on, the transcript database is part of the phone's own backup; audio is marked to be
left out.

## Running it

Requires Flutter on the **stable** channel, with Dart 3.12 or later.

```sh
flutter pub get
flutter run
```

To run on an iPhone, first copy `ios/Flutter/Signing.xcconfig.example` to
`ios/Flutter/Signing.xcconfig` and put your Apple team ID in it. Git ignores the copy.

Before your first commit, turn on the hooks that refuse signing keys, API keys, recordings and other
private files:

```sh
git config core.hooksPath tool/githooks
```

They are a safety net on your machine, and CI repeats the check on every pull request. What is
refused, and how to clear a false alarm, is at the top of `tool/check_no_secrets.sh`.

To have the same check in every repository on your machine, including ones you create later, run
`tool/install_global_guard.sh` once. In other projects it leaves out the rules that are only about
Minute, such as the one on recordings, and it never runs code that came with a clone. A repository
that sets its own `core.hooksPath`, as Husky does, is not reached, and neither is a commit made with
`--no-verify`. What it changes, and how to remove it, is at the top of that script.

Audio and on-device ML need a **physical device** — the iOS simulator is CPU-only and debug builds
run the JIT, so neither tells you anything true about performance.

```sh
flutter test                    # unit and widget tests
flutter analyze                 # add no new issues
dart run build_runner build     # after a database or JSON change
```

## Documentation

Start with [docs/decisions.md](docs/decisions.md) — every significant choice, its rationale, and
what it costs to reverse. [CLAUDE.md](CLAUDE.md) is the orientation file for coding agents and
covers the rules that aren't guessable from the source.

| | |
|---|---|
| [docs/design/](docs/design/) | Design language, screen specs, motion |
| [docs/eng/](docs/eng/) | Toolchain, architecture, ML stack, audio, data layer, ported algorithms, testing, roadmap, risks |

## Status

All five phases of [docs/eng/08-roadmap.md](docs/eng/08-roadmap.md) are written and tested in code:
capture, on-device transcription, cleanup and summaries, speaker identity, the archive agent, and
the index.

**That is not the same as done, and the distinction is deliberate.** This project's definition of
done for a phase is a measurement on real hardware, and most of those measurements have not been
taken. The ones that exist come from a single Android phone, a Galaxy S23. On iOS the app has been
tried by hand on an iPad Pro (M1), and nothing was measured. Recording through a locked screen or a
phone call has not been tested on a device.
[docs/eng/07-testing.md §8](docs/eng/07-testing.md#8-measured-results) is the ledger, and it is
the honest answer to "where is this". This file is not.

## Lineage

Minute is inspired by [**Ghost Pepper**](https://github.com/matthartman/ghost-pepper), a macOS
dictation app by Matt Hartman. It is its own app, not a port. The algorithms that carried over are
documented in [docs/eng/06-ported-logic.md](docs/eng/06-ported-logic.md).

## Contributing

Pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) says what to check first and what will
not be merged; security problems go through [SECURITY.md](SECURITY.md).

## Support

Minute is free, carries no ads and collects nothing. If it is useful to you, a coffee helps keep it
that way.

<a href="https://buymeacoffee.com/flocsdev"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy me a coffee" height="48"></a>

## Licence

Minute is licensed under the [Apache License 2.0](LICENSE), with attributions in [NOTICE](NOTICE).
The software it bundles and the models it downloads have licences of their own, listed in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and in the app under Settings → Licences.
