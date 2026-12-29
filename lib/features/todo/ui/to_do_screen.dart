// DESIGN BRIEF: somebody between two things, asking what was promised and by
// whom, and crossing off what has happened since.
// LANGUAGE: instrument · live · candid → a plain list with boxes. Nothing is
// guessed to be done, nothing is coloured to be urgent, and every line leads
// back to the conversation it came from.
// Framework: Flutter
// Screen: Recordings → To do

/// What came out of every recording and is still to be done.
///
/// **Job:** see what is open, and tick off what is not.
/// **Hero:** the items, by whose they are.
///
/// The items are what the summaries say, and only a person closes one
/// (decision D17). Which are open, whose they are and in what order is decided
/// in `to_do.dart`; this only draws it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/scroll_edge_fade.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../library/minute_status.dart';
import '../../library/ui/archive_row.dart';
import '../../library/ui/minute_detail_screen.dart';
import '../to_do.dart';
import 'to_do_box.dart';

/// Shows the list of every recording's to-dos: the one this page was reached
/// from, where it was left, or a new one when there is none beneath.
void openToDos(BuildContext context) {
  final navigator = Navigator.of(context);
  final beneath = _ToDoRoute._latest;
  if (beneath != null && beneath.isActive && beneath.navigator == navigator) {
    navigator.popUntil((route) => route == beneath);
  } else {
    unawaited(navigator.push(_ToDoRoute()));
  }
}

/// The list's page, which knows whether there is one: a navigator does not say
/// what is in it.
class _ToDoRoute extends MaterialPageRoute<void> {
  _ToDoRoute() : super(builder: (context) => const ToDoScreen());

  static _ToDoRoute? _latest;

  @override
  void install() {
    super.install();
    _latest = this;
  }

  @override
  void dispose() {
    if (_latest == this) _latest = null;
    super.dispose();
  }
}

class ToDoScreen extends ConsumerWidget {
  const ToDoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final toDos = ref.watch(toDosProvider);

