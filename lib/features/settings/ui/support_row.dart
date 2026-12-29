/// *Buy me a coffee*: the one row in Settings that leaves the app.
library;

import 'package:flutter/widgets.dart';

import 'settings_parts.dart';

/// Used here and nowhere else: if a store objects to it, remove this file and
/// its line in `settings_screen.dart`.
final Uri supportPage = Uri.parse('https://buymeacoffee.com/flocsdev');

class SupportRow extends StatelessWidget {
  const SupportRow({super.key});

  @override
  Widget build(BuildContext context) => SettingsLinkRow(
    label: 'Buy me a coffee',
    answer: 'Free, no ads',
    page: supportPage,
  );
}
