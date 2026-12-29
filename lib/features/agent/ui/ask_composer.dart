// Framework: Flutter
// Screen: Ask → the question field

/// Where a question is written, and the one bright control on this tab.
library;

import 'package:flutter/material.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';

class AskComposer extends StatelessWidget {
  const AskComposer({
    required this.controller,
    required this.focusNode,
    required this.writing,
    required this.hint,
    required this.onSend,
    required this.onStop,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// True while an answer is being written, which can be stopped.
  final bool writing;

  /// "Ask a follow-up" inside a thread: the field says which thread the next
  /// question lands in before it is sent.
  final String hint;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.sm,
        MinuteSpace.gutter,
        MinuteSpace.sm,
      ),
      child: ListenableBuilder(
        listenable: focusNode,
        // The control is in the field rather than beside it, so that the whole
        // reads as one object, and at its foot when the question grows.
        builder: (context, child) => Container(
          decoration: BoxDecoration(
            color: colors.panel,
            borderRadius: MinuteRadius.control,
          ),
          // As every other field shows it has the keyboard.
          foregroundDecoration: BoxDecoration(
            borderRadius: MinuteRadius.control,
            border: focusNode.hasFocus
                ? Border.all(color: colors.text, width: 1.5)
                : null,
          ),
          child: child,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                maxLines: 4,
                minLines: 1,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                style: MinuteType.body.copyWith(color: colors.text),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: MinuteType.body.copyWith(color: colors.mute),
                  hintMaxLines: 1,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  constraints: const BoxConstraints(
                    minHeight: MinuteMetrics.touchTarget,
                  ),
                  contentPadding: const EdgeInsets.fromLTRB(
                    MinuteSpace.md,
                    MinuteSpace.md,
                    MinuteSpace.sm,
                    MinuteSpace.md,
                  ),
                ),
              ),
            ),
            if (writing)
              _RoundControl(
                icon: Icons.stop_rounded,
                label: 'Stop',
                onPressed: onStop,
              )
            else
              ValueListenableBuilder(
                valueListenable: controller,
                builder: (context, value, _) => _RoundControl(
                  icon: Icons.arrow_upward,
                  label: 'Send',
                  onPressed: value.text.trim().isEmpty ? null : onSend,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 40 dp to look at and 48 to touch.
class _RoundControl extends StatelessWidget {
  const _RoundControl({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;

  /// Null while there is nothing to send.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return IconButton(
      onPressed: onPressed,
      tooltip: label,
      iconSize: 20,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(40),
        minimumSize: const Size.square(40),
        padding: EdgeInsets.zero,
        shape: const CircleBorder(),
        tapTargetSize: MaterialTapTargetSize.padded,
        backgroundColor: colors.bright,
        foregroundColor: colors.onBright,
        disabledBackgroundColor: colors.ridge,
        disabledForegroundColor: colors.mute,
      ),
      icon: Icon(icon),
    );
  }
}
