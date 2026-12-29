/// What a follow-up question is given of the thread before it.
///
/// Both routes get the same shape — the last couple of questions with their
/// answers, cut short — so switching route does not switch what a follow-up
/// can see. It is deliberately small. On the local route every character here
/// is prefilled before the first word of the answer (see
/// `archiveContextBudgetChars`), and an earlier answer is the model's reading
/// of the archive, not the archive: it says what "her" and "that" refer to, and
/// the excerpts still have to carry the facts.
library;

/// An earlier question in the thread and the answer it got.
class PriorTurn {
  const PriorTurn({required this.question, required this.answer});

  final String question;
  final String answer;
}

/// How many earlier turns a follow-up sees.
const int priorTurnLimit = 2;

/// How much of each earlier answer it sees.
const int priorAnswerChars = 600;

/// The earlier turns as the prompt shows them, oldest first, or empty.
String renderPriorTurns(
  List<PriorTurn> history, {
  int maxTurns = priorTurnLimit,
  int maxAnswerChars = priorAnswerChars,
}) {
  final recent = history.length <= maxTurns
      ? history
      : history.sublist(history.length - maxTurns);
  return [
    for (final turn in recent)
      'Q: ${_oneLine(turn.question)}\n'
          'A: ${_clip(_oneLine(turn.answer), maxAnswerChars)}',
  ].join('\n\n');
}

/// `path:line` references in an answer, in the order written.
///
/// A follow-up re-reads them: "what else did she say about that" is a question
/// about the place the last answer came from. What the Ask screen makes of them
/// is `cited_answer.dart`.
List<String> citationsIn(String answer) => [
  for (final match in _citationPattern.allMatches(answer)) match.group(0)!,
];

final RegExp _citationPattern = RegExp(
  r'/?(?:recordings|notes|wiki)/[^\s:()\[\]]+\.md:\d+',
);

String _oneLine(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

String _clip(String text, int limit) =>
    text.length <= limit ? text : '${text.substring(0, limit).trimRight()}…';
