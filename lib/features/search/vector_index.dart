/// The archive's vectors, held in a worker isolate and searched there.
///
/// Brute force over every passage (`vector_math.dart`): at a few thousand
/// passages it is a few milliseconds, and at sixty thousand it is tens — which
/// would be a dropped frame or two if it ran on the UI isolate while the Ask
/// screen is animating its steps. So the matrix lives in a long-lived worker
/// and only the query vector and the top-k cross the port per search.
///
/// The root isolate keeps the worker current. Before each search it asks the
/// database for a fingerprint of the active vector space (row count, highest
/// id); new rows only — the common case, a recording just embedded — are sent
/// as a delta, and anything else (a recording re-embedded or purged, a model
/// switch) reloads the space. Rows cross as `TransferableTypedData`, which
/// moves the buffer rather than copying it.
///
/// Location-agnostic like every isolate here: no Riverpod, no Flutter, ports
/// only (`docs/eng/02-architecture.md` §4 rule 7).
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import '../../core/logging.dart';
import 'embedding_repository.dart';
import 'semantic_search.dart';
import 'vector_math.dart';

class IsolatePassageIndex implements PassageIndex {
  IsolatePassageIndex(this._repository);

  final EmbeddingRepository _repository;

  Isolate? _isolate;
  SendPort? _worker;
  Future<SendPort>? _starting;

  String? _loadedKey;
  ({int count, int maxId})? _loaded;

  /// Serialises syncs, so two questions in a row do not both reload.
  Future<void> _sync = Future<void>.value();

  @override
  Future<List<PassageMatch>> nearest(
    Float32List query,
    int limit, {
    required String key,
    Set<int> excludeRecordings = const {},
  }) async {
    final (modelId, dim) = _parseKey(key);
    if (dim == null) return const [];

    final synced = _sync.then((_) => _syncSpace(key, modelId, dim));
    _sync = synced.catchError((Object _) {});
    await synced;
    if ((_loaded?.count ?? 0) == 0) return const [];

    final worker = await _workerPort();
    final reply = ReceivePort();
    worker.send(
      _Search(
        reply.sendPort,
        key,
        query,
        limit,
        Int64List.fromList(excludeRecordings.toList()),
      ),
    );
    final started = DateTime.now();
    final result = await reply.first as _Found;
    reply.close();
    final elapsed = DateTime.now().difference(started).inMilliseconds;
    if (elapsed > 50) {
      // The measurement that would justify int8 vectors or an index
      // (`docs/eng/11-semantic-search-plan.md` §2, step 5).
      logWarning(
        'search',
        'vector search took $elapsed ms over ${_loaded?.count} passages',
      );
    }
    return [
      for (var i = 0; i < result.scores.length; i++)
        PassageMatch(_decodeRef(result.refs, i), result.scores[i]),
    ];
  }

  Future<void> _syncSpace(String key, String modelId, int dim) async {
    final now = await _repository.fingerprint(modelId, dim);
    final loaded = _loaded;
    if (key == _loadedKey && loaded != null && loaded == now) return;

    // Only new rows since the last load: append them. Anything else — fewer
    // rows, or rows replaced under the same count — reload the space.
    final appendable =
        key == _loadedKey &&
        loaded != null &&
        now.maxId > loaded.maxId &&
        now.count > loaded.count;
    final rows = await _repository.passagesAfter(
      modelId,
      dim,
      afterId: appendable ? loaded.maxId : 0,
    );
    final reset = !appendable;
    if (appendable && loaded.count + rows.length != now.count) {
      // Rows were deleted as well as added; the delta is not the whole story.
      return _reload(key, modelId, dim);
    }
    await _send(key, dim, rows, reset: reset);
    _loadedKey = key;
    _loaded = now;
  }

  Future<void> _reload(String key, String modelId, int dim) async {
    final rows = await _repository.passagesAfter(modelId, dim);
    await _send(key, dim, rows, reset: true);
    _loadedKey = key;
    _loaded = await _repository.fingerprint(modelId, dim);
  }

  Future<void> _send(
    String key,
    int dim,
    List<StoredPassage> rows, {
    required bool reset,
  }) async {
    final matrix = Float32List(rows.length * dim);
    final refs = Int64List(rows.length * _refWidth);
    for (final (i, (ref, vector)) in rows.indexed) {
      if (vector.length != dim) continue;
      matrix.setRange(i * dim, (i + 1) * dim, vector);
      _encodeRef(refs, i, ref);
    }
    final worker = await _workerPort();
    final reply = ReceivePort();
    worker.send(
      _Load(
        reply.sendPort,
        key,
        dim,
        reset,
        TransferableTypedData.fromList([matrix]),
        TransferableTypedData.fromList([refs]),
      ),
    );
    await reply.first;
    reply.close();
  }

