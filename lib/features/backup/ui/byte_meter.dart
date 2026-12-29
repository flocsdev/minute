/// How far a backup or a restore is, in bytes, and the way to stop it.
library;

import 'package:flutter/material.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/formatters.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../settings/ui/settings_parts.dart' show stackedRows;

/// The same shape as a model download's meter (`DownloadMeter`), for work that
/// is not one.
class ByteMeter extends StatelessWidget {
  const ByteMeter({
    required this.what,
    required this.done,
    required this.total,
    required this.onCancel,
    super.key,
  });

  /// For a screen reader: `Restoring`.
  final String what;
  final int done;
  final int total;

  /// Null once it can no longer be stopped.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final amount = '${formatBytes(done)} of ${formatBytes(total)}';
    final onCancel = this.onCancel;
    final reading = Semantics(
      label: what,
      value: amount,
      excludeSemantics: true,
      child: Text(
        amount,
        style: MinuteType.reading_.copyWith(
          color: MinuteTheme.colorsOf(context).mute,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkMeter(fraction: total == 0 ? 0 : done / total),
        const SizedBox(height: MinuteSpace.xxs),
        if (stackedRows(context) || onCancel == null) ...[
          const SizedBox(height: MinuteSpace.xs),
          reading,
          if (onCancel != null) QuietAction(label: 'Cancel', onTap: onCancel),
        ] else
          Row(
            children: [
              Expanded(child: reading),
              InlineAction(label: 'Cancel', endPadding: 0, onTap: onCancel),
            ],
          ),
      ],
    );
  }
}
