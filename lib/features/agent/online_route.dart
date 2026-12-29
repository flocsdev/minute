/// Where a question goes when it leaves this phone, and what is still missing
/// before it can.
library;

import '../../core/llm/online_provider.dart';
import '../../core/llm/openai_compatible/server_address.dart';
import '../../core/result.dart';
import 'agent_loop.dart';

/// A provider as it is set up: `onlineSetupProvider` whether or not Ask uses it,
/// `onlineRouteProvider` only while it does.
class OnlineRoute {
  const OnlineRoute({
    required this.provider,
    required this.address,
    required this.hasKey,
    required this.model,
  });

  final OnlineProvider provider;

  /// Null while the user's own server has none, and a failure when the one that
  /// is stored may not be used.
  final Result<ServerAddress>? address;

  final bool hasKey;

  /// The model that answers, by its id, or null while none is chosen. Nothing
  /// stands in for it: Minute knows no model of any provider.
  final String? model;

  OnlineEndpoint? get endpoint => switch (address?.valueOrNull) {
    final address? => (provider: provider, address: address),
    null => null,
  };

  /// Who gets the questions, as short as it can be said: `OpenAI`,
  /// `192.168.1.20:1234`.
  String get recipient => provider == OnlineProvider.ownServer
      ? endpoint?.address.host ?? 'your own server'
      : provider.label;

  /// The same with the address: `OpenAI (api.openai.com)`.
  String get recipientAndHost => switch ((provider, endpoint?.address.host)) {
    (OnlineProvider.ownServer, _) || (_, null) => recipient,
    (_, final host?) => '$recipient ($host)',
  };

  /// Whether the provider can be reached with what is stored.
  bool get canConnect => endpoint != null && (hasKey || !provider.needsKey);

  /// The first thing that is missing before anything can be sent, in a
  /// sentence, or null when nothing is.
  String? get missing => switch (address) {
    null => 'No server is set.',
    Err() => 'The address that is stored may not be used.',
    Ok() when !canConnect => 'No API key is stored for ${provider.label}.',
    Ok() when model == null => 'No model is chosen for $recipient.',
    Ok() => null,
  };

  /// What else there is to know about where a text goes, in sentences.
  List<String> get caveats => switch (provider) {
    OnlineProvider.anthropic || OnlineProvider.openAi => const [],
    OnlineProvider.openRouter => const [
      'OpenRouter passes them on to a company that runs the model you chose.',
    ],
    OnlineProvider.ownServer => [
      'Minute cannot know who runs that server or what it keeps.',
      if (endpoint?.address.isEncrypted == false)
        'Minute does not encrypt that connection, so others on the network '
            'could read along unless a VPN such as Tailscale does.',
    ],
  };

  /// Where to send a question, or the first thing that is missing before one
  /// can be.
  Result<OnlineEndpoint> get ready => switch (address) {
    null => Err(
      AppFailure(
        FailureKind.networkUnavailable,
        '$missing Add its address in Settings, under Ask.',
      ),
    ),
    Err(:final failure) => Err(failure),
    Ok() when !canConnect => Err(
      AppFailure(
        FailureKind.networkUnavailable,
        '$missing Add one in Settings, under Ask.',
      ),
    ),
    Ok() when model == null => Err(
      AppFailure(
        FailureKind.modelMissing,
        '$missing Choose one in Settings, under Ask.',
      ),
    ),
    Ok(:final value) => Ok((provider: provider, address: value)),
  };

  bool get isComplete => ready.isOk;

  /// Who writes the answers, as their tag names it.
  String get writer => provider == OnlineProvider.anthropic
      ? anthropicWriter
      : serverWriter(model: model ?? 'A MODEL', host: recipient);
}

/// Which provider wrote an answer that was not written on this phone, from the
/// tag it was kept with ([OnlineRoute.writer]).
OnlineProvider onlineWriterOf(String provenance) {
  for (final provider in OnlineProvider.values) {
    // The host of a server is in lower case, so none can pass for one of these.
    if (provenance.endsWith(' ON ${provider.label}')) return provider;
  }
  return provenance.contains('BY $anthropicWriter')
      ? OnlineProvider.anthropic
      : OnlineProvider.ownServer;
}
