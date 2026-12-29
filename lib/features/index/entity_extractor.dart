/// Turns one recording into entity candidates.
///
/// The LLM call is injected as a function rather than taken as a session, so
/// this class has no engine and no drift in it. In production the closure is an
/// `ExtractionSession`'s `complete`; in tests it is a list of canned strings. That is the whole reason the interesting rule in
/// here — the verbatim guard — is testable at all.
library;

import 'dart:collection';

import '../../core/db/database.dart' show WikiKind;
import '../../core/llm/local/local_llm_runtime.dart' show LlmInputTooLong;
import '../../core/logging.dart';
import 'extraction_prompt.dart';
import 'name_matching.dart';

/// Everything one recording contributes to the index.
class ExtractionInput {
  const ExtractionInput({
    required this.recordingId,
    required this.title,
    required this.startedAt,
    required this.segments,
    this.summaryText = '',
  });

  final int recordingId;
  final String title;
  final DateTime startedAt;
  final List<ExtractionSegment> segments;

  /// The summary and action items, when they exist. Extracted first because
  /// they are the densest names-and-owners text in the archive — a summary
  /// names who owns what in a paragraph, where the transcript takes an hour.
  final String summaryText;
}

/// A subject the extractor believes this recording is about.
///
/// Not yet an entry and not yet linked to one — [AliasResolver] decides that.
class EntityCandidate {
  const EntityCandidate({
    required this.kind,
    required this.surfaceName,
    required this.normalizedName,
    required this.recordingId,
    this.facts = const [],
    this.segmentId,
    this.speakerId,
    this.excerpt = '',
    this.startMs,
    this.mentions = 1,
  });

  final WikiKind kind;

  /// Exactly as written in the transcript. Never normalized for display — the
  /// entry's canonical name comes from here, and "correcting" it is how an
  /// index ends up confidently calling someone by a name they do not use.
  final String surfaceName;

  final String normalizedName;
  final int recordingId;

  /// Up to three clauses the model stated about this subject.
  final List<String> facts;

  final int? segmentId;

  /// Set only on candidates derived from a speaker attribution, never on ones
  /// the model produced. It is what lets the resolver bind an entry to a voice
  /// without asking, and it must not be inferable from text.
  final int? speakerId;

  final String excerpt;
  final int? startMs;

  /// Occurrences across this recording. Drives relevance and breaks ties when
  /// a merge suggestion has to pick which entry survives.
  final int mentions;

  /// Saturating at five: past a handful of mentions the difference between
  /// "central" and "very central" is not a distinction the UI makes.
  double get relevance => (mentions / 5).clamp(0.0, 1.0);

  EntityCandidate _mergedWith(EntityCandidate other) => EntityCandidate(
    kind: kind,
    surfaceName: surfaceName,
    normalizedName: normalizedName,
    recordingId: recordingId,
    facts: [
      ...facts,
      ...other.facts.where((f) => !facts.contains(f)),
    ].take(3).toList(),
    // Keep the first evidence found. Later chunks are later in the meeting,
    // and the first mention is where a subject gets introduced.
    segmentId: segmentId ?? other.segmentId,
    speakerId: speakerId ?? other.speakerId,
    excerpt: excerpt.isNotEmpty ? excerpt : other.excerpt,
    startMs: startMs ?? other.startMs,
    mentions: mentions + other.mentions,
  );
}

/// How much of a segment to keep as a quote.
const int _excerptChars = 160;

class EntityExtractor {
  EntityExtractor({
    required this.complete,
    this.maxChunkChars = 6000,
    this.maxTokensPerChunk = 384,
  });

  /// Runs one generation. Injected — see the library comment.
  final Future<String> Function(String chunk, {int maxTokens}) complete;

  final int maxChunkChars;
  final int maxTokensPerChunk;

  /// How many times [complete] was called on the last [extract]. Read by the
  /// service for logging, and by tests asserting the no-model path really uses
  /// no model.
  int lastCallCount = 0;

