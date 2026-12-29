// DESIGN BRIEF: someone whose transcript keeps switching into languages
// nobody in the room spoke, looking for the thing that makes it stop.
// LANGUAGE: instrument · live · candid → the row states the language, and
// when the chosen model cannot be told one, it says so rather than appearing
// to work.

// Framework: Flutter
// Screen: Settings → Language

/// **Job:** tell the recogniser what language to expect.
///
/// Only Whisper and SenseVoice can be told (`spoken_language.dart`). The
/// setting is still offered with any model, because it is a fact about the
/// user's recordings rather than about a model, and it starts applying the
/// moment they switch to one that listens. It also decides which model
/// Automatic uses (`defaultAsrFor`). What the row must never do is
/// show "German" over a model that is still guessing — so the note says
/// exactly that, and names who can be told.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/models/model_catalog.dart';
import '../../../core/models/spoken_language.dart';
import 'settings_parts.dart';

class SpokenLanguageRow extends ConsumerWidget {
  const SpokenLanguageRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preference = ref.watch(
      preferencesProvider.select((p) => p.value?.spokenLanguage),
    );
    final spec = ref.watch(asrModelSpecProvider).value;
    final pin = spec == null ? null : languagePinFor(spec, preference);

    final answer = switch (pin) {
      LanguageSingle(:final code) => _nameOf(code),
      _ => preference == null ? 'Automatic' : _nameOf(preference),
    };

    return ModeRow(
      label: 'Language',
      answer: answer,
      note: spec == null || pin == null ? null : noteFor(spec, pin),
      onTap: () => unawaited(_choose(context, ref, preference, spec)),
    );
  }

  /// What the pick does *not* do on this model, or nothing when it does what
  /// it says. Public for the widget test.
  static String? noteFor(ModelSpec spec, LanguagePin pin) => switch (pin) {
    LanguageDetected() || LanguagePinned() => null,
    LanguageSingle(:final code) =>
      '${spec.displayName} only transcribes ${_nameOf(code)}',
    LanguageNotSettable() =>
      '${spec.displayName} works the language out for itself and cannot be '
          'told. Whisper and SenseVoice can.',
    LanguageNotCovered(:final code) =>
      '${spec.displayName} cannot be told ${_nameOf(code)}, so it still '
          'guesses. Whisper can be told.',
  };

  static String _nameOf(String code) => spokenLanguageFor(code)?.name ?? code;

  static Future<void> _choose(
    BuildContext context,
    WidgetRef ref,
    String? current,
    ModelSpec? spec,
  ) async {
    final chosen = await showSpokenLanguagePicker(
      context,
      current: current,
      spec: spec,
      choosesModel: true,
    );
    if (chosen == null) return;
    await ref
        .read(preferencesStoreProvider)
        .put(PreferenceKey.spokenLanguage, chosen.stored);
  }
}

/// What the language picker returned: a code, or Automatic.
class LanguageChoice {
  const LanguageChoice(this.code);

  /// Null is Automatic.
  final String? code;

  String get stored => code ?? automaticSentinel;
}

/// The list of languages, as a sheet. Null when it was dismissed.
///
/// Shared by the Settings row and *Transcribe again*, so both say the same
/// thing about what [spec] can be told. [choosesModel] is the Settings row's:
/// there the language also decides which speech model Automatic uses, and in
/// *Transcribe again* it does not.
Future<LanguageChoice?> showSpokenLanguagePicker(
  BuildContext context, {
  required String? current,
  required ModelSpec? spec,
  String title = 'Spoken language',
  bool choosesModel = false,
}) {
  final name = spec?.displayName ?? 'This model';
  final architecture = spec?.architecture;
  final settable = architecture != null && acceptsLanguage(architecture);

  // Only where this model is told some languages and not others. A model
  // that cannot be told any is said once, in the blurb.
  String? detailFor(String code) =>
      settable &&
          spec != null &&
          languagePinFor(spec, code) is LanguageNotCovered
      ? '$name cannot be told this one'
      : null;

  return showSettingsSheet<LanguageChoice>(
    context,
    title: title,
    blurb: [
      settable
          ? 'Telling $name the language stops it guessing on short phrases, '
                'which is where other languages creep in.'
          : 'Only Whisper and SenseVoice can be told. $name works the '
                'language out for itself.',
      if (choosesModel)
        'With the speech model on Automatic, the language also decides which '
            'model is used.',
    ].join(' '),
    builder: (context) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
      children: [
        SheetChoice(
          title: 'Automatic',
          detail: 'The model works out the language of each phrase',
          selected: current == null,
          onTap: () => Navigator.of(context).pop(const LanguageChoice(null)),
        ),
        for (final language in spokenLanguages)
          SheetChoice(
            title: language.name,
            detail: detailFor(language.code),
            selected: current == language.code,
            onTap: () =>
                Navigator.of(context).pop(LanguageChoice(language.code)),
          ),
      ],
    ),
  );
}
