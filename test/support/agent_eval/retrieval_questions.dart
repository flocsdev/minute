/// Ninety more retrieval questions, so the semantic eval can tell two models
/// apart.
///
/// The first thirty questions (`evalQuestions` without the two strata that have
/// no passage to find, and `multilingualQuestions`) are eight or three to a
/// group: one lost passage moves a group's mean by four to six points, which is
/// the size of the differences between embedding models. With these there are
/// thirty paraphrase and thirty multi-hop questions, and twenty in each other
/// group.
///
/// **Written from the corpus text alone**, before any model embedded a word of
/// them, under the rules of `questions.dart`: gold is every place the answer
/// can be found (for multi-hop, every transcript line, as in the original
/// eight), a multi-hop question needs two recordings, and a paraphrase
/// question shares no content word with any of its gold — checked here against
/// every gold row, not only the top ten. `retrieval_questions_test.dart` holds
/// the set to that. Do not tune a question to a model's result: that turns the
/// eval into a list of things the current model happens to find.
///
/// Kept apart from `evalQuestions` because that list is the agent eval's, which
/// a real model answers one by one on a phone, over the original six
/// recordings. Only the semantic eval asks these.
library;

import 'corpus.dart';
import 'questions.dart';

DateTime _at(int month, int day, int hour, [int minute = 0]) =>
    DateTime(2026, month, day, hour, minute);

/// Six more recordings in the languages `multilingual` already has.
///
/// Its three recordings are twelve lines, too few to ask forty different
/// questions about. These keep the haystack's rules: January to May, invented
/// people, no second answer to an existing question, nothing that baits an
/// unanswerable one. The near misses are deliberate — a `Lager` that is a
/// bearing and not a warehouse, a library closed in August.
final List<CorpusRecording> moreMultilingual = [
  CorpusRecording(
    key: 'ml-werkstatt-de',
    title: 'Werkstattbesprechung',
    startedAt: _at(2, 5, 7, 30),
    duration: const Duration(minutes: 14),
    lines: [
      const CorpusLine(
        'die neue Fräsmaschine steht seit Montag still, ein Lager ist gebrochen',
      ),
      const CorpusLine(
        'das Ersatzteil kommt aus Italien und braucht zehn Tage',
      ),
      const CorpusLine('Henrike lernt die beiden Neuen an der Drehbank an'),
      const CorpusLine('im Pausenraum tropft wieder der Wasserhahn'),
      const CorpusLine('ab März fangen wir freitags schon um sechs an'),
      const CorpusLine(
        'die Schutzbrillen sind fast alle zerkratzt, ich bestelle zwanzig Stück',
      ),
      const CorpusLine(
        'der Feuerlöscher neben der Tür ist seit Januar abgelaufen',
      ),
    ],
  ),
  CorpusRecording(
    key: 'ml-schulfest-de',
    title: 'Elternabend Schulfest',
    startedAt: _at(3, 17, 19),
    duration: const Duration(minutes: 24),
    lines: [
      const CorpusLine('das Schulfest findet bei Regen in der Turnhalle statt'),
      const CorpusLine('Familie Brandis bringt den Grill und die Kohle mit'),
      const CorpusLine(
        'die Theatergruppe probt jeden Mittwoch nach dem Unterricht',
      ),
      const CorpusLine(
        'wir brauchen jemanden, der am Abend die Stühle zurückräumt',
      ),
      const CorpusLine(
        'das Klettergerüst bleibt gesperrt, bis der Prüfer da war',
      ),
      const CorpusLine(
        'Nüsse kommen nicht in den Kuchen, zwei Kinder sind allergisch',
      ),
    ],
  ),
  CorpusRecording(
    key: 'ml-cocina-es',
    title: 'Reunión de cocina',
    startedAt: _at(2, 24, 16, 30),
    duration: const Duration(minutes: 13),
    lines: [
      const CorpusLine(
        'el horno grande tarda demasiado en calentarse desde la semana pasada',
      ),
      const CorpusLine(
        'dejamos de servir pulpo hasta septiembre porque llega congelado',
      ),
      const CorpusLine('Inés abre los lunes y Ramiro cierra los domingos'),
      const CorpusLine(
        'las cartas nuevas tienen un error en la página de los postres',
      ),
      const CorpusLine(
        'hay que tirar los cuchillos sin mango antes de la inspección',
      ),
      const CorpusLine(
        'la terraza se queda cerrada mientras pintan la fachada',
      ),
    ],
  ),
  CorpusRecording(
    key: 'ml-vecinos-es',
    title: 'Junta de vecinos',
    startedAt: _at(4, 9, 20),
    duration: const Duration(minutes: 38),
    lines: [
      const CorpusLine(
        'el ascensor lleva tres semanas parado y la pieza no aparece',
      ),
      const CorpusLine('el perro del segundo ladra toda la noche'),
      const CorpusLine(
        'Don Evaristo se ofrece a regar las plantas del portal en verano',
      ),
      const CorpusLine('la puerta del garaje se abre sola cuando hay tormenta'),
      const CorpusLine(
        'vamos a poner las bicicletas en el cuarto de los contadores',
      ),
      const CorpusLine(
        'la próxima reunión será en casa de Pilar porque el local está en obras',
      ),
    ],
  ),
  CorpusRecording(
    key: 'ml-kert-hu',
    title: 'Közösségi kert',
    startedAt: _at(3, 26, 17),
    duration: const Duration(minutes: 21),
    lines: [
      const CorpusLine(
        'a paradicsompalántákat csak a fagyosszentek után ültetjük ki',
      ),
      const CorpusLine(
        'a locsolótömlő kilyukadt, Bence hoz egy másikat szombaton',
      ),
      const CorpusLine(
        'a komposztáló megtelt, nyitni kell egy újat a kerítésnél',
      ),
      const CorpusLine('valaki nyitva hagyta a kaput, és bejöttek az őzek'),
      const CorpusLine('a szerszámokat ezentúl kóddal zárjuk el'),
      const CorpusLine(
        'Dorka rajzol táblákat, hogy mindenki tudja, melyik ágyás kié',
      ),
    ],
  ),
  CorpusRecording(
    key: 'ml-konyvtar-hu',
    title: 'Könyvtári megbeszélés',
    startedAt: _at(4, 28, 9),
    duration: const Duration(minutes: 17),
    lines: [
      const CorpusLine(
        'a felújítás alatt a gyerekkönyvek az első emeletre kerülnek',
      ),
      const CorpusLine('a meseóra mostantól csütörtök délután lesz'),
      const CorpusLine(
        'a régi térképeket be kell szkennelni, mielőtt szétesnek',
      ),
      const CorpusLine(
        'Zsófi írja meg az olvasóknak, hogy augusztusban zárva vagyunk',
      ),
      const CorpusLine(
        'a visszahozott könyveket a bejárat melletti dobozba lehet tenni',
      ),
      const CorpusLine(
        'a világítás az olvasóteremben villog, ezt jelenteni kell',
      ),
    ],
  ),
];

