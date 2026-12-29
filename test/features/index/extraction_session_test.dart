/// Constrained extraction, and what happens on an engine that cannot do it.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/index/extraction_prompt.dart';
import 'package:minute/features/index/extraction_session.dart';

import '../../support/llm_fakes.dart';

void main() {
  late FakeLlmEngineHost host;
  late ExtractionSession session;

  setUp(() {
    host = FakeLlmEngineHost();
    session = ExtractionSession();
  });

  tearDown(() => session.dispose());

  test('one constrained session serves every chunk', () async {
    host.sessionReplies = [
      ScriptedReply.whole('[]'),
      ScriptedReply.whole('[]'),
    ];

    await session.complete(host, 'one');
    await session.complete(host, 'two');

    final only = host.sessions.single;
    expect(only.jsonSchema, entitySchema);
    expect(only.system, entityJsonInstructions);
    expect(only.inputs, ['one', 'two']);
  });

  test('an engine without constrained decoding gets the line format', () async {
    host
      ..supportsSchema = false
      ..sessionReplies = [ScriptedReply.whole('person\tMaya\tA fact.')];

    expect(await session.complete(host, 'one'), 'person\tMaya\tA fact.');

    final only = host.sessions.single;
    expect(only.jsonSchema, isNull);
    expect(only.system, entityLineInstructions);
  });

  test(
    'a refusal mid-turn reads the same chunk again without a schema',
    () async {
      host.sessionReplies = [
        ScriptedReply.whole('person\tMaya\tA fact.'),
        ScriptedReply.whole('person\tDevrim\tA fact.'),
      ];
      host.failsSchemaMidTurn = true;

      expect(await session.complete(host, 'one'), 'person\tMaya\tA fact.');
      expect(await session.complete(host, 'two'), 'person\tDevrim\tA fact.');

      // The refused session is closed, and the run stays unconstrained rather
      // than asking for the schema again on every chunk.
      final [refused, plain] = host.sessions;
      expect(refused.disposed, isTrue);
      expect(plain.jsonSchema, isNull);
      expect(plain.inputs, ['one', 'two']);
    },
  );

  test('a model loaded again is asked in a session of its own', () async {
    await session.complete(host, 'one');
    final reloaded = FakeLlmEngineHost();
    await session.complete(reloaded, 'two');

    expect(host.sessions.single.disposed, isTrue);
    expect(reloaded.sessions.single.inputs, ['two']);
  });

  test('any other failure is the caller\'s', () async {
    host.generateError = StateError('decode failed');
    await expectLater(session.complete(host, 'one'), throwsStateError);
  });

  test('dispose closes the session', () async {
    await session.complete(host, 'one');
    await session.dispose();
    expect(host.sessions.single.disposed, isTrue);
  });
}
