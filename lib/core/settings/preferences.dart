/// User preferences, as plain values.
///
/// No drift, no Riverpod, no Flutter. Everything here is a pure function of a
/// `Map<String, String>`, which is what makes the selection layer that consumes
/// it testable without a database.
library;

import '../llm/online_provider.dart';
import '../summary_shape.dart';

/// The persisted keys.
///
/// Const strings rather than an enum. The `models` table already carries one
/// "persisted by name, so a value may be added but never renamed" hazard
/// (`ModelKind`), and an enum here would add a second one that looks safer than
/// it is — `enum.name` is a refactor away from silently orphaning every row a
/// user has written.
abstract final class PreferenceKey {
  /// Which offline recogniser transcribes new recordings.
  static const asrModel = 'model.asr';

  /// Which streaming recogniser drives the live preview.
  static const asrStreamingModel = 'model.asr.streaming';

  /// Which embedding space voices are recognised in. Changing this is not a
  /// neutral swap — see `ModelSpec.matchDistanceThreshold`.
  static const speakerModel = 'model.speaker';

  /// The cleanup model. Runs many times per recording, so a user may
  /// deliberately want something smaller here than they want for a summary.
  static const cleanupModel = 'model.llm.cleanup';

  /// The summary model. Also drives index prose — a summary of the archive is
  /// the same job as a summary of one recording.
  static const summaryModel = 'model.llm.summary';

  /// The model the archive agent reasons with.
  static const agentModel = 'model.llm.agent';

  /// The embedding model Ask searches by meaning with.
  static const searchModel = 'model.embedding.search';

  /// When older recordings are indexed for search by meaning: `anytime` (the
  /// default) or `charging`. New recordings are indexed as they finish either
  /// way — see [SearchBackfill].
  static const searchBackfill = 'search.backfill';

  /// Whether Ask answers on this phone, online, or picks between the two.
  ///
  /// Up to 2026-12-27 this also said which provider, so `anthropic` and
  /// `server` are still read ([AgentBackend.parse],
  /// [Preferences.onlineProvider]). Write it with
  /// `PreferencesStoreX.putAgentBackend`, which keeps that half.
  static const agentBackend = 'agent.backend';

  /// Which provider Ask goes online with: an [OnlineProvider.stored].
  static const onlineProvider = 'online.provider';

  /// The model asked for at each provider, by the id the provider gives it.
  /// One for each, so that going back to a provider finds its model again.
  static const anthropicModel = 'anthropic.model';
  static const openAiModel = 'openai.model';
  static const openRouterModel = 'openrouter.model';
  static const serverModel = 'server.model';

  static String modelFor(OnlineProvider provider) => switch (provider) {
    OnlineProvider.anthropic => anthropicModel,
    OnlineProvider.openAi => openAiModel,
    OnlineProvider.openRouter => openRouterModel,
    OnlineProvider.ownServer => serverModel,
  };

  /// What the model with this [id] is called, as its provider said when it was
  /// chosen. One row for each model that ever was: a summary names its model for
  /// as long as it is kept, and nobody is asked again to show it.
  static String onlineModelName(String id) => 'online.model_name.$id';

  /// The address of the user's own server, as `ServerAddress` writes it.
  ///
  /// Its key is not here and has no setting: this table is in every backup.
  static const serverAddress = 'server.address';

  /// Whether captured audio survives finalization. Off by default; it is the
  /// difference between a recording costing kilobytes and costing megabytes.
  static const retainAudio = 'recording.retain_audio';

  /// Whether recordings are transcribed afterwards rather than live.
  ///
  /// Off by default: live transcription is what makes a transcript exist the
  /// moment the recording ends, and that immediacy is the product. Deferred
  /// capture trades it for compute — no recogniser resident while the
  /// microphone is open, and room to run a model the live path could not keep
  /// up with.
  static const deferredTranscription = 'recording.deferred_transcription';

  /// The language recordings are spoken in: `auto`, or a code from
  /// `spokenLanguages`.
  ///
  /// Reaches only the recognisers whose sherpa config takes a language —
  /// Whisper and SenseVoice. `languagePinFor` decides, and is also what the
  /// Settings row reads to say when a pick cannot reach the chosen model.
  static const spokenLanguage = 'transcription.language';

  /// Whether a new recording takes the name of the meeting in the phone's
  /// calendar.
  ///
  /// Off by default, and on only means it was asked for: the permission can be
  /// withdrawn while this stays `true`, and a restored backup brings the setting
  /// to a phone that never gave it.
  static const namesFromCalendar = 'recording.names_from_calendar';

  /// Whether the model rewrites every transcript after recording.
  ///
  /// Off by default. The rule-based pass (`rule_cleanup.dart`) runs on every
  /// segment for free; the model pass re-generates the whole transcript a
  /// token at a time, which on a phone CPU is minutes per meeting and used to
  /// stand between Stop and the summary. Off, it is one tap away on any
  /// recording.
  static const llmCleanupAfterRecording = 'cleanup.llm_after_recording';

