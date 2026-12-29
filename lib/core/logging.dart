/// Logging.
///
/// `dart:developer`'s `log` rather than `print`: it carries a name and a level,
/// it shows up in DevTools as structured entries, and it is what the analysis
/// options' `avoid_print` rule is pointing at.
///
/// **Never log transcript text, audio, or a file path containing either.** The
/// numbers here — sample rates, byte counts, real-time factors — are what a
/// field report needs; the content is what the privacy claim is about. A
/// question, an answer, a person's name, a recording's title and the name of an
/// imported file are content too: other tools can read the device log.
///
/// An error is the way content gets in by accident, so an error is never
/// interpolated into a message. It is passed as the `error` argument, and
/// [describeError] decides what of it is written.
library;

import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:dio/dio.dart' show DioException;
import 'package:drift/drift.dart'
    show CouldNotRollBackException, DriftWrappedException;
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:just_audio/just_audio.dart' show PlayerException;
import 'package:sqlite3/common.dart' show SqliteException;

import 'result.dart';

/// Mirrors every log line to stdout, which is the only sink a *device* has.
///
/// `developer.log` goes to the Dart VM service and nowhere else. That is
/// perfect in DevTools and useless in the field: on Android none of it reaches
/// `adb logcat`, and the VM-service connection drops the moment Samsung's
/// background management touches the app — which it does as soon as the screen
/// changes. Measured on a Galaxy S23: `adb logcat -s flutter` showed the engine
/// announcing Impeller and the VM service URL, and not one application line.
///
/// An app whose stated debugging story is "run it on real hardware, the
/// simulator will lie to you" cannot also be an app whose logs only exist
/// inside an attached debugger. `print` reaches logcat on Android and the
/// device console on iOS, and every entry here is already forbidden from
/// carrying transcript text by the rule at the top of this file — so the thing
/// this makes visible is exactly the thing that was meant to be visible.
///
/// The lint is suppressed deliberately and only here. `avoid_print` is pointing
/// at scattered debugging `print`s, and one routed sink is the opposite of
/// that.
// ignore_for_file: avoid_print
void _emit(String scope, String message) {
  print('minute.$scope: $message');
}

/// Logs under a stable name so DevTools can filter on it.
void logInfo(String scope, String message) {
  developer.log(message, name: 'minute.$scope');
  _emit(scope, message);
}

void logWarning(String scope, String message, [Object? error]) {
  final cause = error == null ? null : describeError(error);
  developer.log(message, name: 'minute.$scope', level: 900, error: cause);
  _emit(scope, cause == null ? message : '$message ($cause)');
}

/// The stack goes to the device log as well: [describeError] often leaves only
/// a type and a code, and the stack is then what says where it happened. It
/// names functions and lines, never values.
void logError(
  String scope,
  String message, [
  Object? error,
  StackTrace? stackTrace,
]) {
  final cause = error == null ? null : describeError(error);
  developer.log(
    message,
    name: 'minute.$scope',
    level: 1000,
    error: cause,
    stackTrace: stackTrace,
  );
  _emit(scope, cause == null ? message : '$message ($cause)');
  if (stackTrace != null) _emit(scope, '$stackTrace');
}

/// Logs what the framework caught.
///
/// In place of `FlutterError.presentError`, which prints the exception's own
/// text and, in a debug build, the widgets around it: `Text` widgets included,
/// with the words they show.
void logFlutterError(FlutterErrorDetails details) => logError(
  'flutter',
  'caught by the ${details.library ?? 'framework'}',
  details.exception,
  details.stack,
);

/// An error that says itself what a log may carry of it.
///
/// For an error of this app whose text [describeError] would hold back although
/// it helps. Whoever implements it promises [logText] holds nothing anybody
/// said, wrote or named.
abstract interface class LogSafeError {
  String get logText;
}

/// Marks an [error] from work that had nobody's content in reach: loading a
/// model file, downloading one, opening the microphone.
///
/// [describeError] then writes its text in full, which for an engine that will
/// not load is the only thing that says why.
class NoUserText {
  const NoUserText(this.error);

  final Object error;
}