    return Scaffold(
      backgroundColor: MinuteTheme.colorsOf(context).void_,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ScreenHeader(
              title: 'To do',
              onBack: () => Navigator.of(context).maybePop(),
              trailing: switch (toDos.value?.open.length ?? 0) {
                0 => null,
                final open => _OpenCount(open),
              },
            ),
            Expanded(
              child: switch (toDos) {
                AsyncData(:final value) when value.all.isEmpty =>
                  const _Empty(),
                AsyncData(:final value) => _ToDoList(toDos: value),
                AsyncError(:final error) => _ReadFailed(error: error),
                // LOADING STATE: the header and nothing under it. Two short
                // queries are answered within a frame or two, and rows that
                // stand in for them for that long are only a flicker.
                _ => const SizedBox.shrink(),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// `5 open`, at the end of the title. Said aloud when it changes, because that
/// is what is left of a row that was ticked off.
class _OpenCount extends StatelessWidget {
  const _OpenCount(this.open);

  final int open;

  @override
  Widget build(BuildContext context) => Padding(
    // With the header's own, the page's gutter.
    padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.sm),
    child: Semantics(
      container: true,
      liveRegion: true,
      child: Text(
        '$open open',
        style: MinuteType.reading_.copyWith(
          color: MinuteTheme.colorsOf(context).mute,
        ),
      ),
    ),
  );
}

/// A row on its way from one list to the other.
class _Move {
  _Move({required this.controller, required this.doneBefore});

  final AnimationController controller;

  /// When it had been ticked off, or null for one that was open.
  final DateTime? doneBefore;

  bool get wasDone => doneBefore != null;

  /// The tick is seen first, then the row goes.
  static final Duration length = MinuteMotion.micro + MinuteMotion.exit;
  static final Animatable<double> _travel = CurveTween(
    curve: Interval(
      MinuteMotion.micro.inMilliseconds / length.inMilliseconds,
      1,
      curve: MinuteMotion.enterCurve,
    ),
  );

  /// How much of it there is where it arrives. One grows by what the other
  /// loses, so nothing below the two of them moves.
  late final Animation<double> arriving = controller.drive(_travel);
  late final Animation<double> leaving = arriving.drive(
    Tween<double>(begin: 1, end: 0),
  );
}

/// The open ones by whose they are, and under them what is done.
class _ToDoList extends ConsumerStatefulWidget {
  const _ToDoList({required this.toDos});

  final ToDos toDos;

  @override
  ConsumerState<_ToDoList> createState() => _ToDoListState();
}

class _ToDoListState extends ConsumerState<_ToDoList>
    with TickerProviderStateMixin {
  final _moves = <ToDoId, _Move>{};
  bool _showDone = false;

  @override
  void didUpdateWidget(_ToDoList old) {
    super.didUpdateWidget(old);
    _dropArrived();
  }

  @override
  void dispose() {
    for (final move in _moves.values) {
      move.controller.dispose();
    }
    super.dispose();
  }

  /// Ends every move that is over: the row has gone from the one list, and the
  /// database has it in the other. Until both, letting go of it would show the
  /// row again where it was.
  void _dropArrived() {
    final doneNow = {for (final toDo in widget.toDos.all) toDo.id: toDo.isDone};
    _moves.removeWhere((id, move) {
      final over = move.controller.isCompleted && doneNow[id] != move.wasDone;
      if (over) move.controller.dispose();
      return over;
    });
  }

  Future<void> _toggle(ToDo toDo) async {
    final id = toDo.id;
    if (_moves.containsKey(id)) return;

    if (!reduceMotion(context)) {
      final controller = AnimationController(
        vsync: this,
        duration: _Move.length,
      );
      setState(() {
        _moves[id] = _Move(controller: controller, doneBefore: toDo.doneAt);
      });
      unawaited(
        controller.forward().then((_) {
          if (mounted) setState(_dropArrived);
        }),
      );
    }

    final saved = await saveToDo(context, ref, id, done: !toDo.isDone);
    if (saved || !mounted) return;
    setState(() => _moves.remove(id)?.controller.dispose());
  }

  Future<void> _markAll() async {
    // What was counted is what is ticked off, whatever a summary finishing
    // meanwhile adds.
    final open = widget.toDos.open;
    if (open.isEmpty) return;
    if (await _confirmAll(context, open.length) != true || !mounted) return;
    await saveAllDone(context, ref, {for (final toDo in open) toDo.id});
  }

  static Future<bool?> _confirmAll(BuildContext context, int count) {
    final colors = MinuteTheme.colorsOf(context);
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.panel,
        scrollable: true,
        title: Text(
          'Mark ${formatCount(count, 'to-do', 'to-dos')} as done?',
          style: MinuteType.body.copyWith(color: colors.text),
        ),
        content: Text(
          'They move to Done, where you can untick any of them.',
          style: MinuteType.secondary.copyWith(color: colors.mute),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Keep open', style: TextStyle(color: colors.mute)),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Mark as done', style: TextStyle(color: colors.bright)),
          ),
        ],
      ),
    );
  }

  /// Where a row is to be drawn as it was, while it moves.
  ToDos _before({required bool done}) => widget.toDos.asIf({
    for (final MapEntry(key: id, value: move) in _moves.entries)
      if (move.wasDone == done) id: move.doneBefore,
  });

  Animation<double> _sizeOf(ToDo toDo, {required bool inDone}) =>
      switch (_moves[toDo.id]) {
        null => kAlwaysCompleteAnimation,
        final move => move.wasDone == inDone ? move.leaving : move.arriving,
      };

  _ToDoRow _rowFor(ToDo toDo, {required bool inDone}) => _ToDoRow(
    toDo: toDo,
    done: switch (_moves[toDo.id]) {
      null => toDo.isDone,
      final move => !move.wasDone,
    },
    size: _sizeOf(toDo, inDone: inDone),
    // Under a person's name the row does not say it again.
    showName: inDone,
    onTick: () => unawaited(_toggle(toDo)),
  );

  List<Widget> _openRows() => [
    for (final (:name, :toDos) in ToDos.byName(_before(done: false).open)) ...[
      _Resizing(
        key: ValueKey(name?.toLowerCase()),
        // A heading goes with the last row under it.
        size: toDos.every((toDo) => _moves.containsKey(toDo.id))
            ? _sizeOf(toDos.first, inDone: false)
            : kAlwaysCompleteAnimation,
        child: _GroupHeading(name),
      ),
      for (final toDo in toDos) _rowFor(toDo, inDone: false),
    ],
  ];

  @override
  Widget build(BuildContext context) {
    // Each with what is still on its way out of it.
    final open = _openRows();
    final done = _before(done: true).done;

    return ScrollEdgeFade(
      child: CustomScrollView(
        slivers: [
          SliverList.list(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MinuteSpace.gutter,
                ),
                child: Text(
                  'What people said they would do, from your summaries.',
                  style: MinuteType.secondary.copyWith(
                    color: MinuteTheme.colorsOf(context).mute,
                  ),
                ),
              ),
              if (open.isEmpty) const _NothingOpen(),
            ],
          ),
          _rows(open),
          if (open.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  MinuteSpace.gutter,
                  MinuteSpace.lg,
                  MinuteSpace.gutter,
                  0,
                ),
                child: QuietAction(
                  label: 'Mark all as done',
                  onTap: () => unawaited(_markAll()),
                ),
              ),
            ),
          if (done.isNotEmpty)
            SliverToBoxAdapter(
              child: _DoneHeading(
                count: widget.toDos.done.length,
                open: _showDone,
                onTap: () => setState(() => _showDone = !_showDone),
              ),
            ),
          if (_showDone)
            _rows([for (final toDo in done) _rowFor(toDo, inDone: true)]),
          const SliverToBoxAdapter(child: SizedBox(height: MinuteSpace.xxl)),
        ],
      ),
    );
  }

  /// EDGE: an archive of years, all of it open. Builder-backed, so a row that
  /// is not on screen is never laid out.
  static Widget _rows(List<Widget> rows) {
    final places = {for (final (index, row) in rows.indexed) row.key: index};
    return SliverList.builder(
      itemCount: rows.length,
      // By key, or the rows under one that goes would all make their entrance
      // again.
      findChildIndexCallback: (key) => places[key],
      itemBuilder: (context, index) => rows[index],
    );
  }
}

