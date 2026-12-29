// DESIGN BRIEF: someone with an API key, or with a good model running on the
// computer in the next room, holding a phone that has never heard of either.
// LANGUAGE: instrument · live · candid → the screen says who is asked, what is
// still missing, and whether they answered, in their own words when they did not.

// Framework: Flutter
// Screen: Settings → Ask → Online model

/// **Job:** set up the one model that is not on this phone, for Ask and for
/// summaries: whose it is, the key for it, and which one.
/// **Hero:** the provider.
///
/// One provider is in use at a time, and what the others were set up with stays.
/// The address row is there only for the user's own server, whose sheet leads on
/// to the models, because a server without one answers nothing.
///
/// Which models there are is the provider's to say. Opening the screen asks it,
/// when there is a key or an address to ask with, and so do *Check* and a new key
/// or address. Nothing asks while the screen is closed.
///
/// STATES: nothing stored · an address that may not be used, with the reason ·
/// not checked · checking · reachable, with how many models · unreachable, with
/// the reason · set up and not in use. The model: not chosen · chosen · not in
/// the list · without tool calling · with newer ones in the list.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/bootstrap.dart';
import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/llm/listed_model.dart';
import '../../../core/llm/online_provider.dart';
import '../../../core/result.dart';
import '../../../shared/formatters.dart';
import '../../../shared/widgets/surfaces.dart';
import '../../agent/online_route.dart';
import '../online_controller.dart';
import 'online_summaries_row.dart';
import 'settings_parts.dart';

/// What the screen and the sheets say about the provider.
String onlineCheckWords(OnlineCheck? check) => switch (check) {
  null => 'Not checked yet',
  OnlineChecking() => 'Checking…',
  OnlineReachable(models: []) => 'Reachable, but it lists no models',
  OnlineReachable(:final models) =>
    'Reachable, ${formatCount(models.length, 'model', 'models')}',
  OnlineUnreachable(:final reason) => reason,
};

/// The way here from Settings, saying how far it is set up.
class OnlineModelRow extends ConsumerWidget {
  const OnlineModelRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(onlineSetupProvider);
    final model = setup.model;
    return SettingsNavRow(
      label: 'Online model',
      answer: switch (setup.address) {
        Ok() when setup.isComplete && model != null =>
          '${ref.watch(onlineModelNameProvider(model))}, ${setup.recipient}',
        null => 'Not set up',
        Err() => 'Not usable',
        Ok() => '${setup.recipient}, not set up',
      },
      builder: (_) => const OnlineModelScreen(),
    );
  }
}

class OnlineModelScreen extends ConsumerStatefulWidget {
  const OnlineModelScreen({super.key});

  @override
  ConsumerState<OnlineModelScreen> createState() => _OnlineModelScreenState();
}

class _OnlineModelScreenState extends ConsumerState<OnlineModelScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(ref.read(onlineControllerProvider.notifier).look());
  }

  @override
  Widget build(BuildContext context) {
    final provider = ref.watch(
      onlineSetupProvider.select((setup) => setup.provider),
    );
    return SettingsSubScreen(
      title: 'Online model',
      children: [
        const _WhatIsSent(),
        SettingsGroup(
          children: [
            const OnlineProviderRow(),
            if (provider == OnlineProvider.ownServer) const ServerAddressRow(),
            const OnlineKeyRow(),
            const OnlineChoiceRow(),
          ],
        ),
        const _Check(),
        SettingsGroup(
          children: [
            OnlineSummariesRow(
              besideSetup: true,
              onSetUp: () => unawaited(_setUpWhatIsMissing(context, ref)),
            ),
          ],
        ),
      ],
    );
  }
}

/// Leads to the first thing the model still lacks.
Future<void> _setUpWhatIsMissing(BuildContext context, WidgetRef ref) =>
    ref.read(onlineSetupProvider).canConnect
    ? _chooseModel(context, ref)
    : _askForMissingOr(context, ref, _askForKey);

