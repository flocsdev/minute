/// Recordings that answer none of the original forty questions, so retrieval has
/// a haystack to search. The questions added in `retrieval_questions.dart` are
/// about these.
///
/// The corpus in `corpus.dart` is six recordings and twenty-seven lines. With
/// eight hits and three recent recordings in a 5,000-character prompt, most of
/// that archive reaches the model whatever retrieval does, and every arm looks
/// equally good. That measures the corpus, not the retriever
/// (`docs/eng/11-semantic-search-plan.md` §0.10).
///
/// **Rules this file keeps**, each one load-bearing:
///
/// - **Dated January to May 2026.** Older than every corpus recording, so the
///   three most recent are unchanged and recency behaves as it did; and nothing
///   in June, which `U4` says has no recordings.
/// - **Opt-in.** Only the semantic eval seeds it. The aggregation questions
///   count recordings and days, and stay on the original six.
/// - **No second answers.** Nothing here is a valid answer to an existing
///   question: no audit, compliance review, migration, runbook, rollback,
///   vendor attestation, supplier responsibility, rehearsal or practice run, no
///   documentation sign-off, no "brief the team on" a day.
/// - **No bait for the unanswerable stratum.** No budgets or prices, no team
///   sizes, no customers, no job titles, no database names, no Q4 roadmap.
/// - **Near misses, on purpose.** Other dates agreed for other reviews, other
///   things held up, other documents out of date. Those are what make
///   meaning-based retrieval have to be *right* rather than merely close.
///
/// The [multilingual] recordings are the exception: they do carry gold, for
/// [multilingualQuestions], which are only asked by the semantic eval. Invented
/// people and places, as everywhere in the fixtures.
library;

import 'corpus.dart';
import 'questions.dart';

DateTime _at(int month, int day, int hour, [int minute = 0]) =>
    DateTime(2026, month, day, hour, minute);

const String _oskar = 'Oskar Lindqvist';
const String _noor = 'Noor Haddad';
const String _teodora = 'Teodora Ilieva';

/// Speakers the haystack attributes lines to, enrolled alongside the corpus's.
const List<String> haystackSpeakers = [_oskar, _noor, _teodora];