/// [child] at [size] of its height, and as faint.
class _Resizing extends StatelessWidget {
  const _Resizing({required this.size, required this.child, super.key});

  final Animation<double> size;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizeTransition(
    sizeFactor: size,
    alignment: AlignmentDirectional.topStart,
    child: FadeTransition(opacity: size, child: child),
  );
}

/// Whose the rows under it are. A person's name is set as a name, as it is
/// above what they said; only the words for having none are a label.
class _GroupHeading extends StatelessWidget {
  const _GroupHeading(this.name);

  final String? name;

  @override
  Widget build(BuildContext context) {
    final name = this.name;
    if (name == null) return const ListHeading('NO NAME GIVEN');
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.lg,
        MinuteSpace.gutter,
        0,
      ),
      child: Semantics(
        container: true,
        header: true,
        child: Text(
          name,
          style: MinuteType.secondaryStrong.copyWith(
            color: MinuteTheme.colorsOf(context).mute,
          ),
        ),
      ),
    );
  }
}

/// One to-do: a box to tick it off, and the words, which lead to the recording
/// they came from.
class _ToDoRow extends StatelessWidget {
  _ToDoRow({
    required this.toDo,
    required this.done,
    required this.size,
    required this.showName,
    required this.onTick,
  }) : super(key: ValueKey((toDo.id, toDo.position)));

  final ToDo toDo;

  /// What the box shows, which is ahead of [toDo] while the row moves.
  final bool done;
  final Animation<double> size;
  final bool showName;
  final VoidCallback onTick;