/// What this does to the claim on the box, before anything is entered.
class _WhatIsSent extends ConsumerWidget {
  const _WhatIsSent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(onlineSetupProvider);
    final backend = ref.watch(
      preferencesProvider.select((p) => p.value?.agentBackend),
    );
    final isUsed = ref.watch(onlineRouteProvider)?.canConnect ?? false;
    final writes = ref.watch(wantsOnlineSummariesProvider);
    final writesHere = ref.watch(llmReadinessProvider) == LlmReadiness.ready;
    final willBeUsed =
        backend == AgentBackend.online ||
        (backend == AgentBackend.automatic &&
            ref.watch(phoneCannotAnswerProvider));
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.md,
        MinuteSpace.gutter,
        0,
      ),
      child: Text(
        [
          switch ((willBeUsed, writes)) {
            (true, _) when isUsed =>
              'Your questions, and the transcript excerpts that answer them, '
                  'are sent to ${setup.recipient}.',
            (true, _) =>
              'Once this is set up, your questions, and the transcript '
                  'excerpts that answer them, are sent to ${setup.recipient}.',
            (false, true) => 'Ask answers on this phone.',
            (false, false) =>
              'Not in use: Ask answers on this phone, and no text is sent. '
                  'Choose Online under Ask, in Settings, to use it.',
          },
          if (writes)
            setup.isComplete
                ? transcriptsAreSentTo(setup.recipientAndHost)
                : transcriptsAreSentTo(setup.recipient, once: true),
          if (willBeUsed || writes) 'Audio never is.',
          if (writes) ...setup.caveats,
          if (!writes && writesHere) 'Summaries are written on this phone.',
        ].join(' '),
        style: MinuteType.secondary.copyWith(
          color: MinuteTheme.colorsOf(context).mute,
        ),
      ),
    );
  }
}

/// Whose model it is.
class OnlineProviderRow extends ConsumerWidget {
  const OnlineProviderRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(onlineSetupProvider).provider;
    final controller = ref.watch(onlineControllerProvider.notifier);
    return ModeRow(
      label: 'Provider',
      answer: chosen.label,
      onTap: () => unawaited(() async {
        final messenger = ScaffoldMessenger.of(context);
        final picked = await showSettingsSheet<OnlineProvider>(
          context,
          title: 'Provider',
          builder: (context) => ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
            children: [
              for (final provider in OnlineProvider.values)
                _ProviderChoice(provider, selected: provider == chosen),
            ],
          ),
        );
        if (picked == null || picked == chosen) return;
        await showFailure(messenger, controller.chooseProvider(picked));
      }()),
    );
  }
}

class _ProviderChoice extends ConsumerWidget {
  const _ProviderChoice(this.provider, {required this.selected});

  final OnlineProvider provider;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(onlineSetupOfProvider(provider));
    return SheetChoice(
      title: provider.label,
      detail: provider.about,
      // What it would not have to be told again.
      extra: switch (provider) {
        OnlineProvider.ownServer => setup.endpoint?.address.host,
        _ => setup.hasKey ? 'API key stored' : null,
      },
      selected: selected,
      onTap: () => Navigator.of(context).pop(provider),
    );
  }
}

/// Where the user's own server is.
class ServerAddressRow extends ConsumerWidget {
  const ServerAddressRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final address = ref.watch(onlineSetupProvider).address;
    return ModeRow(
      label: 'Server',
      answer: switch (address) {
        null => 'Not set',
        Ok(:final value) => value.host,
        // A backup from another version, or one that was edited.
        Err() => 'Not usable',
      },
      note: address?.failureOrNull?.message,
      onTap: () => unawaited(_askForServer(context, ref)),
    );
  }
}

/// The key for it, which only the user's own server may do without.
class OnlineKeyRow extends ConsumerWidget {
  const OnlineKeyRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(onlineSetupProvider);
    return ModeRow(
      label: 'API key',
      answer: setup.hasKey ? 'Stored' : 'Not stored',
      note: switch (setup) {
        OnlineRoute(hasKey: true) => null,
        OnlineRoute(provider: OnlineProvider.ownServer) =>
          'Only if the server asks for one',
        _ => 'Add the one ${setup.provider.label} gave you',
      },
      onTap: () => unawaited(_askForMissingOr(context, ref, _askForKey)),
    );
  }
}

