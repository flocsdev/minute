/// Getting exported markdown off the device.
///
/// Split from `markdown_export.dart` so what a file *says* stays testable
/// without a file system: this half owns `path_provider` and `share_plus`, and
/// contains no formatting decisions at all.
///
/// Files are written to the temporary directory rather than to documents. An
/// export is a handoff, not a second copy of the archive — leaving a full
/// transcript sitting in app storage after the user shared it is a quiet
/// duplicate of the thing the product promises to keep in one place.
library;

import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/logging.dart';
import '../../core/result.dart';
import '../index/index_repository.dart';
import '../library/recording.dart';
import '../library/recording_repository.dart';
import 'audio_export.dart';
import 'markdown_export.dart';

/// What an audio export is about to hand over, quoted before the work starts.
class AudioExportSize {
  const AudioExportSize({required this.duration, required this.bytes});
  final Duration duration;
  final int bytes;
}

class ExportService {
  ExportService({
    required this.library,
    required this.index,
    Future<Directory> Function()? directory,
    Future<void> Function(List<XFile> files, {String? subject})? share,
  }) : _directory = directory ?? getTemporaryDirectory,
       _share = share ?? _shareFiles;

  final RecordingRepository library;
  final IndexRepository index;

  /// Injected so the tests need neither a platform channel nor a share sheet.
  final Future<Directory> Function() _directory;
  final Future<void> Function(List<XFile> files, {String? subject}) _share;

  static Future<void> _shareFiles(
    List<XFile> files, {
    String? subject,
  }) async {
    await SharePlus.instance.share(ShareParams(files: files, subject: subject));
  }

  /// One recording, as a file the user can send somewhere.
  Future<Result<void>> exportRecording(int recordingId) async {
    try {
      final recording = await library.byId(recordingId);
      if (recording == null) {
        return const Err(
          AppFailure(FailureKind.notFound, 'That recording is no longer here.'),
        );
      }

      final markdown = renderRecordingMarkdown(
        recording: recording,
        segments: await library.segmentsOf(recordingId),
        notes: await library.notesOf(recordingId),
        speakers: await _speakers(),
      );

      final file = await _write(exportFileName(recording), markdown);
      await _share([XFile(file.path)], subject: recording.title);
      return const Ok(null);
    } on Object catch (error, stack) {
      logError('export', 'recording $recordingId failed', error, stack);
      return Err(
        AppFailure(
          FailureKind.io,
          "Couldn't write the export. Your recording is unchanged.",
          cause: error,
        ),
      );
    }
  }

  /// One recording's audio, as a single WAV handed to the share sheet.
  ///
  /// [onPrepared] is told the length and size before the file is written, so
  /// the caller can say what is coming — an hour is 115 MB, and a share sheet
  /// that takes a few seconds to appear should not be a mystery.
  Future<Result<void>> exportAudio(
    int recordingId, {
    void Function(AudioExportSize size)? onPrepared,
  }) async {
    try {
      final recording = await library.byId(recordingId);
      final audioPath = recording?.audioPath;
      if (recording == null) {
        return const Err(
          AppFailure(FailureKind.notFound, 'That recording is no longer here.'),
        );
      }
      final chunks = audioPath == null || !recording.audioRetained
          ? const <File>[]
          : await chunkFilesIn(Directory(audioPath));
      if (chunks.isEmpty) {
        return const Err(
          AppFailure(
            FailureKind.notFound,
            'The audio for this recording is no longer on this phone.',
          ),
        );
      }

      final silences = silenceFor(await library.segmentsOf(recordingId));
      var chunkBytes = 0;
      for (final chunk in chunks) {
        chunkBytes += (await chunk.length()) - 44;
      }
      final estimate = stitchedBytes(
        chunkDataBytes: chunkBytes,
        silences: silences,
      );
      onPrepared?.call(
        AudioExportSize(
          duration: Duration(
            microseconds: ((estimate - 44) ~/ 2) * 1000000 ~/ 16000,
          ),
          bytes: estimate,
        ),
      );

      final dir = await _exportDirectory();
      final out = p.join(dir.path, audioExportFileName(recording));
      final paths = [for (final chunk in chunks) chunk.path];
      // Off the root isolate: an hour is 115 MB through a byte loop, and the
      // snackbar announcing it should not stutter while it happens.
      await Isolate.run(
        () => stitchWav(chunkPaths: paths, silences: silences, outPath: out),
      );

      await _share([XFile(out, mimeType: 'audio/wav')], subject: recording.title);
      return const Ok(null);
    } on Object catch (error, stack) {
      logError('export', 'audio of recording $recordingId failed', error, stack);
      final full = error is FileSystemException && error.osError?.errorCode == 28;
      return Err(
        AppFailure(
          full ? FailureKind.storageFull : FailureKind.io,
          full
              ? 'There is not enough space on this phone to export the audio.'
              : "Couldn't export the audio. The recording is unchanged.",
          cause: error,
        ),
      );
    }
  }

