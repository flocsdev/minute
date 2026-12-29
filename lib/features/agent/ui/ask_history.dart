// DESIGN BRIEF: someone coming back to a question they asked last week — to
// read the answer again, or to ask the next thing. The job of this list is
// recognition: which thread was it? Or someone here for the first time, who has
// to see what can be asked.
// LANGUAGE: instrument · live · candid → the archive's own list: a day over its
// rows, everything on one edge, and what cannot be done said in words.
// Framework: Flutter
// Screen: Ask (no thread open)

/// The history: every kept thread, newest activity first, grouped by day.
///
/// **Delete** has three routes to the same act, because a swipe is an
/// accelerator and never the only way: swipe the row, long-press it for the
/// row sheet, or open the thread and use its menu. Screen-reader users get it
/// as a custom action on the row. Every route ends in the same Undo bar, and
/// none of them asks "are you sure?" first — Undo is the safer design, because
/// a confirmation is the thing people learn to tap through without reading.
/// Deleting *every* thread is the exception: it has no row to undo onto, so it
/// is confirmed, and it names the count.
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
import '../../../shared/widgets/scroll_edge_fade.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../library/ui/archive_row.dart';
import '../../settings/ui/models_screen.dart';
import '../../settings/ui/settings_screen.dart';
import '../ask_examples.dart';
import '../ask_threads.dart';
import 'ask_controller.dart';
import 'ask_thread_actions.dart';
import 'ask_thread_row.dart';

/// The Ask screen with no thread open.
class AskLobby extends ConsumerStatefulWidget {
  const AskLobby({required this.unavailable, required this.onExample, super.key});

  /// Whether a question was just asked that nothing here can answer.
  final bool unavailable;
  final ValueChanged<String> onExample;

  @override
  ConsumerState<AskLobby> createState() => _AskLobbyState();
}

class _AskLobbyState extends ConsumerState<AskLobby> {
  /// Rows swiped away whose delete the stream has not caught up with yet.
  ///
  /// A `Dismissible` must leave the tree in the frame it is dismissed; the
  /// list only drops the row when the database write comes back round as a
  /// stream event. Hiding it here closes that gap.
  final _gone = <int>{};

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(askThreadsProvider);
    final archive = ref.watch(recordingsProvider);
    ref.listen(
      askThreadsProvider,
      (_, _) {},
      onError: (error, _) =>
          logWarning('ask', 'could not read the kept threads', error),
    );
    // LOADING: nothing, for the moment it takes. Whatever stood here would be a
    // guess about whether there is anything.
    if (_unknown(history) || _unknown(archive)) return const SizedBox.shrink();

    final threads = [
      for (final thread in history.value ?? const <AskThreadSummary>[])
        if (!_gone.contains(thread.id)) thread,
    ];
    final recordings = archive.value?.length ?? 0;

    return ScrollEdgeFade(
      child: ListView(
        padding: const EdgeInsets.only(bottom: MinuteSpace.xxl),
        children: [
          if (widget.unavailable)
            const _Unavailable()
          else if (recordings == 0 && threads.isEmpty && !history.hasError)
            const _NothingToAsk(),
          if (history.hasError) const _HistoryFailed(),
          ..._rows(threads),
          if (!widget.unavailable &&
              offersExamples(recordings: recordings, threads: threads.length))
            _Examples(
              onExample: widget.onExample,
              first: threads.isEmpty && !history.hasError,
            ),
        ],
      ),
    );
  }

  static bool _unknown(AsyncValue<Object?> read) =>
      !read.hasValue && !read.hasError;

  List<Widget> _rows(List<AskThreadSummary> threads) {
    final rows = <Widget>[];
    String? day;
    for (final (index, thread) in threads.indexed) {
      final header = formatDateHeader(thread.updatedAt);
      if (header != day) {
        day = header;
        rows.add(ListHeading(header));
      }
      rows.add(
        RevealOnEnter(
          key: ValueKey(thread.id),
          index: index,
          child: KeptThreadRow(
            thread: thread,
            onDelete: () => unawaited(_delete(thread)),
          ),
        ),
      );
    }
    return rows;
  }

  Future<void> _delete(AskThreadSummary thread) async {
    void bringBack() {
      if (mounted) setState(() => _gone.remove(thread.id));
    }

    setState(() => _gone.add(thread.id));
    final deleted = await deleteThread(
      ScaffoldMessenger.of(context),
      ref.read(askControllerProvider.notifier),
      thread.id,
      onRestored: bringBack,
    );
    if (!deleted) bringBack();
  }
}

/// What can be asked, for somebody who has not asked much yet. Each goes into
/// the field, where it can be changed before it is sent.
class _Examples extends StatelessWidget {
  const _Examples({required this.onExample, required this.first});