/// Which of its models answers.
class OnlineChoiceRow extends ConsumerWidget {
  const OnlineChoiceRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(onlineSetupProvider);
    final model = setup.model;
    final check = ref.watch(onlineControllerProvider);
    return ModeRow(
      label: 'Model',
      answer: model == null
          ? 'Not chosen'
          : ref.watch(onlineModelNameProvider(model)),
      note: switch (check) {
        // Before it can connect that is what is missing, and a row above says so.
        _ when model == null =>
          setup.canConnect ? 'Choose one, or answers will fail' : null,
        OnlineReachable(:final models) when models.isNotEmpty => _noteAbout(
          model,
          models,
          setup,
        ),
        _ => null,
      },
      onTap: () => unawaited(
        setup.canConnect
            ? _chooseModel(context, ref)
            : _askForMissingOr(context, ref, _askForKey),
      ),
    );
  }

  /// What the list says about the [chosen] model that its user would want to
  /// know, the gravest alone.
  static String? _noteAbout(
    String chosen,
    List<ListedModel> models,
    OnlineRoute setup,
  ) => switch (models.withId(chosen)) {
    null =>
      '${setup.recipient} does not list this model. Choose another, or answers '
          'may fail.',
    ListedModel(callsTools: false) => _noTools,
    // It lists every maker's, and those of the others are no newer version.
    ListedModel(:final maker) when setup.provider == OnlineProvider.openRouter =>
      maker == null
          ? null
          : _newer(models.newerThan(chosen, maker: maker), ' from $maker'),
    _ => _newer(models.newerThan(chosen)),
  };

  static String? _newer(int count, [String whose = '']) => count == 0
      ? null
      : '${formatCount(count, 'newer model', 'newer models')}$whose';
}

/// Said of a model whose provider says so. Summaries need no tools.
const String _noTools = 'No tool calling: cannot be used for Ask';

/// Whether the provider answers, and what to do next: find out, or choose a model
/// once it did.
class _Check extends ConsumerWidget {
  const _Check();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Nothing to ask yet, and the rows say what is missing.
    final setup = ref.watch(onlineSetupProvider);
    if (!setup.canConnect) return const SizedBox.shrink();
    final colors = MinuteTheme.colorsOf(context);
    final check = ref.watch(onlineControllerProvider);
    void ask() =>
        unawaited(ref.read(onlineControllerProvider.notifier).check());
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        MinuteSpace.xl,
        MinuteSpace.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              onlineCheckWords(check),
              style: MinuteType.secondary.copyWith(
                color: switch (check) {
                  OnlineUnreachable() => colors.alert,
                  null => colors.mute,
                  _ => colors.text,
                },
              ),
            ),
          ),
          ...switch (check) {
            OnlineReachable() when setup.model != null => [
              QuietAction(label: 'Check again', onTap: ask),
            ],
            OnlineReachable() => [
              const SizedBox(height: MinuteSpace.md),
              ActionButton(
                label: 'Choose a model',
                onTap: () => unawaited(_chooseModel(context, ref)),
              ),
            ],
            OnlineChecking() => const [
              SizedBox(height: MinuteSpace.md),
              ActionButton(label: 'Checking', onTap: null),
            ],
            OnlineUnreachable() || null => [
              const SizedBox(height: MinuteSpace.md),
              ActionButton(label: 'Check', onTap: ask),
            ],
          },
        ],
      ),
    );
  }
}

/// Asks for the address first, when the user's own server has none that can be
/// used: a key belongs to an address, and so do models.
Future<void> _askForMissingOr(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function(BuildContext context, WidgetRef ref) ask,
) => ref.read(onlineSetupProvider).endpoint == null
    ? _askForServer(context, ref)
    : ask(context, ref);

/// Asks where the server is, and then for a model when it was found.
Future<void> _askForServer(BuildContext context, WidgetRef ref) async {
  final chooseModel = await showSettingsSheet<bool>(
    context,
    title: 'Server',
    blurb:
        'LM Studio, Ollama or llama.cpp on your own computer, or any service '
        'that speaks the OpenAI API. http works on your own network only.',
    dismissible: false,
    builder: (context) => const _AddressSheet(),
  );
  if (chooseModel != true || !context.mounted) return;
  await _chooseModel(context, ref);
}

