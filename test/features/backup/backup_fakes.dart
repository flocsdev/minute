/// A backup and a restore that do what a test tells them to, and touch no disk.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:minute/app/bootstrap.dart';
import 'package:minute/core/result.dart';
import 'package:minute/features/backup/backup_controller.dart';
import 'package:minute/features/backup/backup_format.dart';
import 'package:minute/features/backup/backup_job.dart';
import 'package:minute/features/backup/backup_outlet.dart';
import 'package:minute/features/backup/backup_service.dart';
import 'package:minute/features/backup/restore_service.dart';
import 'package:minute/features/capture/background/foreground_service_host.dart';
import 'package:minute/features/capture/background/recording_keep_alive.dart';
import 'package:minute/features/capture/capture_controller.dart';
import 'package:minute/features/import/import_providers.dart';
import 'package:minute/features/import/import_queue.dart';

const int mb = 1 << 20;

final manifest = BackupManifest(
  schemaVersion: 12,
  createdAt: DateTime(2026, 12, 12, 21, 40),
  includesAudio: true,
  recordings: 38,
  totalBytes: 400 * mb,
);

/// Made, and kept under a name the phone reports.
MadeBackup madeBackup({
  String? name = 'Minute backup 2026-12-12.minutebackup',
  bool onThisPhone = false,
}) => MadeBackup(
  at: DateTime(2026, 12, 12, 21, 40),
  saved: SavedBackup(name: name, onThisPhone: onThisPhone),
);

class FakeBackupService implements BackupService {
  FakeBackupService({
    this.size = const ArchiveSize(
      recordings: 42,
      databaseBytes: 18 * mb,
      audioBytes: 412 * mb,
    ),
    this.outcome,
  });

  final ArchiveSize? size;

  /// How making one ends, at once. Null leaves it to [result].
  final Result<MadeBackup?>? outcome;

  /// Held open until the test completes it. Made when first used, so that it
  /// belongs to the test's clock and not to `setUp`'s.
  late final result = Completer<Result<MadeBackup?>>();
  final List<({String passphrase, bool includeAudio})> made = [];
  BackupStepProgress? report;
  CancelSignal? cancel;

  @override
  Future<ArchiveSize?> measure() async => size;

  @override
  Future<Result<MadeBackup?>> make({
    required String passphrase,
    required bool includeAudio,
    BackupStepProgress? onProgress,
    CancelSignal? cancel,
  }) {
    made.add((passphrase: passphrase, includeAudio: includeAudio));
    report = onProgress;
    this.cancel = cancel;
    final outcome = this.outcome;
    return outcome == null ? result.future : Future.value(outcome);
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// As [RestoreService] words it: damage in the first piece of a file looks the
/// same as a wrong passphrase.
const wrongPassphrase =
    'That passphrase does not open this backup. If you are sure it is the '
    'right one, the file is damaged.';

class FakeRestoreService implements RestoreService {
  FakeRestoreService({this.picked, this.opens = 'correct horse'});

  /// What the picker answers. A file, unless the test says otherwise.
  Result<File?>? picked;
  final String opens;

  /// Held open until the test completes it, and late as in the other.
  late final staged = Completer<Result<void>>();
  int picks = 0;
  int abandoned = 0;
  int stagings = 0;
  void Function(int done, int total)? report;
  CancelSignal? cancel;

  @override
  Future<Result<File?>> pick() async {
    picks++;
    return picked ?? Ok(File('/nowhere/a.minutebackup'));
  }

  @override
  Future<Result<BackupManifest>> open(File file, String passphrase) async =>
      passphrase == opens
      ? Ok(manifest)
      : const Err(AppFailure(FailureKind.io, wrongPassphrase));

  @override
  Future<Result<void>> stage(
    File file,
    String passphrase,
    BackupManifest manifest, {
    void Function(int done, int total)? onProgress,
    CancelSignal? cancel,
  }) {
    stagings++;
    report = onProgress;
    this.cancel = cancel;
    return staged.future;
  }

  @override
  Future<void> abandon() async => abandoned++;

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeCapture extends CaptureController {
  FakeCapture(this._state);
  final RecordUiState _state;

  @override
  RecordUiState build() => _state;
}

class FakeImports extends ImportController {
  FakeImports(this._jobs);
  final List<ImportJob> _jobs;

  @override
  List<ImportJob> build() => _jobs;
}

class _NoKeepAlive implements ProcessingKeepAlive {
  @override
  Future<void> acquire() async {}

  @override
  Future<void> release() async {}
}

class _NoService implements ServiceControl {
  @override
  Object? noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// What the Backup screen does, without a phone under it.
List<Override> backupOverrides({
  FakeBackupService? backup,
  FakeRestoreService? restore,
}) => [
  backupServiceProvider.overrideWithValue(backup ?? FakeBackupService()),
  restoreServiceProvider.overrideWithValue(restore ?? FakeRestoreService()),
  processingKeepAliveProvider.overrideWithValue(_NoKeepAlive()),
  foregroundServiceHostProvider.overrideWith(
    (ref) => ForegroundServiceHost(_NoService()),
  ),
];

/// Preferences that know of one backup, or of none.
Preferences backedUp(DateTime? at) => Preferences({
  if (at != null) PreferenceKey.lastBackupAt: '${at.millisecondsSinceEpoch}',
});
