/// How much the agent loop may do.
///
/// Every number the loop depends on derives from [AgentTier.contextTokens], so
/// changing the budget is one changed value rather than an audit of magic
/// numbers scattered across three files.
library;

import '../../core/memory_probe.dart';

class AgentTier {
  const AgentTier({
    required this.id,
    required this.contextTokens,
    required this.maxIterations,
    required this.toolNames,
  });

  /// ≥8 GB. The full loop.
  static const AgentTier full = AgentTier(
    id: 'full',
    contextTokens: 8192,
    maxIterations: 15,
    toolNames: {'search', 'grep', 'read_file', 'list_dir'},
  );

  /// 6 GB. Fewer iterations, and the two tools that answer most questions.
  static const AgentTier limited = AgentTier(
    id: 'limited',
    contextTokens: 4096,
    maxIterations: 6,
    toolNames: {'search', 'read_file'},
  );

  final String id;

  /// The conversation budget. Everything below is computed from it.
  final int contextTokens;

  final int maxIterations;
  final Set<String> toolNames;

  /// Ceiling for a tool result early in the run, in characters.
  ///
  /// Roughly four characters per token, and a quarter of the window spent on
  /// the first two results still leaves room for the rest.
  int get earlyResultChars => (contextTokens * 4 * 0.06).round();

  /// Ceiling for a tool result once the conversation is long.
  ///
  /// The taper is what makes the iteration cap reachable at all: a flat 4000
  /// characters per result overflows an 8192 window at around iteration seven.
  int get lateResultChars => (contextTokens * 4 * 0.024).round();

  /// How many results get [earlyResultChars] before the taper applies.
  static const int generousResults = 2;

  /// The budget for one tool result at [index] (0-based) in the run.
  int resultBudget(int index) =>
      index < generousResults ? earlyResultChars : lateResultChars;

  /// Rough token cost of the whole run at the iteration cap, for the arithmetic
  /// test. Four characters per token is the usual English approximation.
  int estimatedPeakTokens({required int systemChars, required int answerTokens}) {
    var chars = systemChars;
    for (var i = 0; i < maxIterations; i++) {
      chars += resultBudget(i);
    }
    return (chars / 4).round() + answerTokens;
  }

  /// Whether the run fits, with headroom for the answer itself.
  bool fits({required int systemChars, int answerTokens = 512}) =>
      estimatedPeakTokens(
        systemChars: systemChars,
        answerTokens: answerTokens,
      ) <=
      contextTokens;

  static AgentTier? forResidency(ResidencyTier residency) =>
      switch (residency) {
        ResidencyTier.coResident => full,
        ResidencyTier.sequential => limited,
        // 4 GB gets no local agent at all: FTS5 keyword search and the
        // online routes instead (`docs/eng/03-ml-stack.md` §2.4).
        ResidencyTier.none => null,
      };
}
