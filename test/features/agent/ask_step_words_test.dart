import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/agent/agent_loop.dart' show serverWriter;
import 'package:minute/features/agent/answer_sources.dart';
import 'package:minute/features/agent/ask_step_words.dart';
import 'package:minute/features/agent/ask_threads.dart';
import 'package:minute/features/library/recording.dart';
import 'package:minute/shared/formatters.dart';

import '../../support/summaries.dart';

/// A step's log line, in a person's words.
///
/// The log lines are the ones `ArchiveAnswerer` writes and the shape
/// `AgentLoop` gives every tool call.
void main() {
  const kitchen = 'recordings/2026-07-21/kitchen-renovation.md';
  const boiler = 'recordings/2026-07-22/boiler.md';
  final names = <String, AnswerSource>{
    kitchen: RecordingSource(summaryOf(id: 1).recording),
    boiler: RecordingSource(summaryOf(id: 2, title: 'Boiler').recording),
    'notes/summary-summary-3.md': RecordingSource(
      summaryOf(id: 1).recording,
      note: NoteKind.summary,
    ),
    'wiki/people/maya-okonkwo.md': const EntrySource(
      id: 1,
      name: 'Maya Okonkwo',
      kind: WikiKind.person,
    ),
  };
  AnswerSource? nameOf(String file) => names[file];

  AskStep done(String summary, {String output = '3 results'}) =>
      AskStep(summary: summary, output: output);
  AskStep failed(String summary, String output) =>
      AskStep(summary: summary, output: output, isError: true);

  String doing(String summary) =>
      workNow([AskStep(summary: summary)], nameOf: nameOf);
  String did(AskStep step) => stepDone(step, nameOf: nameOf);

  test('every step the agent takes has words, while and after', () {
    for (final (summary, now, after) in const [
      (
        'most recent recordings',
        'Looking at your latest recordings…',
        'Looked at your latest recordings',
      ),
      (
        'search "window order"',
        'Searching for “window order”…',
        'Searched for “window order”',
      ),
      (
        'search by meaning',
        'Searching by meaning…',
        'Searched by meaning',
      ),
      (
        'sources of the earlier answer',
        "Reading the last answer's sources again…",
        "Read the last answer's sources again",
      ),
      (
        'grep "two weeks"',
        'Searching for “two weeks”…',
        'Searched for “two weeks”',
      ),
      // A pattern is code.
      (
        r'grep "\d{2} (July|August)"',
        'Searching your recordings…',
        'Searched your recordings',
      ),
      (
        'read_file "/$kitchen"',
        'Reading Kitchen renovation…',
        'Read Kitchen renovation',
      ),
      (
        'read_file "/notes/summary-summary-3.md"',
        'Reading the summary of Kitchen renovation…',
        'Read the summary of Kitchen renovation',
      ),
      (
        'read_file "wiki/people/maya-okonkwo.md"',
        'Reading about Maya Okonkwo…',
        'Read about Maya Okonkwo',
      ),
      (
        'read_file "/recordings/2026-07-23/unknown.md"',
        'Reading a recording…',
        'Read a recording',
      ),
      (
        'list_dir "/recordings"',
        'Looking through your recordings…',
        'Looked through your recordings',
      ),
      (
        'list_dir "/notes"',
        'Looking through your summaries and notes…',
        'Looked through your summaries and notes',
      ),
      (
        'list_dir "/wiki/people"',
        'Looking through people and topics…',
        'Looked through people and topics',
      ),
      (
        'list_dir',
        'Looking through your recordings…',
        'Looked through your recordings',
      ),
      ('write_file "Order"', 'Writing a note…', 'Wrote a note'),
      (
        'divine "tea leaves"',
        'Looking something up…',
        'Looked something up',
      ),
      ('', 'Looking something up…', 'Looked something up'),
    ]) {
      expect(doing(summary), now, reason: summary);
      expect(did(done(summary)), after, reason: summary);
    }
  });

  test('a day is said as a day', () {
    expect(
      did(done('list_dir "/recordings/2026-07-21"')),
      'Looked through the recordings of ${formatDay(DateTime(2026, 7, 21))}',
    );
  });

  test('a search that found nothing did not fail', () {
    expect(
      did(failed('search "oak"', 'No matches for "oak".')),
      'Found nothing for “oak”',
    );
    expect(
      did(failed('grep "oak"', 'No matches for /oak/ in 3 documents.')),
      'Found nothing for “oak”',
    );
    expect(
      did(failed('search by meaning', 'Nothing close in meaning.')),
      'Found nothing close in meaning',
    );
  });

  test('a step that failed says what it could not do', () {
    for (final (summary, words) in const [
      ('search "oak"', "Couldn't search for “oak”"),
      ('search by meaning', "Couldn't search by meaning"),
      ('read_file "/$kitchen"', "Couldn't open Kitchen renovation"),
      ('read_file "/etc/hosts"', "Couldn't open a recording"),
      ('divine "tea leaves"', "Couldn't look something up"),
    ]) {
      expect(did(failed(summary, 'It broke.')), words);
    }
  });

  group('the line while it works', () {
    String now(List<AskStep> trail, {bool writing = false, String? status}) =>
        workNow(trail, nameOf: nameOf, writing: writing, status: status);

    test('before, between and after the steps', () {
      expect(now(const []), 'Getting ready…');
      expect(
        now([done('most recent recordings')]),
        'Working out what to search for…',
      );
      expect(
        now([done('most recent recordings'), done('search "oak"')]),
        'Reading what was found…',
      );
      expect(now([done('search "oak"')], writing: true), 'Writing the answer…');
    });

    test('says so when a recording cuts it short', () {
      expect(
        now(const [], status: 'Recording started — wrapping up'),
        startsWith('A recording started.'),
      );
      expect(
        now(const [], status: 'Synthesizing answer…'),
        'Writing the answer…',
      );
    });
  });

  group('the line that is left', () {
    String after(List<AskStep> trail) => workDone(trail, nameOf: nameOf);

    test('counts each recording that was opened, once', () {
      expect(
        after([
          done('search "oak"'),
          done('read_file "/$kitchen"'),
          done('read_file "$kitchen"'),
          done('read_file "/notes/summary-summary-3.md"'),
          done('read_file "/$boiler"'),
          failed('read_file "/recordings/2026-07-23/no.md"', 'No such file'),
        ]),
        'Looked in 2 recordings',
      );
      expect(after([done('read_file "/$kitchen"')]), 'Looked in 1 recording');
    });

    test("and the last answer's sources, which were read again", () {
      expect(
        after([
          done(
            'sources of the earlier answer',
            output: '$kitchen:21\n/$kitchen:24\n$boiler:4',
          ),
        ]),
        'Looked in 2 recordings',
      );
    });

    test('names people and topics apart', () {
      expect(
        after([
          done('read_file "/$kitchen"'),
          done('read_file "/wiki/people/maya-okonkwo.md"'),
        ]),
        'Looked in 1 recording, and in people and topics',
      );
      expect(
        after([done('read_file "/wiki/people/gone.md"')]),
        'Looked in people and topics',
      );
    });

    test('claims no more than a search when nothing was opened', () {
      expect(
        after([done('most recent recordings'), done('search "oak"')]),
        'Searched your recordings',
      );
    });

    test('still counts one that has been deleted since', () {
      expect(
        after([done('read_file "/recordings/2026-07-23/gone.md"')]),
        'Looked in 1 recording',
      );
    });
  });

  test('a notice says how the answer ended, not what the machine was at', () {
    expect(noticeWords(null), isNull);
    expect(noticeWords('Synthesizing answer…'), isNull);
    expect(noticeWords('Stopped'), 'You stopped this answer.');
    expect(noticeWords('Stopped after 15 steps'), startsWith('It ran out'));
    expect(
      noticeWords('Stopped · Not kept'),
      "You stopped this answer. This answer couldn't be saved. It is gone "
      'when you leave.',
    );
    expect(noticeWords('Something new'), 'Something new');
  });

  test('stopped is not the same as out of steps', () {
    expect(wasStopped('Stopped'), isTrue);
    expect(wasStopped('Stopped — recording started'), isTrue);
    expect(wasStopped('Stopped · Not kept'), isTrue);
    expect(wasStopped('Stopped after 15 steps'), isFalse);
    expect(wasStopped(null), isFalse);
  });

  test('an answer from elsewhere is never said to be from this device', () {
    expect(writtenBy('ANSWER · WRITTEN BY ANTHROPIC'), 'Written by Anthropic');
    for (final local in [
      'ANSWER · WRITTEN ON THIS DEVICE',
      'ANSWER · WRITTEN ON THIS DEVICE · KEYWORDS + MEANING',
    ]) {
      expect(writtenBy(local), 'Written on this device');
    }
    expect(writtenBy('ANSWER'), 'Written by a model');
    // Kept by its id, shown by its name.
    expect(
      writtenBy(
        'ANSWER · WRITTEN BY ${serverWriter(model: 'maker/m', host: 'OpenRouter')}',
        nameOf: (id) => id == 'maker/m' ? 'Maker: M' : id,
      ),
      'Written by Maker: M on OpenRouter',
    );
  });

  test('an answer from a server names the model and the server', () {
    expect(
      writtenBy(
        'ANSWER · WRITTEN BY '
        '${serverWriter(model: 'qwen3-30b', host: '192.168.1.20:1234')}',
      ),
      'Written by qwen3-30b on 192.168.1.20:1234',
    );
    expect(
      writtenBy(
        'ANSWER · WRITTEN BY '
        '${serverWriter(model: 'google/gemini-3', host: 'OpenRouter')}',
      ),
      'Written by google/gemini-3 on OpenRouter',
    );
  });
}
