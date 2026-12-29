/// Setting up the online model Ask can use, and what came of checking it.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/bootstrap.dart';
import '../../core/llm/listed_model.dart';
import '../../core/llm/online_provider.dart';
import '../../core/llm/openai_compatible/server_address.dart';
import '../../core/logging.dart';
import '../../core/result.dart';
import '../../core/settings/preferences_store.dart';
import '../agent/online_route.dart';

/// What is known about the provider that is chosen.
sealed class OnlineCheck {
  const OnlineCheck();
}

final class OnlineChecking extends OnlineCheck {
  const OnlineChecking();
}

/// It answered, and took the key. [models] are those to choose from, the newest
/// first, and may be none.
final class OnlineReachable extends OnlineCheck {
  const OnlineReachable(this.models);
  final List<ListedModel> models;
}

final class OnlineUnreachable extends OnlineCheck {
  const OnlineUnreachable(this.reason);

  /// A sentence for the user.
  final String reason;
}

/// What turned *Online summaries* off when nobody asked for that. Whoever turned
/// it on agreed to one recipient, and another one needs a new yes.
enum SummariesStopped {
  provider('provider'),
  server('server address');

  const SummariesStopped(this.what);

  /// As it is called in a sentence.
  final String what;
}

/// Set as it happens, for the row to say, and gone with the screens that show
/// it: later the row is simply off.
class SummariesStoppedNotifier extends Notifier<SummariesStopped?> {
  @override
  SummariesStopped? build() => null;

  void by(SummariesStopped? cause) => state = cause;
}

final summariesStoppedProvider =
    NotifierProvider.autoDispose<SummariesStoppedNotifier, SummariesStopped?>(
      SummariesStoppedNotifier.new,
    );

/// Lives as long as the rows that show it: a provider that answered yesterday
/// says nothing about today. It is asked when the Online model screen is opened
/// ([look]) and when somebody asks for it, and never by itself.
class OnlineController extends Notifier<OnlineCheck?> {
  /// Bumped by every check and every change, so an answer about something that
  /// is no longer in use is dropped.
  int _generation = 0;

  @override
  OnlineCheck? build() => null;

  OnlineRoute get _setup => ref.read(onlineSetupProvider);

  /// Everything that writes gives back why it could not, or null when it did.
  ///
  /// What the last provider was set up with stays, for going back to it. Ask
  /// goes on with the new one, and *Online summaries* goes off
  /// ([SummariesStopped]).
  Future<AppFailure?> chooseProvider(OnlineProvider provider) =>
      _write(() async {
        _forgetCheck();
        final store = ref.read(preferencesStoreProvider);
        if (provider != _setup.provider) {
          await _stopSummaries(store, SummariesStopped.provider);
        }
        await store.put(PreferenceKey.onlineProvider, provider.stored);
      });

  /// Stores the address of the user's own server and looks for it there.
  Future<AppFailure?> setAddress(String typed) async {
    // Not a switch that returns from one case and assigns a late local in the
    // other: Dart 3.14's AOT compiler crashes on that here (linearscan.cc), in
    // profile and release builds only.
    final parsed = ServerAddress.parse(typed);
    final address = parsed.valueOrNull;
    if (address == null) return parsed.failureOrNull;
    final failure = await _write(() async {
      final before = _ownServer.endpoint;
      final store = ref.read(preferencesStoreProvider);
      // The path too: behind one name there can be several services.
      if (_setup.provider == OnlineProvider.ownServer &&
          '${before?.address}' != '$address') {
        await _stopSummaries(store, SummariesStopped.server);
      }
      if (before?.address.origin != address.origin) {
        // Another server: its models are others, and the key was not issued by
        // it. The key would not be sent there (`apiKeyStoreProvider`), but
        // nothing would show that it is still stored either. Unless it is the
        // key of a provider in the list, reached this way before that was one.
        if (before != null && !OnlineProvider.isListed(before.address)) {
          await _forgetKey(before);
        }
        await store.remove(PreferenceKey.serverModel);
      }
      await store.put(PreferenceKey.serverAddress, '$address');
    });
    if (failure == null) {
      await _check((provider: OnlineProvider.ownServer, address: address));
    }
    return failure;
  }

  /// Asks for the list that the Online model screen is about, as it opens. With
  /// a key or an address missing there is nobody to ask.
  Future<void> look() async {
    // The key may not have been read yet, and then there seems to be none.
    // Listened to while waiting: it starts over with what it is made of, and
    // for nobody it would not.
    final settling = ref.listen(settledOnlineSetupProvider, (_, _) {});
    try {
      await ref.read(settledOnlineSetupProvider.future);
    } on Object catch (error, stack) {
      if (!ref.mounted) return;
      logError('settings', 'could not read the online model', error, stack);
      return;
    } finally {
      settling.close();
    }
    if (ref.mounted && state is! OnlineChecking) await check();
  }

  Future<void> check() async {
    final setup = _setup;
    if (!setup.canConnect) return;
    if (setup.endpoint case final endpoint?) await _check(endpoint);
  }

