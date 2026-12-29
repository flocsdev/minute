/// The onnxruntime config file, and the provider string that points at it.
///
/// The property that matters most is negative: nothing here may ever hand
/// sherpa a path it cannot open, because sherpa answers that with `exit(-1)`.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/asr/ort_session_profile.dart';

void main() {
  group('renderOrtConfig', () {
    test('stock writes no file at all', () {
      expect(renderOrtConfig(OrtSessionProfile.stock), isNull);
    });

    test('each profile adds exactly one setting to the one before', () {
      // So a measurement across the profiles changes one thing at a time.
      List<String> settings(OrtSessionProfile profile) => renderOrtConfig(
        profile,
      )!.split('\n').where((l) => l.isNotEmpty && !l.startsWith('#')).toList();

      expect(settings(OrtSessionProfile.arenaOff), ['EnableCpuMemArena=0']);
      expect(settings(OrtSessionProfile.arenaOffNoPattern), [
        'EnableCpuMemArena=0',
        'EnableMemPattern=0',
      ]);
      expect(
        settings(OrtSessionProfile.lean).last,
        'SessionConfig.session.use_device_allocator_for_initializers=1',
      );
      expect(
        settings(OrtSessionProfile.leanest).last,
        'SessionConfig.session.disable_prepacking=1',
      );
      expect(settings(OrtSessionProfile.leanest), hasLength(4));
    });

    test('debug asks sherpa to log what it read', () {
      expect(
        renderOrtConfig(OrtSessionProfile.arenaOff, debug: true),
        contains('DEBUG=1'),
      );
      expect(
        renderOrtConfig(OrtSessionProfile.arenaOff),
        isNot(contains('DEBUG')),
      );
    });

    test(
      'every line is key=value or a comment, the only format sherpa reads',
      () {
        for (final profile in OrtSessionProfile.values) {
          final text = renderOrtConfig(profile, debug: true);
          if (text == null) continue;
          for (final line in text.split('\n').where((l) => l.isNotEmpty)) {
            expect(
              line.startsWith('#') || line.contains('='),
              isTrue,
              reason: line,
            );
          }
        }
      },
    );
  });

  group('resolveAsrProvider', () {
    bool always(String _) => true;
    bool never(String _) => false;

    test('no path is plain cpu', () {
      expect(resolveAsrProvider(null, exists: always), 'cpu');
    });

    test('an existing file is passed after the colon', () {
      expect(
        resolveAsrProvider('/data/asr/ort-cpu-lean.config', exists: always),
        'cpu:/data/asr/ort-cpu-lean.config',
      );
    });

    test('a missing file falls back to cpu rather than reaching sherpa', () {
      expect(resolveAsrProvider('/data/asr/gone.config', exists: never), 'cpu');
    });

    test('a path sherpa would split differently is never passed', () {
      // sherpa splits on the first colon and trims: each of these would be
      // opened as some other file, and that is an exit(-1).
      for (final path in [
        '/data/a:b/ort.config',
        ' /data/ort.config',
        '/data/ort.config ',
        'relative/ort.config',
        '',
      ]) {
        expect(resolveAsrProvider(path, exists: always), 'cpu', reason: path);
      }
    });

    test("iOS's Application Support space is fine", () {
      const path =
          '/var/mobile/Containers/Data/Application/X/Library/'
          'Application Support/asr/ort-cpu-lean.config';
      expect(resolveAsrProvider(path, exists: always), 'cpu:$path');
    });
  });

  group('writeOrtConfig', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('ort-config-');
    });

    tearDown(() => dir.delete(recursive: true));

    test('writes the rendered profile and returns its path', () async {
      final path = await writeOrtConfig(dir, OrtSessionProfile.lean);

      expect(path, isNotNull);
      expect(
        File(path!).readAsStringSync(),
        renderOrtConfig(OrtSessionProfile.lean),
      );
      expect(isUsableOrtConfigPath(path), isTrue);
    });

    test('stock writes nothing', () async {
      expect(await writeOrtConfig(dir, OrtSessionProfile.stock), isNull);
      expect(dir.listSync(), isEmpty);
    });

    test('leaves no temporary file behind', () async {
      await writeOrtConfig(dir, OrtSessionProfile.arenaOff);
      await writeOrtConfig(dir, OrtSessionProfile.arenaOff);

      expect(
        dir.listSync().map((e) => e.path).where((p) => p.endsWith('.tmp')),
        isEmpty,
      );
    });
  });

  test('fromName falls back for anything it does not know', () {
    expect(OrtSessionProfile.fromName('lean'), OrtSessionProfile.lean);
    expect(OrtSessionProfile.fromName('nonsense'), OrtSessionProfile.stock);
  });
}
