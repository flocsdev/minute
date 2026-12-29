import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/api_key_store.dart';
import 'package:minute/core/llm/online_failure.dart';
import 'package:minute/core/result.dart';

/// What a refusal means to whoever has to decide about trying again: the user
/// has to do something, waiting is enough, or it was about this text. The words
/// are tested with the providers.
void main() {
  FailureKind kindOf(int status, {bool own = false, Object? missingModel}) =>
      OnlineFailures(
        host: 'api.openai.com',
        whereToLook: '',
        unreadable: const AppFailure(FailureKind.engineFailed, ''),
        isOwnServer: own,
      ).refused(status, hasKey: true, missingModel: missingModel).kind;

  test('a key, an account and a model are for the user to put right', () {
    for (final status in [401, 402, 403]) {
      expect(kindOf(status), FailureKind.needsSetup, reason: '$status');
      expect(kindOf(status, own: true), FailureKind.needsSetup);
    }
    expect(kindOf(404, missingModel: 'gpt-0'), FailureKind.needsSetup);
  });

  test('a limit, too much to do, and an outage pass', () {
    for (final status in [429, 502, 503, 504, 529]) {
      expect(kindOf(status), FailureKind.serviceBusy, reason: '$status');
      expect(kindOf(status, own: true), FailureKind.serviceBusy);
    }
    expect(kindOf(500), FailureKind.serviceBusy);
  });

  test('anything else is about what was sent', () {
    for (final status in [400, 413, 422]) {
      expect(kindOf(status), FailureKind.engineFailed, reason: '$status');
    }
    // One computer, which may fail at the same text every time.
    expect(kindOf(500, own: true), FailureKind.engineFailed);
  });

  test('a key that cannot be read has to be entered again', () async {
    await expectLater(
      readApiKey(_BrokenKeyStore()),
      throwsA(
        isA<AppFailure>().having((f) => f.kind, 'kind', FailureKind.needsSetup),
      ),
    );
  });
}

class _BrokenKeyStore extends InMemoryApiKeyStore {
  @override
  Future<String?> read() async => throw StateError('locked');
}
