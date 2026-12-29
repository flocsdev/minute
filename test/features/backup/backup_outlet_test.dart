/// The Dart half of saving straight to a place on Android. The Kotlin half
/// (`BackupFiles.kt`) needs a phone.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/backup/backup_format.dart';
import 'package:minute/features/backup/backup_job.dart';
import 'package:minute/features/backup/backup_outlet.dart';

const _channel = MethodChannel('dev.flocs.minute/backup_files');
const _name = 'Minute backup 2026-12-27.minutebackup';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;

  void answer(Future<Object?> Function(MethodCall call) handler) {
    calls = [];
    messenger.setMockMethodCallHandler(_channel, (call) {
      calls.add(call);
      return handler(call);
    });
  }

  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  Object? created(MethodCall call) => {
    'uri': 'content://place/1',
    'name': _name,
    'onThisPhone': true,
  };

  /// What the phone says while it writes.
  Future<void> written(int bytes) => messenger.handlePlatformMessage(
    _channel.name,
    _channel.codec.encodeMethodCall(MethodCall('written', bytes)),
    (_) {},
  );

  Future<BackupPlace> choose() async =>
      (await const DocumentOutlet().choose(_name))!;

  test('backing out of the picker is no place', () async {
    answer((_) async => null);
    expect(await const DocumentOutlet().choose(_name), isNull);
    expect(calls.single.arguments, {'name': _name});
  });

  test('keeps the file there, counting, under the name it got', () async {
    answer((call) async {
      if (call.method == 'create') return created(call);
      await written(40);
      return 'Minute backup 2026-12-27 (1).minutebackup';
    });
    final place = await choose();
    expect(place.onThisPhone, isTrue);
    final told = <int>[];
    final saved = await place.keep(File('/tmp/x'), onProgress: told.add);
    expect(told, [40]);
    expect(saved!.name, 'Minute backup 2026-12-27 (1).minutebackup');
    expect(saved.onThisPhone, isTrue);
    expect(calls.last.arguments, {
      'uri': 'content://place/1',
      'path': '/tmp/x',
    });
  });

  test('says what went wrong there', () async {
    for (final (code, problem) in [
      ('full', BackupProblem.placeFull),
      ('io', BackupProblem.notKept),
      ('cancelled', BackupProblem.cancelled),
    ]) {
      answer(
        (call) async => call.method == 'create'
            ? created(call)
            : throw PlatformException(code: code),
      );
      final place = await choose();
      await expectLater(
        place.keep(File('/tmp/x')),
        throwsA(
          isA<BackupException>().having((e) => e.problem, 'problem', problem),
        ),
      );
    }
  });

  test(
    'stopping it reaches the phone while it writes, and not after',
    () async {
      final writing = Completer<Object?>();
      answer(
        (call) async => switch (call.method) {
          'create' => created(call),
          'write' => writing.future,
          _ => null,
        },
      );
      final cancel = CancelSignal();
      final place = await choose();
      final kept = place.keep(File('/tmp/x'), cancel: cancel);
      await pumpEventQueue();
      cancel.cancel();
      await pumpEventQueue();
      expect(calls.last.method, 'cancel');
      writing.completeError(PlatformException(code: 'cancelled'));
      await expectLater(kept, throwsA(isA<BackupException>()));

      // Already stopped: nothing is written at all.
      calls.clear();
      await expectLater(
        place.keep(File('/tmp/x'), cancel: cancel),
        throwsA(isA<BackupException>()),
      );
      expect(calls, isEmpty);
    },
  );

  test('discarding says whether anything is left', () async {
    for (final gone in [true, false]) {
      answer((call) async => call.method == 'create' ? created(call) : gone);
      final place = await choose();
      expect(await place.discard(), gone);
      expect(calls.last.method, 'discard');
      expect(calls.last.arguments, {'uri': 'content://place/1'});
    }
  });
}
