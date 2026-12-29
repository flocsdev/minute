import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/models/backup_exclusion.dart';
import 'package:minute/core/models/model_catalog.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const exclusion = BackupExclusion();

  late Directory support;
  late List<MethodCall> calls;
  Object? failure;

  setUp(() async {
    support = await Directory.systemTemp.createTemp('minute_backup');
    calls = [];
    failure = null;
    messenger
      ..setMockMethodCallHandler(paths, (_) async => support.path)
      ..setMockMethodCallHandler(exclusion.channel, (call) async {
        calls.add(call);
        if (failure case final error?) throw error;
        return null;
      });
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    messenger
      ..setMockMethodCallHandler(paths, null)
      ..setMockMethodCallHandler(exclusion.channel, null);
    await support.delete(recursive: true);
  });

  String write(String name) =>
      (File(p.join(support.path, name))..writeAsStringSync('x')).path;

  test("marks the model's caches, and nothing the user made", () async {
    final cache = write('${gemma4E2b.primary.fileName}_123.xnnpack_cache');
    write('minute.sqlite');
    write('${lfm25_1_2b.primary.fileName}_123.xnnpack_cache');

    await exclusion.excludeEngineCachesOf(gemma4E2b);

    expect(calls.single.method, 'exclude');
    expect(calls.single.arguments, [cache]);
  });

  test('says nothing when there is no cache, or no iCloud', () async {
    await exclusion.excludeEngineCachesOf(gemma4E2b);
    write('${gemma4E2b.primary.fileName}_123.xnnpack_cache');
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await exclusion.excludeEngineCachesOf(gemma4E2b);
    expect(calls, isEmpty);
  });

  test('a refusal is not a failed load', () async {
    write('${gemma4E2b.primary.fileName}_123.xnnpack_cache');
    failure = PlatformException(code: 'exclude_failed');
    await exclusion.excludeEngineCachesOf(gemma4E2b);
    expect(calls, hasLength(1));
  });
}
