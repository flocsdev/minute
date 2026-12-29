/// A copy of the archive's database, beside the one the app is using.
///
/// Both directions need to change a copy before it goes anywhere: a backup
/// leaves out what was deleted, and a restore fits the archive to this phone.
library;

import 'dart:io';

import 'package:drift/native.dart';

import '../../core/db/connection.dart';
import '../../core/db/database.dart';

/// Opens [file], brings its schema up to date, runs [body], and leaves one
/// complete file behind with nothing beside it.
///
/// The live database is this file and a write-ahead log. A copy is moved and
/// encrypted as a file, so the log has to be folded in first.
Future<T> withDetachedDatabase<T>(
  File file,
  Future<T> Function(AppDatabase database) body,
) async {
  final database = _DetachedDatabase(
    NativeDatabase.createInBackground(file, setup: applyPragmas),
  );
  try {
    final result = await body(database);
    final mode = await database
        .customSelect('PRAGMA journal_mode = DELETE')
        .getSingle();
    if (mode.data.values.single != 'delete') {
      throw StateError('the copy still has a write-ahead log');
    }
    return result;
  } finally {
    await database.close();
  }
}

/// A type of its own, because drift warns about a second database of one type.
/// It means two connections to one file, and these are two files.
class _DetachedDatabase extends AppDatabase {
  _DetachedDatabase(super.executor);
}