final List<CorpusRecording> haystack = [
  CorpusRecording(
    key: 'hs-onboarding-redesign',
    title: 'Onboarding redesign kickoff',
    startedAt: _at(1, 12, 10),
    duration: const Duration(minutes: 35),
    summary:
        'The new onboarding drops the account step until after the first '
        'recording. Teodora prototypes three variants by the end of January.',
    lines: [
      const CorpusLine(
        'the main complaint is that people bounce on the account screen',
        speaker: _noor,
      ),
      const CorpusLine(
        'so what if we let them record something before we ask for anything',
        speaker: _teodora,
      ),
      const CorpusLine('first value then the ask, I like that'),
      const CorpusLine(
        'the permission prompt for the microphone has to come first though',
        speaker: _oskar,
      ),
      const CorpusLine(
        'yes but with one sentence explaining why, not the system default',
        speaker: _teodora,
      ),
      const CorpusLine(
        'I can mock up three variants by the end of the month',
        speaker: _teodora,
      ),
      const CorpusLine('let us test them with five people each'),
      const CorpusLine(
        'and keep the skip button visible on every step',
        speaker: _noor,
      ),
    ],
  ),

  CorpusRecording(
    key: 'hs-oncall-retro',
    title: 'On-call retro',
    startedAt: _at(1, 20, 15, 30),
    duration: const Duration(minutes: 41),
    summary:
        'Pager noise is mostly the disk alert on the build machines. The '
        'threshold moves to ninety percent and the alert links to the fix.',
    lines: [
      const CorpusLine(
        'I got paged eleven times last week and nine were the same disk alert',
        speaker: _oskar,
      ),
      const CorpusLine('the build machines fill up with cached layers'),
      const CorpusLine(
        'can we just prune them nightly instead of alerting',
        speaker: _noor,
      ),
      const CorpusLine(
        'we should do both, prune at night and only page at ninety percent',
        speaker: _oskar,
      ),
      const CorpusLine(
        'the handover note at the end of a shift is also too thin',
        speaker: _teodora,
      ),
      const CorpusLine(
        'agreed, a template with open incidents and anything flaky',
      ),
      const CorpusLine(
        'and nobody should be on call two weekends in a row',
        speaker: _noor,
      ),
      const CorpusLine('I will fix the rotation in the calendar today'),
    ],
  ),

  CorpusRecording(
    key: 'hs-accessibility-review',
    title: 'Accessibility review planning',
    startedAt: _at(2, 3, 11),
    duration: const Duration(minutes: 29),
    summary:
        'The accessibility review is set for the ninth of April. Screen reader '
        'labels on the record bar are the biggest known gap.',
    lines: [
      const CorpusLine(
        'we picked the ninth of April for the accessibility review',
        speaker: _teodora,
      ),
      const CorpusLine(
        'the record bar has no label at all for screen readers',
        speaker: _noor,
      ),
      const CorpusLine('and the waveform is just noise to voiceover'),
      const CorpusLine(
        'text at two hundred percent breaks the settings rows',
        speaker: _teodora,
      ),
      const CorpusLine(
        'I would rather fix those before anyone outside looks at it',
        speaker: _oskar,
      ),
      const CorpusLine('let us do a pass with talkback on a real phone first'),
      const CorpusLine(
        'reduced motion is fine already, the trace stops',
        speaker: _noor,
      ),
    ],
  ),

  CorpusRecording(
    key: 'hs-office-move',
    title: 'Office move',
    startedAt: _at(2, 10, 9, 30),
    duration: const Duration(minutes: 22),
    summary:
        'The office move is held up by the lease on the new floor. Desks stay '
        'where they are until it is countersigned.',
    lines: [
      const CorpusLine(
        'the move is stuck until the landlord countersigns the lease',
        speaker: _noor,
      ),
      const CorpusLine('so we cannot book the movers yet'),
      const CorpusLine(
        'the new floor has no quiet rooms on the plan either',
        speaker: _teodora,
      ),
      const CorpusLine(
        'we asked for two phone booths near the kitchen',
        speaker: _noor,
      ),
      const CorpusLine('and bike parking, that came up three times'),
      const CorpusLine(
        'I would keep the monitors and buy nothing new until we are in',
        speaker: _oskar,
      ),
    ],
  ),

  CorpusRecording(
    key: 'hs-interview-debrief',
    title: 'Interview debrief',
    startedAt: _at(2, 18, 16),
    duration: const Duration(minutes: 18),
    lines: [
      const CorpusLine(
        'the take-home was strong, clean tests and a clear readme',
        speaker: _oskar,
      ),
      const CorpusLine(
        'in the pairing session she asked good questions before typing',
        speaker: _teodora,
      ),
      const CorpusLine('the system design part was thinner'),
      const CorpusLine(
        'she never talked about what happens when the network drops',
        speaker: _noor,
      ),
      const CorpusLine(
        'I would still say yes, with a mentor for the first months',
      ),
      const CorpusLine('let us send the feedback by Friday either way'),
    ],
  ),

  CorpusRecording(
    key: 'hs-dashboard-critique',
    title: 'Dashboard design critique',
    startedAt: _at(3, 2, 14),
    duration: const Duration(minutes: 47),
    summary:
        'The usage dashboard shows too many charts at once. The next version '
        'leads with one number and moves the rest behind a tap.',
    lines: [
      const CorpusLine(
        'eight charts on one screen and I cannot tell which one matters',
        speaker: _noor,
      ),
      const CorpusLine(
        'the colours also mean nothing, it is just a palette',
        speaker: _teodora,
      ),
      const CorpusLine('lead with one number, minutes recorded this week'),
      const CorpusLine(
        'and put the breakdown behind a tap for people who want it',
        speaker: _oskar,
      ),
      const CorpusLine('the empty state is a blank grid right now'),
      const CorpusLine(
        'it should say what will appear there after the first recording',
        speaker: _teodora,
      ),
      const CorpusLine('dark mode makes the axis labels unreadable too'),
      const CorpusLine(
        'I will redo it in grayscale first and add colour only where it means something',
        speaker: _teodora,
      ),
    ],
  ),

  CorpusRecording(
    key: 'hs-usability-test',
    title: 'Usability test readout',
    startedAt: _at(3, 11, 13),
    duration: const Duration(minutes: 33),
    summary:
        'Five participants tried the new import flow. Four found the share '
        'sheet path; nobody found the picker in the overflow menu.',
    lines: [
      const CorpusLine(
        'five people tried importing a voice memo with no help from us',
        speaker: _noor,
      ),
      const CorpusLine('four of them went straight to the share sheet'),
      const CorpusLine(
        'nobody found the import option inside the overflow menu',
        speaker: _noor,
      ),
      const CorpusLine(
        'one person thought the import had failed because the row said waiting',
        speaker: _teodora,
      ),
      const CorpusLine(
        'the word waiting reads like an error, we should say queued',
      ),
      const CorpusLine(
        'and show the file name the moment it arrives',
        speaker: _oskar,
      ),
    ],
  ),

  CorpusRecording(
    key: 'hs-offsite-planning',
    title: 'Offsite planning',
    startedAt: _at(3, 19, 10),
    duration: const Duration(minutes: 26),
    lines: [
      const CorpusLine(
        'we want two days, not three, everyone said three was too long',
      ),
      const CorpusLine(
        'mornings for planning and afternoons for hacking on whatever people pick',
        speaker: _teodora,
      ),
      const CorpusLine(
        'somewhere reachable by train, nobody wants to fly for this',
        speaker: _oskar,
      ),
      const CorpusLine('and a proper dinner on the first night'),
      const CorpusLine(
        'I would skip the trust exercises this time',
        speaker: _noor,
      ),
      const CorpusLine('let us put a poll out for the dates'),
    ],
  ),

  CorpusRecording(
    key: 'hs-data-retention',
    title: 'Data retention discussion',
    startedAt: _at(3, 30, 15),
    duration: const Duration(minutes: 39),
    summary:
        'Recordings stay until the user deletes them. Crash logs are kept for '
        'thirty days and never contain transcript text.',
    lines: [
      const CorpusLine(
        'should old recordings expire on their own after a year',
        speaker: _oskar,
      ),
      const CorpusLine(
        'no, people would lose things they did not know they needed',
        speaker: _noor,
      ),
      const CorpusLine('the user deletes, we never do, that is the promise'),
      const CorpusLine(
        'crash logs are different, thirty days and then gone',
        speaker: _teodora,
      ),
      const CorpusLine(
        'and they must never include a single word of a transcript',
        speaker: _noor,
      ),
      const CorpusLine('we should write that down where people can read it'),
    ],
  ),

  CorpusRecording(
    key: 'hs-battery-investigation',
    title: 'Battery drain investigation',
    startedAt: _at(4, 6, 11, 30),
    duration: const Duration(minutes: 31),
    summary:
        'The battery drain was the waveform repainting at sixty frames while '
        'the screen was off. Fixed by pausing the painter when the app is in '
        'the background.',
    lines: [
      const CorpusLine(
        'an hour of recording took a third of the battery on the older phone',
        speaker: _oskar,
      ),
      const CorpusLine(
        'the profiler shows the painter running with the screen off',
      ),
      const CorpusLine(
        'so the level trace kept repainting sixty times a second for nobody',
        speaker: _oskar,
      ),
      const CorpusLine(
        'pause it when the app goes to the background and resume on return',
        speaker: _teodora,
      ),
      const CorpusLine('with that the same hour costs about eight percent'),
      const CorpusLine(
        'we should keep that phone in the test lab for exactly this',
        speaker: _noor,
      ),
    ],
  ),

  CorpusRecording(
    key: 'hs-release-notes',
    title: 'Release notes review',
    startedAt: _at(4, 14, 16),
    duration: const Duration(minutes: 15),
    lines: [
      const CorpusLine(
        'the notes read like a commit log, nobody cares about the refactor',
        speaker: _noor,
      ),
      const CorpusLine('lead with the import feature and the battery fix'),
      const CorpusLine(
        'and say plainly that nothing is uploaded, people ask that every time',
        speaker: _teodora,
      ),
      const CorpusLine('three bullet points at most'),
    ],
  ),

  CorpusRecording(
    key: 'hs-localisation',
    title: 'Localisation kickoff',
    startedAt: _at(4, 22, 10, 30),
    duration: const Duration(minutes: 37),
    summary:
        'German and Spanish first. Strings move to ARB files, and dates use '
        'the phone locale instead of a hard-coded format.',
    lines: [
      const CorpusLine(
        'German and Spanish first, those are most of the requests',
      ),
      const CorpusLine(
        'every string is hard-coded in the widgets right now',
        speaker: _oskar,
      ),
      const CorpusLine(
        'move them to arb files before anyone translates a word',
        speaker: _teodora,
      ),
      const CorpusLine(
        'dates are also printed in one fixed format, that has to follow the phone',
        speaker: _noor,
      ),
      const CorpusLine(
        'German labels run about a third longer, the buttons will wrap',
      ),
      const CorpusLine(
        'the onboarding guide still shows the old screenshots in every language',
        speaker: _teodora,
      ),
    ],
  ),

  CorpusRecording(
    key: 'hs-design-review',
    title: 'Design review',
    startedAt: _at(5, 4, 14, 30),
    duration: const Duration(minutes: 44),
    summary:
        'The design review slipped a week past the date first promised. The '
        'detail screen needs a clearer state for transcripts that are still '
        'being written.',
    lines: [
      const CorpusLine(
        'we said the review would be last Monday and it slipped a week',
        speaker: _teodora,
      ),
      const CorpusLine(
        'mostly because the detail screen kept changing under us',
        speaker: _oskar,
      ),
      const CorpusLine(
        'a transcript that is still being written looks finished',
      ),
      const CorpusLine(
        'it needs a word next to it, not just a spinner',
        speaker: _noor,
      ),
      const CorpusLine('and the title should be editable right there'),
      const CorpusLine(
        'the share button is too close to delete',
        speaker: _teodora,
      ),
    ],
  ),

  CorpusRecording(
    key: 'hs-kitchen-rota',
    title: 'Kitchen rota',
    startedAt: _at(5, 12, 9),
    duration: const Duration(minutes: 7),
    lines: [
      const CorpusLine('the dishwasher was full again on Monday morning'),
      const CorpusLine(
        'we will rotate it weekly, names on the fridge',
        speaker: _noor,
      ),
      const CorpusLine('and whoever finishes the coffee orders more'),
    ],
  ),

  CorpusRecording(
    key: 'hs-sync-spike',
    title: 'Sync spike debrief',
    startedAt: _at(5, 20, 15),
    duration: const Duration(minutes: 28),
    summary:
        'Device-to-device sync is not worth building yet. Export covers what '
        'people asked for, and conflict handling would need a server.',
    lines: [
      const CorpusLine(
        'the spike worked for two phones on the same wifi and nothing else',
        speaker: _oskar,
      ),
      const CorpusLine('as soon as both edit a title you need conflict rules'),
      const CorpusLine(
        'and real conflict rules need something in the middle, which means a server',
        speaker: _oskar,
      ),
      const CorpusLine(
        'which breaks the whole point of the app',
        speaker: _noor,
      ),
      const CorpusLine('export covers what people actually asked for'),
      const CorpusLine('let us park it and write down why', speaker: _teodora),
    ],
  ),

  ...multilingual,
];

