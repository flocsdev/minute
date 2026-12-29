// DESIGN BRIEF: someone reading a transcript who has just seen the app call
// one person two, or call them nothing at all, and wants to fix it in one go.
// LANGUAGE: instrument · live · candid → the speaker's colour is the same
// one they carry in the strip and down the transcript.

// Framework: Flutter

/// Renaming a speaker, and merging two that turned out to be one.
///
/// Merge lives inside rename on purpose. Renaming *"Recognized Voice 3"* to
/// *"Maya"* when a Maya already exists **is** the user saying they are the same
/// person, so asking them to find a separate merge tool afterwards would be
/// asking them to say it twice.
///
/// Two voices nobody has named have no name to type, so the other voices of the
/// recording are listed as well, each with a way to hear it.
///
/// That correction is not an edge case — the shipped match threshold is a
/// considered guess biased toward calling one person two
/// (`docs/eng/06-ported-logic.md` §5), so this is the path that makes the bias
/// affordable.
///
/// For a voice nobody has named the sheet helps with the answer: it lets the
/// voice be heard, and offers the names said in the recording
/// (`name_suggestions.dart`). Neither names anybody. Only a tap does.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/logging.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../playback/playback_controller.dart';
import '../../speakers/name_suggestion_providers.dart';
import '../../speakers/name_suggestions.dart';
import '../../speakers/voices_here.dart';
import '../recording.dart';
import '../recording_repository.dart';

/// Opens the sheet that names [speaker], from the recording [recordingId].
Future<void> showSpeakerSheet(
  BuildContext context,
  WidgetRef ref,
  Speaker speaker, {
  required int recordingId,
}) async {
  // Read before the sheet: what opened it may be gone when it closes.
  final player = ref.read(playbackControllerProvider(recordingId).notifier);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: MinuteTheme.colorsOf(context).panel,
    // As the other sheets: however much is in it, some of the page is left to
    // tap on.
    builder: (context) => LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.92),
        child: _SpeakerSheet(speaker: speaker, recordingId: recordingId),
      ),
    ),
  );
  await player.stopLine();
}

class _SpeakerSheet extends ConsumerStatefulWidget {
  const _SpeakerSheet({required this.speaker, required this.recordingId});

  final Speaker speaker;
  final int recordingId;

  @override
  ConsumerState<_SpeakerSheet> createState() => _SpeakerSheetState();
}

class _SpeakerSheetState extends ConsumerState<_SpeakerSheet> {
  late final TextEditingController _controller = TextEditingController(
    // A generated placeholder starts empty: the field is asking for a name,
    // and pre-filling `Recognized Voice 3` invites the user to keep it.
    text: widget.speaker.isNamed ? widget.speaker.displayName : '',
  );
  final _focus = FocusNode();
  late final VoiceInRecording _voice = (
    recordingId: widget.recordingId,
    speakerId: widget.speaker.id,
  );
  bool _busy = false;
  bool _failed = false;

  /// The voice whose line was asked for last. What the player has to say is
  /// said where it was asked.
  late int _asked = widget.speaker.id;

