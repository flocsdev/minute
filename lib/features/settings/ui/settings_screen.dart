// DESIGN BRIEF: someone who wants to know what this phone will do with their
// next recording, and to change one part of it without learning a package
// manager first.
// LANGUAGE: instrument · live · candid → five panels in the order a recording
// travels; a model row leads with the model's name; every hue on the screen
// means something about the machine.

// Framework: Flutter
// Screen: Settings

/// **Job:** answer "what will this app do", and let the user change the answer.
/// **Hero:** the model names, one per job.
///
/// ## Why it is shaped like this
///
/// The index was one list: a section was an 11pt grey label over a hairline,
/// and every row under it ended in a hairline too, so a section break and a
/// row break were the same mark. Every row had one shape whatever it did, and
/// the model name — the fact the screen exists to state — was its quietest
/// text. The audit is `docs/design/01-settings-revamp.md` §1.
///
/// Now (§3.1):
///
/// - **Panels in pipeline order** — Transcription → Speakers → Cleanup &
///   summaries → Ask → This phone. The order a recording is worked on, so the
///   screen reads as a description of what the app does.
/// - **Three row shapes** (`settings_parts.dart`), so a model row is
///   recognisable before it is read.
/// - **Cleanup and summaries share a row while they agree.** Most people want
///   one language model for both; the sheet offers the split to those who do
///   not, and two rows appear the moment the choices differ.
/// - **Ask shows only what applies** to where its answers come from.
///
/// The second question — *which files are on this phone* — stays behind the
/// Models door, as it was: asked twice in a product's life, not on every
/// visit.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/memory_probe.dart';
import '../../../shared/formatters.dart';
import '../../../shared/widgets/readings.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../app_lock/ui/app_lock_screen.dart';
import '../../backup/ui/backup_screen.dart';
import '../settings_controller.dart';
import 'ask_backend_row.dart';
import 'calendar_names_row.dart';
import 'capture_mode_row.dart';
import 'cleanup_mode_row.dart';
import 'corrections_screen.dart';
import 'keep_audio_row.dart';
import 'licences_screen.dart';
import 'model_picker.dart';
import 'models_screen.dart';
import 'online_model_screen.dart';
import 'online_summaries_row.dart';
import 'privacy_screen.dart';
import 'search_index_row.dart';
import 'settings_parts.dart';
import 'spoken_language_row.dart';
import 'storage_screen.dart';
import 'summary_shape_row.dart';
import 'support_row.dart';
import 'tidy_voices_row.dart';
import 'voices_row.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(settingsControllerProvider);

    return switch (async) {
      AsyncData(:final value) => SettingsSubScreen(
        title: 'Settings',
        children: [
          _Readout(state: value),
          ..._groups(
            context,
            value,
            asksOnDevice: ref.watch(onlineRouteProvider) == null,
            showsOnlineModel: _watchShowsOnlineModel(ref),
            showsVoices: watchShowsVoicesRow(ref),
            showsTidy: watchShowsTidyRow(ref),
          ),
          const _About(),
        ],
      ),
      AsyncError(:final error) => SettingsSubScreen(
        title: 'Settings',
        children: [_ReadFailed(error: error)],
      ),
      // LOADING: panels at their real heights, so nothing jumps when the
      // probe answers. The old blank screen flashed and then everything
      // arrived at once.
      _ => const SettingsSubScreen(title: 'Settings', children: [_Skeleton()]),
    };
  }

  List<Widget> _groups(
    BuildContext context,
    SettingsState state, {
    required bool asksOnDevice,
    required bool showsOnlineModel,
    required bool showsVoices,
    required bool showsTidy,
  }) {
    final cleanupSpec = state.selections[ModelRole.cleanup]?.spec;
    final agentSpec = state.selections[ModelRole.agent]?.spec;

    return [
      SettingsGroup(
        label: 'TRANSCRIPTION',
        children: [
          ModelPickerRow(
            roles: const [ModelRole.asr],
            job: 'Transcription',
            state: state,
          ),
          const SpokenLanguageRow(),
          const CaptureModeRow(),
          const KeepAudioRow(),
          const CalendarNamesRow(),
        ],
      ),
      SettingsGroup(
        label: 'SPEAKERS',
        children: [
          ModelPickerRow(
            roles: const [ModelRole.speakerEmbedding],
            job: 'Speaker recognition',
            state: state,
          ),
          if (showsVoices) const VoicesRow(),
          if (showsTidy) const TidyVoicesRow(),
        ],
      ),
      SettingsGroup(
        label: 'CLEANUP & SUMMARIES',
        children: [
          if (state.cleanupMatchesSummary)
            ModelPickerRow(
              roles: const [ModelRole.cleanup, ModelRole.summary],
              job: 'Cleanup and summaries',
              state: state,
              offerSplit: true,
            )
          else ...[
            ModelPickerRow(
              roles: const [ModelRole.cleanup],
              job: 'Cleanup',
              state: state,
            ),
            ModelPickerRow(
              roles: const [ModelRole.summary],
              job: 'Summaries',
              state: state,
            ),
          ],
          const SummaryShapeRow(),
          OnlineSummariesRow(
            onSetUp: () => unawaited(
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const OnlineModelScreen(),
                ),
              ),
            ),
          ),
          const CleanupModeRow(),
          const CorrectionsRow(),
        ],
      ),
      SettingsGroup(
        label: 'ASK',
        children: [
          const AskBackendRow(),
          if (asksOnDevice)
            ModelPickerRow(
              roles: const [ModelRole.agent],
              job: 'Ask',
              state: state,
              // Said rather than repeated: the same file, already counted.
              sameAs: agentSpec != null && agentSpec.id == cleanupSpec?.id
                  ? 'same model as cleanup'
                  : null,
            ),
          // Search by meaning feeds the on-device route only; the online
          // routes search the way they always have (doc 11 §7). And only where
          // that route can answer: on a phone no language model fits, a
          // search model would be a download that does nothing.
          if (asksOnDevice) ...[
            if (_localAskPossible(state))
              ModelPickerRow(
                roles: const [ModelRole.search],
                job: 'Search by meaning',
                state: state,
              ),
            if (state.selections[ModelRole.search]?.spec != null)
              const SearchIndexRow(),
          ],
          if (showsOnlineModel) const OnlineModelRow(),
        ],
      ),
      SettingsGroup(
        label: 'THIS PHONE',
        children: [
          SettingsNavRow(
            label: 'Models',
            answer: _modelsAnswer(state),
            builder: (_) => const ModelsScreen(),
          ),
          SettingsNavRow(
            label: 'Storage',
            answer: formatBytes(state.modelBytes + state.audioBytes),
            builder: (_) => const StorageScreen(),
          ),
          const BackupRow(),
          const _PrivacyRow(),
          const AppLockRow(),
          SettingsNavRow(
            label: 'Licences',
            answer: 'Apache 2.0, open source',
            builder: (_) => const LicencesScreen(),
          ),
          const SupportRow(),
        ],
      ),
    ];
  }

  /// While Ask or summaries go online, and while Automatic would if it could.
  static bool _watchShowsOnlineModel(WidgetRef ref) {
    if (ref.watch(wantsOnlineSummariesProvider)) return true;
    final backend = ref.watch(
      preferencesProvider.select((p) => p.value?.agentBackend),
    );
    return switch (backend) {
      AgentBackend.online => true,
      AgentBackend.automatic => ref.watch(phoneCannotAnswerProvider),
      AgentBackend.local || null => false,
    };
  }

  /// Whether Ask can answer on this phone now, or could after a download that
  /// fits it.
  static bool _localAskPossible(SettingsState state) =>
      state.selections[ModelRole.agent]?.spec != null ||
      state.obtainableFor(ModelRole.agent).isNotEmpty;

  /// What is useful, not a total nobody is collecting toward. `4 of 27 kept`
  /// counted against a catalog; `4 on phone using 3.4 GB` counts against the disk.
  static String _modelsAnswer(SettingsState state) {
    final kept = state.tiles.where((t) => t.status.isPresent).length;
    if (kept == 0) return 'None on this phone';
    return '$kept on phone using ${formatBytes(state.modelBytes)}';
  }
}

