import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:minute/features/capture/background/foreground_service_host.dart';
import 'package:minute/features/capture/background/recording_keep_alive.dart';

/// One service, two reasons to run it. The types it runs with have to follow
/// the claims exactly: a recording without `microphone` loses its exemption,
/// and processing without any service is frozen when the user leaves.
void main() {
  late FakeServiceControl control;
  late ForegroundServiceHost host;

  setUp(() {
    control = FakeServiceControl();
    host = ForegroundServiceHost(control);
  });

  test('recording runs the service as microphone', () async {
    await host.claim(KeepAliveClaim.recording, title: 'Recording', text: 'x');

    expect(control.running, [ServiceType.microphone]);
  });

  test('Stop hands the service from recording to processing', () async {
    // The sequence the Stop tap produces: processing is claimed while the
    // app is in front, then the recording claim goes.
    await host.claim(KeepAliveClaim.recording);
    await host.claim(KeepAliveClaim.processing);
    expect(control.running, [ServiceType.microphone, ServiceType.dataSync]);

    await host.release(KeepAliveClaim.recording);

    expect(control.running, [ServiceType.dataSync]);
    expect(control.lastTitle, 'Finishing your recording');
  });

  test(
    'a recording started during processing gets its microphone type',
    () async {
      // The case a naive "already running, do nothing" check gets wrong: the
      // service is up, as dataSync, and a recording would run without the
      // microphone exemption.
      await host.claim(KeepAliveClaim.processing);
      await host.claim(KeepAliveClaim.recording);

      expect(control.running, contains(ServiceType.microphone));
    },
  );

  test('the last release stops the service', () async {
    await host.claim(KeepAliveClaim.processing);
    await host.release(KeepAliveClaim.processing);

    expect(control.running, isNull);
    expect(control.stops, 1);
  });

  test('an unchanged set of types updates rather than restarts', () async {
    await host.claim(KeepAliveClaim.recording, text: 'one');
    await host.update(KeepAliveClaim.recording, title: 'Paused', text: 'two');

    expect(control.starts, 1);
    expect(control.lastTitle, 'Paused');
  });

  test(
    'a service that will not start is logged, not thrown at the tap',
    () async {
      control.startError = StateError('no notification permission');

      await host.claim(KeepAliveClaim.processing);

      expect(control.running, isNull);
    },
  );

  test('the notification icon is one the manifest declares', () {
    // The plugin looks the name up at run time and reports nothing when it is
    // missing, so a rename on one side would only show on a phone.
    const main = 'android/app/src/main';
    final name = FlutterForegroundTaskControl.notificationIcon.metaDataName;
    final drawable = RegExp(
      'android:name="${RegExp.escape(name)}"\\s+'
      'android:resource="@drawable/([a-z_]+)"',
    ).firstMatch(File('$main/AndroidManifest.xml').readAsStringSync());

    expect(drawable, isNotNull, reason: '$name is not in the manifest');
    expect(
      File('$main/res/drawable/${drawable?.group(1)}.xml').existsSync(),
      isTrue,
    );
  });

  test('a share finds the app that is open, not a second one beside it', () {
    // Each activity has an engine of its own, and what keeps a language model
    // away from a recogniser knows of one engine only.
    final manifest = File('android/app/src/main/AndroidManifest.xml');
    final activity = RegExp(
      '<activity\\s+android:name="\\.MainActivity"[^>]*>',
    ).firstMatch(manifest.readAsStringSync());
    expect(activity?.group(0), contains('android:launchMode="singleTask"'));
  });

  group('ProcessingKeepAlive', () {
    test('holds the claim until the last holder lets go', () async {
      final keepAlive = PlatformProcessingKeepAlive(host);

      await keepAlive.acquire(); // Stop
      await keepAlive.acquire(); // the queue's drain
      await keepAlive.release(); // Stop's handoff
      expect(host.claims, contains(KeepAliveClaim.processing));

      await keepAlive.release(); // the drain ends
      expect(host.claims, isEmpty);
      expect(control.running, isNull);
    });

    test('an unmatched release is harmless', () async {
      final keepAlive = PlatformProcessingKeepAlive(host);
      await keepAlive.release();
      await keepAlive.acquire();

      expect(host.claims, contains(KeepAliveClaim.processing));
    });
  });
}

class FakeServiceControl implements ServiceControl {
  List<ServiceType>? running;
  String? lastTitle;
  int starts = 0;
  int stops = 0;
  Object? startError;

  @override
  Future<bool> get isRunning async => running != null;

  @override
  Future<void> start({
    required List<ServiceType> types,
    required String title,
    required String text,
  }) async {
    if (startError case final error?) throw error;
    starts++;
    running = types;
    lastTitle = title;
  }

  @override
  Future<void> update({required String title, required String text}) async {
    lastTitle = title;
  }

  @override
  Future<void> stop() async {
    stops++;
    running = null;
  }
}
