/// What a "Spoken language" pick does to each recogniser.
///
/// Pure, like the rest of `core/models`: the same answer decides the language
/// handed to the ASR isolate and the sentence the Settings row shows under it,
/// so the two cannot disagree (`docs/eng/13-capture-quality-plan.md` §3).
library;

import 'model_catalog.dart';

/// A language the user can say their recordings are in.
class SpokenLanguage {
  const SpokenLanguage(this.code, this.name);

  /// The code both Whisper and SenseVoice take — ISO 639-1, plus `yue`.
  final String code;

  /// In English, like the rest of the app.
  final String name;
}

/// The languages offered, in name order.
///
/// Not Whisper's whole list of ~99: these are the ones at least one model in
/// the catalog both recognises well and can be *told* to expect. A longer list
/// would mostly offer picks that change nothing.
const List<SpokenLanguage> spokenLanguages = [
  SpokenLanguage('ar', 'Arabic'),
  SpokenLanguage('bg', 'Bulgarian'),
  SpokenLanguage('yue', 'Cantonese'),
  SpokenLanguage('zh', 'Chinese'),
  SpokenLanguage('hr', 'Croatian'),
  SpokenLanguage('cs', 'Czech'),
  SpokenLanguage('da', 'Danish'),
  SpokenLanguage('nl', 'Dutch'),
  SpokenLanguage('en', 'English'),
  SpokenLanguage('fi', 'Finnish'),
  SpokenLanguage('fr', 'French'),
  SpokenLanguage('de', 'German'),
  SpokenLanguage('el', 'Greek'),
  SpokenLanguage('he', 'Hebrew'),
  SpokenLanguage('hi', 'Hindi'),
  SpokenLanguage('hu', 'Hungarian'),
  SpokenLanguage('id', 'Indonesian'),
  SpokenLanguage('it', 'Italian'),
  SpokenLanguage('ja', 'Japanese'),
  SpokenLanguage('ko', 'Korean'),
  SpokenLanguage('no', 'Norwegian'),
  SpokenLanguage('fa', 'Persian'),
  SpokenLanguage('pl', 'Polish'),
  SpokenLanguage('pt', 'Portuguese'),
  SpokenLanguage('ro', 'Romanian'),
  SpokenLanguage('ru', 'Russian'),
  SpokenLanguage('sk', 'Slovak'),
  SpokenLanguage('es', 'Spanish'),
  SpokenLanguage('sv', 'Swedish'),
  SpokenLanguage('th', 'Thai'),
  SpokenLanguage('tr', 'Turkish'),
  SpokenLanguage('uk', 'Ukrainian'),
  SpokenLanguage('vi', 'Vietnamese'),
];

SpokenLanguage? spokenLanguageFor(String code) {
  for (final language in spokenLanguages) {
    if (language.code == code) return language;
  }
  return null;
}

/// What happens to the user's pick on one model.
sealed class LanguagePin {
  const LanguagePin();

  /// What reaches the recogniser: a code, or null to let it detect.
  String? get forcedLanguage => null;
}

/// Automatic: the model identifies the language of each segment itself.
final class LanguageDetected extends LanguagePin {
  const LanguageDetected();
}

/// The model is told, and will not guess.
final class LanguagePinned extends LanguagePin {
  const LanguagePinned(this.code);

  final String code;

  @override
  String get forcedLanguage => code;
}

/// The model only knows one language, so there is nothing to choose.
final class LanguageSingle extends LanguagePin {
  const LanguageSingle(this.code);

  final String code;
}

/// A language was picked, and this model has no way to be told one. It still
/// detects per segment.
final class LanguageNotSettable extends LanguagePin {
  const LanguageNotSettable(this.code);

  final String code;
}

/// A language was picked that this model can be told about in general, but
/// not this one — SenseVoice and German, say. It still detects.
final class LanguageNotCovered extends LanguagePin {
  const LanguageNotCovered(this.code);

  final String code;
}

/// The architectures whose sherpa config takes a language.
///
/// Qwen3-ASR, Parakeet and Dolphin are multilingual and detect for
/// themselves, and sherpa 1.13.8 gives them no field to say otherwise.
bool acceptsLanguage(AsrArchitecture architecture) => switch (architecture) {
  AsrArchitecture.whisper || AsrArchitecture.senseVoice => true,
  _ => false,
};

/// The language to choose a speech model for: the user's pick, or the phone's
/// own language while that is Automatic.
///
/// [preference] is read as [languagePinFor] reads it, so a code an update
/// dropped counts as Automatic here too. Null when neither names a language.
String? expectedLanguage({
  required String? preference,
  required String? deviceLanguage,
}) => preference != null && spokenLanguageFor(preference) != null
    ? preference
    : deviceLanguage;

/// The pick, as it applies to [spec].
///
/// [preference] is the stored code, or null for Automatic. A code no longer in
/// [spokenLanguages] — removed by an update — is treated as Automatic rather
/// than passed to native code that may refuse it at load.
LanguagePin languagePinFor(ModelSpec spec, String? preference) {
  if (spec.languages.length == 1) return LanguageSingle(spec.languages.single);

  if (preference == null || spokenLanguageFor(preference) == null) {
    final forced = spec.forcedLanguage;
    return forced == null ? const LanguageDetected() : LanguagePinned(forced);
  }

  final architecture = spec.architecture;
  if (architecture == null || !acceptsLanguage(architecture)) {
    return LanguageNotSettable(preference);
  }

  return spec.covers(preference)
      ? LanguagePinned(preference)
      : LanguageNotCovered(preference);
}