/// `8 GB phone  3.4 GB of models  1.2 GB of audio`.
///
/// The candid summary the index never had: the one fact that decides which
/// models are offered, and the two that decide how full the phone is.
class _Readout extends StatelessWidget {
  const _Readout({required this.state});

  final SettingsState state;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final reading = state.reading;
    final parts = [
      if (reading != null) '${nominalRamGb(reading.totalBytes)} GB phone',
      '${formatBytes(state.modelBytes)} of models',
      '${formatBytes(state.audioBytes)} of audio',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
      child: Readings(
        parts,
        style: MinuteType.reading_.copyWith(color: colors.mute),
      ),
    );
  }
}

/// Privacy states its own answer, and the answer is the product's whole claim.
///
/// It watches the one exception a user can switch on, for Ask or for summaries,
/// so the row cannot say "Nothing is uploaded" while it is used for either. A
/// settings index that lies about privacy in its summary line is worse than one
/// that says nothing.
class _PrivacyRow extends ConsumerWidget {
  const _PrivacyRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open =
        (ref.watch(onlineRouteProvider)?.canConnect ?? false) ||
        ref.watch(onlineSummaryRouteProvider) != null;
    return SettingsNavRow(
      label: 'Privacy',
      answer: open ? 'One exception is on' : 'Nothing is uploaded',
      builder: (_) => const PrivacyScreen(),
    );
  }
}

class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.xl,
        MinuteSpace.gutter,
        0,
      ),
      child: Text(
        'Minute — meeting minutes, and minute as in small and exact.',
        style: MinuteType.secondary.copyWith(color: colors.mute),
      ),
    );
  }
}

/// Four panels at the heights the real ones take.
class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    Widget row() => const Padding(
      padding: settingsRowPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBar(width: 140),
          SizedBox(height: MinuteSpace.sm),
          SkeletonBar(width: 200),
        ],
      ),
    );

    return ExcludeSemantics(
      child: Column(
        children: [
          for (final rows in const [4, 1, 2, 2])
            SettingsGroup(children: [for (var i = 0; i < rows; i++) row()]),
        ],
      ),
    );
  }
}

class _ReadFailed extends StatelessWidget {
  const _ReadFailed({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return Padding(
      padding: const EdgeInsets.all(MinuteSpace.gutter),
      child: Panel(
        child: Text(
          "Couldn't read your settings. Everything already downloaded still "
          'works.\n\n$error',
          style: MinuteType.reading.copyWith(color: colors.text),
        ),
      ),
    );
  }
}