  Future<SendPort> _workerPort() {
    final worker = _worker;
    if (worker != null) return Future.value(worker);
    return _starting ??= () async {
      final ready = ReceivePort();
      _isolate = await Isolate.spawn(
        _indexWorker,
        ready.sendPort,
        debugName: 'minute.search_index',
      );
      final port = await ready.first as SendPort;
      ready.close();
      _worker = port;
      return port;
    }();
  }

  Future<void> dispose() async {
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _worker = null;
    _starting = null;
    _loaded = null;
    _loadedKey = null;
  }
}

/// `modelId@dim` → (modelId, dim).
(String, int?) _parseKey(String key) {
  final at = key.lastIndexOf('@');
  if (at <= 0) return (key, null);
  return (key.substring(0, at), int.tryParse(key.substring(at + 1)));
}

// ── The wire format ─────────────────────────────────────────────────────────

const int _refWidth = 5;
const int _none = -1;

void _encodeRef(Int64List out, int row, PassageRef ref) {
  final at = row * _refWidth;
  out[at] = ref.id;
  out[at + 1] = ref.recordingId;
  out[at + 2] = ref.fromSegmentId ?? _none;
  out[at + 3] = ref.toSegmentId ?? _none;
  out[at + 4] = ref.noteId ?? _none;
}

PassageRef _decodeRef(Int64List refs, int row) {
  final at = row * _refWidth;
  int? orNull(int value) => value == _none ? null : value;
  return PassageRef(
    id: refs[at],
    recordingId: refs[at + 1],
    fromSegmentId: orNull(refs[at + 2]),
    toSegmentId: orNull(refs[at + 3]),
    noteId: orNull(refs[at + 4]),
  );
}

final class _Load {
  const _Load(
    this.reply,
    this.key,
    this.dim,
    this.reset,
    this.matrix,
    this.refs,
  );

  final SendPort reply;
  final String key;
  final int dim;
  final bool reset;
  final TransferableTypedData matrix;
  final TransferableTypedData refs;
}

final class _Search {
  const _Search(this.reply, this.key, this.query, this.limit, this.exclude);

  final SendPort reply;
  final String key;
  final Float32List query;
  final int limit;
  final Int64List exclude;
}

final class _Found {
  const _Found(this.refs, this.scores);

  final Int64List refs;
  final Float64List scores;
}

// ── The worker ──────────────────────────────────────────────────────────────

class _Space {
  _Space(this.dim);

  final int dim;
  Float32List matrix = Float32List(0);
  Int64List refs = Int64List(0);

  int get length => refs.length ~/ _refWidth;

  void append(Float32List rows, Int64List rowRefs) {
    matrix = Float32List(matrix.length + rows.length)
      ..setRange(0, matrix.length, matrix)
      ..setRange(matrix.length, matrix.length + rows.length, rows);
    refs = Int64List(refs.length + rowRefs.length)
      ..setRange(0, refs.length, refs)
      ..setRange(refs.length, refs.length + rowRefs.length, rowRefs);
  }
}

@pragma('vm:entry-point')
void _indexWorker(SendPort ready) {
  final inbox = ReceivePort();
  ready.send(inbox.sendPort);
  final spaces = <String, _Space>{};

  inbox.listen((message) {
    switch (message) {
      case _Load():
        final rows = message.matrix.materialize().asFloat32List();
        final rowRefs = message.refs.materialize().asInt64List();
        // One space at a time: a model switch makes the old one dead weight.
        if (message.reset || !spaces.containsKey(message.key)) {
          spaces
            ..clear()
            ..[message.key] = _Space(message.dim);
        }
        spaces[message.key]!.append(rows, rowRefs);
        message.reply.send(true);
      case _Search():
        final space = spaces[message.key];
        if (space == null || space.length == 0) {
          message.reply.send(_Found(Int64List(0), Float64List(0)));
          return;
        }
        // Straight over the packed arrays: decoding every reference into an
        // object per search would allocate the whole archive each question.
        final excluded = message.exclude.toSet();
        final matches = message.query.length != space.dim
            ? const <ScoredRow>[]
            : topK(
                space.matrix,
                message.query,
                message.limit,
                accept: excluded.isEmpty
                    ? null
                    : (row) =>
                          !excluded.contains(space.refs[row * _refWidth + 1]),
              );
        final refs = Int64List(matches.length * _refWidth);
        final scores = Float64List(matches.length);
        for (final (i, (:row, :score)) in matches.indexed) {
          refs.setRange(
            i * _refWidth,
            (i + 1) * _refWidth,
            space.refs,
            row * _refWidth,
          );
          scores[i] = score;
        }
        message.reply.send(_Found(refs, scores));
    }
  });
}