  @override
  void initState() {
    super.initState();
    if (widget.speaker.isNamed) {
      _focus.requestFocus();
      return;
    }
    // With names to tap, the keyboard would cover them and Save. Decided once,
    // by the first answer: names that come later move nothing.
    var decided = false;
    ref.listenManual(nameSuggestionsProvider(_voice), (_, names) {
      if (decided || names == null) return;
      decided = true;
      if (names.isEmpty) _focus.requestFocus();
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final segments =
        ref.watch(segmentsProvider(widget.recordingId)).value ??
        const <TranscriptSegment>[];
    final here = voicesHere(
      segments,
      ref.watch(speakersInProvider(widget.recordingId)).value ?? const [],
    );
    final voice = here
        .where((v) => v.speaker.id == widget.speaker.id)
        .firstOrNull;
    // Without a line of its own there is nothing to set the others beside.
    final othersHere = [
      if (voice != null)
        for (final other in here)
          if (other != voice) other,
    ];
    final listed = {for (final other in othersHere) other.speaker.id};
    final others = (ref.watch(allSpeakersProvider).value ?? const <Speaker>[])
        .where(
          (s) =>
              s.id != widget.speaker.id && s.isNamed && !listed.contains(s.id),
        )
        .toList();
    final hasAudio = ref.watch(
      recordingProvider(
        widget.recordingId,
      ).select((r) => r?.audioRetained ?? false),
    );
    final askedHere = _asked == widget.speaker.id;
    final suggestions = widget.speaker.isNamed
        ? const <NameSuggestion>[]
        : ref.watch(nameSuggestionsProvider(_voice)) ?? const [];

    return SafeArea(
      // Around what scrolls and not inside it, so that the field is brought
      // above the keyboard rather than under it.
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(MinuteSpace.gutter),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.speaker.label,
                style: MinuteType.secondaryStrong.copyWith(
                  color: widget.speaker.isNamed ? colors.text : colors.mute,
                ),
              ),
              const SizedBox(height: MinuteSpace.xs),
              Text(
                'Who is this?',
                style: MinuteType.heading.copyWith(color: colors.text),
              ),
              const SizedBox(height: MinuteSpace.xs),
              Text(
                // Says plainly that the app guessed. The product rule is that
                // attribution is a suggestion; the copy has to carry it.
                'Minute matched this voice on how it sounds. The name applies '
                'everywhere this speaker appears.',
                style: MinuteType.secondary.copyWith(color: colors.mute),
              ),
              const SizedBox(height: MinuteSpace.lg),

              if (longestLineOf(widget.speaker.id, segments) case final said?)
                _VoiceLine(
                  said,
                  recordingId: widget.recordingId,
                  hasAudio: hasAudio,
                  asked: askedHere,
                  onAsked: () => _ask(widget.speaker.id),
                ),

              TextField(
                controller: _controller,
                focusNode: _focus,
                enabled: !_busy,
                textCapitalization: TextCapitalization.words,
                style: MinuteType.reading.copyWith(color: colors.text),
                decoration: InputDecoration(
                  hintText: 'Name',
                  hintStyle: MinuteType.reading.copyWith(color: colors.mute),
                  enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: colors.line),
                  ),
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: colors.bright),
                  ),
                ),
                onSubmitted: (_) => unawaited(_save()),
              ),
              // The Index may finish reading the recording while this is open.
              Unfolding(
                child: suggestions.isEmpty
                    ? const SizedBox(width: double.infinity)
                    : _Suggestions(
                        suggestions,
                        onChosen: _busy ? null : _choose,
                      ),
              ),
              if (_failed)
                Padding(
                  padding: const EdgeInsets.only(top: MinuteSpace.md),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      "Couldn't save that. Nothing was changed. Try again.",
                      style: MinuteType.secondary.copyWith(color: colors.alert),
                    ),
                  ),
                ),
              const SizedBox(height: MinuteSpace.md),

              _SheetAction(
                label: 'Save',
                emphasis: true,
                onTap: _busy ? null : () => unawaited(_save()),
              ),

              if (othersHere.isNotEmpty || others.isNotEmpty) ...[
                const SizedBox(height: MinuteSpace.md),
                const Rule(),
                const SizedBox(height: MinuteSpace.md),
                Text(
                  'OR THE SAME PERSON AS',
                  style: MinuteType.label.copyWith(color: colors.mute),
                ),
                const SizedBox(height: MinuteSpace.xxs),
                Text(
                  'Minute errs toward splitting one voice in two rather than '
                  'merging two people into one.',
                  style: MinuteType.secondary.copyWith(color: colors.mute),
                ),
                if (voice != null && othersHere.isNotEmpty) ...[
                  const SizedBox(height: MinuteSpace.lg),
                  _PlayerLabel(
                    'IN THIS RECORDING',
                    recordingId: widget.recordingId,
                    speaks: hasAudio && !askedHere,
                  ),
                  for (final other in othersHere)
                    _OtherVoice(
                      other,
                      line: hasAudio
                          ? longestLineOf(other.speaker.id, segments)
                          : null,
                      onAsked: () => _ask(other.speaker.id),
                      onTap: _busy
                          ? null
                          : () => unawaited(_mergeHere(voice, other)),
                    ),
                  if (hasAudio && !askedHere)
                    _PlayerFailure(recordingId: widget.recordingId),
                  if (others.isNotEmpty) ...[
                    const SizedBox(height: MinuteSpace.md),
                    Text(
                      'OTHER NAMES YOU GAVE',
                      style: MinuteType.label.copyWith(color: colors.mute),
                    ),
                  ],
                ],
                for (final other in others)
                  _SheetAction(
                    label: other.label,
                    onTap: _busy
                        ? null
                        : () => unawaited(_merge(into: other)),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _ask(int speakerId) => setState(() => _asked = speakerId);

  /// The same as typing [name] and pressing Save, so the field says what is
  /// being saved, and still has it if the answer is *Keep separate*.
  void _choose(String name) {
    _controller.text = name;
    unawaited(_save());
  }

  Future<void> _save() async {
    final name = _controller.text.trim();
    if (name.isEmpty || _busy) return;
    setState(() => _busy = true);

    final existing = (ref.read(allSpeakersProvider).value ?? const <Speaker>[])
        .where(
          (s) =>
              s.id != widget.speaker.id &&
              s.isNamed &&
              s.label.toLowerCase() == name.toLowerCase(),
        )
        .firstOrNull;

    // Typing a name that already exists is the user telling you these are the
    // same person. Ask once, then do the whole thing.
    if (existing != null) {
      final merge = await _confirmMerge(
        '${existing.label} already exists — same person?',
        gone: widget.speaker,
        kept: existing,
      );
      if (!mounted) return;
      if (merge) {
        await _write(
          (r) => r.mergeSpeakers(
            fromId: widget.speaker.id,
            intoId: existing.id,
          ),
        );
      } else {
        setState(() => _busy = false);
      }
      return;
    }

    await _write((r) => r.renameSpeaker(widget.speaker.id, name));
  }

  Future<void> _merge({required Speaker into}) => _mergeAsked(
    '${into.label} already exists — same person?',
    gone: widget.speaker,
    kept: into,
  );

  /// Of two voices in this recording either may be the one to keep.
  Future<void> _mergeHere(VoiceHere voice, VoiceHere other) {
    final (:gone, :kept) = mergeOf(voice, other);
    return _mergeAsked(
      '${voice.speaker.label} and ${other.speaker.label} — same person?',
      gone: gone,
      kept: kept,
    );
  }

  Future<void> _mergeAsked(
    String question, {
    required Speaker gone,
    required Speaker kept,
  }) async {
    if (_busy) return;
    final confirmed = await _confirmMerge(question, gone: gone, kept: kept);
    if (!confirmed || !mounted) return;

    await _write((r) => r.mergeSpeakers(fromId: gone.id, intoId: kept.id));
  }

  /// Makes the one change this sheet is for, and closes it.
  Future<void> _write(
    Future<void> Function(RecordingRepository repository) change,
  ) async {
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await change(ref.read(recordingRepositoryProvider));
    } on Object catch (error, stack) {
      logError('library', 'could not name a voice', error, stack);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failed = true;
      });
      return;
    }
    if (mounted) navigator.pop();
  }

  Future<bool> _confirmMerge(
    String question, {
    required Speaker gone,
    required Speaker kept,
  }) async {
    final colors = MinuteTheme.colorsOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.panel,
        // Names both sides. A confirmation that says "are you sure?" is one
        // people learn to dismiss without reading.
        title: Text(
          question,
          style: MinuteType.body.copyWith(color: colors.text),
        ),
        content: Text(
          'Everything ${gone.label} said becomes ${kept.label}, in every '
          'recording. This cannot be undone automatically.',
          style: MinuteType.secondary.copyWith(color: colors.mute),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Keep separate', style: TextStyle(color: colors.mute)),
          ),
          TextButton(
            onPressed: () {
              MinuteHaptics.destructiveConfirmed();
              Navigator.of(context).pop(true);
            },
            child: Text(
              'Same person',
              style: TextStyle(color: colors.bright),
            ),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}

/// One line this voice said, and the way to hear it.
///
/// A name is a claim about a person, and what identifies them is how they
/// sound. Only the line is played: the rest of the recording is other people.
class _VoiceLine extends StatelessWidget {
  const _VoiceLine(
    this.said, {
    required this.recordingId,
    required this.hasAudio,
    required this.asked,
    required this.onAsked,
  });

  final TranscriptSegment said;
  final int recordingId;
  final bool hasAudio;

  /// Whether this is the line the player was last asked for.
  final bool asked;
  final VoidCallback onAsked;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: MinuteSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PlayerLabel(
            'THIS VOICE SAID',
            recordingId: recordingId,
            speaks: hasAudio && asked,
          ),
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: MinuteSpace.xs),
                  child: Text(
                    '“${said.displayText.trim()}”',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: MinuteType.reading.copyWith(color: colors.text),
                  ),
                ),
              ),
              if (hasAudio)
                _PlayLine(said, tooltip: 'Play this line', onAsked: onAsked),
            ],
          ),
          if (hasAudio && asked) _PlayerFailure(recordingId: recordingId),
        ],
      ),
    );
  }
}

