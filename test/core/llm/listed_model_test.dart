import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/listed_model.dart';

void main() {
  ListedModel model(String id, [DateTime? releasedAt]) =>
      ListedModel(id: id, releasedAt: releasedAt);

  group('an entry of a list', () {
    test('gives what the provider says and guesses nothing', () {
      final read = ListedModel.parse({
        'id': 'a-model',
        'name': 'a-model',
        'created': 0,
      }, isDated: true);
      expect(read?.id, 'a-model');
      expect(read?.name, isNull, reason: 'its id is no name');
      expect(read?.releasedAt, isNull);
      expect(read?.callsTools, isNull);
    });

    test('without an id is none', () {
      for (final entry in [
        null,
        'a-model',
        const {'name': 'A model'},
        const {'id': ''},
        const {'id': 7},
      ]) {
        expect(ListedModel.parse(entry, isDated: true), isNull);
      }
    });

    test('keeps the day it was released on, wherever the phone is', () {
      final read = ListedModel.parse({
        'id': 'a-model',
        'created_at': '2026-09-21T00:00:00Z',
      }, isDated: true);
      expect(read?.releasedAt?.isUtc, isTrue);
      expect(read?.releasedAt?.day, 21);
    });
  });

  group('a list', () {
    final spring = DateTime.utc(2026, 3);
    final autumn = DateTime.utc(2026, 9);

    test('is newest first, and otherwise as it was sent', () {
      expect(
        [
          for (final m in [
            model('undated-1'),
            model('spring-1', spring),
            model('autumn', autumn),
            model('undated-2'),
            model('spring-2', spring),
          ].newestFirst)
            m.id,
        ],
        ['autumn', 'spring-1', 'spring-2', 'undated-1', 'undated-2'],
      );
    });

    test('counts what came out after a model, where that is known', () {
      final models = [
        model('autumn', autumn),
        model('spring-1', spring),
        model('spring-2', spring),
        model('undated'),
      ];
      expect(models.newerThan('spring-1'), 1);
      expect(models.newerThan('autumn'), 0);
      expect(models.newerThan('undated'), 0);
      expect(models.newerThan('gone'), 0);
    });
  });

  test('a maker is counted alone, and a name for the latest has none', () {
    final models = [
      for (final (day, id) in [
        'acme/large-4',
        '~acme/large-latest',
        'other/huge',
        'acme-labs/tiny',
        'acme/large-3',
        'acme/large-2',
        'no-maker',
      ].indexed)
        model(id, DateTime.utc(2026, 9, 20 - day)),
    ];
    expect(models.newerThan('acme/large-2', maker: 'acme'), 2);
    expect(models.newerThan('acme/large-4', maker: 'acme'), 0);
    expect(models.newerThan('acme/large-2'), 5);
    expect(
      [for (final model in models) model.maker],
      ['acme', null, 'other', 'acme-labs', 'acme', 'acme', null],
    );
  });

  test('the app names no model of any provider', () {
    // What a provider offers changes without an update of the app, so an id in
    // the code is one that goes out of date. Comments may give examples.
    final id = RegExp(
      r'''\b(claude|gpt|chatgpt|gemini|grok|mistral|deepseek)-[\w.]+|['"/]o\d(-\w+)?['"]''',
      caseSensitive: false,
    );
    final named = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final (index, line) in file.readAsLinesSync().indexed)
            if (!line.trimLeft().startsWith('//') && id.hasMatch(line))
              '${file.path}:${index + 1}: ${line.trim()}',
    ];
    expect(named, isEmpty);
  });
}
