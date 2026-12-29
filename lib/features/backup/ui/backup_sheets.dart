// DESIGN BRIEF: the three questions a backup asks: a new passphrase, an old one,
// and whether to go through with it.
// LANGUAGE: instrument · live · candid → the consequence before the field, the
// reason a button is not enough beside the button.

// Framework: Flutter
// Sheets: Settings → Backup

library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../settings/ui/settings_parts.dart';
import '../backup_controller.dart';

/// A passphrase for a new backup, typed twice. Null when they thought again.
Future<String?> askForNewPassphrase(BuildContext context) =>
    showSettingsSheet<String>(
      context,
      title: 'Choose a passphrase',
      blurb:
          'You need it to restore this backup, on this phone or another. Write '
          'it down: if it is lost, so is what is in the file.',
      dismissible: false,
      builder: (context) => const _NewPassphrase(),
    );

/// The passphrase of the file that was picked. The sheet closes when one opens
/// it, and the controller's state says so.
Future<void> askForPassphrase(BuildContext context) => showSettingsSheet<void>(
  context,
  title: 'Passphrase',
  blurb: 'The one this backup was made with.',
  dismissible: false,
  builder: (context) => const _Unlock(),
);

/// What is in the backup, what is on this phone, and one button that trades
/// them. With no recordings here there is nothing to trade, and it only asks
/// whether this is the right one.
Future<bool> confirmRestore(BuildContext context, RestoreOpened opened) async {
  final colors = MinuteTheme.colorsOf(context);
  final manifest = opened.manifest;
  final here = opened.recordingsHere;
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: colors.panel,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(MinuteSpace.gutter),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(switch (here) {
                null => 'Replace everything on this phone?',
                0 => 'Restore this backup?',
                _ =>
                  'Replace ${formatCount(here, 'recording', 'recordings')} '
                      'on this phone?',
              }, style: MinuteType.heading.copyWith(color: colors.text)),
            ),
            const SizedBox(height: MinuteSpace.md),
            Text(
              'The backup was made on ${formatDateAndTime(manifest.createdAt)}. '
              'It holds '
              '${formatCount(manifest.recordings, 'recording', 'recordings')}'
              '${manifest.recordings == 0
                  ? ''
                  : manifest.includesAudio
                  ? ', with audio'
                  : ', without audio'}.',
              style: MinuteType.reading.copyWith(color: colors.text),
            ),
            if (here != 0) ...[
              const SizedBox(height: MinuteSpace.sm),
              Text(
                'Everything Minute holds here now is deleted: recordings, '
                'audio, transcripts, voices, Ask threads and settings. This '
                'cannot be undone.',
                style: MinuteType.reading.copyWith(color: colors.mute),
              ),
            ],
            const SizedBox(height: MinuteSpace.lg),
            if (here == 0)
              ActionButton(
                label: 'Restore',
                onTap: () => Navigator.of(context).pop(true),
              )
            else
              ActionButton(
                label: 'Replace with the backup',
                destructive: true,
                onTap: () {
                  unawaited(MinuteHaptics.destructiveConfirmed());
                  Navigator.of(context).pop(true);
                },
              ),
            const SizedBox(height: MinuteSpace.sm),
            QuietAction(
              label: here == 0 ? 'Cancel' : 'Keep what is here',
              onTap: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    ),
  );
  return confirmed ?? false;
}

class _NewPassphrase extends StatefulWidget {
  const _NewPassphrase();

  @override
  State<_NewPassphrase> createState() => _NewPassphraseState();
}

class _NewPassphraseState extends State<_NewPassphrase> {
  final _first = TextEditingController();
  final _second = TextEditingController();
  final _secondFocus = FocusNode();

