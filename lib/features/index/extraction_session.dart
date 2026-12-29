/// The model session entity extraction reads recordings with.
///
/// It asks for JSON the engine is held to, because a small model drifts out of
/// any format it is only told about. Whether the engine can hold a reply to a
/// schema depends on the model, the backend and the phone, so a refusal is an
/// ordinary answer: the session goes on in plain lines, and
/// `parseEntities` reads both.
library;

import '../../core/llm/local/held_session.dart';
import '../../core/llm/local/local_llm_runtime.dart';
import '../../core/logging.dart';
import 'extraction_prompt.dart';

class ExtractionSession {
  late final HeldSession _session = HeldSession(
    (host) => host.createSession(
      system: _constrained ? entityJsonInstructions : entityLineInstructions,
      jsonSchema: _constrained ? entitySchema : null,
    ),
  );
  bool _constrained = true;

  /// Whether there is anything to [dispose].
  bool get isOpen => _session.isOpen;

  /// The raw reply for one chunk, in whichever of the two formats is in use.
  /// [host] is the model as this pass found it.
  Future<String> complete(
    LlmEngineHost host,
    String chunk, {
    int maxTokens = 384,
  }) async {
    if (_constrained) {
      try {
        return await _reply(host, chunk, maxTokens);
      } on LlmSchemaException catch (error) {
        logWarning('index', 'extracting without a schema', error);
        _constrained = false;
        await dispose();
      }
    }
    return _reply(host, chunk, maxTokens);
  }

  Future<String> _reply(LlmEngineHost host, String chunk, int maxTokens) async {
    final session = await _session.on(host);
    return session.complete(chunk, maxTokens: maxTokens).join();
  }

  Future<void> dispose() => _session.dispose();
}