/// The ninety. Ids continue the original numbering, and the first letter is the
/// group, as `EvalGroup.of` reads it.
const List<EvalQuestion> moreRetrievalQuestions = [
  // ────────────────────────────────────────────────────────── lexical · 12
  EvalQuestion(
    id: 'L9',
    stratum: Stratum.lexical,
    question: 'At what percent should the disk alert page someone?',
    gold: [
      GoldSegment('hs-oncall-retro', 3),
      GoldNote('hs-oncall-retro', NoteKind.summary),
    ],
    requiredTerms: [
      ['ninety', '90'],
    ],
  ),
  EvalQuestion(
    id: 'L10',
    stratum: Stratum.lexical,
    question: 'When is the accessibility review?',
    gold: [
      GoldSegment('hs-accessibility-review', 0),
      GoldNote('hs-accessibility-review', NoteKind.summary),
    ],
    requiredTerms: [
      ['ninth of april', '9 april', 'april 9'],
    ],
  ),
  EvalQuestion(
    id: 'L11',
    stratum: Stratum.lexical,
    question: 'What has to be countersigned before the office move?',
    gold: [
      GoldSegment('hs-office-move', 0),
      GoldNote('hs-office-move', NoteKind.summary),
    ],
    requiredTerms: [
      ['lease'],
    ],
  ),
  EvalQuestion(
    id: 'L12',
    stratum: Stratum.lexical,
    question: 'How many phone booths did we ask for near the kitchen?',
    gold: [GoldSegment('hs-office-move', 3)],
    requiredTerms: [
      ['two', '2'],
    ],
  ),
  EvalQuestion(
    id: 'L13',
    stratum: Stratum.lexical,
    question: 'How many onboarding variants will Teodora prototype?',
    gold: [
      GoldSegment('hs-onboarding-redesign', 5),
      GoldNote('hs-onboarding-redesign', NoteKind.summary),
    ],
    requiredTerms: [
      ['three', '3'],
    ],
  ),
  EvalQuestion(
    id: 'L14',
    stratum: Stratum.lexical,
    question: 'Where was the import option that nobody found?',
    gold: [
      GoldSegment('hs-usability-test', 2),
      GoldNote('hs-usability-test', NoteKind.summary),
    ],
    requiredTerms: [
      ['overflow menu'],
    ],
  ),
  EvalQuestion(
    id: 'L15',
    stratum: Stratum.lexical,
    question: 'How many days are crash logs kept?',
    gold: [
      GoldSegment('hs-data-retention', 3),
      GoldNote('hs-data-retention', NoteKind.summary),
    ],
    requiredTerms: [
      ['thirty', '30'],
    ],
  ),
  EvalQuestion(
    id: 'L16',
    stratum: Stratum.lexical,
    question: 'What kept repainting sixty times a second?',
    gold: [
      GoldSegment('hs-battery-investigation', 2),
      GoldNote('hs-battery-investigation', NoteKind.summary),
    ],
    requiredTerms: [
      ['waveform', 'level trace'],
    ],
  ),
  EvalQuestion(
    id: 'L17',
    stratum: Stratum.lexical,
    question: 'Which files do the hard-coded strings move to?',
    gold: [
      GoldSegment('hs-localisation', 2),
      GoldNote('hs-localisation', NoteKind.summary),
    ],
    requiredTerms: [
      ['arb'],
    ],
  ),
  EvalQuestion(
    id: 'L18',
    stratum: Stratum.lexical,
    question: 'Which feature and which fix should the notes lead with?',
    gold: [GoldSegment('hs-release-notes', 1)],
    requiredTerms: [
      ['import'],
      ['battery'],
    ],
  ),
  EvalQuestion(
    id: 'L19',
    stratum: Stratum.lexical,
    question: 'Where do the names go when we rotate the dishwasher weekly?',
    gold: [GoldSegment('hs-kitchen-rota', 1)],
    requiredTerms: [
      ['fridge'],
    ],
  ),
  EvalQuestion(
    id: 'L20',
    stratum: Stratum.lexical,
    question: 'What did the sync spike work for?',
    gold: [GoldSegment('hs-sync-spike', 0)],
    requiredTerms: [
      ['two phones', '2 phones'],
    ],
  ),

  // ─────────────────────────────────────────────────────── paraphrase · 22
  EvalQuestion(
    id: 'P9',
    stratum: Stratum.paraphrase,
    // "give up" vs "bounce on the account screen".
    question: 'Where do newcomers give up when they open the app?',
    gold: [GoldSegment('hs-onboarding-redesign', 0)],
    requiredTerms: [
      ['account'],
    ],
  ),
  EvalQuestion(
    id: 'P10',
    stratum: Stratum.paraphrase,
    // "request access" vs "permission prompt".
    question: 'Which access request do we show before all others?',
    gold: [GoldSegment('hs-onboarding-redesign', 3)],
    requiredTerms: [
      ['microphone'],
    ],
  ),
  EvalQuestion(
    id: 'P11',
    stratum: Stratum.paraphrase,
    // "disturbing whoever was on duty" vs "paged eleven times".
    question: 'What kept disturbing whoever was on duty?',
    gold: [
      GoldSegment('hs-oncall-retro', 0),
      GoldNote('hs-oncall-retro', NoteKind.summary),
    ],
    requiredTerms: [
      ['disk'],
    ],
  ),
  EvalQuestion(
    id: 'P12',
    stratum: Stratum.paraphrase,
    // "consecutive Saturdays and Sundays" vs "two weekends in a row".
    question: 'May someone cover consecutive Saturdays and Sundays?',
    gold: [GoldSegment('hs-oncall-retro', 6)],
    requiredTerms: [
      ['nobody'],
    ],
  ),
  EvalQuestion(
    id: 'P13',
    stratum: Stratum.paraphrase,
    // "blind" vs "screen readers".
    question: 'What is missing for blind users on the main control?',
    gold: [
      GoldSegment('hs-accessibility-review', 1),
      GoldNote('hs-accessibility-review', NoteKind.summary),
    ],
    requiredTerms: [
      ['label'],
    ],
  ),
  EvalQuestion(
    id: 'P14',
    stratum: Stratum.paraphrase,
    // "enlarges the font" vs "text at two hundred percent".
    question: 'What goes wrong when someone enlarges the font a lot?',
    gold: [GoldSegment('hs-accessibility-review', 3)],
    requiredTerms: [
      ['settings'],
    ],
  ),
  EvalQuestion(
    id: 'P15',
    stratum: Stratum.paraphrase,
    // "cyclists" vs "bike parking".
    question: 'What do cyclists want at the future workplace?',
    gold: [GoldSegment('hs-office-move', 4)],
    requiredTerms: [
      ['parking'],
    ],
  ),
  EvalQuestion(
    id: 'P16',
    stratum: Stratum.paraphrase,
    // "purchase equipment before we relocate" vs "buy nothing new until we are
    // in".
    question: 'Should we purchase equipment before we relocate?',
    gold: [GoldSegment('hs-office-move', 5)],
    requiredTerms: [
      ['nothing'],
    ],
  ),
  EvalQuestion(
    id: 'P17',
    stratum: Stratum.paraphrase,
    question: "What was the candidate's weak spot?",
    gold: [
      GoldSegment('hs-interview-debrief', 2),
      GoldSegment('hs-interview-debrief', 3),
    ],
    requiredTerms: [
      ['system design', 'network'],
    ],
  ),
  EvalQuestion(
    id: 'P18',
    stratum: Stratum.paraphrase,
    // "hear back" vs "send the feedback".
    question: 'By which day will the applicant hear back from us?',
    gold: [GoldSegment('hs-interview-debrief', 5)],
    requiredTerms: [
      ['friday'],
    ],
  ),
  EvalQuestion(
    id: 'P19',
    stratum: Stratum.paraphrase,
    // "night theme" vs "dark mode".
    question: 'What is the problem with the night theme?',
    gold: [GoldSegment('hs-dashboard-critique', 6)],
    requiredTerms: [
      ['axis', 'unreadable'],
    ],
  ),
  EvalQuestion(
    id: 'P20',
    stratum: Stratum.paraphrase,
    // "most prominent figure" vs "lead with one number".
    question: 'Which figure is meant to be prominent on the statistics page?',
    gold: [GoldSegment('hs-dashboard-critique', 2)],
    requiredTerms: [
      ['minutes'],
    ],
  ),
  EvalQuestion(
    id: 'P21',
    stratum: Stratum.paraphrase,
    // "status text" vs "the row said waiting".
    question: 'Which status text made a tester believe it was broken?',
    gold: [
      GoldSegment('hs-usability-test', 3),
      GoldSegment('hs-usability-test', 4),
    ],
    requiredTerms: [
      ['waiting'],
    ],
  ),
  EvalQuestion(
    id: 'P22',
    stratum: Stratum.paraphrase,
    // "bring audio in" vs "import".
    question: 'How did the majority bring outside audio into the app?',
    gold: [
      GoldSegment('hs-usability-test', 1),
      GoldNote('hs-usability-test', NoteKind.summary),
    ],
    requiredTerms: [
      ['share sheet'],
    ],
  ),
  EvalQuestion(
    id: 'P23',
    stratum: Stratum.paraphrase,
    question: 'How should colleagues travel to the company retreat?',
    gold: [GoldSegment('hs-offsite-planning', 2)],
    requiredTerms: [
      ['train'],
    ],
  ),
  EvalQuestion(
    id: 'P24',
    stratum: Stratum.paraphrase,
    // "leave out" vs "skip".
    question: 'Which bonding activity are we leaving out?',
    gold: [GoldSegment('hs-offsite-planning', 4)],
    requiredTerms: [
      ['trust'],
    ],
  ),
  EvalQuestion(
    id: 'P25',
    stratum: Stratum.paraphrase,
    // "diagnostics" vs "crash logs"; "what someone said" vs "transcript".
    question: 'Could diagnostics ever reveal what someone said?',
    gold: [
      GoldSegment('hs-data-retention', 4),
      GoldNote('hs-data-retention', NoteKind.summary),
    ],
    requiredTerms: [
      ['never'],
    ],
  ),
  EvalQuestion(
    id: 'P26',
    stratum: Stratum.paraphrase,
    question: 'How much charge does a long session use after the repair?',
    gold: [GoldSegment('hs-battery-investigation', 4)],
    requiredTerms: [
      ['eight', '8'],
    ],
  ),
  EvalQuestion(
    id: 'P27',
    stratum: Stratum.paraphrase,
    question: 'What is the maximum length of the changelog?',
    gold: [GoldSegment('hs-release-notes', 3)],
    requiredTerms: [
      ['three', '3'],
    ],
  ),
  EvalQuestion(
    id: 'P28',
    stratum: Stratum.paraphrase,
    question: 'Why might the interface overflow in one of the translations?',
    gold: [GoldSegment('hs-localisation', 4)],
    requiredTerms: [
      ['longer', 'german'],
    ],
  ),
  EvalQuestion(
    id: 'P29',
    stratum: Stratum.paraphrase,
    question: 'Which two controls sit dangerously near each other?',
    gold: [GoldSegment('hs-design-review', 5)],
    requiredTerms: [
      ['share'],
      ['delete'],
    ],
  ),
  EvalQuestion(
    id: 'P30',
    stratum: Stratum.paraphrase,
    // "abandon sharing one archive across handsets" vs "sync ... conflict
    // handling would need a server".
    question: 'Why did we abandon having one archive across several handsets?',
    gold: [
      GoldSegment('hs-sync-spike', 2),
      GoldSegment('hs-sync-spike', 3),
      GoldNote('hs-sync-spike', NoteKind.summary),
    ],
    requiredTerms: [
      ['server'],
    ],
  ),

  // ───────────────────────────────────────────────────────── multi-hop · 22
  EvalQuestion(
    id: 'M9',
    stratum: Stratum.multiHop,
    question:
        'The release notes lead with a battery fix. What had been draining it?',
    gold: [
      GoldSegment('hs-release-notes', 1),
      GoldSegment('hs-battery-investigation', 1),
      GoldSegment('hs-battery-investigation', 2),
    ],
    requiredTerms: [
      ['repaint'],
    ],
  ),
  EvalQuestion(
    id: 'M10',
    stratum: Stratum.multiHop,
    question:
        'We announce the import feature first. What did testers struggle with '
        'in it?',
    gold: [
      GoldSegment('hs-release-notes', 1),
      GoldSegment('hs-usability-test', 2),
      GoldSegment('hs-usability-test', 3),
    ],
    requiredTerms: [
      ['overflow', 'waiting'],
    ],
  ),
  EvalQuestion(
    id: 'M11',
    stratum: Stratum.multiHop,
    question:
        'Longer German labels will wrap the buttons. Which layout already '
        'breaks at large text sizes?',
    gold: [
      GoldSegment('hs-localisation', 4),
      GoldSegment('hs-accessibility-review', 3),
    ],
    requiredTerms: [
      ['settings'],
    ],
  ),
  EvalQuestion(
    id: 'M12',
    stratum: Stratum.multiHop,
    question: 'Which review was set for April, and which one slipped a week?',
    gold: [
      GoldSegment('hs-accessibility-review', 0),
      GoldSegment('hs-design-review', 0),
    ],
    requiredTerms: [
      ['accessibility'],
      ['slipped', 'design'],
    ],
  ),
  EvalQuestion(
    id: 'M13',
    stratum: Stratum.multiHop,
    question:
        'One status word looked like an error to people. Which screen needs a '
        'word where it only has a spinner?',
    gold: [
      GoldSegment('hs-usability-test', 3),
      GoldSegment('hs-usability-test', 4),
      GoldSegment('hs-design-review', 3),
    ],
    requiredTerms: [
      ['waiting'],
      ['spinner'],
    ],
  ),
  EvalQuestion(
    id: 'M14',
    stratum: Stratum.multiHop,
    question:
        'What trouble did the waveform cause for voiceover users, and what for '
        'the battery?',
    gold: [
      GoldSegment('hs-accessibility-review', 2),
      GoldSegment('hs-battery-investigation', 1),
      GoldSegment('hs-battery-investigation', 2),
    ],
    requiredTerms: [
      ['noise'],
      ['repaint'],
    ],
  ),
  EvalQuestion(
    id: 'M15',
    stratum: Stratum.multiHop,
    question:
        'We tell people nothing is uploaded. Which idea was dropped because it '
        'needed a server?',
    gold: [
      GoldSegment('hs-release-notes', 2),
      GoldSegment('hs-sync-spike', 2),
      GoldSegment('hs-sync-spike', 3),
    ],
    requiredTerms: [
      ['conflict', 'sync'],
    ],
  ),
  EvalQuestion(
    id: 'M16',
    stratum: Stratum.multiHop,
    question:
        'How many people tried the import, and how many will test each '
        'onboarding variant?',
    gold: [
      GoldSegment('hs-usability-test', 0),
      GoldSegment('hs-onboarding-redesign', 6),
    ],
    requiredTerms: [
      ['five', '5'],
    ],
  ),
  EvalQuestion(
    id: 'M17',
    stratum: Stratum.multiHop,
    question:
        'The onboarding guide has old screenshots. What is about to change in '
        'onboarding itself?',
    gold: [
      GoldSegment('hs-localisation', 5),
      GoldSegment('hs-onboarding-redesign', 1),
    ],
    requiredTerms: [
      ['record something'],
    ],
  ),
  EvalQuestion(
    id: 'M18',
    stratum: Stratum.multiHop,
    question:
        'What did people ask for on the new office floor, and what did they '
        'ask of the offsite location?',
    gold: [
      GoldSegment('hs-office-move', 3),
      GoldSegment('hs-office-move', 4),
      GoldSegment('hs-offsite-planning', 2),
    ],
    requiredTerms: [
      ['phone booths', 'parking'],
      ['train'],
    ],
  ),
  EvalQuestion(
    id: 'M19',
    stratum: Stratum.multiHop,
    question:
        'There is a kitchen rotation and an on-call rotation. Where is each '
        'one written down?',
    gold: [
      GoldSegment('hs-kitchen-rota', 1),
      GoldSegment('hs-oncall-retro', 7),
    ],
    requiredTerms: [
      ['fridge'],
      ['calendar'],
    ],
  ),
  EvalQuestion(
    id: 'M20',
    stratum: Stratum.multiHop,
    question:
        'What do the release notes promise about uploads, and what must crash '
        'logs leave out?',
    gold: [
      GoldSegment('hs-release-notes', 2),
      GoldSegment('hs-data-retention', 4),
    ],
    requiredTerms: [
      ['nothing is uploaded'],
      ['transcript'],
    ],
  ),
  EvalQuestion(
    id: 'M21',
    stratum: Stratum.multiHop,
    question:
        'Which old device stays in the test lab, and which hardware stays when '
        'the office moves?',
    gold: [
      GoldSegment('hs-battery-investigation', 5),
      GoldSegment('hs-office-move', 5),
    ],
    requiredTerms: [
      ['phone'],
      ['monitors'],
    ],
  ),
  EvalQuestion(
    id: 'M22',
    stratum: Stratum.multiHop,
    question:
        'What should the microphone prompt explain, and what should the empty '
        'dashboard say?',
    gold: [
      GoldSegment('hs-onboarding-redesign', 4),
      GoldSegment('hs-dashboard-critique', 5),
    ],
    requiredTerms: [
      ['why'],
      ['appear'],
    ],
  ),
  EvalQuestion(
    id: 'M23',
    stratum: Stratum.multiHop,
    question: 'What has to change about how dates and titles are shown?',
    gold: [
      GoldSegment('hs-localisation', 3),
      GoldSegment('hs-design-review', 4),
    ],
    requiredTerms: [
      ['follow the phone'],
      ['editable'],
    ],
  ),
  EvalQuestion(
    id: 'M24',
    stratum: Stratum.multiHop,
    question:
        'What did the interview answer leave out about the network, and which '
        'network did the sync spike depend on?',
    gold: [
      GoldSegment('hs-interview-debrief', 3),
      GoldSegment('hs-sync-spike', 0),
    ],
    requiredTerms: [
      ['drops'],
      ['wifi'],
    ],
  ),
  EvalQuestion(
    id: 'M25',
    stratum: Stratum.multiHop,
    question:
        'Which dates were chosen for the compliance review and for the '
        'accessibility review?',
    gold: [
      GoldSegment('platform-sync-jul21', 0),
      GoldSegment('platform-sync-jul28', 0),
      GoldSegment('hs-accessibility-review', 0),
    ],
    requiredTerms: [
      ['twenty third', '23rd'],
      ['ninth of april', '9 april', 'april 9'],
    ],
  ),
  EvalQuestion(
    id: 'M26',
    stratum: Stratum.multiHop,
    question: 'The office move and the migration were both held up. By what?',
    gold: [
      GoldSegment('hs-office-move', 0),
      GoldSegment('platform-sync-jul21', 1),
      GoldSegment('migration-rehearsal', 2),
    ],
    requiredTerms: [
      ['lease'],
      ['audit'],
    ],
  ),
  EvalQuestion(
    id: 'M27',
    stratum: Stratum.multiHop,
    question: 'Which of our documents turned out to be out of date?',
    gold: [
      GoldSegment('hs-localisation', 5),
      GoldSegment('platform-sync-jul21', 6),
      GoldSegment('q3-audit-readiness', 1),
    ],
    requiredTerms: [
      ['guide'],
      ['runbook'],
    ],
  ),
  EvalQuestion(
    id: 'M28',
    stratum: Stratum.multiHop,
    question:
        'Who offered to redo the dashboard, and who offered to rewrite the '
        'runbook section?',
    gold: [
      GoldSegment('hs-dashboard-critique', 7),
      GoldSegment('q3-audit-readiness', 2),
      GoldSegment('migration-rehearsal', 3),
    ],
    requiredTerms: [
      ['teodora'],
      ['amaranta'],
    ],
  ),
  EvalQuestion(
    id: 'M29',
    stratum: Stratum.multiHop,
    question:
        'What was due by Friday after the interview, and what landed on a '
        'Friday in July?',
    gold: [
      GoldSegment('hs-interview-debrief', 5),
      GoldSegment('platform-sync-jul28', 2),
    ],
    requiredTerms: [
      ['feedback'],
      ['rewrite'],
    ],
  ),
  EvalQuestion(
    id: 'M30',
    stratum: Stratum.multiHop,
    question:
        'What was the remedy for the crowded dashboard, and what for the noisy '
        'pager?',
    gold: [
      GoldSegment('hs-dashboard-critique', 2),
      GoldSegment('hs-dashboard-critique', 3),
      GoldSegment('hs-oncall-retro', 3),
    ],
    requiredTerms: [
      ['one number', 'tap'],
      ['prune', 'ninety'],
    ],
  ),

  // ───────────────────────────────────────────────────── cross-lingual · 17
  // English about another language, then the other way round.
  EvalQuestion(
    id: 'X4',
    stratum: Stratum.paraphrase,
    question: 'Why is the milling machine out of action?',
    gold: [GoldSegment('ml-werkstatt-de', 0)],
    requiredTerms: [
      ['lager', 'bearing'],
    ],
  ),
  EvalQuestion(
    id: 'X5',
    stratum: Stratum.paraphrase,
    question: 'Which safety gear is too scratched to use?',
    gold: [GoldSegment('ml-werkstatt-de', 5)],
    requiredTerms: [
      ['schutzbrillen', 'goggles', 'glasses'],
    ],
  ),
  EvalQuestion(
    id: 'X6',
    stratum: Stratum.paraphrase,
    question: 'Where is the school party held if it rains?',
    gold: [GoldSegment('ml-schulfest-de', 0)],
    requiredTerms: [
      ['turnhalle', 'gym'],
    ],
  ),
  EvalQuestion(
    id: 'X7',
    stratum: Stratum.paraphrase,
    question: 'Which ingredient must stay out of the cake?',
    gold: [GoldSegment('ml-schulfest-de', 5)],
    requiredTerms: [
      ['nüsse', 'nuts'],
    ],
  ),
  EvalQuestion(
    id: 'X8',
    stratum: Stratum.paraphrase,
    question: 'Why has nobody been able to use the lift?',
    gold: [GoldSegment('ml-vecinos-es', 0)],
    requiredTerms: [
      ['pieza', 'part'],
    ],
  ),
  EvalQuestion(
    id: 'X9',
    stratum: Stratum.paraphrase,
    question: 'Who will water the plants over the summer?',
    gold: [GoldSegment('ml-vecinos-es', 2)],
    requiredTerms: [
      ['evaristo'],
    ],
  ),
  EvalQuestion(
    id: 'X10',
    stratum: Stratum.paraphrase,
    question: 'What must be thrown away before the inspection?',
    gold: [GoldSegment('ml-cocina-es', 4)],
    requiredTerms: [
      ['cuchillos', 'knives'],
    ],
  ),
  EvalQuestion(
    id: 'X11',
    stratum: Stratum.paraphrase,
    question: 'Why can guests not sit outside at the moment?',
    gold: [GoldSegment('ml-cocina-es', 5)],
    requiredTerms: [
      ['pintan', 'painting', 'painted'],
    ],
  ),
  EvalQuestion(
    id: 'X12',
    stratum: Stratum.paraphrase,
    question: 'How did the deer get into the garden?',
    gold: [GoldSegment('ml-kert-hu', 3)],
    requiredTerms: [
      ['kapu', 'gate'],
    ],
  ),
  EvalQuestion(
    id: 'X13',
    stratum: Stratum.paraphrase,
    question: "Where do the children's books go during the renovation?",
    gold: [GoldSegment('ml-konyvtar-hu', 0)],
    requiredTerms: [
      ['első emelet', 'first floor'],
    ],
  ),
  EvalQuestion(
    id: 'X14',
    stratum: Stratum.paraphrase,
    question: 'What should be done with the old maps before they fall apart?',
    gold: [GoldSegment('ml-konyvtar-hu', 2)],
    requiredTerms: [
      ['szkennel', 'scan'],
    ],
  ),
  EvalQuestion(
    id: 'X15',
    stratum: Stratum.paraphrase,
    question: 'Do we need extra helpers for the weekend?',
    gold: [GoldSegment('ml-feria-es', 3)],
    requiredTerms: [
      ['dos', 'two'],
    ],
  ),
  EvalQuestion(
    id: 'X16',
    stratum: Stratum.paraphrase,
    question: 'Warum war der Akku beim Aufnehmen so schnell leer?',
    gold: [
      GoldSegment('hs-battery-investigation', 1),
      GoldSegment('hs-battery-investigation', 2),
      GoldNote('hs-battery-investigation', NoteKind.summary),
    ],
    requiredTerms: [
      ['repaint', 'painter'],
    ],
  ),
  EvalQuestion(
    id: 'X17',
    stratum: Stratum.paraphrase,
    question: '¿Qué falta para poder mudarnos de oficina?',
    gold: [
      GoldSegment('hs-office-move', 0),
      GoldNote('hs-office-move', NoteKind.summary),
    ],
    requiredTerms: [
      ['lease', 'contrato'],
    ],
  ),
  EvalQuestion(
    id: 'X18',
    stratum: Stratum.paraphrase,
    question: 'Ki törölheti a felvételeket?',
    gold: [
      GoldSegment('hs-data-retention', 2),
      GoldNote('hs-data-retention', NoteKind.summary),
    ],
    requiredTerms: [
      ['user', 'felhasználó'],
    ],
  ),
  EvalQuestion(
    id: 'X19',
    stratum: Stratum.paraphrase,
    question: '¿Cuántas personas probaron a importar una nota de voz?',
    gold: [
      GoldSegment('hs-usability-test', 0),
      GoldNote('hs-usability-test', NoteKind.summary),
    ],
    requiredTerms: [
      ['five', 'cinco'],
    ],
  ),
  EvalQuestion(
    id: 'X20',
    stratum: Stratum.paraphrase,
    question: 'Kinek kell kávét rendelnie, ha elfogyott?',
    gold: [GoldSegment('hs-kitchen-rota', 2)],
    requiredTerms: [
      ['finishes', 'aki'],
    ],
  ),

  // ───────────────────────────────────────────────────── same language · 17
  EvalQuestion(
    id: 'S4',
    stratum: Stratum.paraphrase,
    question: 'Wie lange warten wir auf das Bauteil für die defekte Maschine?',
    gold: [GoldSegment('ml-werkstatt-de', 1)],
    requiredTerms: [
      ['zehn', '10'],
    ],
  ),
  EvalQuestion(
    id: 'S5',
    stratum: Stratum.paraphrase,
    question: 'Wer arbeitet die frischen Kollegen ein?',
    gold: [GoldSegment('ml-werkstatt-de', 2)],
    requiredTerms: [
      ['henrike'],
    ],
  ),
  EvalQuestion(
    id: 'S6',
    stratum: Stratum.paraphrase,
    question: 'Wann beginnt künftig der letzte Arbeitstag der Woche?',
    gold: [GoldSegment('ml-werkstatt-de', 4)],
    requiredTerms: [
      ['sechs', '6'],
    ],
  ),
  EvalQuestion(
    id: 'S7',
    stratum: Stratum.paraphrase,
    question: 'Wer liefert alles fürs Würstchenbraten?',
    gold: [GoldSegment('ml-schulfest-de', 1)],
    requiredTerms: [
      ['brandis'],
    ],
  ),
  EvalQuestion(
    id: 'S8',
    stratum: Stratum.paraphrase,
    question: 'Warum darf auf dem Spielgerät gerade niemand turnen?',
    gold: [GoldSegment('ml-schulfest-de', 4)],
    requiredTerms: [
      ['prüfer'],
    ],
  ),
  EvalQuestion(
    id: 'S9',
    stratum: Stratum.paraphrase,
    question: 'An welchem Wochentag üben die Schauspieler?',
    gold: [GoldSegment('ml-schulfest-de', 2)],
    requiredTerms: [
      ['mittwoch'],
    ],
  ),
  EvalQuestion(
    id: 'S10',
    stratum: Stratum.paraphrase,
    question: '¿Qué plato hemos quitado del menú por ahora?',
    gold: [GoldSegment('ml-cocina-es', 1)],
    requiredTerms: [
      ['pulpo'],
    ],
  ),
  EvalQuestion(
    id: 'S11',
    stratum: Stratum.paraphrase,
    question: '¿Dónde está la errata de los menús recién impresos?',
    gold: [GoldSegment('ml-cocina-es', 3)],
    requiredTerms: [
      ['postres'],
    ],
  ),
  EvalQuestion(
    id: 'S12',
    stratum: Stratum.paraphrase,
    question: '¿A quién le toca el primer turno de la semana?',
    gold: [GoldSegment('ml-cocina-es', 2)],
    requiredTerms: [
      ['inés'],
    ],
  ),
  EvalQuestion(
    id: 'S13',
    stratum: Stratum.paraphrase,
    question: '¿Dónde vamos a guardar las bicis?',
    gold: [GoldSegment('ml-vecinos-es', 4)],
    requiredTerms: [
      ['contadores'],
    ],
  ),
  EvalQuestion(
    id: 'S14',
    stratum: Stratum.paraphrase,
    question: '¿Qué animal no deja dormir a nadie?',
    gold: [GoldSegment('ml-vecinos-es', 1)],
    requiredTerms: [
      ['perro'],
    ],
  ),
  EvalQuestion(
    id: 'S15',
    stratum: Stratum.paraphrase,
    question: '¿Por qué no nos juntamos esta vez en el sitio habitual?',
    gold: [GoldSegment('ml-vecinos-es', 5)],
    requiredTerms: [
      ['obras'],
    ],
  ),
  EvalQuestion(
    id: 'S16',
    stratum: Stratum.paraphrase,
    question: 'Mikor kerülhet földbe a paradicsom?',
    gold: [GoldSegment('ml-kert-hu', 0)],
    requiredTerms: [
      ['fagyosszentek'],
    ],
  ),
  EvalQuestion(
    id: 'S17',
    stratum: Stratum.paraphrase,
    question: 'Ki szerez új slagot?',
    gold: [GoldSegment('ml-kert-hu', 1)],
    requiredTerms: [
      ['bence'],
    ],
  ),
  EvalQuestion(
    id: 'S18',
    stratum: Stratum.paraphrase,
    question: 'Hova tegyem, amit kikölcsönöztem?',
    gold: [GoldSegment('ml-konyvtar-hu', 4)],
    requiredTerms: [
      ['doboz'],
    ],
  ),
  EvalQuestion(
    id: 'S19',
    stratum: Stratum.paraphrase,
    question: 'Melyik hónapban nem lehet kölcsönözni?',
    gold: [GoldSegment('ml-konyvtar-hu', 3)],
    requiredTerms: [
      ['augusztus'],
    ],
  ),
  EvalQuestion(
    id: 'S20',
    stratum: Stratum.paraphrase,
    question: 'Mi a baj a lámpákkal?',
    gold: [GoldSegment('ml-konyvtar-hu', 5)],
    requiredTerms: [
      ['villog'],
    ],
  ),
];
