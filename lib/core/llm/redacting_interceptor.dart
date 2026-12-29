/// Keeps an API key out of a failed request.
library;

import 'package:dio/dio.dart';

/// Redacts the key from anything that inspects a failed request.
///
/// Measured rather than assumed: Dio 5's `DioException.toString()` prints its
/// message and *not* the headers, so the key does not leak through a plain
/// `print(error)`. It leaks one level down — `error.requestOptions.headers`
/// still holds it, and that is exactly what a crash reporter serializes when it
/// walks an exception object, and what a `jsonEncode` of the request in a debug
/// log picks up. A response carries the same options again.
///
/// So the scrubbing happens on the **error** path, not only on the request
/// path. An interceptor that cleans outgoing logs and leaves `onError` alone
/// protects the case nobody was worried about and misses the one that reaches a
/// server months later.
class RedactingInterceptor extends Interceptor {
  static const String redacted = '<redacted>';

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final scrubbed = _scrub(err.requestOptions);
    err.response?.requestOptions = scrubbed;
    handler.next(err.copyWith(requestOptions: scrubbed));
  }

  static RequestOptions _scrub(RequestOptions options) =>
      options.copyWith(headers: scrubHeaders(options.headers));

  /// Public because it is the security-critical part and deserves a direct
  /// test, rather than one that can only reach it through a thrown exception.
  static Map<String, Object?> scrubHeaders(Map<String, Object?> headers) => {
    for (final entry in headers.entries)
      entry.key: _isSecret(entry.key) ? redacted : entry.value,
  };

  static bool _isSecret(String header) {
    final lower = header.toLowerCase();
    return lower == 'x-api-key' || lower == 'authorization';
  }
}
