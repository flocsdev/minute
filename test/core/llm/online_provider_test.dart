import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/anthropic/anthropic_provider.dart';
import 'package:minute/core/llm/online_provider.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/agent/online_route.dart';

void main() {
  group('the providers', () {
    test('keep the names they are stored under', () {
      expect(
        [for (final provider in OnlineProvider.values) provider.stored],
        ['anthropic', 'openai', 'openrouter', 'server'],
      );
      for (final provider in OnlineProvider.values) {
        expect(OnlineProvider.parse(provider.stored), provider);
        expect(OnlineProvider.parse(' ${provider.stored} '), provider);
      }
      expect(OnlineProvider.parse(null), isNull);
      expect(OnlineProvider.parse('mistral'), isNull);
    });

    test('are at one address each, over https, whatever was entered', () {
      const entered = 'http://192.168.1.20:1234/v1';
      for (final (provider, host) in [
        (OnlineProvider.anthropic, 'api.anthropic.com'),
        (OnlineProvider.openAi, 'api.openai.com'),
        (OnlineProvider.openRouter, 'openrouter.ai'),
      ]) {
        final address = provider.addressFrom(entered)?.valueOrNull;
        expect(address?.host, host);
        expect(provider.baseUrl, startsWith('https://'));
        expect(provider.needsKey, isTrue);
      }
      expect(OnlineProvider.anthropic.baseUrl, '$anthropicBaseUrl/v1');
    });

    test('my own server is where the user says, by the same rule', () {
      const own = OnlineProvider.ownServer;
      expect(own.needsKey, isFalse);
      expect(own.addressFrom(null), isNull);
      expect(
        own.addressFrom('http://192.168.1.20:1234/v1')?.valueOrNull?.host,
        '192.168.1.20:1234',
      );
      expect(own.addressFrom('http://api.example.com/v1'), isA<Err<Object?>>());
    });
  });

  group('an answer', () {
    OnlineRoute route(OnlineProvider provider, {String? model}) => OnlineRoute(
      provider: provider,
      address: provider.addressFrom('https://models.example.com/v1'),
      hasKey: true,
      model: model,
    );

    test('is known by its tag for the provider that wrote it', () {
      for (final provider in OnlineProvider.values) {
        final writer = route(provider, model: 'some-model').writer;
        expect(onlineWriterOf('WRITTEN BY $writer'), provider, reason: writer);
      }
    });

    test('has no model until one is chosen, from any of them', () {
      for (final provider in OnlineProvider.values) {
        expect(route(provider).model, isNull);
        expect(
          route(provider).ready.failureOrNull?.message,
          contains('No model is chosen'),
        );
        expect(route(provider, model: 'some-model').isComplete, isTrue);
      }
    });
  });
}
