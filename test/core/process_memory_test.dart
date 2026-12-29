/// Parsing `/proc/self` into a footprint.
///
/// The fixture is a real `smaps_rollup` and `status`, captured from a shell on
/// the reference Galaxy S23 — the format is the kernel's, and a test against an
/// invented one would only prove the parser agrees with its author.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/core/process_memory.dart';

const String _rollup = '''
59e7ea8000-7fcb663000 ---p 00000000 00:00 0                              [rollup]
Rss:                4808 kB
Pss:                1869 kB
Pss_Anon:            784 kB
Pss_File:           1083 kB
Pss_Shmem:             1 kB
Shared_Clean:       2800 kB
Shared_Dirty:        384 kB
Private_Clean:       840 kB
Private_Dirty:       784 kB
Referenced:         4188 kB
Anonymous:           784 kB
Swap:                  8 kB
SwapPss:               3 kB
Locked:                0 kB
''';

const String _status = '''
Name:	sh
VmPeak:	   10960 kB
VmHWM:	    4608 kB
VmRSS:	    4608 kB
VmSwap:	       0 kB
Threads:	1
''';

void main() {
  test('reads the fields the guard decides on', () {
    final memory = parseProcMemory(smapsRollup: _rollup, status: _status)!;

    expect(memory.rssBytes, 4808 * 1024);
    expect(memory.pssBytes, 1869 * 1024);
    expect(memory.swapBytes, 8 * 1024);
    expect(memory.swapPssBytes, 3 * 1024);
    expect(memory.peakRssBytes, 4608 * 1024);
  });

  test(
    'the footprint is what the process is charged, not the shared total',
    () {
      final memory = parseProcMemory(smapsRollup: _rollup, status: _status)!;

      expect(memory.footprintBytes, (1869 + 3) * 1024);
      expect(memory.rssPlusSwapBytes, (4808 + 8) * 1024);
    },
  );

  test('Pss_Anon does not shadow Pss', () {
    // The prefix match a careless parser would make: `Pss_Anon:` starts with
    // `Pss`, and reading it as Pss would undercount by the file pages.
    final memory = parseProcMemory(smapsRollup: _rollup, status: _status)!;

    expect(memory.pssBytes, isNot(784 * 1024));
  });

  test('no Pss means no reading, never a reading of zero', () {
    // A guard that decides on zeros would wave through every replay.
    expect(
      parseProcMemory(smapsRollup: 'Rss: 10 kB\n', status: _status),
      isNull,
    );
  });

  test('falls back to status for RSS and swap when the rollup lacks them', () {
    final memory = parseProcMemory(
      smapsRollup: 'Pss: 100 kB\n',
      status: 'VmRSS:\t 200 kB\nVmSwap:\t 50 kB\n',
    )!;

    expect(memory.rssBytes, 200 * 1024);
    expect(memory.swapBytes, 50 * 1024);
    expect(memory.peakRssBytes, 200 * 1024);
  });
}
