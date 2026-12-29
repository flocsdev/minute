// DESIGN BRIEF: someone who recorded a conversation and now needs one fact back
// out of it, standing up, one-handed — or who is coming back to a question they
// asked before, to read it again or ask the next thing. The job of this screen
// is the answer; the history exists so an answer is never lost.
// LANGUAGE: instrument · live · candid → what the machine is doing is said in
// words, not hidden behind a spinner; everything it wrote is tagged; and the one
// bright control is the one that sends the question.
// Screen: Ask
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../shared/motion.dart';
import 'ask_composer.dart';
import 'ask_controller.dart';
import 'ask_header.dart';
import 'ask_history.dart';
import 'ask_thread_view.dart';

/// Ask: the history when no thread is open, the thread when one is.
///
/// ## Why the thread is not a pushed route
///
/// The archive's detail screen is a route, and it covers the tabs and the
/// transport bar. A thread must not: an answer can take a minute on a phone,
/// recording always wins, and while it is being written Record has to stay one
/// tab away and a recording under way has to stay visible. So the thread lives inside the tab — the `IndexedStack` in `AppShell` keeps
/// it alive across a look at the archive — and the system back gesture is
/// caught here to close it, but only while this tab is the one on screen.
class AskScreen extends ConsumerStatefulWidget {
  const AskScreen({super.key});

  @override
  ConsumerState<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends ConsumerState<AskScreen> {
  final _composer = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _composer.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final question = _composer.text.trim();
    final controller = ref.read(askControllerProvider.notifier);
    // The keyboard can send while the button in the field is Stop.
    if (question.isEmpty || controller.isGenerating) return;
    _focus.unfocus();
    // The box clears once the question is on screen above it: it is a
    // composer, and a follow-up starts from nothing.
    _composer.clear();
    unawaited(controller.ask(question));
  }

  void _newQuestion() {
    unawaited(ref.read(askControllerProvider.notifier).close());
    _composer.clear();
    _focus.requestFocus();
  }

  /// Into the field and not on its way: it is an example, to be changed or
  /// sent.
  void _tryAsking(String example) {
    _composer.value = TextEditingValue(
      text: example,
      selection: TextSelection.collapsed(offset: example.length),
    );
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final colors = MinuteTheme.colorsOf(context);
    final state = ref.watch(askControllerProvider);
    final inThread = state is AskInThread;

    ref.listen(askControllerProvider, (previous, next) {
      // Nothing here can answer it yet. The question goes back into the field
      // rather than being lost on the way to a download.
      if ((previous, next) case (
        AskWorking(:final question),
        AskUnavailable(),
      ) when _composer.text.isEmpty) {
        _composer.text = question;
      }
    });

    return PopScope(
      // Hidden tabs stay mounted. Without the visibility check an open thread
      // here would swallow the back gesture on the archive tab as well.
      canPop: !(inThread && Visibility.of(context)),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(ref.read(askControllerProvider.notifier).close());
      },
      child: Scaffold(
        backgroundColor: colors.void_,
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AskHeader(state: state, onNewQuestion: _newQuestion),
              Expanded(
                // Orient: the thread arrives from the side it would come from
                // if it were a route, and the history fades back in under it.
                child: AnimatedSwitcher(
                  duration: enterDuration(context, MinuteMotion.screen),
                  reverseDuration: MinuteMotion.exit,
                  switchInCurve: MinuteMotion.enterCurve,
                  switchOutCurve: MinuteMotion.exitCurve,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween(
                        begin: slideOffset(
                          context,
                          child.key == const ValueKey('thread')
                              ? const Offset(0.06, 0)
                              : Offset.zero,
                        ),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: switch (state) {
                    AskInThread() => AskThreadView(
                      key: const ValueKey('thread'),
                      state: state,
                    ),
                    AskIdle() || AskUnavailable() => AskLobby(
                      key: const ValueKey('lobby'),
                      unavailable: state is AskUnavailable,
                      onExample: _tryAsking,
                    ),
                  },
                ),
              ),
              AskComposer(
                controller: _composer,
                focusNode: _focus,
                writing: ref.read(askControllerProvider.notifier).isGenerating,
                hint: inThread ? 'Ask a follow-up' : 'Ask about your recordings',
                onSend: _submit,
                onStop: () => ref.read(askControllerProvider.notifier).stop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
