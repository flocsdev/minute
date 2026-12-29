/// The address of a server the user entered, and which addresses may be used.
///
/// The one place that decides both. Settings parses what was typed with it, and
/// every request passes [refusalFor] again on its way out
/// (`openai_compatible_client.dart`).
library;

import 'dart:io' show InternetAddress, InternetAddressType;

import '../../result.dart';

/// Where an OpenAI-compatible API starts: `http://192.168.1.20:1234/v1`.
class ServerAddress {
  const ServerAddress._(this._uri);

  /// Reads what somebody typed or pasted: spaces around it, a slash at the end
  /// and the full path of the chat endpoint are all forgiven.
  static Result<ServerAddress> parse(String typed) {
    final text = typed.trim();
    final uri = Uri.tryParse(text);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return const Err(
        AppFailure(
          FailureKind.networkUnavailable,
          'Start the address with http:// or https://, like '
          'http://192.168.1.20:1234/v1.',
        ),
      );
    }
    // Anything here would be kept with the address, in the settings and in
    // every backup, and a password or a key is what people put here.
    if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      return const Err(
        AppFailure(
          FailureKind.networkUnavailable,
          'Leave out the user name, and everything from a ? or a # on. A key '
          'has a row of its own.',
        ),
      );
    }
    if (refusalFor(uri) case final refusal?) return Err(refusal);

    final path = uri.path
        .replaceFirst(RegExp(r'/+$'), '')
        .replaceFirst(RegExp(r'/chat/completions$'), '')
        .replaceFirst(RegExp(r'/+$'), '');
    return Ok(ServerAddress._(uri.replace(path: path)));
  }

  final Uri _uri;

  /// `192.168.1.20:1234`: what the user is told is being asked.
  String get host => _uri.authority;

  /// The scheme and the host: whose server it is, whatever the path.
  String get origin => _uri.origin;

  /// False for plain `http`, which others on the same network can read.
  bool get isEncrypted => _uri.isScheme('https');

  /// True for a computer on the user's own network, or this phone.
  bool get isOnOwnNetwork => _isOwnNetwork(_uri.host);

  /// True when the address is this phone itself, which `localhost` copied from
  /// the screen of a computer is.
  bool get isThisPhone =>
      _uri.host == 'localhost' || (_ipOf(_uri.host)?.isLoopback ?? false);

  /// [path] of the API: `chat/completions`.
  Uri endpoint(String path) => _uri.replace(path: '${_uri.path}/$path');

  /// As it is stored, and as it is shown for editing.
  @override
  String toString() => _uri.toString();

  @override
  bool operator ==(Object other) =>
      other is ServerAddress && other._uri == _uri;

  @override
  int get hashCode => _uri.hashCode;
}

/// Why nothing may be sent to [uri], or null when it may.
///
/// `https` goes anywhere. Plain `http` can be read by everyone between here and
/// there, and what is sent is transcripts, so it goes no further than the
/// user's own network: this phone, a private or link-local address, one in the
/// range Tailscale gives out (100.64.0.0/10), a `.local` name, or a name without
/// a dot.
///
/// Nothing else decides this. The manifest's `usesCleartextTraffic` and iOS's
/// App Transport Security hold for native code, and Dart's sockets read neither
/// (`docs/eng/03-ml-stack.md` §2.5).
AppFailure? refusalFor(Uri uri) {
  if (!_host.hasMatch(uri.host)) {
    return const AppFailure(
      FailureKind.networkUnavailable,
      'There is no server name in that address. It looks like '
      'http://192.168.1.20:1234/v1.',
    );
  }
  if (uri.isScheme('https')) return null;
  if (uri.isScheme('http') && _isOwnNetwork(uri.host)) return null;
  return AppFailure(
    FailureKind.networkUnavailable,
    '${uri.host} is not on your own network, and http would send your '
    'transcripts there unencrypted. Use an https address.',
  );
}

/// A name or an IPv4 address, or an IPv6 one, which may name the network
/// interface it is reached through.
final RegExp _host = RegExp(
  r'^(?:[a-z0-9._-]+|[0-9a-f.]*:[0-9a-f:.]*(?:%[a-z0-9%._-]+)?)$',
);

/// A name or an address that only means something on the network the phone is
/// on.
bool _isOwnNetwork(String host) {
  final ip = _ipOf(host);
  if (ip != null) return _isPrivate(ip);

  final name = host.endsWith('.') ? host.substring(0, host.length - 1) : host;
  if (name.endsWith('.local')) return true;
  // A number without dots is an address too: 134744072 is 8.8.8.8, and so is
  // 0x8080808. A colon is an IPv6 address that would not parse.
  return !name.contains(RegExp('[.:]')) &&
      name.contains(RegExp('[a-z]')) &&
      !RegExp(r'^0x[0-9a-f]*$').hasMatch(name);
}

/// The address [host] is, or null when it is a name. The network interface at
/// the end of a link-local one (`%wlan0`) is not part of it.
InternetAddress? _ipOf(String host) =>
    InternetAddress.tryParse(host.split('%').first);

bool _isPrivate(InternetAddress ip) {
  if (ip.isLoopback) return true;
  final bytes = ip.rawAddress;
  if (ip.type == InternetAddressType.IPv4) return _isPrivateV4(bytes);

  // ::ffff:8.8.8.8 is an IPv4 address in the clothes of the other.
  final isMapped =
      bytes.take(10).every((b) => b == 0) &&
      bytes[10] == 0xff &&
      bytes[11] == 0xff;
  if (isMapped) return _isPrivateV4(bytes.sublist(12));

  final isUniqueLocal = (bytes[0] & 0xfe) == 0xfc;
  final isLinkLocal = bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80;
  return isUniqueLocal || isLinkLocal;
}

bool _isPrivateV4(List<int> bytes) => switch (bytes) {
  [10 || 127, ...] => true,
  [172, >= 16 && <= 31, ...] => true,
  [192, 168, ...] => true,
  [169, 254, ...] => true,
  // 100.64.0.0/10. Set aside for the inside of a provider's network, and what
  // Tailscale numbers its devices with: a computer at home, reached from
  // anywhere, over a connection Tailscale encrypts.
  [100, >= 64 && <= 127, ...] => true,
  _ => false,
};
