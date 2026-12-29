/// Export delivery: what gets written, and what gets handed off.
///
/// A real database and a real temp directory, with only `share_plus` injected
/// — a share sheet is the one thing a test genuinely cannot exercise.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/db/database.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/export/export_service.dart';
import 'package:minute/features/index/index_repository.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/features/library/recording_repository.dart';

void main() {
  late AppDatabase db;
  late RecordingRepository library;
  late IndexRepository index;
  late Directory tempDir;
  late List<List<String>> shared;

  setUp(() {
    db = AppDatabase.memory();
    library = DriftRecordingRepository(db);
    index = IndexRepository(db);
    tempDir = Directory.systemTemp.createTempSync('minute-export-test');
    shared = [];
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  ExportService buildService() => ExportService(
    library: library,
    index: index,
    directory: () async => tempDir,
    share: (files, {String? subject}) async {
      shared.add(files.map((f) => f.path.split('/').last).toList());
    },
  );

  Future<Recording> readyRecording({
    String uuid = 'r1',
    String title = 'Platform sync',
  }) async {
    final recording = await library.startRecording(
      uuid: uuid,
      title: title,
      startedAt: DateTime(2026, 3, 3, 14, 30),
      asrModelId: 'sensevoice-small-int8-2025-09-09',
      effectiveSampleRate: 16000,
    );
    await library.appendSegments(recording.id, [
      const NewSegment(
        idx: 0,
        start: Duration.zero,
        end: Duration(seconds: 3),
        text: 'The audit closes Thursday.',
      ),
    ]);
    await library.setState(recording.id, RecordingLifecycle.ready);
    return recording;
  }

  Future<void> mentioned(String name, Recording recording) async {
    final entryId = await index.createEntry(
      kind: WikiKind.person,
      canonicalName: name,
    );
    await index.replaceLinksFor(
      entryId: entryId,
      recordingId: recording.id,
      links: [
        PendingLink(
          recordingId: recording.id,
          occurredAt: recording.startedAt.millisecondsSinceEpoch,
          excerpt: 'The audit closes Thursday.',
        ),
      ],
    );
  }

  group('exportRecording', () {
    test('writes a dated file and hands it off', () async {
      final recording = await readyRecording();
      final result = await buildService().exportRecording(recording.id);

      expect(result.isOk, isTrue);
      expect(shared, [
        ['2026-03-03-platform-sync.md'],
      ]);

      final file = File(
        '${tempDir.path}/minute-export/2026-03-03-platform-sync.md',
      );
      expect(file.existsSync(), isTrue);
      expect(file.readAsStringSync(), contains('The audit closes Thursday.'));
    });

    test('a deleted recording is reported, not crashed on', () async {
      final result = await buildService().exportRecording(999);
      expect(result.isOk, isFalse);
      expect(result.failureOrNull!.kind, FailureKind.notFound);
      expect(shared, isEmpty);
    });
  });

  group('exportWikiEntry', () {
    test('writes the entry with its aliases', () async {
      final entryId = await index.createEntry(
        kind: WikiKind.person,
        canonicalName: 'Maya Okonkwo',
      );
      await index.addAlias(entryId, 'M.O.');

      final result = await buildService().exportWikiEntry(entryId);
      expect(result.isOk, isTrue);

      final file = File(
        '${tempDir.path}/minute-export/person-maya-okonkwo.md',
      );
      expect(file.existsSync(), isTrue);
      expect(file.readAsStringSync(), contains('- Also known as: M.O.'));
    });

    test('a merged-away entry is reported, not crashed on', () async {
      final result = await buildService().exportWikiEntry(999);
      expect(result.failureOrNull!.kind, FailureKind.notFound);
    });
  });

  group('exportArchive', () {
    test('writes one file per recording and per entry', () async {
      final recording = await readyRecording();
      await readyRecording(uuid: 'r2', title: 'Standup');
      await mentioned('Maya Okonkwo', recording);

      final progress = <(int, int)>[];
      final result = await buildService().exportArchive(
        onProgress: (done, total) => progress.add((done, total)),
      );

      expect(result.valueOrNull, 3);
      expect(shared.single, hasLength(3));
      // Determinate progress, and it ends where it says it will.
      expect(progress.last, (3, 3));
    });

    test('leaves out an entry whose last recording was deleted', () async {
      // Its text was drawn from what the user deleted, and no list shows it.
      await readyRecording();
      final deleted = await readyRecording(uuid: 'r2', title: 'Standup');
      await mentioned('Maya Okonkwo', deleted);
      await library.softDelete(deleted.id);

      final result = await buildService().exportArchive();
      expect(result.valueOrNull, 1);
      expect(shared.single, ['2026-03-03-platform-sync.md']);
    });

    test('an empty archive says so rather than sharing nothing', () async {
      final result = await buildService().exportArchive();
      expect(result.isOk, isFalse);
      expect(result.failureOrNull!.kind, FailureKind.notFound);
      expect(shared, isEmpty);
    });

    test('a second export does not carry the first one along', () async {
      // A stale file from a previous export would be shared beside the current
      // one, and nothing on either would say which was which.
      final first = await readyRecording();
      await buildService().exportArchive();

      await library.rename(first.id, 'Renamed sync');
      await buildService().exportArchive();

      final dir = Directory('${tempDir.path}/minute-export');
      final names = dir.listSync().map((e) => e.path.split('/').last).toList();
      expect(names, ['2026-03-03-renamed-sync.md']);
      expect(shared.last, ['2026-03-03-renamed-sync.md']);
    });
  });

  test('nothing is written outside the export directory', () async {
    // The file name is built from a user-supplied title, so this is the test
    // that the slug is a name rather than a path.
    await readyRecording(title: '../../escaped');
    await buildService().exportArchive();

    final dir = Directory('${tempDir.path}/minute-export');
    expect(dir.listSync(), hasLength(1));
    expect(
      Directory(tempDir.path).listSync().map((e) => e.path.split('/').last),
      ['minute-export'],
    );
  });
}
