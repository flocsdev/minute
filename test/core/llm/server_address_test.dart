import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/llm/anthropic/anthropic_provider.dart';
import 'package:minute/core/llm/openai_compatible/server_address.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:minute/core/result.dart';

/// Which servers may be asked, and what is made of what somebody typed.
///
/// The rule is the only thing between a transcript and an unencrypted
/// connection to the internet: what the Android manifest and iOS say about
/// cleartext does not reach Dart's sockets.
void main() {
  bool allowed(String url) => refusalFor(Uri.parse(url)) == null;

  group('https goes anywhere', () {
    for (final url in [
      'https://api.openai.com/v1',
      'https://8.8.8.8/v1',
      'https://192.168.1.20/v1',
      'https://[2606:4700::1111]/v1',
    ]) {
      test(url, () => expect(allowed(url), isTrue));
    }
  });

  group('http goes to the user\'s own network', () {
    for (final host in [
      'localhost',
      '127.0.0.1',
      '127.8.9.1',
      '[::1]',
      '10.0.0.1',
      '10.255.255.255',
      '172.16.0.1',
      '172.31.255.255',
      '192.168.0.1',
      '192.168.255.255',
      '169.254.1.1',
      // Both ends of what Tailscale gives out.
      '100.64.0.0',
      '100.127.255.255',
      '[fc00::1]',
      '[fd12:3456:789a::1]',
      '[fe80::1]',
      '[fe80::1%25wlan0]',
      '[febf::1]',
      '[::ffff:192.168.1.20]',
      '[::ffff:100.64.0.1]',
      'studio.local',
      'studio.local.',
      'STUDIO.LOCAL',
      'studio',
      'gaming-pc',
    ]) {
      test(host, () => expect(allowed('http://$host:1234/v1'), isTrue));
    }
  });

  group('http goes nowhere else', () {
    for (final host in [
      'api.openai.com',
      '8.8.8.8',
      // The edges of each range, from outside.
      '9.255.255.255',
      '11.0.0.0',
      '172.15.255.255',
      '172.32.0.0',
      '192.167.255.255',
      '192.169.0.0',
      '169.253.255.255',
      '100.63.255.255',
      '100.128.0.0',
      '0.0.0.0',
      '[2606:4700::1111]',
      '[fbff::1]',
      '[fe00::1]',
      '[fec0::1]',
      '[::ffff:8.8.8.8]',
      // Names made to look like something on the network.
      '192.168.1.20.example.com',
      'studio.local.example.com',
    ]) {
      test(host, () => expect(allowed('http://$host:1234/v1'), isFalse));
    }

    test('8.8.8.8 written as one number, which has no dots in it', () {
      expect(allowed('http://134744072/v1'), isFalse);
      expect(allowed('http://0x8080808/v1'), isFalse);
      expect(allowed('http://010.8.8.8/v1'), isFalse);
    });

    test('a public host behind a private one in the user name', () {
      expect(allowed('http://192.168.1.20@example.com/v1'), isFalse);
    });

    test('and the refusal says why, and what to do', () {
      final refusal = refusalFor(Uri.parse('http://api.example.com/v1'));
      expect(refusal?.message, contains('api.example.com'));
      expect(refusal?.message, contains('unencrypted'));
      expect(refusal?.message, contains('https'));
    });
  });

  test('no other scheme goes anywhere', () {
    for (final url in [
      'ftp://192.168.1.20/v1',
      'file:///etc/hosts',
      'ws://studio/',
    ]) {
      expect(allowed(url), isFalse, reason: url);
    }
  });

  group('what was typed', () {
    String? read(String typed) =>
        ServerAddress.parse(typed).valueOrNull?.toString();

    test('is tidied', () {
      const address = 'http://192.168.1.20:1234/v1';
      for (final typed in [
        address,
        '  $address\n',
        '$address/',
        '$address///',
        '$address/chat/completions',
        '$address/chat/completions/',
        'HTTP://192.168.1.20:1234/v1',
      ]) {
        expect(read(typed), address, reason: typed);
      }
      expect(read('https://API.openai.com/v1'), 'https://api.openai.com/v1');
      expect(read('http://studio:11434/'), 'http://studio:11434');
    });

    test('is refused with a sentence', () {
      for (final (typed, says) in [
        ('', 'http://'),
        ('192.168.1.20:1234', 'http://'),
        ('studio.local/v1', 'http://'),
        ('http://', 'no server name'),
        ('http:///v1', 'no server name'),
        ('http://my studio/v1', 'http'),
        ('http://api.example.com/v1', 'unencrypted'),
        ('https://me:secret@example.com/v1', 'user name'),
        ('https://example.com/v1?key=secret', 'a ?'),
        ('https://example.com/v1#here', 'a #'),
      ]) {
        final failure = ServerAddress.parse(typed).failureOrNull;
        expect(failure, isNotNull, reason: typed);
        expect(failure?.message, contains(says), reason: typed);
        expect(failure?.message, isNot(contains('secret')), reason: typed);
      }
    });

    test('says whose server it is, and where its endpoints are', () {
      final address = switch (ServerAddress.parse(
        'http://192.168.1.20:1234/v1',
      )) {
        Ok(:final value) => value,
        Err(:final failure) => throw failure,
      };
      expect(address.host, '192.168.1.20:1234');
      expect(address.origin, 'http://192.168.1.20:1234');
      expect(
        address.endpoint('chat/completions').toString(),
        'http://192.168.1.20:1234/v1/chat/completions',
      );
      expect(address.isOnOwnNetwork, isTrue);
      expect(address.isThisPhone, isFalse);
      expect(
        ServerAddress.parse(
          'http://localhost:1234/v1',
        ).valueOrNull?.isThisPhone,
        isTrue,
      );
    });
  });

  // Their addresses are constants. Anthropic's is asked over Dart's sockets,
  // which the manifest does not guard.
  group('everything that is not that server is https', () {
    test('the models', () {
      for (final spec in modelCatalog) {
        for (final asset in spec.assets) {
          expect(asset.url, startsWith('https://'), reason: spec.id);
        }
      }
    });

    test('Anthropic', () => expect(anthropicBaseUrl, startsWith('https://')));
  });
}
