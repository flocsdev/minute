/// Which names are offered for a voice, and in what order.
///
/// Everyone here is invented.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/speakers/name_suggestions.dart';

import '../../support/index.dart';

/// The voice being named.
const _voice = 1;

/// Another one in the same recording.
const _other = 2;

TranscriptSegment _said(
  String text, {
  int? by = _voice,
  String? cleaned,
  bool isGap = false,
}) => TranscriptSegment(
  id: text.hashCode,
  recordingId: 1,
  idx: 0,
  start: Duration.zero,
  end: const Duration(seconds: 4),
  text: text,
  cleanedText: cleaned,
  confidence: null,
  isGap: isGap,
  source: SegmentSource.offline,
  speakerId: by,
);

Speaker _speaker(int id, [String? name]) => Speaker(
  id: id,
  uuid: 'speaker-$id',
  displayName: name ?? 'Recognized Voice $id',
  isSelf: false,
  updateCount: 3,
  embeddingModelId: 'campplus-zh-en',
);

List<NameSuggestion> _suggest(
  List<TranscriptSegment> segments, {
  List<String> names = const ['Dana'],
  List<EntryWithAliases>? people,
  List<Speaker>? speakers,
}) => suggestNames(
  speakerId: _voice,
  segments: segments,
  people: people ?? [for (final name in names) personOf(name)],
  speakers: speakers ?? [_speaker(_voice), _speaker(_other)],
);

List<String> _names(List<NameSuggestion> suggestions) => [
  for (final suggestion in suggestions) suggestion.name,
];

/// What [line] shows as an introduction of [name], or null.
String? _introduction(String line, {String name = 'Dana'}) =>
    _suggest([_said(line)], names: [name]).single.introduction;

