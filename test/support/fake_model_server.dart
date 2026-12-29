import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/llm/api_key_store.dart';

/// Where the keys of the providers in the list are for.
const String anthropicOrigin = 'https://api.anthropic.com';
const String openAiOrigin = 'https://api.openai.com';
const String openRouterOrigin = 'https://openrouter.ai';

/// A model server that is not there: what the screens and the routing see of
/// one, without a socket.
class FakeModelServer implements HttpClientAdapter {
  FakeModelServer({this.models = const [], this.isDown = false});

  List<String> models;

  /// The entries it lists instead, with whatever a provider says of a model.
  List<Map<String, Object?>>? listing;
  bool isDown;

  /// The key it wants, if any.
  String? wantedKey;

  /// What it answers every question with instead, if anything.
  ({int status, String said})? refusal;

  /// While set, nothing is answered until it completes.
  Completer<void>? hold;

  final List<RequestOptions> requests = [];

  /// The keys on the phone, by the server they are for. Anthropic's is among
  /// them, though the app keeps that one under a name of its own.
  final Map<String, InMemoryApiKeyStore> keys = {};

  InMemoryApiKeyStore keyFor(String origin) =>
      keys.putIfAbsent(origin, InMemoryApiKeyStore.new);

  /// Everything the app reads of a server, from here.
  List<Override> get overrides => [
    apiKeyStoreProvider.overrideWith(
      (ref, endpoint) => keyFor(endpoint.address.origin),
    ),
    onlineClientProvider.overrideWith(
      (ref, endpoint) => onlineClient(
        endpoint,
        keyStore: ref.watch(apiKeyStoreProvider(endpoint)),
        dio: Dio()..httpClientAdapter = this,
      ),
    ),
  ];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    await hold?.future;
    if (isDown) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'refused',
      );
    }
    if (wantedKey != null &&
        options.headers['authorization'] != 'Bearer $wantedKey' &&
        options.headers['x-api-key'] != wantedKey) {
      return ResponseBody.fromString('{"error":{"message":"No key"}}', 401);
    }
    if (options.method == 'GET') {
      return ResponseBody.fromString(
        jsonEncode({
          'data':
              listing ??
              [
                for (final id in models) {'id': id},
              ],
        }),
        200,
      );
    }
    if (refusal case (:final status, :final said)?) {
      return ResponseBody.fromString(
        jsonEncode({
          'error': {'message': said},
        }),
        status,
      );
    }
    return ResponseBody.fromString(
      'data: {"choices":[{"delta":{"content":"On Thursday."},'
      '"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}