/// Another voice of the same recording: tap it to say that it is this one.
class _OtherVoice extends StatelessWidget {
  const _OtherVoice(
    this.voice, {
    required this.line,
    required this.onAsked,
    required this.onTap,
  });

  final VoiceHere voice;

  /// What to know it by, or null when it cannot be played.
  final TranscriptSegment? line;
  final VoidCallback onAsked;

  /// Null while something is being saved.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final VoiceHere(:speaker, :colour, :said) = voice;
    final length = formatShortLength(said);
    return Row(
      children: [
        Expanded(
          child: _SheetAction(
            label: speaker.label,
            isGuess: !speaker.isNamed,
            semanticLabel: 'The same person as ${speaker.label}',
            colour: colour,
            reading: length,
            onTap: onTap,
          ),
        ),
        if (line case final line?)
          _PlayLine(line, tooltip: 'Play ${speaker.label}', onAsked: onAsked),
      ],
    );
  }
}

/// Plays one line, or stops it.
class _PlayLine extends ConsumerWidget {
  const _PlayLine(this.said, {required this.tooltip, required this.onAsked});

  final TranscriptSegment said;

  /// While it does not play.
  final String tooltip;
  final VoidCallback onAsked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final line = (from: said.start, to: said.end);
    final provider = playbackControllerProvider(said.recordingId);
    // Selected, so that a moving playhead rebuilds nothing here.
    final (:preparing, :playing) = ref.watch(
      provider.select(
        (state) => (
          preparing: state is PlaybackPreparing,
          playing:
              state is PlaybackReady && state.playing && state.line == line,
        ),
      ),
    );
    return IconButton(
      onPressed: preparing
          ? null
          : () {
              onAsked();
              final player = ref.read(provider.notifier);
              unawaited(playing ? player.stopLine() : player.playLine(line));
            },
      iconSize: 24,
      color: colors.text,
      disabledColor: colors.line,
      // The icon ends where the field does.
      padding: EdgeInsets.zero,
      alignment: Alignment.centerRight,
      constraints: const BoxConstraints(
        minWidth: MinuteMetrics.touchTarget,
        minHeight: MinuteMetrics.touchTarget,
      ),
      tooltip: playing ? 'Stop' : tooltip,
      icon: Icon(playing ? Icons.stop : Icons.play_arrow),
    );
  }
}

