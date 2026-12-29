# Contributing

Pull requests are welcome. Minute is maintained by one person in their spare time, so a small, clear
change gets read sooner than a large one, and an answer can take a week.

## Before you start

- **A bug or a small fix:** open the pull request.
- **A feature, or anything that changes how the app behaves:** open an issue first and say what you
  have in mind. It saves you from building something that will not be merged.
- **A security problem:** do not open an issue. Follow [SECURITY.md](SECURITY.md).

## What will not be merged

Minute promises that speech recognition, cleanup, speaker identification and search run on the phone,
and that audio never leaves it. Text goes online only to a model the user has set up themselves. So
these are declined, however well they are built:

- A network call in capture, transcription, cleanup, storage or search.
- Analytics, crash reporting to a server, advertising, or an account.
- The platform's own speech recognition, which on Android may go to the cloud.

The reasons are in [CLAUDE.md](CLAUDE.md) and [docs/decisions.md](docs/decisions.md). If you think a
feature needs one of these, raise it in an issue before writing code.

## Setting up

[Running it](README.md#running-it) in the README covers the toolchain and the commit hooks. Turn the
hooks on before your first commit:

```sh
git config core.hooksPath tool/githooks
```

They refuse signing keys, API keys, recordings and other private files, and CI repeats the check.

## Making the change

- Read [CLAUDE.md](CLAUDE.md) before touching audio, the models or the database. It lists the rules
  that raise no error when they are broken.
- Follow the patterns already in the file you are changing. Providers are hand-written, and the only
  code generators are `drift_dev` and `json_serializable`.
- New behaviour comes with tests. A bug fix comes with a test that fails without the fix.
- Never commit real recordings, transcripts, model files or databases. Test fixtures use invented
  names and invented speech.
- Anything involving audio or a model has to be tried on a real phone. The simulator and debug builds
  say nothing true about speed or memory.

## Before you open the pull request

Run what CI runs:

```sh
flutter analyze                       # add no new issues
flutter test --exclude-tags speed
dart run build_runner build           # after a database or JSON change; commit the result
```

Then:

- One logical change per commit, with a subject in the imperative under 72 characters and a body that
  says why.
- In the pull request, say what changed, why, and how you checked it. Name the phone if you tested
  on one.
- CI does not start by itself on a first pull request; it waits for the maintainer to approve the run.

## Licence

Minute is under the [Apache License 2.0](LICENSE). By opening a pull request you agree that your
contribution is licensed under the same terms.
