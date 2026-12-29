/// The one Android foreground service, shared by everything that needs it.
///
/// Two jobs need the process kept alive with the app out of sight, and they
/// need it for different reasons that Android checks separately:
///
/// - **recording** — the `microphone` type, which is what exempts an open
///   microphone from the background restrictions;
/// - **processing** — cleanup, transcription of a deferred recording, and the
///   summary, which run *after* the microphone has closed. The `dataSync` type.
///
/// The second used to have nothing. The recording service was stopped the
/// moment capture ended, before any of that work started, and since Android 14
/// a cached app is frozen ten seconds after the user leaves it — every thread
/// suspended (source.android.com, "Cached apps freezer"). A summary the user
/// walked away from did not run slowly; it did not run at all until they came
/// back.
///
/// `flutter_foreground_task` runs a single service, so the two cannot each
/// start their own. This holds the set of current claims and keeps the one
/// service running with exactly the types they add up to, restarting it when
/// that changes. A restart is always made from the foreground: claims are
/// taken on a user's tap (Record, Stop) or at launch, and only *released* from
/// the background, which Android permits.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../../../core/logging.dart';

/// Why the process is being kept alive.
enum KeepAliveClaim {
  recording,
  processing;

  /// What the notification says while this is the most important claim.
  ({String title, String text}) get defaultNotice => switch (this) {
    recording => (title: 'Recording', text: ''),
    processing => (
      title: 'Finishing your recording',
      // Not where: the online model may be writing the summary.
      text: 'Writing the transcript and summary',
    ),
  };
}

/// The Android foreground-service types this app uses.
enum ServiceType { microphone, dataSync }

/// The platform calls, behind an interface so the claim logic is testable.
abstract interface class ServiceControl {
  Future<bool> get isRunning;

  Future<void> start({
    required List<ServiceType> types,
    required String title,
    required String text,
  });

  Future<void> update({required String title, required String text});

  Future<void> stop();
}

/// Holds the claims and keeps the service's types in step with them.
class ForegroundServiceHost {
  ForegroundServiceHost(this._control);

  final ServiceControl _control;

  final Set<KeepAliveClaim> _claims = {};
  final Map<KeepAliveClaim, ({String title, String text})> _notices = {};
  List<ServiceType>? _runningTypes;

  /// Serializes changes. Two claims arriving together must not both see the
  /// service stopped and both start it.
  Future<void> _lock = Future<void>.value();

  Set<KeepAliveClaim> get claims => Set.unmodifiable(_claims);

  Future<void> claim(KeepAliveClaim claim, {String? title, String? text}) =>
      _serialized(() async {
        _claims.add(claim);
        _notices[claim] = (
          title: title ?? claim.defaultNotice.title,
          text: text ?? claim.defaultNotice.text,
        );
        await _apply();
      });

  Future<void> release(KeepAliveClaim claim) => _serialized(() async {
    if (!_claims.remove(claim)) return;
    _notices.remove(claim);
    await _apply();
  });

  /// Updates the notification for [claim], if it is held.
  Future<void> update(
    KeepAliveClaim claim, {
    required String title,
    required String text,
  }) => _serialized(() async {
    if (!_claims.contains(claim)) return;
    _notices[claim] = (title: title, text: text);
    if (_runningTypes == null) return;
    final notice = _notice();
    await _control.update(title: notice.title, text: notice.text);
  });

  /// The types the current claims need. Recording first, because a recording
  /// that loses its microphone exemption is the failure that loses data.
  static List<ServiceType> typesFor(Set<KeepAliveClaim> claims) => [
    if (claims.contains(KeepAliveClaim.recording)) ServiceType.microphone,
    if (claims.contains(KeepAliveClaim.processing)) ServiceType.dataSync,
  ];

  ({String title, String text}) _notice() {
    for (final claim in KeepAliveClaim.values) {
      if (_notices[claim] case final notice?) return notice;
    }
    return KeepAliveClaim.processing.defaultNotice;
  }

  Future<void> _apply() async {
    final wanted = typesFor(_claims);

    if (wanted.isEmpty) {
      if (_runningTypes != null || await _control.isRunning) {
        await _control.stop();
      }
      _runningTypes = null;
      return;
    }

    final notice = _notice();
    if (_sameTypes(_runningTypes, wanted)) {
      await _control.update(title: notice.title, text: notice.text);
      return;
    }

    // A service's types are fixed when it starts, so a change is a restart.
    if (_runningTypes != null || await _control.isRunning) {
      await _control.stop();
    }
    await _control.start(types: wanted, title: notice.title, text: notice.text);
    _runningTypes = wanted;
  }

  static bool _sameTypes(List<ServiceType>? a, List<ServiceType> b) =>
      a != null && a.length == b.length && a.toSet().containsAll(b);

  Future<void> _serialized(Future<void> Function() body) {
    final next = _lock.then((_) => body()).catchError((Object error) {
      // A service that would not start is a degraded app — work stops when
      // the user leaves — not a broken one. Logged, never thrown at the tap.
      logWarning('background', 'foreground service change failed', error);
    });
    _lock = next;
    return next;
  }
}

/// [ServiceControl] over `flutter_foreground_task`.
///
/// On iOS the plugin runs for **recording only**, exactly as it did before
/// processing had a claim. There is no iOS equivalent of a `dataSync` service:
/// a backgrounded app gets seconds and cannot use the GPU at all — Apple's
/// continued-processing task grants background GPU to M3 iPads and to no
/// iPhone. The summary queue's job there is to not *start* work in the
/// background and to finish it on return.
class FlutterForegroundTaskControl implements ServiceControl {
  const FlutterForegroundTaskControl({required this.callback});

  /// The service isolate's entry point. See `recording_keep_alive.dart` for
  /// why it is deliberately empty.
  final Function callback;

  /// The status-bar icon, by the name its drawable has in the manifest. A name
  /// the manifest does not have raises no error: the plugin then posts the
  /// notification without the icon Android requires.
  static const NotificationIcon notificationIcon = NotificationIcon(
    metaDataName: 'dev.flocs.minute.notification_icon',
  );

  static bool get _supported => Platform.isAndroid || Platform.isIOS;

  @override
  Future<bool> get isRunning async =>
      _supported && await FlutterForegroundTask.isRunningService;

  @override
  Future<void> start({
    required List<ServiceType> types,
    required String title,
    required String text,
  }) async {
    if (!_supported) return;
    if (Platform.isIOS && !types.contains(ServiceType.microphone)) return;
    final result = await FlutterForegroundTask.startService(
      serviceId: 256,
      serviceTypes: [
        for (final type in types)
          switch (type) {
            ServiceType.microphone => ForegroundServiceTypes.microphone,
            ServiceType.dataSync => ForegroundServiceTypes.dataSync,
          },
      ],
      notificationTitle: title,
      notificationText: text,
      // Only here: the plugin keeps it across updates.
      notificationIcon: notificationIcon,
      callback: callback,
    );
    if (result case ServiceRequestFailure(:final error)) throw error;
  }

  @override
  Future<void> update({required String title, required String text}) async {
    if (!await isRunning) return;
    await FlutterForegroundTask.updateService(
      notificationTitle: title,
      notificationText: text,
    );
  }

  @override
  Future<void> stop() async {
    if (!await isRunning) return;
    await FlutterForegroundTask.stopService();
  }
}
