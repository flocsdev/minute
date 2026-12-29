/// The HTTP half of the OpenAI-compatible route: which server, with which key,
/// and what went wrong in words the user can act on.
///
/// Anthropic lists its models in the same shape, so checking its key goes
/// through here too. Its answers do not (`anthropic_provider.dart`).
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../../result.dart';
import '../api_key_store.dart';
import '../listed_model.dart';
import '../online_failure.dart';
import '../online_provider.dart';
import '../redacting_interceptor.dart';
import 'server_address.dart';

/// One server, reached over the Chat Completions API.
///
/// Every failure leaves here as one of [OnlineFailures].
class OpenAiCompatibleClient {
  OpenAiCompatibleClient({
    required this.address,
    required this._keyStore,
    this.modelsPath = 'models',
    this.nextPageParameter = 'after',
    this.headersFor = bearer,
    Dio? dio,
  }) : // Its own Dio, as Anthropic has its own: neither may see the other's
       // key, and the downloader may see none.
       _dio = (dio ?? Dio())
         ..options.connectTimeout = const Duration(seconds: 10)
         ..interceptors.add(_OwnNetworkOnly())
         ..interceptors.add(RedactingInterceptor());

  final ServerAddress address;
  final ApiKeyStore _keyStore;

  /// Where the models are listed, from [address].
  final String modelsPath;

  /// See [OnlineProvider.nextPageParameter].
  final String nextPageParameter;

  /// How a key is sent.
  final Map<String, String> Function(String key) headersFor;

  static Map<String, String> bearer(String key) => {
    'authorization': 'Bearer $key',
  };

  final Dio _dio;

  /// Nobody entered the address, so there is nothing to check about it.
  bool get _isListed => OnlineProvider.isListed(address);

