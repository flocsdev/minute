/// The import queue, as directories. It survives a killed process only if a
/// half-copied file is never mistaken for a whole one.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/import/audio_files.dart';
import 'package:minute/features/import/import_staging.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late ImportStaging staging;

  setUp(() {
    root = Directory.systemTemp.createTempSync('minute_staging');
    staging = ImportStaging(root);
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// What the platform leaves behind after a complete copy.
  IncomingAudio copied(String id, String name, {DateTime? modified}) {
    final dir = Directory(p.join(root.path, id))..createSync();
    final file = File(p.join(dir.path, name))..writeAsBytesSync([1, 2, 3]);
    return IncomingAudio(path: file.path, name: name, modifiedAt: modified);
  }

  test('an admitted file comes back with its name and date', () async {
    final modified = DateTime(2026, 9, 3, 14);
    final staged = await staging.admit(
      copied('a1', 'Interview_with_Dana.m4a', modified: modified),
    );
    expect(staged.id, 'a1');

    final pending = await staging.pending();
    expect(pending, hasLength(1));
    expect(pending.single.name, 'Interview_with_Dana.m4a');
    expect(pending.single.modifiedAt, modified);
  });

  test('a copy the process died during is discarded, not imported', () async {
    final dir = Directory(p.join(root.path, 'cut'))..createSync();
    File(p.join(dir.path, 'Lecture.mp3.part')).writeAsBytesSync([1]);

    expect(await staging.pending(), isEmpty);
    expect(dir.existsSync(), isFalse);
  });

  test('a file with no metadata still imports under its own name', () async {
    // Killed between the copy and `admit`. Losing the date beats losing the
    // file.
    copied('b2', 'Standup.wav');
    final pending = await staging.pending();
    expect(pending.single.name, 'Standup.wav');
    expect(pending.single.modifiedAt, isNull);
  });

  test('oldest first, and removal is the end of a job', () async {
    await staging.admit(copied('first', 'One.m4a'));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await staging.admit(copied('second', 'Two.m4a'));

    expect((await staging.pending()).map((s) => s.id), ['first', 'second']);
    await staging.remove('first');
    expect((await staging.pending()).map((s) => s.id), ['second']);
  });

  test(
    'a running job finds itself without touching a copy in progress',
    () async {
      // The user picks a second file while the first is being read. Its copy
      // is still a `.part`, and must survive the first job looking itself up.
      await staging.admit(copied('running', 'One.m4a'));
      final inProgress = Directory(p.join(root.path, 'copying'))..createSync();
      File(p.join(inProgress.path, 'Two.m4a.part')).writeAsBytesSync([1]);

      expect((await staging.find('running'))?.name, 'One.m4a');
      expect(inProgress.existsSync(), isTrue);
      expect(await staging.find('missing'), isNull);
    },
  );

  test('titles drop the extension and the underscores recorders use', () {
    expect(titleFromFileName('Interview_with_Dana.m4a'), 'Interview with Dana');
    expect(titleFromFileName('New Recording 14.m4a'), 'New Recording 14');
    expect(titleFromFileName('.m4a'), '.m4a');
  });
}
