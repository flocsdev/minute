import 'package:drift/drift.dart';
import 'package:minute/core/models/model_catalog.dart';

export 'package:minute/core/models/model_catalog.dart' show ModelKind;

/// Where a model file stands.
///
/// [downloaded] and [verified] are different states on purpose: the cheap
/// verification tier (byte count) is what `downloaded` means, and the expensive
/// one (streaming SHA-256) is what promotes it to `verified`
/// (`docs/eng/06-ported-logic.md` §7).
/// Persisted by name, so a value may be added but never renamed — the same
/// rule [ModelKind] carries, for the same reason.
enum ModelState {
  absent,
  downloading,
  downloaded,
  verified,
  corrupt,

  /// Intact on disk, and this build's engine cannot parse it.
  ///
  /// **Not [corrupt].** Corrupt deletes the file, because a bad download is
  /// worth nothing to anybody. This keeps it: the bytes are exactly right, and
  /// a later build with a newer llama.cpp will load them without the user
  /// paying for the download twice.
  unsupported,
}

/// What is on disk, as opposed to what this binary knows how to fetch.
///
/// The distinction matters. [modelCatalog] is const data compiled into the app —
/// a property of the build. This table is state about files in the application
/// support directory, and it is the only place [verifiedAt] can live. Without a
/// persisted `verifiedAt`, the SHA-256 pass over a 1.1 GB GGUF would run on
/// every launch; with it, the expensive tier runs exactly once.
///
/// Keyed by [ModelSpec.id] so a catalog entry and its on-disk state join without
/// a surrogate key.
@DataClassName('ModelRow')
class Models extends Table {
  /// Matches [ModelSpec.id].
  TextColumn get id => text()();

  TextColumn get kind => textEnum<ModelKind>()();

  /// Denormalized from the catalog so an entry removed from a later build still
  /// has a name in the storage list. A file the app no longer knows about still
  /// takes up space, and the user still needs to be able to delete it.
  TextColumn get displayName => text()();

  /// Directory under the models root, relative. Absolute paths do not survive
  /// an iOS app update — the container UUID changes.
  TextColumn get relPath => text()();

  IntColumn get expectedBytes => integer()();
  TextColumn get expectedSha256 => text()();

  /// Below this, the model is listed but marked unavailable on this device.
  IntColumn get minRamBytes => integer().nullable()();

  TextColumn get state => textEnum<ModelState>()();

  IntColumn get downloadedAt => integer().nullable()();

  /// When the full SHA-256 pass last succeeded. Null means it has never run.
  IntColumn get verifiedAt => integer().nullable()();

  /// Actual bytes on disk, which is what the storage breakdown adds up — not
  /// [expectedBytes], because a partial download occupies space too.
  IntColumn get sizeOnDisk => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