Future<void> _askForKey(BuildContext context, WidgetRef ref) async {
  final setup = ref.read(onlineSetupProvider);
  final host = setup.endpoint?.address.host;
  if (host == null) return;
  final controller = ref.read(onlineControllerProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  final key = await showSettingsSheet<String>(
    context,
    title: setup.provider == OnlineProvider.ownServer
        ? 'API key'
        : '${setup.provider.label} API key',
    blurb: [
      'Sent to $host and nowhere else. Stored in the device keychain, never in '
          'a backup.',
      // Removing it is a privacy decision, and stays beside what is sent.
      if (setup.hasKey)
        'It replaces the key that is stored. To remove that one, go to '
            'Privacy, in Settings.',
    ].join(' '),
    dismissible: false,
    builder: (context) => _KeySheet(hint: setup.provider.keyHint),
  );
  if (key == null) return;
  await showFailure(messenger, controller.setKey(key));
}

Future<void> _chooseModel(BuildContext context, WidgetRef ref) async {
  final controller = ref.read(onlineControllerProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  // Opening the list is asking for it, when it is not there or on its way.
  if (ref.read(onlineControllerProvider) case null || OnlineUnreachable()) {
    unawaited(controller.check());
  }
  final chosen = await showSettingsSheet<String>(
    context,
    title: 'Model',
    builder: (context) => const _ModelSheet(),
  );
  if (chosen == null) return;
  await showFailure(messenger, controller.chooseModel(chosen));
}

/// What to know before choosing one of [provider], if anything.
String? _modelAdvice(OnlineProvider provider) => switch (provider) {
  OnlineProvider.anthropic => null,
  OnlineProvider.openAi =>
    '$_toolsAdvice OpenAI lists models of every kind and does not say which '
        'can.',
  OnlineProvider.openRouter => _toolsAdvice,
  OnlineProvider.ownServer =>
    '$_toolsAdvice On your own computer, give it a context of 8,000 tokens '
        'or more.',
};

const String _toolsAdvice =
    'For Ask it has to support tool calling, which is how it looks things up in '
    'your recordings.';

/// The one field a key is typed into, whoever it is for.
class _KeySheet extends StatefulWidget {
  const _KeySheet({required this.hint});

  final String hint;

  @override
  State<_KeySheet> createState() => _KeySheetState();
}

class _KeySheetState extends State<_KeySheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final key = _text.text.trim();
    if (key.isNotEmpty) Navigator.of(context).pop(key);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        0,
        MinuteSpace.gutter,
        // The field and its buttons stay above the keyboard.
        MediaQuery.viewInsetsOf(context).bottom + MinuteSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: 'API key',
            child: TextField(
              controller: _text,
              autofocus: true,
              // Obscured: a key on screen is a key in a screenshot, a screen
              // share, and over a shoulder.
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              style: MinuteType.body.copyWith(color: colors.text),
              decoration: InputDecoration(hintText: widget.hint),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
            ),
          ),
          const SizedBox(height: MinuteSpace.md),
          Wrap(
            spacing: MinuteSpace.lg,
            runSpacing: MinuteSpace.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ActionButton(
                label: 'Save',
                onTap: _text.text.trim().isEmpty ? null : _save,
              ),
              // As wide as its word, or it would take a line for itself.
              IntrinsicWidth(
                child: QuietAction(
                  label: 'Cancel',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AddressSheet extends ConsumerStatefulWidget {
  const _AddressSheet();

  @override
  ConsumerState<_AddressSheet> createState() => _AddressSheetState();
}

class _AddressSheetState extends ConsumerState<_AddressSheet> {
  late final TextEditingController _text;

  /// Why what is in the field was not taken.
  String? _refusal;

  /// What was typed when it was last taken, or null before that. The check is
  /// about this and not about what is being typed over it.
  String? _saved;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(
      text: ref.read(preferencesProvider).value?.serverAddress ?? '',
    );
    _refusal = ref.read(onlineSetupProvider).address?.failureOrNull?.message;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final typed = _text.text;
    setState(() {
      _refusal = null;
      _saved = typed;
    });
    final failure = await ref
        .read(onlineControllerProvider.notifier)
        .setAddress(typed);
    if (failure == null || !mounted) return;
    setState(() {
      _refusal = failure.message;
      _saved = null;
    });
  }

  Future<void> _remove() async {
    final failure = await ref
        .read(onlineControllerProvider.notifier)
        .removeServer();
    if (!mounted) return;
    if (failure == null) {
      Navigator.of(context).pop(false);
    } else {
      setState(() => _refusal = failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final latest = ref.watch(onlineControllerProvider);
    final isUnusable = ref.watch(onlineSetupProvider).address is Err;
    final check = _saved == null || _saved != _text.text ? null : latest;
    final failed = _refusal != null || check is OnlineUnreachable;
    final words = _refusal ?? (check == null ? null : onlineCheckWords(check));
    final checking = check is OnlineChecking;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        MinuteSpace.gutter,
        0,
        MinuteSpace.gutter,
        // The field and its buttons stay above the keyboard.
        MediaQuery.viewInsetsOf(context).bottom + MinuteSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: 'Address',
            child: TextField(
              controller: _text,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              style: MinuteType.body.copyWith(color: colors.text),
              decoration: const InputDecoration(
                hintText: 'http://192.168.1.20:1234/v1',
              ),
              // What was said below is about what was there before.
              onChanged: (_) => setState(() => _refusal = null),
              onSubmitted: (_) => checking ? null : unawaited(_check()),
            ),
          ),
          if (words != null)
            Padding(
              padding: const EdgeInsets.only(top: MinuteSpace.sm),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  words,
                  style: MinuteType.secondary.copyWith(
                    color: failed ? colors.alert : colors.text,
                  ),
                ),
              ),
            ),
          const SizedBox(height: MinuteSpace.md),
          Wrap(
            spacing: MinuteSpace.lg,
            runSpacing: MinuteSpace.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (check is OnlineReachable)
                ActionButton(
                  label: 'Choose a model',
                  onTap: () => Navigator.of(context).pop(true),
                )
              else
                ActionButton(
                  label: checking ? 'Checking' : 'Check',
                  onTap: checking || _text.text.trim().isEmpty
                      ? null
                      : () => unawaited(_check()),
                ),
              // As wide as its word, or it would take a line for itself.
              IntrinsicWidth(
                child: QuietAction(
                  // Once it is stored there is nothing left to cancel.
                  label: _saved == null ? 'Cancel' : 'Close',
                  onTap: () => Navigator.of(context).pop(false),
                ),
              ),
              // One that can be used is removed on Privacy, with what it is sent.
              // This one is sent nothing, and may be all there is to do here.
              if (isUnusable)
                IntrinsicWidth(
                  child: QuietAction(
                    label: 'Remove server',
                    onTap: () => unawaited(_remove()),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The models the provider lists, and a field that searches them and also takes
/// an id that is not among them.
///
/// The one in use stays on top whatever is typed: OpenRouter lists hundreds, and
/// it would be anywhere among them.
class _ModelSheet extends ConsumerStatefulWidget {
  const _ModelSheet();

  @override
  ConsumerState<_ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends ConsumerState<_ModelSheet> {
  final _text = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Whether every word of [typed] is in the name of [model] or in its id.
  static bool _matches(ListedModel model, String typed) {
    final said = '${model.name ?? ''} ${model.id}'.toLowerCase();
    return typed.toLowerCase().split(RegExp(r'\s+')).every(said.contains);
  }

  void _search() {
    // What was found starts at the top, wherever the list was.
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {});
  }

  /// Takes what was typed for an id, unless it is a word that found something.
  void _submit(List<ListedModel> listed) {
    final typed = _text.text.trim();
    final isSearch =
        listed.withId(typed) == null &&
        listed.any((model) => _matches(model, typed));
    if (typed.isNotEmpty && !isSearch) Navigator.of(context).pop(typed);
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final check = ref.watch(onlineControllerProvider);
    final setup = ref.watch(onlineSetupProvider);

    final listed = check is OnlineReachable
        ? check.models
        : const <ListedModel>[];
    final typed = _text.text.trim();
    final found = [
      for (final model in listed)
        if (_matches(model, typed)) model,
    ];
    final others = [
      for (final model in found)
        if (model.id != setup.model) model,
    ];
    final byHand = typed.isNotEmpty && listed.withId(typed) == null;
    // With a list to choose from there is nothing to say about the provider.
    final words = listed.isEmpty ? onlineCheckWords(check) : null;

    // Scrolled with the list, and the advice gone once a search starts: over the
    // keyboard, at large text, there is room for the field and little else.
    final above = [
      if (_modelAdvice(setup.provider) case final advice? when typed.isEmpty)
        _SheetNote(advice, color: colors.mute),
      if (words != null)
        Semantics(
          liveRegion: true,
          child: _SheetNote(
            words,
            color: check is OnlineUnreachable ? colors.alert : colors.mute,
          ),
        ),
      if (setup.model case final chosen?) ...[
        const SheetLabel('CHOSEN'),
        _ModelChoice(
          listed.withId(chosen) ??
              ListedModel(
                id: chosen,
                name: ref.watch(onlineModelNameProvider(chosen)),
              ),
          selected: true,
          isGone: listed.isNotEmpty && listed.withId(chosen) == null,
        ),
      ],
      if (others.isNotEmpty)
        if (others.first.releasedAt != null)
          const SheetLabel('NEWEST FIRST')
        else if (setup.model != null)
          const SheetLabel('OTHERS'),
    ];
    final below = [
      if (listed.isNotEmpty && found.isEmpty)
        Semantics(
          liveRegion: true,
          child: _SheetNote(
            'No model in the list matches “$typed”.',
            color: colors.mute,
          ),
        ),
      if (byHand)
        SheetChoice(
          title: 'Use “$typed”',
          detail: listed.isEmpty
              ? null
              : '${setup.recipient} does not list a model with this id',
          selected: false,
          onTap: () => Navigator.of(context).pop(typed),
        ),
    ];

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: MinuteSpace.gutter),
            child: Semantics(
              label: 'Model',
              child: TextField(
                controller: _text,
                autocorrect: false,
                enableSuggestions: false,
                style: MinuteType.body.copyWith(color: colors.text),
                decoration: InputDecoration(
                  hintText: listed.isEmpty
                      ? "Type the model's id"
                      : 'Search, or type an id',
                ),
                onChanged: (_) => _search(),
                onSubmitted: (_) => _submit(listed),
              ),
            ),
          ),
          const SizedBox(height: MinuteSpace.sm),
          Flexible(
            child: ListView.builder(
              controller: _scroll,
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: MinuteSpace.lg),
              itemCount: above.length + others.length + below.length,
              itemBuilder: (context, index) {
                if (index < above.length) return above[index];
                final at = index - above.length;
                return at < others.length
                    ? _ModelChoice(others[at])
                    : below[at - others.length];
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// A sentence among the models.
class _SheetNote extends StatelessWidget {
  const _SheetNote(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: MinuteSpace.gutter,
      vertical: MinuteSpace.sm,
    ),
    child: Text(text, style: MinuteType.secondary.copyWith(color: color)),
  );
}

/// One model: its name over its id, or its id alone, and when it came out.
class _ModelChoice extends StatelessWidget {
  const _ModelChoice(this.model, {this.selected = false, this.isGone = false});

  final ListedModel model;
  final bool selected;

  /// Chosen, and not in the list that came.
  final bool isGone;

  @override
  Widget build(BuildContext context) {
    final name = model.name;
    final released = switch (model.releasedAt) {
      final date? => formatShortDay(date),
      null => null,
    };
    // Beside a name at large text there is no room for a date.
    final stacked = stackedRows(context);
    final under = [
      if (name != null && name != model.id) model.id,
      if (stacked) ?released,
    ];
    return SheetChoice(
      title: name ?? model.id,
      detail: under.isEmpty ? null : under.join('\n'),
      trailing: stacked ? null : released,
      extra: switch (model) {
        _ when isGone => 'Not in the list',
        ListedModel(callsTools: false) => _noTools,
        _ => null,
      },
      selected: selected,
      onTap: () => Navigator.of(context).pop(model.id),
    );
  }
}
