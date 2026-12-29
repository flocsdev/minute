// Framework: Flutter
// Screen: Ask → an answer and where it is from

/// An answer, on a panel like a summary's, because it is the same thing: text a
/// machine wrote about what people said.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/logging.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../index/ui/index_entry_screen.dart';
import '../../library/minute_status.dart';
import '../../library/ui/detail_sections.dart';
import '../../library/ui/minute_detail_screen.dart';
import '../../library/ui/selectable_lines.dart';
import '../answer_sources.dart';
import '../ask_step_words.dart';
import '../cited_answer.dart';

/// An answer that is still being written: the words so far, without the numbers
/// leading anywhere yet.
class WritingAnswer extends StatelessWidget {
  const WritingAnswer({required this.text, super.key});

  /// Changes with every token. Only the paragraph listens to it.
  final ValueListenable<String> text;

  @override
  Widget build(BuildContext context) => _AnswerPanel(
    children: [
      ValueListenableBuilder(
        valueListenable: text,
        builder: (context, text, _) => _AnswerText(
          spans: CitedAnswer.of(text, unfinished: true).spans,
        ),
      ),
    ],
  );
}

class WrittenAnswerPanel extends ConsumerWidget {
  const WrittenAnswerPanel({
    required this.text,
    required this.at,
    required this.provenance,
    this.notice,
    super.key,
  });

  /// As the model wrote it.
  final String text;
  final DateTime at;

  /// The tag it was kept with, which says who wrote it.
  final String provenance;

  /// What was kept beside it, when it did not end by itself.
  final String? notice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    final answer = CitedAnswer.of(text);
    final cites = answer.citations.isNotEmpty;
    final looked = cites
        ? ref.watch(answerSourcesProvider((text: text, at: at)))
        : null;
    if (cites) {
      ref.listen(
        answerSourcesProvider((text: text, at: at)),
        (_, _) {},
        onError: (error, _) =>
            logWarning('ask', 'could not look up the sources', error),
      );
    }
    final sources = looked?.value;
    final today = DateUtils.isSameDay(at, DateTime.now());

    return _AnswerPanel(
      children: [
        if (answer.spans.isNotEmpty)
          _AnswerText(
            spans: sources?.number(answer.spans) ?? answer.spans,
            sources: sources?.sources ?? const [],
          ),
        if (noticeWords(notice) case final words?) ...[
          const SizedBox(height: MinuteSpace.md),
          Text(
            words,
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
        ],
        if (sources != null)
          _Sources(sources.sources)
        else if (looked?.hasError ?? false) ...[
          const SizedBox(height: MinuteSpace.md),
          Text(
            "Where this is from couldn't be looked up.",
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
        ],
        const SizedBox(height: MinuteSpace.lg),
        Readings(
          [
            writtenBy(
              provenance,
              nameOf: (id) => ref.watch(onlineModelNameProvider(id)),
            ),
            // An answer is the archive as it was then, and a thread can be
            // opened again weeks later, when the day says more than the time.
            if (today) formatTimeOfDay(at) else formatDay(at),
          ],
          style: MinuteType.label.copyWith(color: colors.mute),
        ),
      ],
    );
  }
}

class _AnswerPanel extends StatelessWidget {
  const _AnswerPanel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
    child: Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Align(alignment: Alignment.centerLeft, child: Tag('ANSWER')),
          const SizedBox(height: MinuteSpace.md),
          ...children,
        ],
      ),
    ),
  );
}

/// The answer's words, with a numbered mark for each source.
///
/// A mark opens its source, but is only as large as a word. The row in the list
/// below is the one that is easy to hit.
class _AnswerText extends StatefulWidget {
  const _AnswerText({required this.spans, this.sources = const []});

  final List<AnswerSpan> spans;

  /// What the marks stand for. Empty while that is not known.
  final List<AnswerSource> sources;

  @override
  State<_AnswerText> createState() => _AnswerTextState();
}

class _AnswerTextState extends State<_AnswerText> {
  var _taps = <GestureRecognizer>[];

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(_AnswerText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (listEquals(oldWidget.sources, widget.sources)) return;
    _dispose();
    _listen();
  }

