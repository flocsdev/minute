/// A model as its provider lists it.
///
/// Minute names no online model itself: which there are, what they are called
/// and how old they are is the provider's to say, and changes without an update
/// of the app. What a provider does not say stays null, and is never guessed
/// from a name.
library;

class ListedModel {
  const ListedModel({
    required this.id,
    this.name,
    this.releasedAt,
    this.callsTools,
  });

  /// Reads one entry of a list, or gives null for one that cannot be used here.
  ///
  /// [isDated] is whether this provider's `created` is about the model. On a
  /// server somebody runs it is not: Ollama gives the day the file was pulled,
  /// and llama.cpp the moment of the request.
  static ListedModel? parse(Object? entry, {required bool isDated}) {
    if (entry is! Map || !_answersChat(entry['endpoints'])) return null;
    final id = entry['id'];
    if (id is! String || id.isEmpty) return null;
    final name = entry['display_name'] ?? entry['name'];
    return ListedModel(
      id: id,
      name: name is String && name.trim().isNotEmpty && name != id
          ? name.trim()
          : null,
      releasedAt: isDated
          ? _date(entry['created_at'] ?? entry['created'])
          : null,
      callsTools: switch (entry['supported_parameters']) {
        final List<Object?> supported => supported.contains('tools'),
        _ => null,
      },
    );
  }

  /// What the provider asks for it by.
  final String id;

  /// Who made it, on OpenRouter: the part of its [id] before the slash. Null for
  /// an id that is only another name for whichever model is the latest, which
  /// OpenRouter starts with a `~`.
  String? get maker {
    final slash = id.indexOf('/');
    return slash < 1 || id.startsWith('~') ? null : id.substring(0, slash);
  }

  /// What it calls it, where that is not the [id].
  final String? name;

  /// In UTC, and only the day of it means anything. OpenRouter gives the day it
  /// began to offer the model.
  final DateTime? releasedAt;

  /// Whether it can use tools, which Ask looks things up with. Null when the
  /// provider does not say.
  final bool? callsTools;

  /// OpenRouter says which of its paths serve a model. Its batch variants are
  /// not answered over the one Minute uses.
  static bool _answersChat(Object? endpoints) =>
      endpoints is! List ||
      endpoints.any((path) => '$path'.endsWith('/chat/completions'));

  /// An RFC 3339 date, or seconds since the epoch. The epoch itself is how
  /// Anthropic says that it does not know.
  static DateTime? _date(Object? raw) {
    final date = switch (raw) {
      final String text => DateTime.tryParse(text)?.toUtc(),
      final num seconds => DateTime.fromMillisecondsSinceEpoch(
        (seconds * 1000).round(),
        isUtc: true,
      ),
      _ => null,
    };
    return date == null || date.year <= 1970 ? null : date;
  }
}

extension ListedModels on List<ListedModel> {
  /// The newest first. Those without a date come last, and they and models of
  /// one date stay in the order they were sent in.
  List<ListedModel> get newestFirst {
    final sent = indexed.toList()
      ..sort((a, b) {
        final byDate = switch ((a.$2.releasedAt, b.$2.releasedAt)) {
          (final ours?, final theirs?) => theirs.compareTo(ours),
          (null, null) => 0,
          (null, _) => 1,
          (_, null) => -1,
        };
        return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
      });
    return [for (final (_, model) in sent) model];
  }

  ListedModel? withId(String? id) {
    for (final model in this) {
      if (model.id == id) return model;
    }
    return null;
  }

  /// How many were released after the one called [id], of those by [maker] when
  /// one is given. None when its date is not known.
  int newerThan(String id, {String? maker}) {
    final date = withId(id)?.releasedAt;
    if (date == null) return 0;
    return where(
      (model) =>
          (model.releasedAt?.isAfter(date) ?? false) &&
          (maker == null || model.maker == maker),
    ).length;
  }
}
