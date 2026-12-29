/// What went wrong online, in words the user can act on.
///
/// One wording for every provider. The Anthropic API and the OpenAI-compatible
/// ones are asked in different ways and fail in the same ones.
library;

import 'package:dio/dio.dart';

import '../result.dart';
import 'api_key_store.dart';
import 'llm_input_too_long.dart';

/// The failures of one provider.
///
/// Every one is an [AppFailure] without a cause: a `DioException` holds the whole
/// request, which is a question, pieces of transcripts and a key.
class OnlineFailures {
  const OnlineFailures({
    required this.host,
    required this.whereToLook,
    required this.unreadable,
    this.isOwnServer = false,
  });

  final String host;

  /// What to check when nothing answers.
  final String whereToLook;

  /// Something came back that is not what this API sends.
  final AppFailure unreadable;

  /// On the user's own network, so its log and its certificate are theirs.
  final bool isOwnServer;

  /// What [error] means, thrown while asking or while reading the answer.
  AppFailure of(Object error) => switch (error) {
    AppFailure() => error,
    DioException(error: final AppFailure refusal) => refusal,
    DioException(type: DioExceptionType.cancel) => const AppFailure(
      FailureKind.cancelled,
      'Stopped.',
    ),
    DioException(type: DioExceptionType.receiveTimeout) => AppFailure(
      FailureKind.networkUnavailable,
      '$host took the request and then said nothing for too long. '
      '${isOwnServer ? 'The model may still be loading. ' : ''}'
      'Try again in a moment.',
    ),
    DioException(type: DioExceptionType.badCertificate) => _badCertificate,
    DioException(error: final Object cause)
        when '$cause'.contains('HandshakeException') ||
            '$cause'.contains('CERTIFICATE_VERIFY_FAILED') =>
      _badCertificate,
    FormatException() || TypeError() => unreadable,
    _ => AppFailure(
      FailureKind.networkUnavailable,
      '$host did not answer. $whereToLook',
    ),
  };

  /// A request that was answered with [status] instead of a reply.
  ///
  /// [missingModel] is the model, when it is what could not be found. [said] is
  /// the provider's own reason, where it may be shown.
  AppFailure refused(
    int status, {
    required bool hasKey,
    Object? missingModel,
    String? said,
  }) {
    final message = quoting(switch (status) {
      401 || 403 when !hasKey =>
        '$host asks for an API key. Add one in Settings, under Ask.',
      401 || 403 =>
        '$host did not accept the API key. Replace it in Settings, under Ask.',
      402 =>
        'The account at $host has no credit left, or has reached its spending '
            'limit. Check its billing there, then try again.',
      404 when missingModel != null =>
        '$host has no model called $missingModel. Choose another in Settings, '
            'under Ask.',
      413 =>
        'The question, with what was looked up for it, is too long for $host. '
            'Ask it in a new thread, or about fewer recordings.',
      429 =>
        '$host is taking no more requests for now. It has too many, or the '
            'account has reached its limit. Wait a minute and try again. If '
            'that does not help, check the account.',
      529 => '$host is overloaded. Try again in a few minutes.',
      >= 500 when isOwnServer =>
        '$host failed ($status). Try again, or look at its log.',
      >= 500 => '$host failed ($status). Try again in a few minutes.',
      _ =>
        '$host refused the request ($status). Try again, or choose another '
            'model in Settings, under Ask.',
    }, said);
    if (status == 413) return LlmInputTooLong(message);
    return AppFailure(switch (status) {
      401 || 402 || 403 => FailureKind.needsSetup,
      404 when missingModel != null => FailureKind.needsSetup,
      429 => FailureKind.serviceBusy,
      // One computer that fails at a text may fail at it every time. Behind a
      // listed provider there are many, and this says that they are in trouble.
      500 when isOwnServer => FailureKind.engineFailed,
      >= 500 => FailureKind.serviceBusy,
      _ => FailureKind.engineFailed,
    }, message);
  }

  /// Whether a provider's own words for a refused request say that the text was
  /// longer than its model reads. Most send that as a 400, like a request that is
  /// malformed. A caller that knows it passes 413 to [refused].
  static bool saysTooLong(String words) => _tooLong.hasMatch(words);

  /// `prompt is too long` (Anthropic), `maximum context length` (OpenAI,
  /// OpenRouter, vLLM), `exceeds the context window` (OpenAI), `exceeds the
  /// available context size` (llama.cpp), `greater than the context length`
  /// (LM Studio).
  static final RegExp _tooLong = RegExp(
    r'\b(prompt|input) is too long\b|\bcontext[ _](length|window|size|limit)',
    caseSensitive: false,
  );

  /// An error where the rest of an answer was expected.
  AppFailure failedMidway([String? said]) => AppFailure(
    FailureKind.engineFailed,
    quoting('$host failed while it was answering. Try again.', said),
  );

  /// The end of the connection where the rest of an answer was expected. It must
  /// not pass for the end of the answer.
  AppFailure get closedEarly => AppFailure(
    FailureKind.networkUnavailable,
    '$host closed the connection before the answer was finished. Try again.',
  );

  AppFailure get _badCertificate => AppFailure(
    FailureKind.networkUnavailable,
    'This phone does not trust the certificate of $host. '
    '${isOwnServer ? 'On your own network, http works.' : "Check the phone's "
              'date and time, or try another network.'}',
  );

  static String quoting(String sentence, String? said) =>
      said == null ? sentence : '$sentence It said: “$said”';
}

/// The key in [store], or null when there is none. Read for each request and
/// never kept.
Future<String?> readApiKey(ApiKeyStore store) async {
  try {
    return await store.read();
  } on Object {
    throw const AppFailure(
      FailureKind.needsSetup,
      "The API key could not be read from this phone's secure storage. "
      'Enter it again in Settings, under Ask.',
    );
  }
}
