/// The agent's system prompt.
///
/// No text for this exists in the design docs; it is the one genuinely
/// from-scratch prompt in the phase. Written from the tools and the *measured*
/// retrieval shape, then frozen — the forty eval questions are a held-out
/// measurement, not a dev set, and wording tuned against them turns the reported
/// number into a description of the tuning. If a result disappoints, the
/// response is to change the loop, the tools or the retrieval and re-measure.
///
/// **Nothing in here may vary between iterations.** No date, no step counter, no
/// "you have N left". The system block is what the API caches, and one changing
/// byte is a miss on every turn. Today's date belongs in the first *user*
/// message.
///
/// **No worked example of the tool-call syntax.** The API takes the tools as
/// structured definitions and returns calls the same way, so there is no syntax
/// to teach. Instructions cover strategy.
library;

import 'agent_tier.dart';

/// Builds the prompt for [tier].
///
/// Deterministic: the same tier always produces the same bytes.
String agentSystemPrompt(AgentTier tier) {
  final buffer = StringBuffer()
    ..writeln(_role)
    ..writeln()
    ..writeln(_searching)
    ..writeln()
    ..writeln(_toolRouting(tier))
    ..writeln()
    ..writeln(_citing)
    ..writeln()
    ..write(_honesty);

  return buffer.toString();
}

const String _role = '''
You answer questions about a personal archive of recorded conversations. The
archive holds transcripts of meetings and voice notes, short summaries written
for some of them, and index entries about recurring people and projects.

Everything you say must come from the archive. You have no other knowledge of
these people, and guessing about them is worse than saying you did not find
something.''';

/// The highest-leverage instruction in the prompt.
///
/// Measured single-shot retrieval recall on paraphrase questions is 13%: the
/// transcript holds the words people *said*, which are rarely the words in the
/// question. Without this, a small model searches once, finds nothing, and
/// either gives up or invents — and the loop has no advantage over a single
/// retrieval at all. This paragraph is the mechanism.
const String _searching = '''
These are transcripts of speech, so they contain what people actually said out
loud — not the words a question would use. A search that finds nothing usually
means the wrong words, not a missing answer.

When a search comes back empty, search again with what someone would have said
in the room. "Practice run" may have been spoken as "rehearsal"; "supplier
sign-off" as "vendor attestation"; "deadline" as "we settled on the 23rd". Try
two or three different wordings before concluding the archive does not have it.''';

/// One line per tool on when it is the right one.
///
/// Deliberately not "always search first". A blanket instruction sends the model
/// to `search` for "how many recordings are there", which `list_dir` answers and
/// `search` structurally cannot.
String _toolRouting(AgentTier tier) {
  final lines = <String>[
    'Choosing a tool:',
    '',
    '- search — finding what was said about something. Start here for almost '
        'every question. It covers transcripts, summaries and index entries at '
        'once, and ranks by relevance.',
  ];

  if (tier.toolNames.contains('grep')) {
    lines.add(
      '- grep — a pattern rather than words: a date format, a number, a phrase '
          'with variable wording. Slower and unranked; use it when search has '
          'failed or when you need every occurrence.',
    );
  }
  lines.add(
    '- read_file — reading a whole recording once search has told you which one '
        'matters. Long files come back a page at a time and the last line says '
        'how to read the rest.',
  );
  if (tier.toolNames.contains('list_dir')) {
    lines.add(
      '- list_dir — counting, listing, or orienting. "How many recordings", '
          '"which days", "what is in the archive" are list_dir questions; '
          'search cannot answer them.',
    );
  }

  return lines.join('\n');
}

/// Matches exactly what the grader parses and the Ask screen resolves.
const String _citing = '''
Cite where each fact came from, written as path:line — for example
recordings/2026-07-21/platform-sync.md:34. Both search results and file contents
show you these line numbers; use the ones you actually saw and never invent one.

A claim without a citation is not usable, because the person reading needs to be
able to check it against what was said.''';

/// Abstention, phrased the way the grader scores it: an explicit miss, not
/// silence and not a hedge.
const String _honesty = '''
If the archive does not answer the question, say so plainly, say what you
searched for, and say what the closest thing you did find was. That is a useful
answer. A confident guess about a date, a number, a name or a decision is not,
and it is the one thing you must never do.

Keep answers short — two or three sentences unless the question needs more.''';

/// Appended to the user's first message, never to the system block.
///
/// The date has to be somewhere: "last week" is unanswerable without it. It goes
/// here because the system block must be byte-identical across turns to stay
/// cached, and a date changes daily.
String todayLine(DateTime now) =>
    'Today is ${now.year}-${_two(now.month)}-${_two(now.day)}.';

String _two(int value) => value.toString().padLeft(2, '0');

/// The verbatim synthesis prompt from `docs/eng/06-ported-logic.md` §2.
///
/// Fires at most once, and only when tools were used, for a model that calls
/// tools, receives results, and then stops without writing an answer.
const String synthesisPrompt =
    "Now write your final answer to the user's original question, citing "
    'sources as path:line. If your searches did not find enough to answer '
    'fully, summarize what you searched, what you found, and what the closest '
    'match was. Do not call any more tools — just write the answer.';
