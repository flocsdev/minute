/// Questions for somebody who does not know yet what can be asked.
library;

/// Each is one the archive can answer whatever is in it: from the to-do lists,
/// from the latest recording, and from who said a word.
///
/// Not in the first person. Minute does not know whose phone it is on, so *what
/// did I say* has no answer in a transcript.
const List<String> askExamples = [
  'What still needs to be done?',
  'What was decided in my last recording?',
  'Who said what about deadlines?',
];

/// Whether to offer them: there has to be something to ask about, and somebody
/// with [_enough] questions behind them knows how it goes.
bool offersExamples({required int recordings, required int threads}) =>
    recordings > 0 && threads < _enough;

const int _enough = 3;