  /// What a new recording is summarized as: `auto`, or a [SummaryShape] name.
  /// A recording that has its own shape ignores this.
  static const summaryShape = 'summary.default_shape';

  /// Whether the online model writes summaries, and reads recordings for their
  /// people and topics, once a transcript is finished.
  ///
  /// Off by default, and never turned on by anything but its own row: Ask sends
  /// the excerpts that answer a question somebody typed, and this sends whole
  /// transcripts by itself (decision M37). On only means it was asked for.
  /// `onlineSummaryRouteProvider` says whether it can happen.
  static const onlineSummaries = 'summary.online';

  /// Set once the first run is finished, or was never needed because there are
  /// recordings already.
  static const onboardingSeen = 'onboarding.seen';

  /// When the last backup left the app, in milliseconds since the epoch. A
  /// restore sets it to when that backup was made.
  static const lastBackupAt = 'backup.last_at';

  /// Whether Minute asks for the phone's own unlock before it shows anything.
  static const appLock = 'privacy.app_lock';

  /// Every key this build writes, except the family [onlineModelName] gives.
  /// Used by tests to assert no two constants collide and that nothing is
  /// parsed from a key nobody sets.
  static const all = <String>[
    asrModel,
    asrStreamingModel,
    speakerModel,
    cleanupModel,
    summaryModel,
    agentModel,
    searchModel,
    searchBackfill,
    agentBackend,
    onlineProvider,
    anthropicModel,
    openAiModel,
    openRouterModel,
    serverModel,
    serverAddress,
    retainAudio,
    deferredTranscription,
    spokenLanguage,
    namesFromCalendar,
    llmCleanupAfterRecording,
    summaryShape,
    onlineSummaries,
    onboardingSeen,
    lastBackupAt,
    appLock,
  ];
}

/// The stored form of "let Minute decide".
///
/// A sentinel string rather than a missing row. An absent row and an explicit
/// `auto` are the same answer today, but only one of them survives a user
/// switching back to Automatic after pinning something — deleting the row on
/// that path would work, and would also mean the code cannot tell "never
/// chose" from "chose Automatic" the day that distinction matters.
const String automaticSentinel = 'auto';

/// Which model fills a role.
///
/// Two cases, and Automatic is one of them. This is deliberately not a nullable
/// `String?`: the codebase already paid for collapsing a four-state answer into
/// a bool once — see `LlmReadiness`, where a device that was *still being
/// probed* reported that it did not have enough memory.
sealed class ModelChoice {
  const ModelChoice();

  /// Parses a stored value. Unreadable input is Automatic, never a throw — a
  /// preference row is not worth failing a launch over.
  factory ModelChoice.parse(String? raw) {
    if (raw == null) return const AutomaticChoice();
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == automaticSentinel) {
      return const AutomaticChoice();
    }
    return PinnedChoice(trimmed);
  }

  /// What goes in the `value` column.
  String get stored;
}

/// Minute picks, using device capability and what is on disk.
final class AutomaticChoice extends ModelChoice {
  const AutomaticChoice();

  @override
  String get stored => automaticSentinel;

  @override
  bool operator ==(Object other) => other is AutomaticChoice;

  @override
  int get hashCode => automaticSentinel.hashCode;

  @override
  String toString() => 'AutomaticChoice()';
}

/// The user named a model.
///
/// [modelId] is not validated here. A pin to a model that has since been
/// deleted, or removed from the catalog by an app update, is an ordinary
/// outcome that the selection layer resolves and reports — not a parse error.
final class PinnedChoice extends ModelChoice {
  const PinnedChoice(this.modelId);

  final String modelId;

  @override
  String get stored => modelId;

  @override
  bool operator ==(Object other) =>
      other is PinnedChoice && other.modelId == modelId;

  @override
  int get hashCode => modelId.hashCode;

  @override
  String toString() => 'PinnedChoice($modelId)';
}

/// Where Ask sends a question.
///
/// [local] exists because it was previously inexpressible: a stored API key
/// meant the online tier won unconditionally, so a user who wanted to keep
/// the key for later had no way to ask this question on-device. Decision M5
/// calls that tier opt-in, and an opt-in you cannot opt back out of without
/// deleting your credentials is not one.
enum AgentBackend {
  /// This phone when it can run a model of its own. Online only when it cannot
  /// and a provider is fully set up.
  automatic,

  /// Never leaves the device, whatever is set up.
  local,

  /// Always the provider in [PreferenceKey.onlineProvider]. Not set up, it is a
  /// stated failure rather than a silent downgrade: a user who chose this wants
  /// to know it did not happen.
  online;