  /// What is wrong with what was typed, said when they try to go on and not
  /// while they are still typing.
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    _secondFocus.dispose();
    super.dispose();
  }

  void _submit() {
    if (_first.text.length < BackupController.minimumPassphrase) {
      return setState(
        () => _error =
            'Use at least ${BackupController.minimumPassphrase} characters.',
      );
    }
    if (_first.text != _second.text) {
      return setState(() => _error = 'The two are not the same.');
    }
    Navigator.of(context).pop(_first.text);
  }

  void _edited(String _) {
    if (_error != null) setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) => _PassphraseForm(
    error: _error,
    action: 'Make a backup',
    onSubmit: _submit,
    fields: [
      _PassphraseField(
        controller: _first,
        hint: 'At least ${BackupController.minimumPassphrase} characters',
        label: 'Passphrase',
        autofocus: true,
        onChanged: _edited,
        onSubmitted: _secondFocus.requestFocus,
      ),
      const SizedBox(height: MinuteSpace.sm),
      _PassphraseField(
        controller: _second,
        focusNode: _secondFocus,
        hint: 'The same again',
        label: 'Passphrase again',
        onChanged: _edited,
        onSubmitted: _submit,
      ),
    ],
  );
}

class _Unlock extends ConsumerStatefulWidget {
  const _Unlock();

  @override
  ConsumerState<_Unlock> createState() => _UnlockState();
}

class _UnlockState extends ConsumerState<_Unlock> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_text.text.isEmpty) return;
    final navigator = Navigator.of(context);
    await ref.read(backupControllerProvider.notifier).unlock(_text.text);
    if (!mounted) return;
    if (ref.read(backupControllerProvider) is RestoreOpened) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(backupControllerProvider);
    final locked = state is RestoreLocked ? state : null;
    final checking = locked?.checking ?? false;
    return _PassphraseForm(
      error: locked?.error,
      action: checking ? 'Checking' : 'Open the backup',
      onSubmit: checking ? null : () => unawaited(_submit()),
      fields: [
        _PassphraseField(
          controller: _text,
          hint: 'Passphrase',
          label: 'Passphrase',
          autofocus: true,
          readOnly: checking,
          onSubmitted: () => unawaited(_submit()),
        ),
      ],
    );
  }
}

/// The fields, what is wrong with them, and the way on.
class _PassphraseForm extends StatelessWidget {
  const _PassphraseForm({
    required this.fields,
    required this.action,
    required this.onSubmit,
    this.error,
  });

  final List<Widget> fields;
  final String action;
  final VoidCallback? onSubmit;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final error = this.error;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        0,
        MinuteSpace.gutter,
        // The field and its buttons stay above the keyboard.
        MediaQuery.viewInsetsOf(context).bottom + MinuteSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...fields,
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: MinuteSpace.sm),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: MinuteType.secondary.copyWith(color: colors.alert),
                ),
              ),
            ),
          const SizedBox(height: MinuteSpace.md),
          Wrap(
            spacing: MinuteSpace.lg,
            runSpacing: MinuteSpace.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ActionButton(label: action, onTap: onSubmit),
              // As wide as its word, or it would take a line for itself.
              IntrinsicWidth(
                child: QuietAction(
                  label: 'Cancel',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Obscured until asked, with nothing the keyboard could learn from it.
class _PassphraseField extends StatefulWidget {
  const _PassphraseField({
    required this.controller,
    required this.hint,
    required this.label,
    required this.onSubmitted,
    this.focusNode,
    this.onChanged,
    this.autofocus = false,
    this.readOnly = false,
  });

  final TextEditingController controller;
  final String hint;
  final String label;
  final VoidCallback onSubmitted;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final bool readOnly;

  @override
  State<_PassphraseField> createState() => _PassphraseFieldState();
}

class _PassphraseFieldState extends State<_PassphraseField> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Semantics(
      label: widget.label,
      child: TextField(
        controller: widget.controller,
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        readOnly: widget.readOnly,
        obscureText: !_shown,
        autocorrect: false,
        enableSuggestions: false,
        style: MinuteType.body.copyWith(color: colors.text),
        decoration: InputDecoration(
          hintText: widget.hint,
          // A passphrase that cannot be reset is worth looking at once.
          suffixIcon: IconButton(
            onPressed: () => setState(() => _shown = !_shown),
            tooltip: _shown ? 'Hide' : 'Show',
            icon: Icon(
              _shown
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 20,
              color: colors.mute,
            ),
          ),
        ),
        onChanged: widget.onChanged,
        onSubmitted: (_) => widget.onSubmitted(),
      ),
    );
  }
}