void main() {
  group('an introduction', () {
    for (final line in [
      "Hi, I'm Dana from finance.",
      'Hi, I’m Dana from finance.',
      'I am Dana.',
      'My name is Dana, I do the books.',
      "My name's Dana.",
      'Dana here, sorry I am late.',
      'Morning, Dana here.',
      'Dana speaking.',
      'Hello, this is Dana speaking.',
      "I'M DANA",
      "i'm dana and i do the books",
    ]) {
      test('is “$line”', () => expect(_introduction(line), line));
    }

    for (final line in [
      'Thanks, Dana.',
      'This is Dana, our designer.',
      "I'm Dana's brother.",
      "I'm Danadyne's new hire, Dana.",
      "I'm with Dana on this.",
      'Is Dana here?',
      'Dana here?',
      'We had Dana speaking first.',
      'Her name is Dana.',
      'Tim Dana called.',
    ]) {
      test('is not “$line”', () => expect(_introduction(line), isNull));
    }

    test('may give a name of several words, or with marks in it', () {
      for (final name in ['Maya Okonkwo', "J.R. O'Neil-Smith", 'Élodie (Lo)']) {
        expect(_introduction("I'm $name.", name: name), "I'm $name.");
      }
      expect(_introduction("I'm ÉLODIE.", name: 'Élodie'), isNotNull);
    });

    test('is read as it is on the page, after cleanup', () {
      final suggestions = _suggest([
        _said("um hi i'm i'm dana", cleaned: "Hi, I'm Dana."),
      ]);
      expect(suggestions.single.introduction, "Hi, I'm Dana.");
    });

    test('is quoted from its own sentence', () {
      expect(
        _introduction("Good to see you. Hi, I'm Dana. Shall we start?"),
        "Hi, I'm Dana. Shall we start?",
      );
    });

    test('is quoted from shortly before it, so one line still shows it', () {
      final quote = _introduction(
        'So thank you for making the time on such short notice '
        "and as some of you know I'm Dana from finance.",
      );
      expect(quote, startsWith('…'));
      expect(quote, endsWith("I'm Dana from finance."));
      expect(quote!.indexOf("I'm Dana"), lessThan(26));
    });
  });

  group('the order', () {
    test('is introduced, then most said, then introduced by another', () {
      final suggestions = _suggest(
        [
          _said("Hello, I'm Tomasz.", by: _other),
          _said('Tomasz, Tomasz, Tomasz.'),
          _said('Ines asked Ruben, and Ruben said no.'),
          _said("And I'm Zoe."),
        ],
        names: ['Ines', 'Ruben', 'Tomasz', 'Zoe'],
      );
      expect(_names(suggestions), ['Zoe', 'Ruben', 'Ines', 'Tomasz']);
      expect(
        suggestions.skip(1).map((s) => s.introduction),
        everyElement(null),
      );
    });

    test('is the order of the Index among names said as often', () {
      final suggestions = _suggest(
        [_said('Ruben, Ines and Dana.')],
        names: ['Dana', 'Ines', 'Ruben'],
      );
      expect(_names(suggestions), ['Dana', 'Ines', 'Ruben']);
    });

    test('counts whole words only', () {
      final suggestions = _suggest(
        [_said('Dana, Danadyne, Danadyne, Ines and Ines.')],
        names: ['Dana', 'Ines'],
      );
      expect(_names(suggestions), ['Ines', 'Dana']);
    });

    test('leaves a name in its place when nobody knows who gave it', () {
      final suggestions = _suggest(
        [_said("I'm Dana.", by: null), _said("I'm Tomasz.", by: _other)],
        names: ['Tomasz', 'Dana'],
      );
      expect(_names(suggestions), ['Dana', 'Tomasz']);
      expect(suggestions.first.introduction, isNull);
    });
  });

  test('at most four are offered', () {
    final suggestions = _suggest(
      [_said("I'm Zoe, with Ann, Ben, Cas and Dov.")],
      names: ['Ann', 'Ben', 'Cas', 'Dov', 'Zoe'],
    );
    expect(_names(suggestions), ['Zoe', 'Ann', 'Ben', 'Cas']);
  });

  group('a person with other names', () {
    final dana = personOf(
      'Dana Whitfield',
      // Its own name is one of them, as the Index stores it.
      aliases: ['Dana Whitfield', 'Dana', "Whitfield's"],
    );

    test('is introduced by any of them, and offered by their own', () {
      final suggestions = _suggest(
        [_said('Tomasz, Tomasz.', by: _other), _said("Hi, I'm Dana.")],
        people: [personOf('Tomasz'), dana],
      );
      expect(_names(suggestions), ['Dana Whitfield', 'Tomasz']);
      expect(suggestions.first.introduction, "Hi, I'm Dana.");
    });

    test('is somebody else when another voice gives one of them', () {
      final suggestions = _suggest(
        [_said("I'm Dana. Dana.", by: _other), _said('Tomasz.')],
        people: [dana, personOf('Tomasz')],
      );
      expect(_names(suggestions), ['Tomasz', 'Dana Whitfield']);
    });

    test('is counted by all of them, and once for each time', () {
      // Two of Dana, however many names each of them matches.
      final twice = _said('Dana Whitfield, or just Dana.');
      expect(
        _names(
          _suggest(
            [twice, _said('Ines, Ines, Ines.')],
            people: [dana, personOf('Ines')],
          ),
        ),
        ['Ines', 'Dana Whitfield'],
      );
      expect(
        _names(
          _suggest([twice, _said('Ines.')], people: [personOf('Ines'), dana]),
        ),
        ['Dana Whitfield', 'Ines'],
      );
    });

    test('is found where the Index kept one with its possessive', () {
      expect(_names(_suggest([_said('Ask Whitfield.')], people: [dana])), [
        'Dana Whitfield',
      ]);
      expect(
        _suggest(
          [_said("I'm Whitfield's brother.")],
          people: [dana],
        ).single.introduction,
        isNull,
      );
    });

    test('is not who somebody with a longer name is', () {
      final suggestions = _suggest(
        [_said("I'm Dana Ng.")],
        people: [dana, personOf('Dana Ng')],
      );
      expect(_names(suggestions), ['Dana Ng']);
    });
  });

  test('a name is found in writing that has no spaces', () {
    for (final (name, line) in [
      ('戴娜', '你好我是戴娜很高兴见到你'),
      ('Dana', '你好我是Dana很高兴见到你'),
      ('다나', '다나는 내일 와요.'),
    ]) {
      expect(_names(_suggest([_said(line)], names: [name])), [name]);
    }
  });

  group('left out is', () {
    test('a person nobody said by any of their names', () {
      final suggestions = _suggest(
        [_said('Tomasz, Danadyne is on the line.')],
        people: [
          personOf('Dana Whitfield', aliases: ['Dana']),
          personOf('Ines'),
          personOf('Tomasz'),
        ],
      );
      expect(_names(suggestions), ['Tomasz']);
    });

    test('a name another speaker here already has, however written', () {
      final suggestions = _suggest(
        [_said("I'm Dana.")],
        speakers: [_speaker(_voice), _speaker(_other, 'DANA')],
      );
      expect(suggestions, isEmpty);
    });

    test('a person another speaker here is named by, under any name', () {
      final suggestions = _suggest(
        [_said('Ask Dana Whitfield.')],
        people: [personOf('Dana Whitfield', aliases: ['Dana'])],
        speakers: [_speaker(_voice), _speaker(_other, 'Dana')],
      );
      expect(suggestions, isEmpty);
    });

    test('a person whose voice is another one here', () {
      List<NameSuggestion> boundTo(int speakerId) => _suggest(
        [_said('Ask Dana Whitfield.')],
        people: [personOf('Dana Whitfield', speakerId: speakerId)],
      );
      expect(boundTo(_other), isEmpty);
      // Somebody known from another recording may well be this one.
      expect(_names(boundTo(99)), ['Dana Whitfield']);
    });
  });

  test('a recording the Index has not read has none', () {
    expect(_suggest([_said("I'm Dana.")], names: const []), isEmpty);
  });

  group('the line to know a voice by', () {
    test('is the longest it said, and nobody else', () {
      final line = longestLineOf(_voice, [
        _said('Short.'),
        _said('Somewhat longer than that.'),
        _said('The longest of them all, by another voice.', by: _other),
        _said('Nobody knows who said this, long as it is.', by: null),
      ]);
      expect(line?.text, 'Somewhat longer than that.');
    });

    test('is none when it has no words', () {
      expect(longestLineOf(_voice, [_said('  ')]), isNull);
      expect(longestLineOf(_voice, const []), isNull);
    });
  });
}