  void _open(BuildContext context) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => MinuteDetailScreen(
          recording: toDo.recording,
          // Where the line is, also on a phone that opens on the words because
          // it cannot write a summary.
          initialView: DetailView.summary,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final style = MinuteType.body;
    final (:name, :what, :due) = toDo.parts;
    final recording = toDo.recording;
    // A recording nobody has named is called by its time, which is the date
    // said twice.
    final title = recording.titleIsAuto ? null : recording.title;
    void open() => _open(context);

    return _Resizing(
      size: size,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ToDoBox(done: done, label: what, style: style, onTap: onTick),
          Expanded(
            child: Semantics(
              button: true,
              label: [
                what,
                name ?? 'No name given',
                ?due,
                ?title,
                formatDay(recording.startedAt),
                if (done) 'Done' else 'Not done',
              ].join('. '),
              hint: 'Opens the recording',
              excludeSemantics: true,
              onTap: open,
              child: Pressable(
                onTap: open,
                child: Padding(
                  padding: EdgeInsets.only(
                    top: ToDoBox.insetFor(context, style),
                    right: MinuteSpace.gutter,
                    bottom: MinuteSpace.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        what,
                        style: style.copyWith(
                          color: done ? colors.mute : colors.text,
                        ),
                      ),
                      const SizedBox(height: MinuteSpace.xs),
                      Readings(
                        [
                          if (showName) ?name,
                          ?due,
                          ?title,
                          formatShortDay(recording.startedAt),
                        ],
                        style: MinuteType.secondary.copyWith(
                          color: colors.mute,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// `Done   12`, which opens and closes what is under it.
class _DoneHeading extends StatelessWidget {
  const _DoneHeading({
    required this.count,
    required this.open,
    required this.onTap,
  });

  final int count;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Semantics(
      button: true,
      expanded: open,
      label: 'Done, ${formatCount(count, 'to-do', 'to-dos')}',
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(
            minHeight: MinuteMetrics.touchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: MinuteSpace.gutter,
            vertical: MinuteSpace.md,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Done',
                  style: MinuteType.body.copyWith(color: colors.text),
                ),
              ),
              Text(
                '$count',
                style: MinuteType.reading_.copyWith(color: colors.mute),
              ),
              const SizedBox(width: MinuteSpace.sm),
              Icon(
                open ? Icons.expand_less : Icons.expand_more,
                size: 20,
                color: colors.mute,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ALL DONE STATE: a fact, and no congratulations.
class _NothingOpen extends StatelessWidget {
  const _NothingOpen();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      MinuteSpace.gutter,
      MinuteSpace.xl,
      MinuteSpace.gutter,
      MinuteSpace.md,
    ),
    child: Text(
      'Nothing open.',
      style: MinuteType.reading.copyWith(
        color: MinuteTheme.colorsOf(context).text,
      ),
    ),
  );
}

/// EMPTY STATE: says where they come from, because there is nothing here to
/// press that would make one.
class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    // Scrollable, as at large text it may be taller than what a small phone
    // has left.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.xl,
        MinuteSpace.gutter,
        MinuteSpace.xxl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'No to-dos yet.',
            style: MinuteType.reading.copyWith(color: colors.text),
          ),
          const SizedBox(height: MinuteSpace.sm),
          Text(
            'They come from your summaries.',
            style: MinuteType.secondary.copyWith(color: colors.mute),
          ),
        ],
      ),
    );
  }
}

/// ERROR STATE: blames the system, says what survived and what to do.
class _ReadFailed extends ConsumerWidget {
  const _ReadFailed({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(MinuteSpace.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Panel(
            accent: colors.alert,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Your to-dos could not be read.',
                  style: MinuteType.bodyStrong.copyWith(color: colors.text),
                ),
                const SizedBox(height: MinuteSpace.sm),
                Text(
                  'Your recordings and their summaries are still on this '
                  'device — nothing has been lost. $error',
                  style: MinuteType.secondary.copyWith(color: colors.mute),
                ),
              ],
            ),
          ),
          QuietAction(
            label: 'Try again',
            onTap: () => ref
              ..invalidate(toDoNotesProvider)
              ..invalidate(doneToDosProvider),
          ),
        ],
      ),
    );
  }
}
