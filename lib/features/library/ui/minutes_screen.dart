// DESIGN BRIEF: someone walking out of a meeting, or on the sofa that evening,
// looking for the record of a conversation they remember having.
// LANGUAGE: instrument · live · candid → a log, not a feed. No cards, no
// thumbnails: what each conversation was, in words, and the machine's own state
// — what it is still working on — stated rather than hidden.
// SIGNATURE: the utterance strip at sparkline scale, on the rows it tells apart.
// Framework: Flutter
// Screen: Recordings (home)

/// The archive.
///
/// **Job:** find the record of a conversation.
/// **Hero:** the rows: a name and a sentence, and a strip where one says more.
///
/// Three ways to it, in the order people reach for them: recognising it in the
/// list, typing a word of it, and narrowing the list to its kind. What a search
/// finds is decided in `archive_search.dart`, and the kinds there are to choose
/// between in `archive_providers.dart`. The files beside this one only draw it.
///
/// ## When the strip earns its place in a list row
///
/// A title and a duration tell you a conversation happened and how long it ran.
/// Neither tells you who talked. The strip does, in 14 pixels: dense
/// alternation is an argument, one long block with a few marks after it is a
/// talk with questions. People remember conversations by their shape long after
/// they have forgotten the title they were given, and this is the only screen
/// where that memory can be used.
///
/// It takes two voices to have such a shape. With one, or with none told apart,
/// the strip is a bar of one colour, the heaviest thing in the row and the
/// emptiest, so that row goes without
/// ([RecordingSummary.stripSaysSomething]).
///
/// It costs a lean bounds query per *visible* row that has one: no transcript
/// text, and nothing for the rows below the fold.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/scroll_edge_fade.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../../shared/widgets/utterance_strip.dart';
import '../../cleanup/summary_shape.dart';
import '../../import/import_providers.dart';
import '../../import/ui/import_tray.dart';
import '../../index/ui/index_entry_screen.dart';
import '../../index/ui/index_screen.dart';
import '../../settings/model_bundle.dart';
import '../../settings/ui/settings_screen.dart';
import '../../todo/ui/to_do_screen.dart';
import '../archive_search.dart';
import '../minute_status.dart';
import '../recording.dart';
import 'archive_kind_bar.dart';
import 'archive_results.dart';
import 'archive_row.dart';
import 'archive_search_field.dart';
import 'minute_detail_screen.dart';

class MinutesScreen extends ConsumerWidget {
  const MinutesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recordings = ref.watch(recordingsProvider);
    final colors = MinuteTheme.colorsOf(context);

    return Scaffold(
      backgroundColor: colors.void_,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ScreenHeader(
              title: 'Recordings',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Here once there is something in it, or on its way.
                  if (ref.watch(indexReachableProvider))
                    _HeaderAction(
                      icon: Icons.group_outlined,
                      label: 'People and topics',
                      onTap: () => _push(context, const IndexScreen()),
                    ),
                  // Always here, so that it is in one place: before the first
                  // summary the page says where its lines will come from.
                  _HeaderAction(
                    icon: Icons.checklist_outlined,
                    label: 'To do',
                    onTap: () => openToDos(context),
                  ),
                  // Import sits with Settings, not on the record bar: Record
                  // is the one primary action, and a file that finished
                  // elsewhere is not urgent (`docs/eng/10-import-export.md`).
                  _HeaderAction(
                    icon: Icons.file_open_outlined,
                    label: 'Import audio',
                    onTap: () => pickAudioToImport(context, ref),
                  ),
                  _HeaderAction(
                    icon: Icons.tune,
                    label: 'Settings',
                    onTap: () => _push(context, const SettingsScreen()),
                  ),
                ],
              ),
            ),
            // Above the list, not in it: an import is filed under the date it
            // was recorded, which may be weeks down. This is where the user
            // looks, so this is where the work is shown.
            const ImportTray(),
            Expanded(
              child: switch (recordings) {
                AsyncData(:final value) when value.isEmpty => const _Empty(),
                AsyncData(:final value) => _Archive(summaries: value),
                AsyncError(:final error) => _ReadFailed(
                  what: 'Your recordings could not be opened.',
                  error: error,
                ),
                _ => const _LoadingSkeleton(),
              },
            ),
          ],
        ),
      ),
      // No transport bar here. `AppShell` pins it above the tab bar, because a
      // recording under way shows on every destination — a screen that owned its
      // own would give the archive two of them and Ask none.
    );
  }
}

