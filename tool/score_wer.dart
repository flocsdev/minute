// Scores a recogniser's transcript against a reference, corpus-level.
//
// Usage: dart run tool/score_wer.dart <reference.txt> <hypothesis.txt> [...]
//
// Each file is plain text; line breaks and punctuation do not matter. Several
// hypotheses may follow one reference, and each gets its own line, so the
// profiles of one recogniser can be compared in one call. Numbers are not
// normalised — see normalizeWords.
// ignore_for_file: avoid_print
import 'dart:io';

import '../test/support/wer.dart';

void main(List<String> args) {
  if (args.length < 2) {
    stderr.writeln(
      'usage: dart run tool/score_wer.dart <reference> <hypothesis>...',
    );
    exit(64);
  }
  final reference = normalizeWords(File(args.first).readAsStringSync());
  for (final path in args.skip(1)) {
    final hypothesis = normalizeWords(File(path).readAsStringSync());
    print('${wordErrorRate(reference, hypothesis)}  $path');
  }
}