/// Three recordings in other languages, carrying gold for
/// [multilingualQuestions]. The catalog's recognisers transcribe German,
/// Spanish and Hungarian, so these are archives people actually have.
final List<CorpusRecording> multilingual = [
  CorpusRecording(
    key: 'ml-lager-de',
    title: 'Lagerumzug',
    startedAt: _at(5, 6, 10),
    duration: const Duration(minutes: 19),
    lines: [
      const CorpusLine(
        'der Umzug des Lagers nach Leipzig ist auf den zwölften Mai verschoben',
      ),
      const CorpusLine('die Gabelstapler kommen erst eine Woche später'),
      const CorpusLine(
        'Jonas kümmert sich um die Versicherung für den Transport',
      ),
      const CorpusLine('bis dahin bleibt die Ware in der alten Halle'),
    ],
  ),
  CorpusRecording(
    key: 'ml-feria-es',
    title: 'Preparación de la feria',
    startedAt: _at(5, 14, 12),
    duration: const Duration(minutes: 16),
    lines: [
      const CorpusLine(
        'el stand de la feria de Valencia todavía no tiene electricidad',
      ),
      const CorpusLine('Lucía va a revisar los folletos impresos mañana'),
      const CorpusLine('las pantallas llegan el jueves por la tarde'),
      const CorpusLine('necesitamos dos personas más para el fin de semana'),
    ],
  ),
  CorpusRecording(
    key: 'ml-csapat-hu',
    title: 'Heti egyeztetés',
    startedAt: _at(5, 26, 9, 30),
    duration: const Duration(minutes: 12),
    lines: [
      const CorpusLine('a csapatépítő idén Balatonfüreden lesz'),
      const CorpusLine('Eszter már intézi a szállást a tó mellett'),
      const CorpusLine('a busz reggel nyolckor indul az irodától'),
      const CorpusLine('aki autóval jön, szóljon előre'),
    ],
  ),
];

