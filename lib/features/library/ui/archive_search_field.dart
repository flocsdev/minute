// Framework: Flutter
// Screen: Archive → search field

/// Where a recording is looked for.
library;

import 'package:flutter/material.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';

class ArchiveSearchField extends StatelessWidget {
  const ArchiveSearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// Called with what is in the field, also when it was cleared.
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    const target = BoxConstraints(
      minWidth: MinuteMetrics.touchTarget,
      minHeight: MinuteMetrics.touchTarget,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
      child: ValueListenableBuilder(
        valueListenable: controller,
        builder: (context, value, _) => TextField(
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          textInputAction: TextInputAction.search,
          // People search for names, and a name is what autocorrect changes.
          autocorrect: false,
          style: MinuteType.body.copyWith(color: colors.text),
          decoration: InputDecoration(
            // One step up from the page, not the two of a field being filled
            // in: it is a way through the list, and part of it.
            fillColor: colors.panel,
            hintText: 'Search titles, transcripts and summaries',
            hintMaxLines: 1,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              vertical: MinuteSpace.md,
            ),
            prefixIcon: Icon(Icons.search, size: 20, color: colors.mute),
            // Not a target, so no wider than its margins.
            prefixIconConstraints: const BoxConstraints(
              minWidth: MinuteSpace.md * 2 + 20,
              minHeight: MinuteMetrics.touchTarget,
            ),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                    iconSize: 20,
                    color: colors.mute,
                    constraints: target,
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close),
                  ),
            suffixIconConstraints: target,
          ),
        ),
      ),
    );
  }
}