  final ValueChanged<String> onExample;

  /// Before anything was ever asked, when it is also worth a word that
  /// questions are kept.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ListHeading('TRY ASKING'),
        for (final example in askExamples)
          Semantics(
            button: true,
            label: example,
            hint: 'Puts it in the question field',
            onTap: () => onExample(example),
            excludeSemantics: true,
            child: Pressable(
              onTap: () => onExample(example),
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: MinuteMetrics.touchTarget,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: MinuteSpace.gutter,
                  vertical: MinuteSpace.xs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        example,
                        style: MinuteType.body.copyWith(color: colors.text),
                      ),
                    ),
                    const SizedBox(width: MinuteSpace.md),
                    // Down to the field, and not off to somewhere else.
                    Icon(Icons.south_west, size: 16, color: colors.mute),
                  ],
                ),
              ),
            ),
          ),
        if (first)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              MinuteSpace.gutter,
              MinuteSpace.md,
              MinuteSpace.gutter,
              0,
            ),
            child: Text(
              'Questions you ask are kept here, on this phone, so you can come '
              'back to them and ask the next thing.',
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          ),
      ],
    );
  }
}

/// EMPTY STATE: nothing recorded, so nothing to ask about.
///
/// It promises nothing about what is uploaded, because an online route may be
/// on. Settings and Privacy say what is.
class _NothingToAsk extends StatelessWidget {
  const _NothingToAsk();

  @override
  Widget build(BuildContext context) => const _Message(
    headline: 'Nothing to ask about yet.',
    detail:
        'Record a conversation and this searches it, along with everything '
        'else you have recorded.',
  );
}

/// ERROR: said, not hidden behind examples that would imply there is none.
class _HistoryFailed extends StatelessWidget {
  const _HistoryFailed();

  @override
  Widget build(BuildContext context) => _Message(
    tag: Tag(
      "COULDN'T READ",
      tone: MinuteTheme.colorsOf(context).alert,
    ),
    headline: "The questions you asked before couldn't be read.",
    detail: 'Asking a new one still works.',
  );
}

/// A question was asked and there is nothing here to answer it, for one of
/// several reasons. Each says what is true and the way on.
class _Unavailable extends ConsumerWidget {
  const _Unavailable();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(Widget screen) => unawaited(
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (context) => screen)),
    );
    void openModels() =>
        open(const ModelsScreen(initialFilter: ModelFilter.language));

    return switch (ref.watch(askReadinessProvider)) {
      LlmReadiness.notDownloaded => _Message(
        tag: const Tag('MODEL NOT DOWNLOADED'),
        headline: 'Answers are written by a model on this phone.',
        detail: 'Download one, then send your question again.',
        action: QuietAction(label: 'Download a model', onTap: openModels),
      ),
      LlmReadiness.unsupportedModel => _Message(
        tag: const Tag('MODEL NOT SUPPORTED'),
        headline: "This version of Minute can't read the downloaded model.",
        detail: 'Choose another model, or update the app.',
        action: QuietAction(label: 'Choose a model', onTap: openModels),
      ),
      LlmReadiness.checking => const _Message(
        tag: Tag('GETTING READY'),
        headline: 'Minute is still checking what this phone can run.',
        detail: 'Send your question again in a moment.',
      ),
      // One was chosen by hand on a phone that has no room for any.
      LlmReadiness.ready || LlmReadiness.unsupportedDevice => _Message(
        tag: const Tag('NOT ENOUGH MEMORY'),
        headline: 'Answering on this phone needs about 6 GB of memory.',
        detail:
            'To ask from here, set up an online model in Settings, under Ask: '
            'Anthropic, OpenAI, OpenRouter or a server of your own.',
        action: QuietAction(
          label: 'Open Settings',
          onTap: () => open(const SettingsScreen()),
        ),
      ),
    };
  }
}

/// A state of the whole page, set as the archive sets its empty one.
class _Message extends StatelessWidget {
  const _Message({
    required this.headline,
    required this.detail,
    this.tag,
    this.action,
  });

  final Tag? tag;
  final String headline;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.xl,
        MinuteSpace.gutter,
        // As far from what follows as a row of the list. An action brings the
        // space itself.
        action == null ? MinuteSpace.lg : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (tag case final tag?) ...[
            tag,
            const SizedBox(height: MinuteSpace.md),
          ],
          Semantics(
            container: true,
            liveRegion: tag != null,
            child: Text(
              headline,
              style: MinuteType.reading.copyWith(color: colors.text),
            ),
          ),
          const SizedBox(height: MinuteSpace.sm),
          Text(
            detail,
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
          ?action,
        ],
      ),
    );
  }
}