  static AgentBackend parse(String? raw) => switch (raw?.trim()) {
    'local' => AgentBackend.local,
    // The two after it are what it was called while it named the provider.
    'online' || 'anthropic' || 'server' => AgentBackend.online,
    _ => AgentBackend.automatic,
  };

  String get stored => name;
}

/// When the archive's older recordings are indexed for search by meaning.
///
/// A recording that just finished is indexed straight after its summary
/// whatever this says: it is one recording, and it is the one the next
/// question is most likely about. This governs the backfill — every recording
/// that predates the model being downloaded — which on a large archive is
/// minutes of CPU nobody asked for at that moment
/// (`docs/eng/11-semantic-search-plan.md` §0.9).
enum SearchBackfill {
  /// Whenever the app is open, pausing below 20% battery unless charging. The
  /// default: someone who has just downloaded the model is about to ask it
  /// something.
  anytime,

  /// Only while the phone is charging.
  charging;

  static SearchBackfill parse(String? raw) =>
      raw?.trim() == 'charging' ? SearchBackfill.charging : SearchBackfill.anytime;

  String get stored => name;
}

/// A snapshot of every preference row.
///
/// Immutable and cheap to rebuild — the store emits a whole new one per change
/// rather than a diff, because there are fewer than a dozen rows and a diff
/// would be more code than the thing it optimises.
class Preferences {
  const Preferences(this._raw);

  const Preferences.empty() : _raw = const {};

  final Map<String, String> _raw;

  ModelChoice choiceFor(String key) => ModelChoice.parse(_raw[key]);

  AgentBackend get agentBackend =>
      AgentBackend.parse(_raw[PreferenceKey.agentBackend]);

  /// Which provider Ask goes online with, whether or not it does.
  ///
  /// Settings from before there was a choice say it in the backend.
  OnlineProvider get onlineProvider =>
      OnlineProvider.parse(_raw[PreferenceKey.onlineProvider]) ??
      OnlineProvider.parse(_raw[PreferenceKey.agentBackend]) ??
      OnlineProvider.anthropic;

  /// The model chosen at [provider], or null when none was.
  String? modelFor(OnlineProvider provider) {
    final id = _nonEmpty(PreferenceKey.modelFor(provider));
    return id == automaticSentinel ? null : id;
  }

  /// What the model [id] is called, or null when its provider never said.
  String? onlineModelName(String id) =>
      _nonEmpty(PreferenceKey.onlineModelName(id));

  /// Null when none is set. Not checked here: `ServerAddress.parse` is the one
  /// place that says which addresses may be used.
  String? get serverAddress => _nonEmpty(PreferenceKey.serverAddress);

  SearchBackfill get searchBackfill =>
      SearchBackfill.parse(_raw[PreferenceKey.searchBackfill]);

  bool get retainAudio => _flag(PreferenceKey.retainAudio);

  bool get deferredTranscription =>
      _flag(PreferenceKey.deferredTranscription);

  /// Null is Automatic — the recogniser detects. The code is not checked
  /// against the list here: a code an update dropped is `languagePinFor`'s to
  /// report, the same way a pinned model that went away is the selection
  /// layer's.
  String? get spokenLanguage {
    final raw = _raw[PreferenceKey.spokenLanguage]?.trim();
    if (raw == null || raw.isEmpty || raw == automaticSentinel) return null;
    return raw;
  }

  bool get namesFromCalendar => _flag(PreferenceKey.namesFromCalendar);

  bool get llmCleanupAfterRecording =>
      _flag(PreferenceKey.llmCleanupAfterRecording);

  /// Null is Automatic, and so is a name this version does not know.
  SummaryShape? get summaryShape =>
      SummaryShape.values.asNameMap()[_raw[PreferenceKey.summaryShape]?.trim()];

  bool get onlineSummaries => _flag(PreferenceKey.onlineSummaries);

  bool get onboardingSeen => _flag(PreferenceKey.onboardingSeen);

  /// Null when no backup was ever made.
  DateTime? get lastBackupAt {
    final at = int.tryParse(_raw[PreferenceKey.lastBackupAt] ?? '');
    return at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
  }

  bool get appLock => _flag(PreferenceKey.appLock);

  String? _nonEmpty(String key) {
    final raw = _raw[key]?.trim();
    return raw == null || raw.isEmpty ? null : raw;
  }

  bool _flag(String key) => _raw[key] == 'true';

  /// For tests and diagnostics. Not a mutation path.
  Map<String, String> get raw => Map.unmodifiable(_raw);

  @override
  bool operator ==(Object other) =>
      other is Preferences &&
      other._raw.length == _raw.length &&
      other._raw.entries.every((e) => _raw[e.key] == e.value);

  @override
  int get hashCode => Object.hashAllUnordered(
    _raw.entries.map((e) => Object.hash(e.key, e.value)),
  );
}

/// The stored form of a boolean preference.
String storedFlag({required bool value}) => value ? 'true' : 'false';
