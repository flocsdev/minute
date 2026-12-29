# Security

Minute keeps recordings and transcripts of private conversations on the phone. A flaw that lets them
leave it, or lets someone else read them, is the kind of report this file is for.

## Reporting a vulnerability

Please report it privately, not in a public issue:

1. Open the repository's **Security** tab.
2. Choose **Report a vulnerability**.

Say what you found, how to reproduce it, and which version or commit you saw it on. Please leave real
recordings and transcripts out of the report; an invented example is enough.

Minute is maintained by one person in their spare time. You can expect an answer within a week, and a
fix or a plan for one as soon as the problem is understood. You will be credited in the release notes
unless you would rather not be.

## What counts

- Text or audio leaving the device in a way [README.md](README.md#privacy) does not describe.
- Anything that reads the archive from outside the app, or gets past the app lock.
- A stored key for an online model being exposed.
- A backup that can be read without its passphrase.
- A model file being accepted without its size and SHA-256 check.

## What does not

- Someone with the unlocked phone and its passcode reading the app's data. App lock keeps a person
  holding your unlocked phone out of Minute; it does not encrypt what is stored.
- What an online provider you set up yourself does with the text you send it.
- Problems in a dependency that Minute's use of it cannot reach. Report those to the dependency.

## Supported versions

Only the latest release, and `main`.
