import 'package:drift/drift.dart';

/// A voice the archive has learned to recognize.
///
/// The row is a **suggestion**, not a fact. Everything here can be renamed,
/// merged, or ignored by the user, and the transcript says `Recognized Voice 3`
/// rather than inventing a name (`docs/eng/06-ported-logic.md` §5).
///
/// [embeddingModelId] is the field that earns its keep on the day the embedder
/// changes. Without it, profiles built by CAM++ would be silently compared
/// against vectors from a different model in a different space — every distance
/// meaningless, and nothing to indicate it. With it, a swap invalidates rather
/// than corrupts (decision D3).
@DataClassName('SpeakerRow')
class Speakers extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get uuid => text().unique()();

  /// Null until the resolver enrols one or the user types one. The UI treats a
  /// generated `Recognized Voice N` differently from a name a person chose.
  TextColumn get displayName => text().nullable()();

  /// The device's owner. Reserved for the "Me" attribution; nothing sets it
  /// yet, and guessing which voice is the user's from audio alone is not
  /// something this app should do silently.
  BoolColumn get isSelf => boolean().withDefault(const Constant(false))();

  /// How many segments have been folded into [embedding]. Weights the running
  /// average so an established voice is not dragged by one noisy sample.
  IntColumn get updateCount => integer().withDefault(const Constant(1))();

  /// Raw little-endian float32 — 768 bytes for 192 dimensions, where JSON
  /// would be several kilobytes and unusable at scale (decision D3).
  ///
  /// Empty when every recording it was learned from has been purged and lines
  /// elsewhere still carry the name. An empty one matches nobody.
  BlobColumn get embedding => blob()();

  IntColumn get embeddingDim => integer()();

  /// Which model produced [embedding]. See the class comment.
  TextColumn get embeddingModelId => text()();

  IntColumn get createdAt => integer()();
  IntColumn get lastSeenAt => integer()();
}