void _push(BuildContext context, Widget screen) => unawaited(
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (context) => screen),
  ),
);

/// One of the ways out of the archive, at the end of its title.
class _HeaderAction extends StatelessWidget {
  const _HeaderAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    iconSize: 21,
    color: MinuteTheme.colorsOf(context).mute,
    constraints: const BoxConstraints(
      minWidth: MinuteMetrics.touchTarget,
      minHeight: MinuteMetrics.touchTarget,
    ),
    tooltip: label,
    icon: Icon(icon),
  );
}

/// Opens the system picker and queues what comes back. Shared by the header
/// button and the empty state, so both say the same thing when it fails.
Future<void> pickAudioToImport(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final failure = await ref.read(importControllerProvider.notifier).pick();
  if (failure != null) {
    messenger.showSnackBar(SnackBar(content: Text(failure.message)));
  }
}

/// EMPTY STATE: teach, don't apologize.
///
/// It also shows an example strip, because the strip is the one thing on this
/// screen nobody has seen before and a legend after the fact is a worse teacher
/// than the thing itself.
class _Empty extends ConsumerWidget {
  const _Empty();

  // A plausible first meeting: two people, one doing most of the talking.
  static const _demo = [
    Utterance(
      start: Duration(seconds: 2),
      duration: Duration(seconds: 14),
      speaker: 0,
    ),
    Utterance(
      start: Duration(seconds: 18),
      duration: Duration(seconds: 5),
      speaker: 1,
    ),
    Utterance(
      start: Duration(seconds: 25),
      duration: Duration(seconds: 22),
      speaker: 0,
    ),
    Utterance(
      start: Duration(seconds: 49),
      duration: Duration(seconds: 3),
      speaker: 1,
    ),
    Utterance(
      start: Duration(seconds: 54),
      duration: Duration(seconds: 6),
      speaker: 0,
    ),
  ];