/// What a log may carry of [error]: its type and its codes, not its text.
///
/// The text of an error is written by whoever threw it, and it often quotes
/// what they were working on. SQLite's repeats the statement with every value
/// bound to it, a parser's the JSON it was reading, LiteRT-LM's the reply it
/// could not decode. So text is written only for the types below where the code
/// that throws them was read and puts no content in it. Every other type gives
/// its name, any status code in its text, and how long that text was.
String describeError(Object error) => switch (error) {
  NoUserText(:final error) => '$error',
  LogSafeError(:final logText) => logText,

  // Messages are fixed sentences around a model's or a codec's name. The cause
  // can be anything.
  AppFailure(:final kind, :final message, :final cause) =>
    'AppFailure(${kind.name}: $message'
        '${cause == null ? '' : ' — ${describeError(cause)}'})',

  // The message too: SQLite quotes the word of a query it could not parse.
  SqliteException(:final extendedResultCode) =>
    'SqliteException($extendedResultCode)',
  // The database runs on its own isolate, and drift hands over that isolate's
  // exception inside this one.
  DriftRemoteException(:final remoteCause) => describeError(remoteCause),
  CouldNotRollBackException(:final cause, :final exception) =>
    'CouldNotRollBackException(${describeError(exception)}, '
        'after ${describeError(cause)})',
  DriftWrappedException(:final cause) =>
    'DriftWrappedException(${cause == null ? '' : describeError(cause)})',
  ProviderException(:final exception) => describeError(exception),

  FormatException(:final message, :final source, :final offset) =>
    'FormatException($message${offset == null ? '' : ', at $offset'}'
        '${source is String ? ', in ${source.length} characters' : ''})',
  // `dart:io` puts paths in the message as well as in the path, and a path can
  // end in an imported file's name or an export's title.
  FileSystemException(:final osError) =>
    '${error.runtimeType}(${osError ?? ''})',
  // Hosts and reasons. Nothing said is ever part of a URL.
  SocketException() || HttpException() || TlsException() => '$error',
  // The answer to a refused request may repeat the request.
  DioException(:final type, :final response, error: final cause) =>
    'DioException(${type.name}'
        '${response?.statusCode == null ? '' : ', ${response?.statusCode}'}'
        '${cause == null ? '' : ', ${describeError(cause)}'})',

  // The platform's message can name the file or the document it was given.
  PlatformException(:final code) => 'PlatformException($code)',
  PlayerException(:final code) => 'PlayerException($code)',
  MissingPluginException() => '$error',

  // Its first part is the summary; the rest describes the widgets.
  FlutterError(:final diagnostics) =>
    'FlutterError(${diagnostics.isEmpty ? '' : diagnostics.first})',
  RangeError(:final name, :final invalidValue, :final start, :final end) =>
    'RangeError(${name ?? 'value'}: '
        '${invalidValue is num ? invalidValue : '?'} not in $start..$end)',
  ArgumentError(:final name) => '${error.runtimeType}(${name ?? ''})',
  // Its second line prints the receiver, and the third the arguments.
  NoSuchMethodError() => '$error'.split('\n').first,
  // Types only.
  TypeError() => '$error',
  TimeoutException(:final duration) =>
    'TimeoutException(${duration ?? 'no duration'})',

  _ => _withheld(error),
};

String _withheld(Object error) {
  final text = '$error';
  final status = _statusCode.stringMatch(text);
  return '${error.runtimeType}(${status == null ? '' : '$status, '}'
      '${text.length} characters withheld)';
}

/// The status names LiteRT-LM and other native libraries put in their messages
/// (`absl::StatusCode`).
final RegExp _statusCode = RegExp(
  r'\b(CANCELLED|UNKNOWN|INVALID_ARGUMENT|DEADLINE_EXCEEDED|NOT_FOUND|'
  r'ALREADY_EXISTS|PERMISSION_DENIED|RESOURCE_EXHAUSTED|FAILED_PRECONDITION|'
  r'ABORTED|OUT_OF_RANGE|UNIMPLEMENTED|INTERNAL|UNAVAILABLE|DATA_LOSS|'
  r'UNAUTHENTICATED)\b',
);
