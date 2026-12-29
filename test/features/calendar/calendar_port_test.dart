import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/calendar/calendar_port.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const port = PlatformCalendarPort();
  const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');

  final calls = <MethodCall>[];
  Object? reply;

  void answer(MethodChannel channel) {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return reply;
          });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  setUp(() {
    calls.clear();
    reply = null;
    answer(port.channel);
    answer(permissions);
  });

  test('reads events the way both platforms send them', () async {
    final from = DateTime(2026, 7, 21, 14, 5);
    final to = from.add(const Duration(minutes: 10));
    reply = [
      {
        'title': 'Harbour project',
        'beginMs': from.millisecondsSinceEpoch,
        'endMs': to.millisecondsSinceEpoch,
        'allDay': false,
        'declined': true,
        'cancelled': false,
      },
      // Android's title can be null, and so can everything else.
      {'title': null, 'beginMs': 1, 'endMs': 2},
      {'title': 'Nowhere in time'},
    ];

    final events = await port.eventsBetween(from, to);
    expect(calls.single.method, 'events');
    expect(calls.single.arguments, {
      'fromMs': from.millisecondsSinceEpoch,
      'toMs': to.millisecondsSinceEpoch,
    });
    expect(events, hasLength(2));
    expect(events.first.title, 'Harbour project');
    expect(events.first.begin, from);
    expect(events.first.end, to);
    expect(events.first.declined, isTrue);
    expect(events.first.allDay || events.first.cancelled, isFalse);
    expect(events.last.title, '');
  });

  group('access', () {
    test('is asked for on Android by Minute itself, to read only', () async {
      for (final access in CalendarAccess.values) {
        reply = access.name;
        expect(await port.requestAccess(), access);
        expect(await port.access(), access);
      }
      expect(
        {for (final call in calls) call.method},
        {'requestAccess', 'access'},
      );

      reply = 'a word from another version';
      expect(await port.access(), CalendarAccess.denied);
    });

    test('is asked for on iOS by permission_handler', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const fullAccess = 37;
      // The plugin's numbers for a status.
      for (final (status, access) in const [
        (0, CalendarAccess.denied),
        (1, CalendarAccess.granted),
        (2, CalendarAccess.blocked),
        (4, CalendarAccess.blocked),
      ]) {
        reply = status;
        expect(await port.access(), access);
        reply = {fullAccess: status};
        expect(await port.requestAccess(), access);
      }
      expect(calls.first.arguments, fullAccess);
      expect(calls.last.arguments, [fullAccess]);
    });
  });
}
