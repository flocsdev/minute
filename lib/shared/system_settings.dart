/// The way to the system's own page for this app.
library;

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/logging.dart';

/// Opens it, because a permission the system no longer asks for can only be
/// given back there. When it will not open, says how to get there by hand.
///
/// [toAllow] is the permission as people call it: `the microphone`.
Future<void> openSystemSettings(
  BuildContext context, {
  required String toAllow,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await openAppSettings();
  } on Object catch (error) {
    logWarning('settings', 'could not open the system settings', error);
  }
  if (opened) return;
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        "Couldn't open Settings. Open it from your home screen and allow "
        '$toAllow for Minute.',
      ),
    ),
  );
}
