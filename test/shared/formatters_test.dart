import 'package:flutter_test/flutter_test.dart';
import 'package:minute/shared/formatters.dart';

void main() {
  group('formatDuration', () {
    test('reads as a scanning value, not a clock', () {
      expect(formatDuration(const Duration(minutes: 42)), '42 min');
      expect(formatDuration(const Duration(minutes: 6)), '6 min');
      expect(
        formatDuration(const Duration(hours: 1, minutes: 51)),
        '1 h 51 min',
      );
    });

    test('under a minute is stated, not rounded to zero', () {
      expect(formatDuration(const Duration(seconds: 20)), '< 1 min');
      expect(formatDuration(Duration.zero), '< 1 min');
    });

    test('an exact hour drops the minutes rather than saying 0', () {
      expect(formatDuration(const Duration(hours: 2)), '2 h 0 min');
    });
  });

  group('formatShortLength', () {
    test('counts seconds under a minute, and minutes from one on', () {
      expect(formatShortLength(const Duration(seconds: 12)), '12 s');
      expect(formatShortLength(const Duration(seconds: 59)), '59 s');
      expect(formatShortLength(const Duration(seconds: 60)), '1 min');
      expect(formatShortLength(const Duration(minutes: 72)), '1 h 12 min');
    });

    test('is never no time at all', () {
      expect(formatShortLength(const Duration(milliseconds: 300)), '1 s');
    });
  });

  group('formatInterruption', () {
    test('counts seconds under a minute, and minutes above one', () {
      expect(
        formatInterruption(const Duration(seconds: 12)),
        'interrupted for 12 s',
      );
      expect(
        formatInterruption(const Duration(seconds: 150)),
        'interrupted for 2 min',
      );
    });

    test('is never no time at all', () {
      expect(
        formatInterruption(const Duration(milliseconds: 300)),
        'interrupted for 1 s',
      );
    });
  });

  group('formatClock', () {
    test('grows a column only when it needs one', () {
      expect(formatClock(const Duration(minutes: 4, seconds: 12)), '04:12');
      expect(formatClock(Duration.zero), '00:00');
      expect(
        formatClock(const Duration(hours: 1, minutes: 51, seconds: 4)),
        '1:51:04',
      );
    });
  });

  group('formatTimecode', () {
    test('is always full width, so the margin column stays a column', () {
      expect(formatTimecode(const Duration(minutes: 4, seconds: 12)),
          '00:04:12');
      expect(
        formatTimecode(const Duration(hours: 1, minutes: 51, seconds: 4)),
        '01:51:04',
      );
    });
  });

  group('formatDateHeader', () {
    final now = DateTime(2026, 7, 21, 14, 0);

    test('uses relative labels only for the two days people think that way',
        () {
      expect(formatDateHeader(DateTime(2026, 7, 21, 9), now: now), 'TODAY');
      expect(
        formatDateHeader(DateTime(2026, 7, 20, 9), now: now),
        'YESTERDAY',
      );
      expect(
        formatDateHeader(DateTime(2026, 7, 19, 9), now: now),
        'SUNDAY 19 JULY',
      );
    });

    test('a different year is stated', () {
      expect(
        formatDateHeader(DateTime(2025, 3, 4), now: now),
        'TUESDAY 4 MARCH 2025',
      );
    });
  });

  group('formatCount', () {
    test('the plural is part of the sentence, not a trailing (s)', () {
      expect(formatCount(0, 'action', 'actions'), 'no actions');
      expect(formatCount(1, 'action', 'actions'), '1 action');
      expect(formatCount(3, 'action', 'actions'), '3 actions');
    });
  });

  group('formatBytes', () {
    test('gives precision the reader can use, and no more', () {
      expect(formatBytes(1807522), '1.7 MB');
      expect(formatBytes(237115547), '226 MB');
      expect(formatBytes(1181116006), '1.1 GB');
      expect(formatBytes(315894), '308 KB');
    });
  });

  group('formatTimecodeShort', () {
    test('says no more than it has to', () {
      expect(formatTimecodeShort(Duration.zero), '0:00');
      expect(
        formatTimecodeShort(const Duration(minutes: 4, seconds: 12)),
        '4:12',
      );
      expect(
        formatTimecodeShort(const Duration(minutes: 59, seconds: 59)),
        '59:59',
      );
      expect(
        formatTimecodeShort(const Duration(hours: 1, minutes: 2, seconds: 5)),
        '1:02:05',
      );
    });
  });

  test('formatDateAndTime says exactly when', () {
    expect(
      formatDateAndTime(DateTime(2026, 7, 21, 9, 5)),
      'Tuesday 21 July 2026, 09:05',
    );
  });

  test('formatSampleRate has a decimal only when there is one', () {
    expect(formatSampleRate(16000), '16 kHz');
    expect(formatSampleRate(44100), '44.1 kHz');
  });

  test('cutAtWord keeps whole words, and what fits', () {
    expect(cutAtWord('Kitchen quote', 13), 'Kitchen quote');
    expect(cutAtWord('Kitchen quote', 12), 'Kitchen');
    expect(cutAtWord('Kitchen quote, and more', 14), 'Kitchen quote');
    expect(cutAtWord('Kitchenquote', 7), 'Kitchen');
    // Counted as people count them, and never cut in half.
    expect(cutAtWord('🎸🎸🎸', 3), '🎸🎸🎸');
    expect(cutAtWord('🎸🎸🎸', 2), '🎸🎸');
  });
}