/// The label over what can be played.
///
/// While [speaks], the player's word takes its place when the audio is being
/// prepared, so that nothing moves when that takes a moment and when it does
/// not.
class _PlayerLabel extends ConsumerWidget {
  const _PlayerLabel(
    this.label, {
    required this.recordingId,
    required this.speaks,
  });

  final String label;
  final int recordingId;
  final bool speaks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preparing =
        speaks &&
        ref.watch(
          playbackControllerProvider(
            recordingId,
          ).select((state) => state is PlaybackPreparing),
        );
    return Text(
      preparing ? 'PREPARING AUDIO' : label,
      style: MinuteType.label.copyWith(
        color: MinuteTheme.colorsOf(context).mute,
      ),
    );
  }
}

/// Why nothing is heard, when it could not be played.
class _PlayerFailure extends ConsumerWidget {
  const _PlayerFailure({required this.recordingId});

  final int recordingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failure = ref.watch(
      playbackControllerProvider(recordingId).select(
        (state) => state is PlaybackFailed ? state.message : null,
      ),
    );
    if (failure == null) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: Text(
        failure,
        style: MinuteType.secondary.copyWith(
          color: MinuteTheme.colorsOf(context).text,
        ),
      ),
    );
  }
}

/// The names to choose from, each with what makes it likely when there is
/// something: the voice's own words, so the reader judges and not the app.
class _Suggestions extends StatelessWidget {
  const _Suggestions(this.suggestions, {required this.onChosen});

