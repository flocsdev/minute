/// What is said when the lock is on and there was nothing to lock with.
library;

import 'package:flutter/material.dart';

/// On whatever page is in front. It has a button and not a deadline: somebody
/// who relies on the lock has to have read it.
void showNotLockedNotice(BuildContext context) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'This phone no longer has a screen lock, so Minute is not locked.',
        ),
        action: SnackBarAction(label: 'OK', onPressed: () {}),
      ),
    );