  /// What pressing Record does, which is not to record while the speech model
  /// is somewhere else. [summarizedBy] is who is sent the transcripts, if anyone.
  static String _whatNow(ModelBundle? speech, {required String? summarizedBy}) {
    final what = switch (speech?.phase) {
      // Unknown for a moment at launch, and nearly always here.
      null || BundlePhase.ready =>
        'Press Record to capture a conversation, or import one you already '
            'have. Either way it is transcribed on this phone',
      BundlePhase.downloading || BundlePhase.verifying =>
        'The speech model is still downloading. Record and import wait for it, '
            'then carry on. Everything is transcribed on this phone',
      BundlePhase.absent || BundlePhase.failed =>
        'The speech model is not on this phone yet. The first time you press '
            'Record or import a file, it is downloaded '
            '(${formatBytes(speech?.missingBytes ?? 0)}). After that everything '
            'is transcribed on this phone',
    };
    return summarizedBy == null
        ? '$what — no account, nothing uploaded.'
        : '$what. The transcript is then sent to $summarizedBy for its summary.';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    // Scrollable rather than a bare Column: at 2x text scale this content
    // exceeds the space between the header and the transport bar, and a fixed
    // Column answers that with an overflow stripe.
    return ScrollEdgeFade(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: MinuteSpace.gutter,
          vertical: MinuteSpace.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Nothing recorded yet.',
              style: MinuteType.reading.copyWith(color: colors.text),
            ),
            const SizedBox(height: MinuteSpace.sm),
            Text(
              _whatNow(
                ref.watch(speechBundleProvider).value,
                summarizedBy: ref.watch(onlineSummaryRouteProvider)?.recipient,
              ),
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
            // First run is where "I already have recordings" is most true.
            QuietAction(
              label: 'Import an audio file',
              onTap: () => pickAudioToImport(context, ref),
            ),
            const SizedBox(height: MinuteSpace.lg),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Tag('WHAT YOU WILL SEE'),
                  const SizedBox(height: MinuteSpace.md),
                  const UtteranceStrip(
                    utterances: _demo,
                    total: Duration(seconds: 60),
                  ),
                  const SizedBox(height: MinuteSpace.md),
                  Text(
                    'A conversation gets a strip like this: one block per turn, '
                    'a colour per speaker, and the gaps drawn to scale. You can '
                    'see its shape before you open it.',
                    style: MinuteType.secondary.copyWith(color: colors.mute),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// LOADING STATE: the search field and rows of the size they will be, so
/// nothing jumps when the data lands. Without strips, as most rows are. Never a
/// centred spinner.
class _LoadingSkeleton extends StatelessWidget {
  const _LoadingSkeleton();

  static const int _rows = 5;

  @override
  Widget build(BuildContext context) => ScrollEdgeFade(
    child: ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: _rows + 1,
      itemBuilder: (context, i) => i == 0
          ? Padding(
              // Down to the first row, past where its date will be.
              padding: const EdgeInsets.fromLTRB(
                MinuteSpace.gutter,
                0,
                MinuteSpace.gutter,
                MinuteSpace.xxl,
              ),
              child: Container(
                height: MinuteMetrics.touchTarget,
                decoration: BoxDecoration(
                  color: MinuteTheme.colorsOf(context).panel,
                  borderRadius: MinuteRadius.control,
                ),
              ),
            )
          : ListEntry(
              lead: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SkeletonLine(MinuteType.title, width: 228 - i * 20),
                  const SizedBox(height: ListEntry.lineGap),
                  _SkeletonLine(MinuteType.secondary, width: 320 - i * 8),
                  _SkeletonLine(MinuteType.secondary, width: 120 + i * 24),
                ],
              ),
              readings: _SkeletonLine(MinuteType.reading_, width: 108),
            ),
    ),
  );
}

/// A line of [style] that has not arrived: a bar the size of its letters, in
/// the height the line will take.
class _SkeletonLine extends StatelessWidget {
  const _SkeletonLine(this.style, {required this.width});

  final TextStyle style;
  final double width;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize ?? 0);
    return SizedBox(
      width: width,
      height: size * (style.height ?? 1),
      child: Center(
        child: Container(
          height: size * 0.7,
          decoration: BoxDecoration(
            color: MinuteTheme.colorsOf(context).ridge,
            borderRadius: MinuteRadius.chip,
          ),
        ),
      ),
    );
  }
}

/// ERROR STATE: blames the system, keeps the user's work, says what survived.
class _ReadFailed extends StatelessWidget {
  const _ReadFailed({required this.what, required this.error});

  final String what;
  final Object error;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.all(MinuteSpace.gutter),
      child: Panel(
        accent: colors.alert,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              what,
              style: MinuteType.bodyStrong.copyWith(color: colors.text),
            ),
            const SizedBox(height: MinuteSpace.sm),
            Text(
              'Your recordings are still on this device — nothing has been '
              'lost. $error',
              style: MinuteType.secondary.copyWith(color: colors.mute),
            ),
          ],
        ),
      ),
    );
  }
}

/// The archive with something in it: the search field, the kinds, and under
/// them the list or what a search found.
class _Archive extends ConsumerStatefulWidget {
  const _Archive({required this.summaries});

  final List<RecordingSummary> summaries;

  @override
  ConsumerState<_Archive> createState() => _ArchiveState();
}

class _ArchiveState extends ConsumerState<_Archive> {
  /// How long typing has to rest before it is searched for.
  static const Duration _rest = Duration(milliseconds: 200);