  Future<List<EntityCandidate>> extract(ExtractionInput input) async {
    lastCallCount = 0;
    final candidates = <String, EntityCandidate>{};

    void add(EntityCandidate candidate) {
      final key = '${candidate.kind.name}:${candidate.normalizedName}';
      final existing = candidates[key];
      candidates[key] = existing == null
          ? candidate
          : existing._mergedWith(candidate);
    }

    // 1. The free candidates. A speaker a person has named is a person, and
    //    establishing that costs no tokens. This is also the *entire* yield on
    //    the 4 GB tier, where `complete` is never called at all.
    for (final candidate in _fromSpeakers(input)) {
      add(candidate);
    }

    // 2. The summary first, then the transcript. Ordering matters only for
    //    which evidence is kept on a merge, and a summary's phrasing is the
    //    better excerpt.
    final pending = Queue<ExtractionChunk>.of([
      if (input.summaryText.trim().isNotEmpty)
        ExtractionChunk(body: input.summaryText.trim(), segments: const []),
      ...chunkTranscript(
        input.segments,
        maxChars: maxChunkChars,
        overlapSegments: 2,
      ),
    ]);

    while (pending.isNotEmpty) {
      final chunk = pending.removeFirst();
      final prompt = renderChunk(
        title: input.title,
        startedAt: input.startedAt,
        body: chunk.body,
      );

      // Sequentially, never concurrently. `InferenceScheduler.withLlm`
      // serializes anyway, so parallelism here would only build a queue — and
      // it would do it while holding N prompts in memory on the tier least able
      // to spare it.
      final String raw;
      try {
        raw = await complete(prompt, maxTokens: maxTokensPerChunk);
      } on LlmInputTooLong {
        // The window was sized in characters, and this text is denser than
        // that guess. Read again in halves, down to a single utterance.
        final half = chunk.segments.length ~/ 2;
        if (half == 0) {
          logWarning('index', 'skipped an excerpt too long to read');
          continue;
        }
        pending
          ..addFirst(ExtractionChunk.of(chunk.segments.sublist(half)))
          ..addFirst(ExtractionChunk.of(chunk.segments.sublist(0, half)));
        continue;
      }
      lastCallCount++;

      for (final entity in parseEntities(raw)) {
        final candidate = _candidateFor(entity, chunk, input);
        if (candidate != null) add(candidate);
      }
    }

    return candidates.values.toList();
  }

  /// Speaker attributions, which are facts rather than guesses.
  Iterable<EntityCandidate> _fromSpeakers(ExtractionInput input) {
    final seen = <int>{};
    final out = <EntityCandidate>[];
    for (final segment in input.segments) {
      final id = segment.speakerId;
      final name = segment.speakerName;
      if (id == null || name == null || name.trim().isEmpty) continue;
      if (!seen.add(id)) continue;

      out.add(
        EntityCandidate(
          kind: WikiKind.person,
          surfaceName: name.trim(),
          normalizedName: normalizeName(name),
          recordingId: input.recordingId,
          segmentId: segment.id,
          speakerId: id,
          excerpt: _excerpt(segment.text),
          startMs: segment.startMs,
        ),
      );
    }
    return out;
  }

  /// Attaches evidence to a parsed subject, or rejects it.
  ///
  /// **This is the hallucination guard, and it is the highest-value rule in the
  /// file.** A small model asked to extract names will, reliably, produce a
  /// plausible name that was never said — completing "Maya" to "Maya Okonkwo",
  /// or supplying the project it assumes a team like this would have. The
  /// schema cannot catch it: an invented name is perfectly well-formed.
  ///
  /// Requiring the surface form to appear in the chunk that produced it is
  /// free, deterministic, and unit-testable, and it removes the entire class.
  /// The cost is real and accepted: a name the model correctly expanded from
  /// context is dropped too. That is the right trade for a product whose claim
  /// is an honest record — a missing entry is a gap, an invented one is a lie.
  EntityCandidate? _candidateFor(
    ParsedEntity entity,
    ExtractionChunk chunk,
    ExtractionInput input,
  ) {
    final haystack = chunk.body.toLowerCase();
    final needle = entity.name.toLowerCase();
    if (!haystack.contains(needle)) return null;

    // Cite the first segment that actually contains the name. A chunk built
    // from a summary has no segments, and a recording-level link is the honest
    // answer there rather than an arbitrary segment.
    ExtractionSegment? evidence;
    for (final segment in chunk.segments) {
      if (segment.text.toLowerCase().contains(needle)) {
        evidence = segment;
        break;
      }
    }

    return EntityCandidate(
      kind: entity.kind,
      surfaceName: entity.name,
      normalizedName: normalizeName(entity.name),
      recordingId: input.recordingId,
      facts: entity.fact.isEmpty ? const [] : [entity.fact],
      segmentId: evidence?.id,
      excerpt: _excerpt(evidence?.text ?? entity.fact),
      startMs: evidence?.startMs,
    );
  }
}

/// Trims to [_excerptChars] at a word boundary.
String _excerpt(String text) {
  final trimmed = text.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (trimmed.length <= _excerptChars) return trimmed;

  final cut = trimmed.substring(0, _excerptChars);
  final lastSpace = cut.lastIndexOf(' ');
  // A single word longer than the budget has no boundary to break on; cutting
  // mid-word beats returning nothing.
  return '${lastSpace > 40 ? cut.substring(0, lastSpace) : cut}…';
}
