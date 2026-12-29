// DESIGN BRIEF: someone checking what this app is made of: a developer who was
// told it is open source, or a maker looking for their own name.
// LANGUAGE: instrument · live · candid → who made each part and on what terms,
// by name, with the full text one tap behind it. Nothing here is a machine
// state, so nothing here has a hue.

// Framework: Flutter
// Screen: Settings → Licences

/// **Job:** say whose work this is and on what terms, and show the terms.
/// **Hero:** the first sentence, Minute's own licence.
///
/// In the order of what a person can recognise: the app, the models they chose,
/// the software under it, then the long list of packages nobody chose by name.
///
/// Only the last is read from the app's files. Everything above it is known to
/// the build, so it is on screen at once and stays there if the read fails.
///
/// Not Flutter's own `LicensePage`: it is Material's list and Material's type.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/models/model_catalog.dart';
import '../../../shared/motion.dart';
import '../../../shared/widgets/surfaces.dart';
import '../licences.dart';
import '../settings_controller.dart';
import 'settings_parts.dart';

class LicencesScreen extends ConsumerWidget {
  const LicencesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = MinuteTheme.colorsOf(context);
    return SettingsSubScreen(
      title: 'Licences',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            MinuteSpace.gutter,
            MinuteSpace.md,
            MinuteSpace.gutter,
            0,
          ),
          child: Text(
            'Minute is open source under the Apache License 2.0. You may use, '
            'change and share its code, as long as its notices stay with it.',
            style: MinuteType.reading.copyWith(color: colors.text),
          ),
        ),
        SettingsGroup(
          children: [
            SettingsNavRow(
              label: 'Read the licence',
              builder: (_) => const LicenceTextScreen(
                title: 'Apache License 2.0',
                package: minutePackage,
              ),
            ),
          ],
        ),
        ..._models(ref.watch(settingsControllerProvider).value),
        SettingsGroup(
          label: 'SOFTWARE',
          count: bundledSoftware.length,
          children: [
            for (final software in bundledSoftware)
              _Licensed(
                name: software.name,
                licence: software.licence,
                note: software.purpose,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => LicenceTextScreen(
                      title: software.name,
                      package: software.package,
                    ),
                  ),
                ),
              ),
          ],
        ),
        ..._packages(context, ref.watch(licencesProvider)),
      ],
    );
  }

  /// The models on this phone first: they are the ones being used. Until the
  /// phone has answered, the catalog in its own order.
  List<Widget> _models(SettingsState? state) {
    final present = {
      for (final tile in state?.tiles ?? const <ModelTile>[])
        if (tile.status.isPresent) tile.spec.id,
    };
    final here = [
      for (final spec in modelCatalog)
        if (present.contains(spec.id)) spec,
    ];
    final others = [
      for (final spec in modelCatalog)
        // A retired model is listed only while its file is still here.
        if (!present.contains(spec.id) && !spec.isRetired) spec,
    ];
    return [
      if (here.isNotEmpty) _modelGroup('MODELS ON THIS PHONE', here),
      if (others.isNotEmpty)
        _modelGroup(here.isEmpty ? 'MODELS' : 'OTHER MODELS', others),
    ];
  }

  Widget _modelGroup(String label, List<ModelSpec> specs) => SettingsGroup(
    label: label,
    count: specs.length,
    children: [
      for (final spec in specs)
        _Licensed(
          name: spec.displayName,
          licence: spec.licence.name,
          note: spec.licence.credit,
        ),
    ],
  );

  List<Widget> _packages(
    BuildContext context,
    AsyncValue<Map<String, List<LicenseEntry>>> licences,
  ) {
    const label = 'PACKAGES';
    switch (licences) {
      case AsyncData(:final value):
        final packages = otherPackages(value);
        return [
          SettingsGroup(
            label: label,
            count: packages.length,
            children: const [],
          ),
          const _PackagesNote(),
          // Not one panel in a [SettingsGroup]: there are hundreds, and a panel
          // builds all of its rows at once.
          for (final (index, package) in packages.indexed)
            _PackageRow(
              package,
              first: index == 0,
              last: index == packages.length - 1,
            ),
        ];
      case AsyncError(:final error):
        return [
          const SettingsGroup(label: label, children: []),
          _ReadFailed(error: error),
        ];
      // LOADING: rows at their real height, so what is above does not move.
      default:
        return const [
          SettingsGroup(label: label, children: []),
          _PackagesNote(),
          _PackagesSkeleton(),
        ];
    }
  }
}

/// A name, what it is licensed under, and what else is owed to the reader.
class _Licensed extends StatelessWidget {
  const _Licensed({
    required this.name,
    required this.licence,
    this.note,
    this.onTap,
  });

  final String name;
  final String licence;
  final String? note;

  /// Opens the text. Null where the app does not hold it.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final note = this.note;
    final onTap = this.onTap;