  void _listen() => _taps = [
    for (final source in widget.sources)
      TapGestureRecognizer()..onTap = () => openSource(context, source),
  ];

  void _dispose() {
    for (final tap in _taps) {
      tap.dispose();
    }
  }

  @override
  void dispose() {
    _dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return SelectableLines(
      child: Text.rich(
        TextSpan(
          style: MinuteType.reading.copyWith(color: colors.text),
          children: [
            for (final span in widget.spans)
              switch (span) {
                WordsSpan(:final text) => TextSpan(text: text),
                MarkSpan(:final citation) => _mark(citation, colors),
              },
          ],
        ),
      ),
    );
  }

  TextSpan _mark(int index, MinuteColors colors) {
    final source = widget.sources.elementAtOrNull(index);
    return TextSpan(
      text: '[${index + 1}]',
      semanticsLabel: source == null
          ? 'source ${index + 1}'
          : 'source ${index + 1}, ${sourceName(source)}',
      style: TextStyle(color: colors.mute),
      recognizer: source == null || source is MissingSource
          ? null
          : _taps[index],
    );
  }
}

/// Where the answer is from, one line for each place, under the numbers the
/// text has for them.
class _Sources extends StatefulWidget {
  const _Sources(this.sources);

  final List<AnswerSource> sources;

  @override
  State<_Sources> createState() => _SourcesState();
}

class _SourcesState extends State<_Sources> {
  /// More than this and the list is longer than the answer.
  static const int _few = 4;

  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final sources = widget.sources;
    final shown = _all ? sources.length : _few;
    final more = sources.length - shown;

    return Unfolding(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: MinuteSpace.lg),
          const SectionHeading(label: 'SOURCES'),
          const SizedBox(height: MinuteSpace.xs),
          for (final (index, source) in sources.take(shown).indexed)
            _SourceRow(number: index + 1, source: source),
          if (more > 0)
            Pressable(
              semanticLabel: 'Show $more more sources',
              onTap: () => setState(() => _all = true),
              child: Container(
                constraints: const BoxConstraints(
                  minHeight: MinuteMetrics.touchTarget,
                ),
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  '+ $more more',
                  style: MinuteType.label.copyWith(color: colors.mute),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.number, required this.source});

  final int number;
  final AnswerSource source;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final name = sourceName(source);
    final facts = sourceFacts(source);
    final gone = source is MissingSource;

    final row = Container(
      constraints: const BoxConstraints(minHeight: MinuteMetrics.touchTarget),
      alignment: AlignmentDirectional.centerStart,
      padding: const EdgeInsets.symmetric(vertical: MinuteSpace.xs),
      child: Row(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '[$number]',
                  style: MinuteType.reading_.copyWith(color: colors.mute),
                ),
                const SizedBox(width: MinuteSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: gone
                            ? MinuteType.secondary.copyWith(color: colors.mute)
                            : MinuteType.secondaryStrong.copyWith(
                                color: colors.text,
                              ),
                      ),
                      if (facts.isNotEmpty) ...[
                        const SizedBox(height: MinuteSpace.xxs),
                        Readings(
                          facts,
                          style: MinuteType.reading_.copyWith(
                            color: colors.mute,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!gone) ...[
            const SizedBox(width: MinuteSpace.sm),
            Icon(Icons.chevron_right, size: 18, color: colors.mute),
          ],
        ],
      ),
    );

    final label = ['Source $number', name, ...facts].join(', ');
    if (gone) {
      return Semantics(label: label, excludeSemantics: true, child: row);
    }
    return Pressable(
      semanticLabel: label,
      onTap: () => openSource(context, source),
      child: row,
    );
  }
}

/// Opens [source] where the answer got it: the recording at the moment or on its
/// summary, or somebody's own page.
void openSource(BuildContext context, AnswerSource source) {
  final Widget page;
  switch (source) {
    case RecordingSource(:final recording, :final said, :final note):
      page = MinuteDetailScreen(
        recording: recording,
        initialView: note == null ? null : DetailView.summary,
        focusSegmentId: said?.segmentId,
      );
    case EntrySource(:final id):
      page = IndexEntryScreen(entryId: id);
    case MissingSource():
      return;
  }
  unawaited(
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (context) => page)),
  );
}
