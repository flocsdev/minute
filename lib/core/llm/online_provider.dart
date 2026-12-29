/// The providers Ask can go online with.
///
/// The one list of them. Everything that names a provider, stores one or finds
/// out where it is reached reads it from here.
library;

import '../result.dart';
import 'openai_compatible/server_address.dart';

enum OnlineProvider {
  anthropic(
    stored: 'anthropic',
    label: 'Anthropic',
    about: 'Claude, with your own API key',
    baseUrl: 'https://api.anthropic.com/v1',
    keyHint: 'sk-ant-…',
    nextPageParameter: 'after_id',
  ),
  openAi(
    stored: 'openai',
    label: 'OpenAI',
    about: 'The GPT models, with your own API key',
    baseUrl: 'https://api.openai.com/v1',
    keyHint: 'sk-…',
  ),
  openRouter(
    stored: 'openrouter',
    label: 'OpenRouter',
    about: 'Models from many companies, with one API key',
    baseUrl: 'https://openrouter.ai/api/v1',
    keyHint: 'sk-or-…',
    // Its `models` answers anybody, so a key that is wrong would pass the check.
    // This one lists what the key can use, and refuses without one.
    modelsPath: 'models/user',
  ),

  /// The only one whose address the user enters, and that may need no key.
  ownServer(
    stored: 'server',
    label: 'My own server',
    about:
        'LM Studio, Ollama or llama.cpp on your computer, or another service '
        'that speaks the OpenAI API',
    keyHint: 'The key this server gave you',
  );

  const OnlineProvider({
    required this.stored,
    required this.label,
    required this.about,
    required this.keyHint,
    this.baseUrl,
    this.modelsPath = 'models',
    this.nextPageParameter = 'after',
  });

  /// What is written to the settings. Never change one.
  final String stored;

  final String label;

  /// One line under [label], where a provider is chosen.
  final String about;

  /// What a key from here looks like.
  final String keyHint;

  /// Where its API starts, or null when the user says.
  final String? baseUrl;

  /// Where it lists the models a key can use, from there.
  final String modelsPath;

  /// What the last id of one page of that list is sent as, to get the next.
  final String nextPageParameter;

  /// Whether nothing can be asked without a key.
  bool get needsKey => baseUrl != null;

  /// The address to use, given the one the user [entered]. Null while none is.
  Result<ServerAddress>? addressFrom(String? entered) =>
      switch (baseUrl ?? entered) {
        final address? => ServerAddress.parse(address),
        null => null,
      };

  /// Whether [address] is that of a provider in the list, whoever entered it.
  static bool isListed(ServerAddress address) => values.any(
    (provider) =>
        provider.addressFrom(null)?.valueOrNull?.origin == address.origin,
  );

  /// Null for a name that is not one of these.
  static OnlineProvider? parse(String? raw) {
    final name = raw?.trim();
    for (final provider in values) {
      if (provider.stored == name) return provider;
    }
    return null;
  }
}

/// A provider at an address: what a key belongs to and a request is sent to.
typedef OnlineEndpoint = ({OnlineProvider provider, ServerAddress address});
