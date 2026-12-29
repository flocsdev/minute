import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show PlayerException;
import 'package:minute/core/db/database.dart';
import 'package:minute/core/logging.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/capture/asr/asr_engine.dart';
import 'package:minute/features/capture/asr/sherpa_asr_isolate.dart';

import '../support/log_capture.dart';

/// What an error may leave in the device log.
///
/// Every error here is a real one, raised by the code that raises it in the
/// app, and carries [_said]. Its own text repeats those words, which is checked
/// first: a test of an error that never held them would prove nothing.
void main() {
  /// Every line printed while [error] is logged, both ways.
  Future<String> logged(Object error, [StackTrace? stack]) async {
    final lines = await printedBy(() {
      logWarning('test', 'as a warning', error);
      logError('test', 'as an error', error, stack);
    });
    return lines.join('\n');
  }

  Future<void> expectWithheld(Object error, String kept) async {
    expect('$error', contains(_said), reason: 'what must not leak');
    final log = await logged(error, StackTrace.current);
    expect(log, isNot(contains(_said)));
    expect(log, contains('as a warning ($kept)'));
    expect(log, contains('as an error ($kept)'));
  }

  group('the database', () {
    late Directory directory;
    late AppDatabase db;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('minute_logging');
      // As the app opens it: on an isolate of its own, whose errors drift wraps.
      db = AppDatabase(
        NativeDatabase.createInBackground(File('${directory.path}/a.sqlite')),
      );
    });

    tearDown(() async {
      await db.close();
      await directory.delete(recursive: true);
    });

    /// A turn in a thread that does not exist, which the foreign key refuses.
    Future<void> refusedInsert() => db
        .into(db.askTurns)
        .insert(
          AskTurnsCompanion.insert(
            threadId: 404,
            position: 0,
            question: _said,
            answer: _said,
            provenance: '',
            offDevice: false,
            trailJson: '[]',
            createdAt: 0,
          ),
        );

    test('a refused insert keeps its code and loses what it bound', () async {
      final error = await _thrownBy(refusedInsert);
      expect(error, isA<DriftRemoteException>());
      // SQLITE_CONSTRAINT_FOREIGNKEY.
      await expectWithheld(error, 'SqliteException(787)');
    });

    test('so does one from a database on this isolate', () async {
      final memory = AppDatabase.memory();
      addTearDown(memory.close);
      final error = await _thrownBy(
        () => memory.customStatement(
          'INSERT INTO ask_turns (thread_id, position, question, answer, '
          'provenance, off_device, trail_json, created_at) '
          "VALUES (404, 0, ?, '', '', 0, '[]', 0)",
          [_said],
        ),
      );
      expect(error, isA<SqliteException>());
      await expectWithheld(error, 'SqliteException(787)');
    });

    test('a query it cannot parse is not quoted', () async {
      final error = await _thrownBy(
        () => db
            .customSelect(
              'SELECT rowid FROM segment_search WHERE segment_search MATCH ?',
              variables: [const Variable<String>("$_said's")],
            )
            .get(),
      );
      await expectWithheld(error, 'SqliteException(1)');
    });

    test('a rollback that fails too keeps both codes', () async {
      final error = await _thrownBy(
        () => db.transaction<void>(() async {
          // Ends the transaction behind drift's back, so its own ROLLBACK has
          // nothing to end.
          await db.customStatement('ROLLBACK');
          await refusedInsert();
        }),
      );
      expect(error, isA<CouldNotRollBackException>());
      await expectWithheld(
        error,
        'CouldNotRollBackException(SqliteException(1), '
        'after SqliteException(787))',
      );
    });

    test('an explanation of drift\'s keeps the code it explains', () async {
      final cause = await _thrownBy(refusedInsert);
      await expectWithheld(
        DriftWrappedException(message: 'maybe this', cause: cause),
        'DriftWrappedException(SqliteException(787))',
      );
    });

    test('a failure passed up through layers is still one', () async {
      final cause = await _thrownBy(refusedInsert);
      await expectWithheld(
        AppFailure(
          FailureKind.engineFailed,
          "Couldn't update the index.",
          cause: cause,
        ),
        "AppFailure(engineFailed: Couldn't update the index. — "
        'SqliteException(787))',
      );
    });

    test('and through a provider that depends on one that failed', () async {
      final cause = await _thrownBy(refusedInsert);
      final failing = Provider<int>((ref) => throw cause);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await expectWithheld(
        await _thrownBy(() async => container.read(failing)),
        'SqliteException(787)',
      );
    });
  });

  test('a parser says where it stopped, not what it was reading', () async {
    final error = await _thrownBy(() async => jsonDecode('{"a": $_said}'));
    expect(error, isA<FormatException>());
    await expectWithheld(
      error,
      'FormatException(Unexpected character, at 6, in ${_said.length + 7} '
      'characters)',
    );
  });

  test('a file error keeps the system error and loses the name', () async {
    const file = '/nowhere/$_said.m4a';
    await expectWithheld(
      await _thrownBy(() => File(file).readAsString()),
      'PathNotFoundException(OS Error: No such file or directory, errno = 2)',
    );
    final directory = await Directory.systemTemp.createTemp('minute_logging');
    addTearDown(() => directory.delete(recursive: true));
    final real = await File('${directory.path}/a').create();
    // The message carries the new path, not only the path field.
    await expectWithheld(
      await _thrownBy(() => real.rename(file)),
      'PathNotFoundException(OS Error: No such file or directory, errno = 2)',
    );
  });

  test('a refused request keeps its status and loses the answer', () async {
    // The test binding answers every request itself unless told not to.
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.write('no: $_said');
      await request.response.close();
    });
    final url = 'http://127.0.0.1:${server.port}/v1/messages';
    final error = await _thrownBy(() => Dio().post<String>(url, data: _said));
    expect((error as DioException).response?.data, contains(_said));
    final log = await logged(error);
    expect(log, isNot(contains(_said)));
    expect(log, contains('(DioException(badResponse, 400))'));

    // An answer that is not what was asked for is quoted by the parser.
    await expectWithheld(
      DioException(
        requestOptions: RequestOptions(),
        error: await _thrownBy(() async => jsonDecode(_said)),
      ),
      'DioException(unknown, FormatException(Unexpected character, at 0, in '
      '${_said.length} characters))',
    );
  });

  test('a platform error keeps its code', () async {
    await expectWithheld(
      PlatformException(code: 'io', message: 'cannot open $_said.m4a'),
      'PlatformException(io)',
    );
    await expectWithheld(
      PlayerException(3, 'cannot open $_said.wav', 0),
      'PlayerException(3)',
    );
  });

  test('a bad argument is named and not shown', () async {
    await expectWithheld(
      ArgumentError.value(_said, 'text', 'is not one of ours'),
      'ArgumentError(text)',
    );
    expect(
      await logged(RangeError.range(9, 0, 4, 'line')),
      contains('(RangeError(line: 9 not in 0..4))'),
    );
    expect(
      await logged(RangeError.index(3, [1, 2, 3])),
      contains('(RangeError(value: 3 not in 0..2))'),
    );
  });

  test('a call that does not exist names the method only', () async {
    const dynamic words = [_said];
    // ignore: avoid_dynamic_calls
    final error = await _thrownBy(() async => words.missing(_said));
    await expectWithheld(
      error,
      "NoSuchMethodError: Class 'List<String>' has no instance method "
      "'missing'.",
    );
  });

  test('a wrong type is said in full, because it holds only types', () async {
    const Object words = _said;
    final error = await _thrownBy(() async => words as int);
    expect('$error', isNot(contains(_said)));
    expect(await logged(error), contains("type 'String' is not a subtype of"));
  });

  group('any other error', () {
    test('gives its type and how much it had to say', () async {
      // What litertlm_dart throws over a reply it cannot decode.
      final error = StateError(
        'not a string or a list of parts: {"text": "$_said"}',
      );
      await expectWithheld(
        error,
        'StateError(${'$error'.length} characters withheld)',
      );
    });

    test('and the status code a native library put in it', () async {
      final error = Exception('INVALID_ARGUMENT: cannot parse $_said');
      await expectWithheld(
        error,
        '_Exception(INVALID_ARGUMENT, ${'$error'.length} characters withheld)',
      );
    });

    test('unless nobody\'s words were in reach', () async {
      const reason = 'no OpenCL on this phone';
      final log = await logged(NoUserText(Exception(reason)));
      expect(log, contains('(Exception: $reason)'));
    });

    test('or it says itself what may be written', () async {
      await expectWithheld(
        const AsrIsolateException(
          'could not read $_said',
          '',
          logText: 'FormatException(Unexpected character)',
        ),
        'AsrIsolateException: FormatException(Unexpected character)',
      );
      expect(
        await logged(const AsrConfigException('whisper needs a tokens file')),
        contains('(AsrConfigException: whisper needs a tokens file)'),
      );
    });
  });

  test('a stack goes to the device log with an error', () async {
    final stack = StackTrace.fromString('#0 AskController._keep (ask.dart:1)');
    expect(
      await logged(StateError('x'), stack),
      contains('minute.test: #0 AskController._keep (ask.dart:1)'),
    );
  });

  testWidgets('an error in a widget is logged without what it showed', (
    tester,
  ) async {
    final before = FlutterError.onError;
    FlutterError.onError = logFlutterError;
    addTearDown(() => FlutterError.onError = before);

    final lines = await printedBy(() async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) => throw StateError('building $_said'),
          ),
        ),
      );
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: UnconstrainedBox(
            child: SizedBox(
              width: 1,
              height: 20,
              child: Row(children: [Text(_said)]),
            ),
          ),
        ),
      );
    });
    FlutterError.onError = before;
    final log = lines.join('\n');

    expect(log, isNot(contains(_said)));
    expect(log, contains('caught by the widgets library (StateError('));
    expect(
      log,
      contains(
        'caught by the rendering library '
        '(FlutterError(A RenderFlex overflowed by',
      ),
    );
  });

  test('audio is never part of it either', () async {
    final error = ArgumentError.value(Float32List(2), 'samples', 'too short');
    expect(await logged(error), contains('(ArgumentError(samples))'));
  });
}

const _said = 'bartholomew';

Future<Object> _thrownBy(Future<Object?> Function() body) async {
  try {
    await body();
  } on Object catch (error) {
    return error;
  }
  fail('nothing was thrown');
}
