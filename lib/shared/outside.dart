/// The ways out of the app: the system's own page for it, and the browser.
library;

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/logging.dart';

/// Opens the system's page for Minute, because a permission the system no
/// longer asks for can only be given back there. When it will not open, says
/// how to get there by hand.
///
/// [toAllow] is the permission as people call it: `the microphone`.
Future<void> openSystemSettings(
  BuildContext context, {
  required String toAllow,
}) => _leave(
  context,
  openAppSettings,
  name: 'the system settings',
  otherwise: SnackBar(
    content: Text(
      "Couldn't open Settings. Open it from your home screen and allow "
      '$toAllow for Minute.',
    ),
  ),
);

/// Hands [page] to the user's own browser. Minute asks the web for nothing:
/// only the browser does, and never inside the app. When no browser takes it,
/// says so and gives the address, to be typed in by hand.
Future<void> openInBrowser(BuildContext context, Uri page) => _leave(
  context,
  () => launchUrl(page, mode: LaunchMode.externalApplication),
  name: 'the browser',
  otherwise: SnackBar(
    // Long enough to copy an address down.
    duration: const Duration(seconds: 10),
    content: Text(
      "Couldn't open your browser. The page is at ${page.host}${page.path}",
    ),
  ),
);

/// Runs [open], and shows [otherwise] when it did not work.
Future<void> _leave(
  BuildContext context,
  Future<bool> Function() open, {
  required String name,
  required SnackBar otherwise,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await open();
  } on Object catch (error) {
    logWarning('settings', 'could not open $name', error);
  }
  if (!opened) messenger.showSnackBar(otherwise);
}