  /// One index entry, with its aliases and every source it was built from.
  Future<Result<void>> exportWikiEntry(int entryId) async {
    try {
      final detail = await index.detail(entryId, mentionLimit: 1000);
      if (detail == null) {
        return const Err(
          AppFailure(FailureKind.notFound, 'That entry is no longer here.'),
        );
      }

      final markdown = renderWikiMarkdown(
        entry: detail.entry,
        aliases: detail.aliases,
        mentions: detail.mentions,
      );

      final file = await _write(
        wikiExportFileName(detail.entry),
        markdown,
      );
      await _share([XFile(file.path)], subject: detail.entry.canonicalName);
      return const Ok(null);
    } on Object catch (error, stack) {
      logError('export', 'entry $entryId failed', error, stack);
      return Err(
        AppFailure(
          FailureKind.io,
          "Couldn't write the export. Your entry is unchanged.",
          cause: error,
        ),
      );
    }
  }

  /// Everything: one file per recording, one per index entry.
  ///
  /// Written as a directory of files rather than one document, and rather than
  /// a zip. A folder of markdown is what every other tool can already read —
  /// which is the entire point of an escape hatch — and adding an archive
  /// format would mean a dependency whose only job is to make the escape
  /// hatch harder to open.
  ///
  /// [onProgress] reports `(done, total)`; a large archive is a background job
  /// with visible progress, the same shape as summaries and indexing.
  Future<Result<int>> exportArchive({
    void Function(int done, int total)? onProgress,
  }) async {
    try {
      final summaries = await library.watchAll().first;
      final entries = <WikiEntry>[
        for (final kind in WikiKind.values)
          ...await index.watchEntries({kind}).first,
      ];

      final total = summaries.length + entries.length;
      if (total == 0) {
        return const Err(
          AppFailure(FailureKind.notFound, 'There is nothing to export yet.'),
        );
      }

      final speakers = await _speakers();
      final root = await _exportDirectory();
      final files = <XFile>[];
      var done = 0;

      for (final summary in summaries) {
        final recording = summary.recording;
        final markdown = renderRecordingMarkdown(
          recording: recording,
          segments: await library.segmentsOf(recording.id),
          notes: await library.notesOf(recording.id),
          speakers: speakers,
        );
        files.add(
          XFile(
            (await _write(
              exportFileName(recording),
              markdown,
              root: root,
            )).path,
          ),
        );
        onProgress?.call(++done, total);
      }

      for (final entry in entries) {
        final detail = await index.detail(entry.id, mentionLimit: 1000);
        if (detail != null) {
          final markdown = renderWikiMarkdown(
            entry: detail.entry,
            aliases: detail.aliases,
            mentions: detail.mentions,
          );
          files.add(
            XFile(
              (await _write(
                wikiExportFileName(entry),
                markdown,
                root: root,
              )).path,
            ),
          );
        }
        onProgress?.call(++done, total);
      }

      await _share(files, subject: 'Minute recordings');
      return Ok(files.length);
    } on Object catch (error, stack) {
      logError('export', 'archive failed', error, stack);
      return Err(
        AppFailure(
          FailureKind.io,
          "Couldn't write the export. Your recordings are unchanged.",
          cause: error,
        ),
      );
    }
  }


  Future<Map<int, Speaker>> _speakers() async => {
    for (final profile in await library.speakerProfiles())
      profile.speaker.id: profile.speaker,
  };

  Future<Directory> _exportDirectory() async {
    final base = await _directory();
    final dir = Directory('${base.path}/minute-export');
    // Recreated each time. A stale file from a previous export would be shared
    // alongside the current one, and the user would have no way to tell which
    // is which.
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    return dir;
  }

  Future<File> _write(String name, String contents, {Directory? root}) async {
    final dir = root ?? await _exportDirectory();
    final file = File('${dir.path}/$name');
    await file.writeAsString(contents);
    return file;
  }
}