  /// How long an answer may take before the screen says it is looking. Under
  /// it, a word that comes and goes is only a flicker.
  static const Duration _patience = Duration(milliseconds: 150);

  final _scroll = ScrollController();
  final _typed = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  Timer? _waiting;

  /// What is being searched for, or null while the list is showing.
  String? _search;
  bool _slow = false;

  /// What the last answered search found, which stays until the next is.
  ({ArchiveQuery query, ArchiveResults results})? _found;

  /// Where the list was when the search began.
  double _listOffset = 0;

  /// Once something has taken the list's place, a list is a list coming back.
  /// Its rows do not make their entrance again.
  bool _returned = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _waiting?.cancel();
    _scroll.dispose();
    _typed.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onTyped(String text) {
    _debounce?.cancel();
    final query = text.trim();
    if (query.length < shortestSearch) {
      _backToList();
    } else {
      _debounce = Timer(_rest, () => _searchFor(query));
    }
  }

  void _onSubmitted(String text) {
    _onTyped(text);
    final query = text.trim();
    if (_debounce?.isActive ?? false) {
      _debounce?.cancel();
      _searchFor(query);
    }
  }

  void _searchFor(String query) {
    if (query == _search) return;
    setState(() {
      if (_search == null) _listOffset = _scroll.offset;
      _search = query;
      _returned = true;
    });
    _wait();
  }

  void _backToList() {
    if (_search == null) return;
    _waiting?.cancel();
    setState(() {
      _search = null;
      _found = null;
    });
    // Before the next layout, which is the first that has the list in it.
    _scroll.position.correctPixels(_listOffset);
  }

  void _show(SummaryShape? kind) {
    if (kind == ref.read(archiveKindProvider)) return;
    ref.read(archiveKindProvider.notifier).show(kind);
    setState(() => _returned = true);
    if (_search != null) _wait();
  }

  void _wait() {
    _waiting?.cancel();
    setState(() => _slow = false);
    _waiting = Timer(_patience, () => setState(() => _slow = true));
  }

  void _open(Recording recording, {DetailView? view, int? segmentId}) =>
      _leaveFor(
        MinuteDetailScreen(
          recording: recording,
          initialView: view,
          focusSegmentId: segmentId,
        ),
      );

  void _leaveFor(Widget screen) {
    // Or the keyboard comes back with this screen.
    _focus.unfocus();
    _push(context, screen);
  }

  @override
  Widget build(BuildContext context) {
    final kind = ref.watch(archiveKindProvider);
    final kinds = kindChoices(widget.summaries, chosen: kind);
    final (:shown, :sliver) = _content(kind);

    return ScrollEdgeFade(
      child: CustomScrollView(
        controller: _scroll,
        // Going through what was found is done with typing, and brings the
        // record bar back.
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: ArchiveSearchField(
              controller: _typed,
              focusNode: _focus,
              onChanged: _onTyped,
              onSubmitted: _onSubmitted,
            ),
          ),
          if (kinds.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: MinuteSpace.sm),
                child: ArchiveKindBar(
                  kinds: kinds,
                  selected: kind,
                  onSelect: _show,
                ),
              ),
            ),
          _Arrival(key: ValueKey(shown), still: !_returned, sliver: sliver),
          const SliverToBoxAdapter(child: SizedBox(height: MinuteSpace.xl)),
        ],
      ),
    );
  }

  /// What goes under the field, and what it is: a different one takes the place
  /// of the last with a fade, and more of the same is simply there.
  ({Object shown, Widget sliver}) _content(SummaryShape? kind) {
    final search = _search;
    if (search != null) {
      final query = (text: search, kind: kind);
      final answer = ref.watch(archiveResultsProvider(query));
      if (answer case AsyncData(:final value)) {
        _found = (query: query, results: value);
      }

      if (answer case AsyncError(:final error)) {
        return (
          shown: 'failed',
          sliver: SliverToBoxAdapter(
            child: _ReadFailed(
              what: 'Your recordings could not be searched.',
              error: error,
            ),
          ),
        );
      }
      if (_found case (:final query, :final results)) {
        return (
          shown: ('results', query.kind),
          sliver: ArchiveResultsList(
            query: query,
            results: results,
            searching: _slow && !answer.hasValue,
            onOpen: _open,
            onOpenEntry: (id) => _leaveFor(IndexEntryScreen(entryId: id)),
            onSearchAll: () => _show(null),
          ),
        );
      }
      if (_slow) {
        return (
          shown: 'searching',
          sliver: const SliverToBoxAdapter(child: ResultsHeading.searching()),
        );
      }
    }

    final summaries = ofKind(widget.summaries, kind);
    return (
      shown: ('list', kind),
      sliver: summaries.isEmpty && kind != null
          ? SliverToBoxAdapter(
              child: _NoneOfKind(kind: kind, onShowAll: () => _show(null)),
            )
          : _RecordingList(
              summaries: summaries,
              enter: !_returned,
              onOpen: _open,
            ),
    );
  }
}