  late final OnlineFailures _failures = OnlineFailures(
    host: address.host,
    whereToLook: _whereToLook(),
    isOwnServer: address.isThisPhone || address.isOnOwnNetwork,
    unreadable: AppFailure(
      FailureKind.engineFailed,
      '${address.host} answered with something Minute cannot read. '
      '${_isListed ? 'Try again.' : 'It has to speak the OpenAI chat '
                'completions API.'}',
    ),
  );

  /// The models the server offers, all pages of them, the newest first.
  ///
  /// A page that fails fails the list: a part of it would pass for all there is.
  Future<Result<List<ListedModel>>> models() async {
    try {
      final key = await readApiKey(_keyStore);
      final models = <String, ListedModel>{};
      final asked = <String>{};
      String? after;
      do {
        final body = await _open(
          'GET',
          modelsPath,
          query: {nextPageParameter: ?after},
          key: key,
          receiveTimeout: const Duration(seconds: 20),
        );
        final text = await _text(body);
        if (body.statusCode != 200) {
          return Err(
            _refused(body.statusCode, _said(text, key), hasKey: key != null),
          );
        }
        final decoded = _decode(text);
        final entries = decoded is Map ? decoded['data'] : decoded;
        if (entries is! List) {
          // What a server says at an address of its own that is not its API.
          // LM Studio does it with a 200.
          return Err(_notTheApi(_said(text, key)));
        }
        for (final entry in entries) {
          final model = ListedModel.parse(entry, isDated: _isListed);
          if (model != null) models.putIfAbsent(model.id, () => model);
        }
        after = switch (decoded) {
          {'has_more': true, 'last_id': final String last} => last,
          _ => null,
        };
        // One that was asked for already is a server that turns no pages.
      } while (after != null && asked.add(after));
      return Ok(models.values.toList().newestFirst);
    } on Object catch (error) {
      return Err(failureOf(error));
    }
  }

  /// Starts a streamed reply to [request], and gives each event's JSON.
  ///
  /// Ends at the server's `[DONE]`, which not every connection lives to see:
  /// one that closes before it fails here rather than passing for the end of an
  /// answer, unless [isFinished] says the reply had already ended.
  Stream<Map<String, Object?>> chat(
    Map<String, Object?> request, {
    required CancelToken cancelToken,
    required bool Function() isFinished,
  }) async* {
    try {
      final key = await readApiKey(_keyStore);
      final body = await _open(
        'POST',
        'chat/completions',
        key: key,
        data: request,
        cancelToken: cancelToken,
        // A model that is being loaded, or a long prompt read by a slow
        // computer, is minutes of nothing.
        receiveTimeout: const Duration(minutes: 5),
      );
      if (body.statusCode != 200) {
        final said = _said(await _text(body), key);
        throw _refused(
          body.statusCode,
          said,
          hasKey: key != null,
          model: request['model'],
          sentTools: request.containsKey('tools'),
        );
      }

      final notEvents = StringBuffer();
      await for (final line in const Utf8Decoder(
        allowMalformed: true,
      ).bind(body.stream.map(List<int>.from)).transform(const LineSplitter())) {
        if (!line.startsWith('data:')) {
          if (notEvents.length < _longestError) notEvents.writeln(line);
          continue;
        }
        final payload = line.substring(5).trim();
        if (payload.isEmpty) continue;
        if (payload == '[DONE]') return;

        final event = _decode(payload);
        if (event is! Map<String, Object?>) throw _failures.unreadable;
        if (event['error'] != null) {
          throw _failures.failedMidway(_said(payload, key));
        }
        yield event;
      }
      if (isFinished()) return;
      // An error where a stream was expected, with a status that says all is
      // well.
      if (_said('$notEvents', key) case final said?) throw _notTheApi(said);
      throw _failures.closedEarly;
    } on Object catch (error) {
      throw failureOf(error);
    }
  }

  Future<ResponseBody> _open(
    String method,
    String path, {
    required String? key,
    required Duration receiveTimeout,
    Map<String, String> query = const {},
    Object? data,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.requestUri<ResponseBody>(
      query.isEmpty
          ? address.endpoint(path)
          : address.endpoint(path).replace(queryParameters: query),
      data: data,
      cancelToken: cancelToken,
      options: Options(
        method: method,
        responseType: ResponseType.stream,
        receiveTimeout: receiveTimeout,
        // A redirect would take the question, and the key, to an address
        // nobody entered and [refusalFor] never saw.
        followRedirects: false,
        // Read here instead: the reason is in the body.
        validateStatus: (_) => true,
        headers: {
          'content-type': ?(data == null ? null : 'application/json'),
          if (key != null) ...headersFor(key),
        },
      ),
    );
    final body = response.data;
    if (body == null) throw _failures.unreadable;
    return body;
  }

  /// What [error] means for the person who asked.
  AppFailure failureOf(Object error) => _failures.of(error);

  String _whereToLook() {
    if (address.isThisPhone) {
      return "That address is this phone itself. Use your computer's address "
          'on the network, like 192.168.1.20.';
    }
    if (address.isOnOwnNetwork) {
      return 'Check that the server is running and lets other devices in, and '
          'that this phone is on the same network.';
    }
    if (_isListed) return "Check the phone's connection.";
    return "Check the address and the phone's connection.";
  }

  AppFailure _refused(
    int status,
    String? said, {
    required bool hasKey,
    Object? model,
    bool sentTools = false,
  }) {
    final words = said?.toLowerCase() ?? '';
    if (sentTools && status >= 400 && _refusesTools.hasMatch(words)) {
      return noToolCalls(said: said);
    }
    if (status >= 300 && status < 400) {
      return AppFailure(
        FailureKind.needsSetup,
        '${address.host} passes requests on to another address, and Minute '
        'does not follow. Enter the address it leads to.',
      );
    }
    final isModelMissing = model != null && words.contains('model');
    if (status == 404 && !isModelMissing) return _notTheApi(said);
    return _failures.refused(
      status == 400 && OnlineFailures.saysTooLong(words) ? 413 : status,
      hasKey: hasKey,
      missingModel: isModelMissing ? model : null,
      said: said,
    );
  }

  AppFailure _notTheApi(String? said) => AppFailure(
    FailureKind.networkUnavailable,
    OnlineFailures.quoting(
      '${address.host} answered, but its API is not at this address. Most end '
      'in /v1.',
      said,
    ),
  );

  /// The model cannot be used for this, whichever way that came out.
  static AppFailure noToolCalls({String? said}) => AppFailure(
    FailureKind.engineFailed,
    OnlineFailures.quoting(
      'This model did not use the tools that look things up in your '
      'recordings. Choose one that supports tool calling, in Settings, under '
      'Ask.',
      said,
    ),
  );

  /// `… does not support tools` (Ollama), `No endpoints found that support tool
  /// use` (OpenRouter), `tools param requires --jinja flag` (llama.cpp),
  /// `"auto" tool choice requires --enable-auto-tool-choice` (vLLM).
  static final RegExp _refusesTools = RegExp(
    r'\bsupport\w*\b[^.]*\b(tool|function)|'
    r'\b(tool|function)\w*\b[^.]*\b(support|requires?\b|not enabled)',
  );

  static const int _longestError = 64 * 1024;
  static const int _longestQuote = 200;

  Future<String> _text(ResponseBody body) async {
    final text = StringBuffer();
    await for (final part in const Utf8Decoder(
      allowMalformed: true,
    ).bind(body.stream.map(List<int>.from))) {
      text.write(part);
    }
    return '$text';
  }

  /// The server's own reason, on one line and no longer than a reader wants, or
  /// null when it gave none. It comes as `{"error": {"message": …}}`, as
  /// `{"error": …}`, or as `{"message": …}`. One that repeats the key it
  /// was given is not shown.
  static String? _said(String body, String? key) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      // A page of HTML from a router, more often than a reason.
      return null;
    }
    final said = switch (decoded) {
      {'error': {'message': final String said}} => said,
      {'error': final String said} => said,
      {'message': final String said} => said,
      _ => null,
    }?.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (said == null || said.isEmpty) return null;
    if (key != null && said.contains(key)) return null;
    return said.length <= _longestQuote
        ? said
        : '${said.substring(0, _longestQuote).trimRight()}…';
  }

  static Object? _decode(String text) => jsonDecode(text) as Object?;
}

/// Stops a request the address rule refuses, whoever made it.
class _OwnNetworkOnly extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final refusal = refusalFor(options.uri);
    if (refusal == null) return handler.next(options);
    handler.reject(DioException(requestOptions: options, error: refusal), true);
  }
}
