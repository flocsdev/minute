/// A "Spoken language" pick reaches a recogniser only where it can be honoured,
/// and says so where it cannot.
///
/// The same answer decides the language handed to the ASR isolate and the
/// note on the Settings row, so a wrong case here is either a transcript still
/// wandering between languages or a row claiming a fix that is not happening.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/models/spoken_language.dart';

void main() {
  group('languagePinFor', () {
    test('Automatic lets every multilingual model detect', () {
      for (final spec in [
        whisperBaseInt8,
        senseVoiceSmallInt8,
        parakeetTdt06bUltraInt8,
        qwen3Asr06bInt8,
      ]) {
        final pin = languagePinFor(spec, null);
        expect(pin, isA<LanguageDetected>(), reason: spec.id);
        expect(pin.forcedLanguage, isNull, reason: spec.id);
      }
    });

    test('Whisper is told any offered language but Cantonese', () {
      for (final language in spokenLanguages) {
        final pin = languagePinFor(whisperSmallInt8, language.code);
        if (language.code == 'yue') {
          expect(pin, isA<LanguageNotCovered>());
          expect(pin.forcedLanguage, isNull);
        } else {
          expect(pin.forcedLanguage, language.code, reason: language.name);
        }
      }
    });

    test('SenseVoice is told only its own five', () {
      for (final code in ['zh', 'en', 'ja', 'ko', 'yue']) {
        expect(languagePinFor(senseVoiceSmallInt8, code).forcedLanguage, code);
      }
      final german = languagePinFor(senseVoiceSmallInt8, 'de');
      expect(german, isA<LanguageNotCovered>());
      expect(german.forcedLanguage, isNull);
    });

    test('models sherpa gives no language field still detect, and say so', () {
      for (final spec in [qwen3Asr06bInt8, parakeetTdt06bUltraInt8]) {
        final pin = languagePinFor(spec, 'en');
        expect(pin, isA<LanguageNotSettable>(), reason: spec.id);
        expect(pin.forcedLanguage, isNull, reason: spec.id);
      }
    });

    test('a single-language model has nothing to choose', () {
      final pin = languagePinFor(moonshineV2BaseEn, 'de');
      expect(pin, isA<LanguageSingle>());
      expect((pin as LanguageSingle).code, 'en');
      expect(pin.forcedLanguage, isNull);
    });

    test(
      'a code no longer offered is Automatic, not passed to native code',
      () {
        // sherpa refuses an unknown SenseVoice language at load, which would
        // turn a stale preference row into a recording that cannot start.
        expect(
          languagePinFor(senseVoiceSmallInt8, 'xx'),
          isA<LanguageDetected>(),
        );
        expect(languagePinFor(whisperBaseInt8, 'xx').forcedLanguage, isNull);
      },
    );
  });

  group('expectedLanguage', () {
    test('the pick wins, the phone answers for Automatic', () {
      expect(expectedLanguage(preference: 'ja', deviceLanguage: 'en'), 'ja');
      expect(expectedLanguage(preference: null, deviceLanguage: 'hu'), 'hu');
      expect(expectedLanguage(preference: null, deviceLanguage: null), isNull);
    });

    test('a code no longer offered is Automatic here too', () {
      expect(expectedLanguage(preference: 'xx', deviceLanguage: 'pl'), 'pl');
    });
  });

  test('the offered list is in name order with unique codes', () {
    final names = [for (final l in spokenLanguages) l.name];
    expect(names, [...names]..sort());
    final codes = {for (final l in spokenLanguages) l.code};
    expect(codes, hasLength(spokenLanguages.length));
  });

  test('only Whisper and SenseVoice accept a language', () {
    for (final architecture in AsrArchitecture.values) {
      expect(
        acceptsLanguage(architecture),
        architecture == AsrArchitecture.whisper ||
            architecture == AsrArchitecture.senseVoice,
        reason: architecture.name,
      );
    }
  });
}