/// Whatever takes the place of the list, or the list taking it back. It fades
/// in; what it replaces is gone at once, and nothing slides.
class _Arrival extends StatefulWidget {
  const _Arrival({required this.sliver, required this.still, super.key});

  final Widget sliver;

  /// True for what the screen opened with, whose rows have their own entrance.
  final bool still;

  @override
  State<_Arrival> createState() => _ArrivalState();
}

class _ArrivalState extends State<_Arrival>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    value: widget.still ? 1 : 0,
  );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: MinuteMotion.enterCurve,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isCompleted) return;
    _controller.duration = enterDuration(context);
    unawaited(_controller.forward());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SliverFadeTransition(opacity: _opacity, sliver: widget.sliver);
}

/// EMPTY STATE: a kind somebody chose, whose last recording has since gone.
class _NoneOfKind extends StatelessWidget {
  const _NoneOfKind({required this.kind, required this.onShowAll});

  final SummaryShape kind;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      MinuteSpace.gutter,
      MinuteSpace.xl,
      MinuteSpace.gutter,
      0,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'No ${kind.plural?.toLowerCase()} yet.',
          style: MinuteType.reading.copyWith(
            color: MinuteTheme.colorsOf(context).text,
          ),
        ),
        QuietAction(label: 'Show all recordings', onTap: onShowAll),
      ],
    ),
  );
}

class _RecordingList extends StatelessWidget {
  const _RecordingList({
    required this.summaries,
    required this.enter,
    required this.onOpen,
  });

  final List<RecordingSummary> summaries;

  /// Whether the rows come in one after the other, as they do at launch.
  final bool enter;
  final ValueChanged<Recording> onOpen;

  @override
  Widget build(BuildContext context) {
    final rows = _withDateHeaders(summaries);

    // EDGE: 5,000 entries. Builder-backed so off-screen rows are never built,
    // which is also what keeps the per-row bounds query cheap.
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = switch (rows[index]) {
          _DateHeaderRow(:final label) => ListHeading(label),
          _MinuteRow(:final summary) => ArchiveRow(
            summary: summary,
            onTap: () => onOpen(summary.recording),
          ),
        };
        return enter ? RevealOnEnter(index: index, child: row) : row;
      },
    );
  }

  static List<_Row> _withDateHeaders(List<RecordingSummary> summaries) {
    final rows = <_Row>[];
    DateTime? currentDay;
    for (final summary in summaries) {
      final started = summary.recording.startedAt;
      final day = DateTime(started.year, started.month, started.day);
      if (currentDay != day) {
        currentDay = day;
        rows.add(_DateHeaderRow(formatDateHeader(started)));
      }
      rows.add(_MinuteRow(summary));
    }
    return rows;
  }
}

sealed class _Row {
  const _Row();
}

final class _DateHeaderRow extends _Row {
  const _DateHeaderRow(this.label);
  final String label;
}

final class _MinuteRow extends _Row {
  const _MinuteRow(this.summary);
  final RecordingSummary summary;
}
