/// A list that can open in its middle.
///
/// Opening an hour-long transcript at one line means scrolling past everything
/// above it, and a list whose rows are as tall as their words does not know how
/// far that is until every one of them has been laid out. This one starts at
/// the row it was asked for, guesses how much room the rows above it take, and
/// lets the guess be corrected as they are scrolled into view, which is what a
/// [SliverList] does anyway when rows above the viewport change size.
///
/// The usual alternative is `CustomScrollView.center` (the Ask thread uses it).
/// It cannot carry a pinned header: whatever is above the centre grows upward,
/// and a header there pins to the wrong end.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A place in a [SliverListFrom].
@immutable
class ListPlace {
  const ListPlace(this.index, {this.into = 0});

  final int index;

  /// How much of the row is already scrolled past.
  final double into;
}

/// A [SliverList] whose first layout scrolls the viewport to [start].
///
/// [start] is read once, when the list first has a row to show. Give the list
/// another key to have it read again.
class SliverListFrom extends SliverList {
  SliverListFrom.builder({
    required super.itemBuilder,
    required int super.itemCount,
    this.start,
    super.key,
  }) : super.builder();

  /// Where to open, or null to leave the scroll position alone.
  final ListPlace? start;

  /// The row at the top of what can be seen of the list whose element is
  /// [context], or null while its first row is still below that.
  static ListPlace? topOf(BuildContext? context) =>
      switch (context?.findRenderObject()) {
        final _RenderSliverListFrom list => list.top,
        _ => null,
      };

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderSliverListFrom(
        childManager: context as SliverMultiBoxAdaptorElement,
        start: start,
      );
}

class _RenderSliverListFrom extends RenderSliverList {
  _RenderSliverListFrom({required super.childManager, required this._start});

  /// Less than any row is tall. The guess has to be too small: a list that
  /// runs out of room above grows some, unseen, while one with room left over
  /// has to jump to close it.
  static const double _leastRowExtent = 40;

  /// Null once the viewport is there.
  ListPlace? _start;

  /// The row the first layout begins from, until it has.
  int? _openAt;

  ListPlace? get top {
    final edge = constraints.scrollOffset + constraints.overlap;
    if (edge <= 0) return null;
    for (var row = firstChild; row != null; row = childAfter(row)) {
      final from = childScrollOffset(row) ?? 0;
      if (from + paintExtentOf(row) > edge) {
        return ListPlace(indexOf(row), into: edge - from);
      }
    }
    return null;
  }

  @override
  void performLayout() {
    if (_start case final start?) {
      // Two corrections, both inside this frame. The first brings the row to
      // the top of the viewport. Only then has a pinned header above it said
      // how much of that top it covers, which is what the second makes up for.
      final viewport = RenderAbstractViewport.of(this) as RenderViewportBase;
      final here = viewport.offset.pixels;
      final there =
          constraints.precedingScrollExtent +
          start.index * _leastRowExtent +
          start.into;
      if ((here - there).abs() > precisionErrorTolerance) {
        geometry = SliverGeometry(scrollOffsetCorrection: there - here);
        return;
      }
      _openAt = start.index;
      _start = null;
      if (constraints.overlap > 0) {
        geometry = SliverGeometry(scrollOffsetCorrection: -constraints.overlap);
        return;
      }
    }
    super.performLayout();
  }

  @override
  bool addInitialChild({int index = 0, double layoutOffset = 0}) {
    final openAt = _openAt;
    _openAt = null;
    return openAt == null
        ? super.addInitialChild(index: index, layoutOffset: layoutOffset)
        : super.addInitialChild(
            index: openAt,
            layoutOffset: openAt * _leastRowExtent,
          );
  }
}
