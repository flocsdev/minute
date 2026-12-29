/// Whether the online model writes summaries, and the object that does.
///
/// The model is the one set up for Ask. Whether Ask uses it has no say here, and
/// turning Ask online turns nothing on here (decision M37).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/llm/online_provider.dart';
import '../../core/llm/online_writer.dart';
import '../../core/result.dart';
import '../agent/online_route.dart';

/// Whether it was asked for, set up or not.
final wantsOnlineSummariesProvider = Provider<bool>(
  (ref) => ref.watch(
    preferencesProvider.select((p) => p.value?.onlineSummaries ?? false),
  ),
);

/// Who is sent every finished transcript, or null while nobody is.
///
/// The one place that says so: what the services do, what Settings shows and
/// what Privacy admits to all come from here.
final onlineSummaryRouteProvider = Provider<OnlineRoute?>((ref) {
  if (!ref.watch(wantsOnlineSummariesProvider)) return null;
  final setup = ref.watch(onlineSetupProvider);
  return setup.isComplete ? setup : null;
});

/// What the online model refused a summary with, when that is for the user to put
/// right and this phone wrote the summary instead. Nothing else would tell them:
/// there is a summary, as ever.
///
/// Kept until an online summary succeeds or the setup changes, and like
/// `summariesStoppedProvider` only in memory.
class OnlineSummaryTrouble extends Notifier<AppFailure?> {
  @override
  AppFailure? build() {
    ref
      ..watch(onlineSetupProvider)
      ..watch(wantsOnlineSummariesProvider);
    return null;
  }

  /// See `SummaryService.onOnlineOutcome`.
  void heard(AppFailure? refusal) => state = refusal;
}

final onlineSummaryTroubleProvider =
    NotifierProvider<OnlineSummaryTrouble, AppFailure?>(
      OnlineSummaryTrouble.new,
    );

/// What a provider gets of a recording beside its transcript, once the Index has
/// been read as well. Speakers only as far as the user named them.
///
/// Everything that says what is sent says it with this or with
/// [transcriptsAreSentTo]. What `IndexService` sends and this have to change
/// together.
const String sentWithTranscript =
    'its name and date, its summary, your note and the names you gave its '
    'speakers';

/// All that *Online summaries* sends, in a sentence. [once] while something is
/// still missing before it can.
String transcriptsAreSentTo(String recipient, {bool once = false}) =>
    '${once ? 'Once this is set up, the' : 'The'} whole transcript of every '
    'recording is sent to $recipient, with $sentWithTranscript.';

/// Whether a summary can be written now, here or online.
///
/// [llmReadinessProvider] is about this phone alone, and stays the question to
/// ask before cleanup or the prose of an index entry, which never go online.
final summaryReadinessProvider = Provider<LlmReadiness>((ref) {
  final phone = ref.watch(llmReadinessProvider);
  if (phone == LlmReadiness.ready || !ref.watch(wantsOnlineSummariesProvider)) {
    return phone;
  }
  return switch (ref.watch(settledOnlineSetupProvider)) {
    AsyncValue(value: final setup?) =>
      setup.isComplete ? LlmReadiness.ready : phone,
    AsyncError() => phone,
    _ => LlmReadiness.checking,
  };
});

/// How much of a transcript a provider is sent at once, as a context window.
///
/// The providers in the list run models that read 128,000 tokens and more, bar a
/// few on OpenRouter. Half of that keeps three and a half hours of speech in one
/// request, and leaves room for a language that spends a token on every
/// character. A model that reads less refuses, and the text goes in smaller
/// parts.
///
/// A server the user runs may not refuse: Ollama drops the start of what does
/// not fit and answers from the rest. So it is given what the phone's own model
/// is given, which is half of the 8,000 tokens the model sheet asks for
/// (`online_model_screen.dart`), and leaves the other half to a model that
/// thinks.
int onlineContextTokens(OnlineProvider provider) => switch (provider) {
  OnlineProvider.anthropic ||
  OnlineProvider.openAi ||
  OnlineProvider.openRouter => 64000,
  OnlineProvider.ownServer => 4096,
};

/// Gives what writes online, or null when nothing may be sent.
///
/// `asked` is for one recording somebody chose to send, whatever the setting.
typedef FindOnlineWriter =
    Future<OnlineWriter?> Function({required bool asked});

/// Asked again for every request rather than watched: a service rebuilt because
/// the setting changed would drop the summary it is writing, and one that did
/// not look again would go on sending after it was turned off.
final findOnlineWriterProvider = Provider<FindOnlineWriter>(
  (ref) => ({required asked}) async {
    // From the store, which knows of a change before anything that watches it.
    if (!asked &&
        !(await ref.read(preferencesStoreProvider).read()).onlineSummaries) {
      return null;
    }
    final setup = await ref.read(settledOnlineSetupProvider.future);
    if (!setup.isComplete) return null;
    return OnlineWriter(
      model: ref.read(onlineModelProvider),
      recipient: setup.recipient,
      contextTokens: onlineContextTokens(setup.provider),
    );
  },
);
