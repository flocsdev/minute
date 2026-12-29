/// Text that can be selected and copied, one line per paragraph.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// A [SelectionArea] whose copy keeps its paragraphs apart.
///
/// The framework joins what was selected in one `Text` straight onto the next,
/// so a list of three to-dos is pasted as one run-on line.
class SelectableLines extends StatefulWidget {
  const SelectableLines({required this.child, super.key});

  final Widget child;

  @override
  State<SelectableLines> createState() => _SelectableLinesState();
}

class _SelectableLinesState extends State<SelectableLines> {
  final _lines = _LineByLine();

  @override
  void dispose() {
    _lines.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionArea(
    child: SelectionContainer(delegate: _lines, child: widget.child),
  );
}

class _LineByLine extends StaticSelectionContainerDelegate {
  @override
  SelectedContent? getSelectedContent() {
    final lines = [
      for (final selectable in selectables)
        if (selectable.getSelectedContent()?.plainText case final text?
            when text.isNotEmpty)
          text,
    ];
    return lines.isEmpty ? null : SelectedContent(plainText: lines.join('\n'));
  }
}
