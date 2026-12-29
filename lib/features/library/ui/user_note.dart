// DESIGN BRIEF: someone who was there and knows the one thing the recording
// does not say.
// LANGUAGE: instrument · live · candid → headed in plain words and never tagged:
// a tag means a machine wrote it, and this is the one part that no machine did.

// Framework: Flutter
// Screen: Minute detail → Summary → your note

/// **Job:** keep one note a person writes about a recording.
/// **Hero:** their words.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/logging.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../settings/ui/settings_parts.dart';
import '../recording.dart';
import 'detail_sections.dart';
import 'selectable_lines.dart';

class UserNoteSection extends StatelessWidget {
  const UserNoteSection({
    required this.recordingId,
    required this.note,
    super.key,
  });

  final int recordingId;

  /// What they wrote, or null before they have.
  final Note? note;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final note = this.note;
    void edit() => unawaited(
      showNoteSheet(context, recordingId: recordingId, current: note?.body),
    );

    return StateFade(
      stateKey: note == null,
      child: Padding(
        padding: const EdgeInsets.only(
          left: MinuteSpace.gutter,
          right: MinuteSpace.gutter,
          bottom: MinuteSpace.lg,
        ),
        child: note == null
            // EMPTY STATE: the way to write one, and no heading over nothing.
            ? QuietAction(label: 'Add a note', onTap: edit)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionHeading(
                    label: 'YOUR NOTE',
                    trailing: InlineAction(
                      label: 'Edit',
                      semanticLabel: 'Edit your note',
                      endPadding: 0,
                      onTap: edit,
                    ),
                  ),
                  SelectableLines(
                    child: Text(
                      note.body,
                      style: MinuteType.reading.copyWith(color: colors.text),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Opens the note for writing. It saves itself; there is nothing to await but
/// the sheet closing.
Future<void> showNoteSheet(
  BuildContext context, {
  required int recordingId,
  required String? current,
}) => showSettingsSheet<void>(
  context,
  title: 'Your note',
  dismissible: false,
  builder: (context) =>
      _NoteEditor(recordingId: recordingId, current: current ?? ''),
);

class _NoteEditor extends ConsumerStatefulWidget {
  const _NoteEditor({required this.recordingId, required this.current});

  final int recordingId;
  final String current;

  @override
  ConsumerState<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends ConsumerState<_NoteEditor> {
  late final _text = TextEditingController(text: widget.current);
  bool _saving = false;
  bool _failed = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    // Nothing to keep. Writing it again would only date it today.
    if (_text.text.trim() == widget.current.trim()) return navigator.pop();
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await ref
          .read(recordingRepositoryProvider)
          .writeUserNote(widget.recordingId, _text.text);
    } on Object catch (error, stack) {
      logError('library', 'could not keep a note', error, stack);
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Grows with the words until the sheet is as tall as it gets, then
          // scrolls inside itself, so Save is never pushed out of reach.
          Flexible(
            child: TextField(
              controller: _text,
              autofocus: true,
              readOnly: _saving,
              minLines: 4,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              style: MinuteType.reading.copyWith(color: colors.text),
              decoration: InputDecoration(
                hintText: 'What you want to remember about this',
                hintStyle: MinuteType.reading.copyWith(color: colors.mute),
              ),
            ),
          ),
          // Here and not in a SnackBar, which would come up under the sheet.
          if (_failed)
            Padding(
              padding: const EdgeInsets.only(top: MinuteSpace.sm),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  "Couldn't save the note. Your words are still here. Try "
                  'again.',
                  style: MinuteType.secondary.copyWith(color: colors.alert),
                ),
              ),
            ),
          const SizedBox(height: MinuteSpace.md),
          Row(
            children: [
              ActionButton(label: 'Save', onTap: _saving ? null : _save),
              const SizedBox(width: MinuteSpace.lg),
              QuietAction(
                label: 'Cancel',
                onTap: _saving ? null : () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
