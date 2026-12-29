/// Which colour each voice in a recording gets, on every screen that draws it.
library;

/// Each speaker's place in the order they first spoke, by database id.
///
/// [speakerIds] is who said each line, in time order, with null for a line
/// nobody could be matched to.
///
/// Colour goes by this and not by the id. Ids are handed out across the whole
/// archive, so the same two people would be two other colours in their next
/// meeting. First to speak is stable within a recording, and it is how a strip
/// is read: the first block is the first person.
Map<int, int> speakerOrder(Iterable<int?> speakerIds) {
  final order = <int, int>{};
  for (final id in speakerIds) {
    if (id != null) order.putIfAbsent(id, () => order.length);
  }
  return order;
}