  final List<NameSuggestion> suggestions;

  /// Null while a name is being saved.
  final ValueChanged<String>? onChosen;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final onChosen = this.onChosen;
    return Padding(
      padding: const EdgeInsets.only(top: MinuteSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'NAMES SAID IN THIS RECORDING',
            style: MinuteType.label.copyWith(color: colors.mute),
          ),
          for (final NameSuggestion(:name, :introduction) in suggestions)
            _SheetAction(
              label: name,
              semanticLabel: 'Name this voice $name',
              quote: introduction,
              onTap: onChosen == null ? null : () => onChosen(name),
            ),
        ],
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.label,
    required this.onTap,
    this.emphasis = false,
    this.semanticLabel,
    this.quote,
    this.colour,
    this.reading,
    this.isGuess = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool emphasis;

  /// For a label that only makes sense under its heading.
  final String? semanticLabel;

  /// Somebody's words, under the label on one line.
  final String? quote;

  /// The voice this row is, by its place among the recording's colours.
  final int? colour;

  /// A machine reading, at the end of the row.
  final String? reading;

  /// Whether [label] is a name nobody chose, which reads dimmer than one
  /// somebody did.
  final bool isGuess;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final enabled = onTap != null;
    final quoted = switch (quote) {
      null => null,
      final quote => '“$quote”',
    };
    return MergeSemantics(
      child: Semantics(
        value: quoted ?? reading,
        child: Pressable(
          onTap: onTap,
          enabled: enabled,
          semanticLabel: semanticLabel ?? label,
          child: Container(
            constraints: const BoxConstraints(
              minHeight: MinuteMetrics.touchTarget,
            ),
            // Keeps a name that wraps apart from the next one.
            padding: const EdgeInsets.symmetric(vertical: MinuteSpace.sm),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                if (colour case final colour?) ...[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: colors.speaker(colour),
                      borderRadius: MinuteRadius.chip,
                    ),
                  ),
                  const SizedBox(width: MinuteSpace.sm),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style:
                            (emphasis ? MinuteType.bodyStrong : MinuteType.body)
                                .copyWith(
                                  color: !enabled || isGuess
                                      ? colors.mute
                                      : (emphasis
                                            ? colors.bright
                                            : colors.text),
                                ),
                      ),
                      if (quoted != null)
                        Text(
                          quoted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: MinuteType.secondary.copyWith(
                            color: colors.mute,
                          ),
                        ),
                    ],
                  ),
                ),
                if (reading case final reading?) ...[
                  const SizedBox(width: MinuteSpace.md),
                  Text(
                    reading,
                    style: MinuteType.reading_.copyWith(color: colors.mute),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