  Future<void> _check(OnlineEndpoint endpoint) async {
    if (!ref.mounted) return;
    final generation = ++_generation;
    state = const OnlineChecking();
    final listed = await ref.read(onlineClientProvider(endpoint)).models();
    if (!ref.mounted || generation != _generation) return;
    switch (listed) {
      case Ok(value: final models):
        state = OnlineReachable(models);
        // Chosen by its id alone, or called something else since.
        final chosen = ref.read(onlineSetupOfProvider(endpoint.provider)).model;
        if (models.withId(chosen) case final model?) {
          await _write(() => _rememberName(model));
        }
      case Err(:final failure):
        state = OnlineUnreachable(failure.message);
    }
  }

  /// For every place that names the model without asking its provider.
  Future<void> _rememberName(ListedModel model) async {
    final name = model.name;
    if (name == null || name == ref.read(onlineModelNameProvider(model.id))) {
      return;
    }
    await ref
        .read(preferencesStoreProvider)
        .put(PreferenceKey.onlineModelName(model.id), name);
  }

  /// Stores [key] for the provider that is chosen, and checks it.
  Future<AppFailure?> setKey(String key) async {
    final endpoint = _setup.endpoint;
    if (endpoint == null) return null;
    final failure = await _write(() async {
      await ref.read(apiKeyStoreProvider(endpoint)).write(key);
      _keysChanged();
    });
    if (failure == null) await _check(endpoint);
    return failure;
  }

  /// Has the online model write summaries, or no longer. Never turned on by
  /// anything but this, and not before there is a model to do it.
  Future<AppFailure?> writeSummaries({required bool online}) async {
    if (online) {
      if (_setup.ready.failureOrNull case final failure?) return failure;
    }
    return _write(() async {
      await _putSummaries(ref.read(preferencesStoreProvider), online: online);
      if (ref.mounted) ref.read(summariesStoppedProvider.notifier).by(null);
    });
  }

  static Future<void> _putSummaries(
    PreferencesStore store, {
    required bool online,
  }) => store.put(PreferenceKey.onlineSummaries, storedFlag(value: online));

  /// Before the change that is the [cause], so that nothing is sent to the new
  /// recipient in between. Nothing to do or to say when it was off.
  Future<void> _stopSummaries(
    PreferencesStore store,
    SummariesStopped cause,
  ) async {
    // From the store: what watches it may not have read it yet.
    if (!(await store.read()).onlineSummaries) return;
    await _putSummaries(store, online: false);
    if (ref.mounted) ref.read(summariesStoppedProvider.notifier).by(cause);
  }

  /// Forgets the key for [provider]. If it was in use and needs one, questions
  /// are answered and summaries are written on this phone after that. A server
  /// that may work without a key goes on answering, or says that it wants one.
  Future<AppFailure?> removeKey(OnlineProvider provider) => _write(() async {
    if (provider.needsKey) await _stopUsing(provider);
    if (ref.read(onlineSetupOfProvider(provider)).endpoint
        case final endpoint?) {
      await _forgetKey(endpoint);
    }
    _forgetCheck();
  });

  Future<AppFailure?> chooseModel(String typed) => _write(() async {
    final id = typed.trim();
    final store = ref.read(preferencesStoreProvider);
    final key = PreferenceKey.modelFor(_setup.provider);
    // The name first, so that the row never shows the id and then the name.
    if (state case OnlineReachable(:final models)) {
      if (models.withId(id) case final model?) await _rememberName(model);
    }
    await store.put(key, id);
  });

  /// Forgets the user's own server, its key and its model. If it was in use,
  /// questions are answered and summaries are written on this phone after that.
  Future<AppFailure?> removeServer() => _write(() async {
    final store = ref.read(preferencesStoreProvider);
    final endpoint = _ownServer.endpoint;
    await _stopUsing(OnlineProvider.ownServer);
    if (endpoint != null) await _forgetKey(endpoint);
    await store.remove(PreferenceKey.serverModel);
    await store.remove(PreferenceKey.serverAddress);
    _forgetCheck();
  });

  OnlineRoute get _ownServer =>
      ref.read(onlineSetupOfProvider(OnlineProvider.ownServer));

  /// Ask goes to the phone, and not to Automatic, which would come back to it by
  /// itself. Summaries go there too: left on, a key stored for Ask one day would
  /// start sending every transcript again.
  Future<void> _stopUsing(OnlineProvider provider) async {
    if (_setup.provider != provider) return;
    final store = ref.read(preferencesStoreProvider);
    if (ref.read(wantsOnlineSummariesProvider)) {
      await _putSummaries(store, online: false);
    }
    if (ref.read(onlineRouteProvider) == null) return;
    await store.putAgentBackend(AgentBackend.local);
  }

  Future<AppFailure?> _write(Future<void> Function() change) async {
    try {
      await change();
      return null;
    } on Object catch (error, stack) {
      logError('settings', 'could not change the online model', error, stack);
      return const AppFailure(
        FailureKind.io,
        "That couldn't be saved on this phone. Try again.",
      );
    }
  }

  Future<void> _forgetKey(OnlineEndpoint endpoint) async {
    await ref.read(apiKeyStoreProvider(endpoint)).clear();
    _keysChanged();
  }

  /// All of them: a server the user entered can be one of the others.
  void _keysChanged() {
    if (ref.mounted) ref.invalidate(hasApiKeyProvider);
  }

  void _forgetCheck() {
    _generation++;
    if (ref.mounted) state = null;
  }
}

final onlineControllerProvider =
    NotifierProvider.autoDispose<OnlineController, OnlineCheck?>(
      OnlineController.new,
    );
