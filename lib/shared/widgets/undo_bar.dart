// DESIGN BRIEF: someone who has just thrown something away, half a second after
// seeing it was the wrong one.
// LANGUAGE: instrument · live · candid → names what went, and offers the one
// way back while it can still be taken.
// Framework: Flutter

/// The bar every undoable delete ends in.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/logging.dart';

/// Says what went ([said], `Deleted “Standup”`) and offers [undo]. If that
/// throws, [failed] is what the bar says instead.
void showUndoBar(
  ScaffoldMessengerState messenger, {
  required String said,
  required String failed,
  required Future<void> Function() undo,
}) {
  Future<void> putBack() async {
    try {
      await undo();
    } on Object catch (error, stack) {
      logError('undo', 'could not undo a delete', error, stack);
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(said, maxLines: 2, overflow: TextOverflow.ellipsis),
        duration: const Duration(seconds: 6),
        // A bar with an action otherwise stays until it is swiped away.
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => unawaited(putBack()),
        ),
      ),
    );
}
