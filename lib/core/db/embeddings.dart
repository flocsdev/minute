/// Float32 embedding ↔ BLOB conversion.
///
/// Speaker embeddings are stored as a raw little-endian float32 BLOB — 768
/// bytes for a 192-dim CAM++ vector, where JSON would be several kilobytes and
/// unusable at scale (decision D3).
///
/// Nothing writes embeddings until Phase 3, but the decode path has a device-
/// dependent crash in it and this is the cheap moment to pin it down with a
/// test rather than the expensive one.
library;

import 'dart:typed_data';

/// Views [v] as bytes. No copy: the returned list aliases the input's buffer.
Uint8List encodeEmbedding(Float32List v) =>
    Uint8List.view(v.buffer, v.offsetInBytes, v.lengthInBytes);

/// Reads a float32 vector back out of a BLOB.
///
/// The `Uint8List.fromList` copy is **required**, not redundant. SQLite returns
/// blobs whose backing buffer may not be 4-byte aligned, and
/// `Float32List.view` on an unaligned buffer throws at runtime — on some
/// devices and not others, which makes it a miserable bug to find in the field.
/// Copying into a fresh list guarantees alignment.
Float32List decodeEmbedding(Uint8List b) =>
    Float32List.view(Uint8List.fromList(b).buffer);
