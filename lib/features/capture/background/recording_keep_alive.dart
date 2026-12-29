/// Keeping a recording alive with the screen off.
///
/// **The architecture decision here is the one worth reading**
/// (`docs/eng/04-audio-capture.md` §3). `flutter_foreground_task` runs its
/// `TaskHandler` in a *separate background FlutterEngine and isolate*, and the
/// plugin's own reference app puts the recorder inside it. We do not.
///
/// The microphone background exemption is granted to the **process** by the
/// existence of a running `microphone`-typed foreground service. It does not
/// matter which isolate holds the `AudioRecord`. Keeping the recorder in the
/// root isolate means one capture code path for both platforms instead of two,
/// and no marshalling for every audio buffer.
///
/// So the service is used purely as a process and permission keep-alive with a
/// no-op handler. If device testing on an aggressive OEM shows the root engine
/// being throttled, the fallback is moving capture into the handler — which is
/// a wiring change precisely because `CaptureSession` and everything under it
/// is isolate-location-agnostic.
library;

import 'dart:io';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/logging.dart';
import 'foreground_service_host.dart';

/// Keeps the process recording while the app is not in front.
abstract interface class RecordingKeepAlive {
  /// Must be called **while the app is in the foreground**, in the same user
  /// gesture as the record tap. Android 14's `while-in-use` check rejects a
  /// `microphone` foreground service started from the background.
  Future<void> start({required String title});

  /// Updates the ongoing notification — elapsed time, paused state.
  Future<void> update({required String title, required String body});

  Future<void> stop();
}

/// Does nothing. The default in tests and on platforms with no service.
class NoopKeepAlive implements RecordingKeepAlive {
  const NoopKeepAlive();

  @override
  Future<void> start({required String title}) async {}

  @override
  Future<void> update({required String title, required String body}) async {}

  @override
  Future<void> stop() async {}
}

/// The real thing: the shared foreground service's `recording` claim, plus a
/// wake lock on both platforms while the recording screen is up.
class PlatformKeepAlive implements RecordingKeepAlive {
  PlatformKeepAlive(this._host);

  final ForegroundServiceHost _host;

  /// Requests what the service needs, and reports whether it got it.
  ///
  /// `POST_NOTIFICATIONS` must be granted before the service starts (Android
  /// 13+) or it fails **silently** — which is the worst kind of failure,
  /// because recording appears to work until the screen locks.
  static Future<bool> ensurePermissions() async {
    if (!Platform.isAndroid) return true;

    final notifications =
        await FlutterForegroundTask.checkNotificationPermission();
    if (notifications != NotificationPermission.granted) {
      final granted =
          await FlutterForegroundTask.requestNotificationPermission();
      if (granted != NotificationPermission.granted) {
        logWarning(
          'background',
          'notification permission refused — background recording is '
              'unavailable and the app must say so',
        );
        return false;
      }
    }
    return true;
  }

  static void configure() {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        // The id is unchanged so an installed channel keeps the user's
        // settings; the name now covers the processing that follows Stop.
        channelId: 'minute_recording',
        channelName: 'Recording and summaries',
        channelDescription:
            'Shown while Minute is recording, and while it finishes the '
            'transcript and summary afterwards, so both keep working when '
            'your screen is off or you switch apps.',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
        // A BOOT_COMPLETED receiver may not start a microphone FGS.
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        // The handler does nothing, so it never needs to be woken.
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: false,
        autoRunOnMyPackageReplaced: false,
        // A partial wake lock: the CPU keeps running with the screen off,
        // which is what a summary written after Stop actually needs.
        allowWakeLock: true,
        // Nothing in this app needs the network while recording.
        allowWifiLock: false,
      ),
    );
  }

  @override
  Future<void> start({required String title}) async {
    // Held only while recording, so the live transcript doesn't dim during a
    // meeting the user is watching. Released in stop() — holding it in the
    // background is battery theft, and screen lock is fully supported.
    await WakelockPlus.enable();
    await _host.claim(KeepAliveClaim.recording, title: 'Recording', text: title);
  }

  @override
  Future<void> update({required String title, required String body}) =>
      _host.update(KeepAliveClaim.recording, title: title, text: body);

  @override
  Future<void> stop() async {
    await WakelockPlus.disable();
    await _host.release(KeepAliveClaim.recording);
  }
}

/// Keeps the process running while a finished recording is processed.
///
/// Counted, because the holders overlap: Stop holds it across cleanup, the
/// summary queue holds it across its drain, and the claim must last until the
/// last of them lets go.
abstract interface class ProcessingKeepAlive {
  /// Must be called while the app is in the foreground the first time — a
  /// `dataSync` service cannot be started from the background.
  Future<void> acquire();

  Future<void> release();
}

class NoopProcessingKeepAlive implements ProcessingKeepAlive {
  const NoopProcessingKeepAlive();

  @override
  Future<void> acquire() async {}

  @override
  Future<void> release() async {}
}

class PlatformProcessingKeepAlive implements ProcessingKeepAlive {
  PlatformProcessingKeepAlive(this._host);

  final ForegroundServiceHost _host;
  int _holders = 0;

  @override
  Future<void> acquire() async {
    if (_holders++ > 0) return;
    await _host.claim(KeepAliveClaim.processing);
  }

  @override
  Future<void> release() async {
    if (_holders == 0) return;
    if (--_holders > 0) return;
    await _host.release(KeepAliveClaim.processing);
  }
}

/// Entry point for the service isolate.
///
/// Annotated for the AOT compiler, and deliberately empty — see the library
/// comment. If this ever grows a body, the decision above has been reversed and
/// the doc needs to say so.
@pragma('vm:entry-point')
void keepAliveEntry() {
  FlutterForegroundTask.setTaskHandler(_KeepAliveHandler());
}

class _KeepAliveHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}