    final row = Padding(
      padding: settingsRowPadding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: MinuteType.title.copyWith(color: colors.text),
                ),
                const SizedBox(height: MinuteSpace.xxs),
                Text(
                  licence,
                  style: MinuteType.secondary.copyWith(color: colors.text),
                ),
                if (note != null) ...[
                  const SizedBox(height: MinuteSpace.xxs),
                  Text(
                    note,
                    style: MinuteType.secondary.copyWith(color: colors.mute),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: MinuteSpace.sm),
            const Chevron(),
          ],
        ],
      ),
    );

    return onTap == null
        ? MergeSemantics(child: row)
        : Pressable(
            onTap: onTap,
            semanticLabel: [name, licence, ?note].join('. '),
            child: row,
          );
  }
}

class _PackagesNote extends StatelessWidget {
  const _PackagesNote();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      MinuteSpace.gutter + MinuteSpace.xs,
      0,
      MinuteSpace.gutter,
      MinuteSpace.md,
    ),
    child: Text(
      'Everything Flutter and its packages declare. Some are only used to '
      'build Minute.',
      style: MinuteType.secondary.copyWith(
        color: MinuteTheme.colorsOf(context).mute,
      ),
    ),
  );
}

/// One row of a panel that is built a row at a time.
class _PackageRow extends StatelessWidget {
  const _PackageRow(this.package, {required this.first, required this.last});

  final String package;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: MinuteTheme.colorsOf(context).panel,
        borderRadius: BorderRadius.vertical(
          top: first ? MinuteRadius.panel : Radius.zero,
          bottom: last ? MinuteRadius.panel : Radius.zero,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!first) const Rule.inset(),
          SettingsNavRow(
            label: package,
            builder: (_) => LicenceTextScreen(title: package, package: package),
          ),
        ],
      ),
    ),
  );
}

class _PackagesSkeleton extends StatelessWidget {
  const _PackagesSkeleton();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
      child: Panel(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final (index, width) in const [
              96.0,
              148.0,
              72.0,
              120.0,
              168.0,
              104.0,
            ].indexed) ...[
              if (index > 0) const Rule.inset(),
              Container(
                constraints: const BoxConstraints(
                  minHeight: MinuteMetrics.touchTarget,
                ),
                padding: settingsRowPadding,
                child: Row(
                  children: [
                    // An empty line of the row's type, so the height is the
                    // real one at every text size.
                    Text('', style: MinuteType.body),
                    SkeletonBar(width: width),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _ReadFailed extends StatelessWidget {
  const _ReadFailed({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
    child: Panel(
      child: Text(
        "Couldn't read the licence texts stored in the app. Go back and open "
        'this screen again.\n\n$error',
        style: MinuteType.reading.copyWith(
          color: MinuteTheme.colorsOf(context).text,
        ),
      ),
    ),
  );
}

/// The full text of every licence filed under one name.
class LicenceTextScreen extends ConsumerWidget {
  const LicenceTextScreen({
    required this.title,
    required this.package,
    super.key,
  });

  final String title;

  /// The name in the registry.
  final String package;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SelectionArea(
    child: SettingsSubScreen(
      title: title,
      children: switch (ref.watch(licencesProvider)) {
        AsyncData(:final value) => _text(value[package] ?? const []),
        AsyncError(:final error) => [_ReadFailed(error: error)],
        // LOADING: only when it is opened faster than the list behind it was
        // read. A skeleton would flash.
        _ => const [],
      },
    ),
  );

  List<Widget> _text(List<LicenseEntry> entries) => [
    // The first line stands where the first line of every other screen does.
    const SizedBox(height: MinuteSpace.md),
    if (entries.isEmpty)
      const _Paragraph('This build has no licence text under that name.'),
    for (final (index, entry) in entries.indexed) ...[
      if (entries.length > 1)
        _EntryLabel('LICENCE ${index + 1} OF ${entries.length}'),
      for (final paragraph in licenceParagraphs(entry))
        _Paragraph(paragraph.text, indent: paragraph.indent),
    ],
  ];
}

/// Where one licence ends and the next begins, on the edge the text is on.
class _EntryLabel extends StatelessWidget {
  const _EntryLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      MinuteSpace.gutter,
      MinuteSpace.md,
      MinuteSpace.gutter,
      MinuteSpace.sm,
    ),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: MinuteType.label.copyWith(
          color: MinuteTheme.colorsOf(context).mute,
        ),
      ),
    ),
  );
}

class _Paragraph extends StatelessWidget {
  const _Paragraph(this.text, {this.indent = 0});

  final String text;

  /// How deep in the document it sits. Flutter marks a centred line with a
  /// negative one; here every line starts at the same edge.
  final int indent;

  /// Deeper than this and a clause of a clause is a column of single words.
  static const int _deepest = 3;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: MinuteSpace.gutter + indent.clamp(0, _deepest) * MinuteSpace.lg,
      right: MinuteSpace.gutter,
    ),
    child: Text(
      // The line break is the space between paragraphs, and it is in the text
      // so that it is also in what a person copies.
      '$text\n',
      style: MinuteType.secondary.copyWith(
        color: MinuteTheme.colorsOf(context).text,
      ),
    ),
  );
}