/// Questions about [multilingual], asked only by the semantic eval.
///
/// Two kinds, reported separately. *Cross-lingual*: an English question about
/// a recording that never uses an English word for it — keywords cannot find
/// these at all, so they measure what the multilingual model adds and nothing
/// else. *Same language*: a question in the recording's language, worded
/// differently from it.
const List<EvalQuestion> multilingualQuestions = [
  EvalQuestion(
    id: 'X1',
    stratum: Stratum.paraphrase,
    question: 'When is the warehouse moving?',
    gold: [GoldSegment('ml-lager-de', 0)],
    requiredTerms: [
      ['12', 'twelfth', 'zwölften'],
    ],
  ),
  EvalQuestion(
    id: 'X2',
    stratum: Stratum.paraphrase,
    question: 'Which trade fair stand still has no power?',
    gold: [GoldSegment('ml-feria-es', 0)],
    requiredTerms: [
      ['Valencia'],
    ],
  ),
  EvalQuestion(
    id: 'X3',
    stratum: Stratum.paraphrase,
    question: 'Where is the team outing this year?',
    gold: [GoldSegment('ml-csapat-hu', 0)],
    requiredTerms: [
      ['Balatonfüred'],
    ],
  ),
  EvalQuestion(
    id: 'S1',
    stratum: Stratum.paraphrase,
    question: 'Wer organisiert den Versicherungsschutz für die Fahrt?',
    gold: [GoldSegment('ml-lager-de', 2)],
    requiredTerms: [
      ['Jonas'],
    ],
  ),
  EvalQuestion(
    id: 'S2',
    stratum: Stratum.paraphrase,
    question: '¿Cuándo llegan los monitores?',
    gold: [GoldSegment('ml-feria-es', 2)],
    requiredTerms: [
      ['jueves'],
    ],
  ),
  EvalQuestion(
    id: 'S3',
    stratum: Stratum.paraphrase,
    question: 'Mikor megy a csapat busza?',
    gold: [GoldSegment('ml-csapat-hu', 2)],
    requiredTerms: [
      ['nyolc'],
    ],
  ),
];
