// DESIGN BRIEF: someone reading along who finds one word that is not what was
// said, and wants it right without losing their place.
// LANGUAGE: instrument · live · candid → their words in the reading face, one
// bright button, and the offer to make it a habit only when the edit is one
// that could be.

// Framework: Flutter
// Screen: Minute detail → Transcript → a line → Correct…

/// **Job:** put a person's words in place of one line's.
/// **Hero:** the line.
///
/// The page behind says nothing more than the line itself changing. The
/// summary is not written again: it takes minutes, and one word rarely
/// changes what a conversation came to.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/logging.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../settings/ui/settings_parts.dart';
import '../line_correction.dart';
import '../recording.dart';

/// Opens [segment] for correcting. It saves itself; there is nothing to await
/// but the sheet closing.
Future<void> showCorrectLineSheet(
  BuildContext context, {
  required TranscriptSegment segment,
}) => showSettingsSheet<void>(
  context,
  title: 'Correct this line',
  dismissible: false,
  builder: (context) => _LineEditor(segment: segment),
);

class _LineEditor extends ConsumerStatefulWidget {
  const _LineEditor({required this.segment});

  final TranscriptSegment segment;

  @override
  ConsumerState<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends ConsumerState<_LineEditor> {
  late final String _was = asOneLine(widget.segment.displayText);
  late final _text = TextEditingController.fromValue(
    TextEditingValue(
      text: _was,
      selection: TextSelection.collapsed(offset: _was.length),
    ),
  );

  /// The change the box was ticked for. Held as the change and not as a flag,
  /// so typing on, which makes it a different one, clears the tick: nobody
  /// agreed to that one yet.
  WordChange? _always;

  bool _saving = false;
  bool _failed = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save(WordChange? always) async {
    final navigator = Navigator.of(context);
    final repository = ref.read(recordingRepositoryProvider);
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await repository.correctSegment(
        recordingId: widget.segment.recordingId,
        segmentId: widget.segment.id,
        text: _text.text,
      );
      if (always != null) {
        await repository.upsertCorrection(
          wrong: always.wrong,
          right: always.right,
        );
      }
    } on Object catch (error, stack) {
      logError('library', 'could not correct a line', error, stack);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failed = true;
      });
      return;
    }
    if (mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        0,
        MinuteSpace.gutter,
        // The field and its buttons stay above the keyboard.
        MediaQuery.viewInsetsOf(context).bottom + MinuteSpace.lg,
      ),
      child: ListenableBuilder(
        listenable: _text,
        builder: (context, _) {
          final now = asOneLine(_text.text);
          final change = replacedWords(_was, now, heard: widget.segment.text);
          final always = change != null && change == _always;
          final canSave = !_saving && now.isNotEmpty && now != _was;

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Everything but the buttons scrolls, so at large text, over a
              // keyboard, Save is still there to press.
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        label: 'What was said',
                        child: TextField(
                          controller: _text,
                          autofocus: true,
                          readOnly: _saving,
                          minLines: 2,
                          maxLines: null,
                          // A line of a transcript has no line breaks in it, so
                          // the key that would add one puts the keyboard away.
                          keyboardType: TextInputType.text,
                          textInputAction: TextInputAction.done,
                          textCapitalization: TextCapitalization.sentences,
                          style: MinuteType.reading.copyWith(
                            color: colors.text,
                          ),
                          decoration: InputDecoration(
                            hintText: 'What was said',
                            hintStyle: MinuteType.reading.copyWith(
                              color: colors.mute,
                            ),
                          ),
                        ),
                      ),
                      Unfolding(
                        child: change == null
                            ? const SizedBox(width: double.infinity)
                            : _AlwaysChange(
                                change: change,
                                checked: always,
                                onChanged: _saving
                                    ? null
                                    : (checked) => setState(
                                        () => _always = checked ? change : null,
                                      ),
                              ),
                      ),
                      // Here and not in a SnackBar, which would come up under
                      // the sheet.
                      if (_failed)
                        Padding(
                          padding: const EdgeInsets.only(top: MinuteSpace.sm),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              "Couldn't save the change. Your words are still "
                              'here. Try again.',
                              style: MinuteType.secondary.copyWith(
                                color: colors.alert,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: MinuteSpace.md),
              Row(
                children: [
                  ActionButton(
                    label: 'Save',
                    onTap: canSave
                        ? () => unawaited(_save(always ? change : null))
                        : null,
                  ),
                  const SizedBox(width: MinuteSpace.lg),
                  QuietAction(
                    label: 'Cancel',
                    onTap: _saving ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// `☐ Always change “for hundred” to “four hundred”`: the edit as a standing correction,
/// asked for and never assumed.
class _AlwaysChange extends StatelessWidget {
  const _AlwaysChange({
    required this.change,
    required this.checked,
    required this.onChanged,
  });

  final WordChange change;
  final bool checked;

  /// Null while the sheet is saving.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final onChanged = this.onChanged;
    final toggle = onChanged == null ? null : () => onChanged(!checked);
    final label = 'Always change “${change.wrong}” to “${change.right}”';
    final firstLine =
        (MinuteType.body.fontSize ?? 0) * (MinuteType.body.height ?? 1);
    const detail =
        'From now on, in new transcripts. Remove it in Settings.';

    return Semantics(
      container: true,
      checked: checked,
      enabled: toggle != null,
      label: '$label. $detail',
      onTap: toggle,
      excludeSemantics: true,
      child: Pressable(
        onTap: toggle,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: MinuteMetrics.touchTarget,
          ),
          padding: const EdgeInsets.only(
            top: MinuteSpace.md,
            bottom: MinuteSpace.xs,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drawn by Material for its tick; the row is what is pressed.
              // Its box starts at the sheet's margin and sits on the middle of
              // the first line, at any text size.
              IgnorePointer(
                child: SizedBox(
                  width: Checkbox.width,
                  height: math.max(
                    Checkbox.width,
                    MediaQuery.textScalerOf(context).scale(firstLine),
                  ),
                  child: Checkbox(
                    value: checked,
                    onChanged: (_) {},
                    activeColor: colors.bright,
                    checkColor: colors.onBright,
                    side: BorderSide(color: colors.mute, width: 1.5),
                    shape: const RoundedRectangleBorder(
                      borderRadius: MinuteRadius.chip,
                    ),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: const VisualDensity(
                      horizontal: VisualDensity.minimumDensity,
                      vertical: VisualDensity.minimumDensity,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: MinuteSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: MinuteType.body.copyWith(color: colors.text),
                    ),
                    const SizedBox(height: MinuteSpace.xxs),
                    Text(
                      detail,
                      style: MinuteType.secondary.copyWith(color: colors.mute),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
