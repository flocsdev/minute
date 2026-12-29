/// Opening the database.
///
/// Hand-rolled rather than using `drift_flutter`, whose latest release is
/// `0.6.0+eol` and which still depends on `sqlite3_flutter_libs`
/// (`docs/eng/05-data-layer.md` §1). `package:sqlite3` 3.5.0 compiles SQLite
/// from source through Dart's build hooks with `SQLITE_ENABLE_FTS5` on by
/// default, so there is nothing to configure and nothing to bundle.
library;

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/common.dart';

/// Where the database file lives on a device.
///
/// Application Support, not Documents: Documents is user-visible and
/// iCloud-backed on iOS, and recordings should not silently sync to a cloud the
/// privacy claim says they don't (decision D5).
Future<File> databaseFile() async {
  final dir = await getApplicationSupportDirectory();
  return File(p.join(dir.path, 'minute.sqlite'));
}

/// The production connection.
///
/// `createInBackground` puts every statement on its own isolate, which is what
/// keeps SQL off the UI isolate for free.
LazyDatabase openConnection() => LazyDatabase(() async {
  final file = await databaseFile();
  await file.parent.create(recursive: true);
  return NativeDatabase.createInBackground(file, setup: applyPragmas);
});

/// Pragmas applied to every connection, including the ones tests open.
///
/// `foreign_keys` is per-connection, not per-database, which is why it is also
/// re-asserted in `beforeOpen` — the two run on different occasions and both
/// are needed.
void applyPragmas(CommonDatabase db) {
  db.execute('PRAGMA journal_mode = WAL;');
  db.execute('PRAGMA foreign_keys = ON;');
  db.execute('PRAGMA synchronous = NORMAL;');
}
