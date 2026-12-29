/// A model session kept open from one pass of a job to the next.
///
/// Opening one costs reading its instructions, so a job that asks the same
/// thing of twenty excerpts opens it once. But the LLM is given up between
/// passes, and whatever ran meanwhile may have had the model unloaded or
/// swapped, and a session does not outlive its model. So each pass says which
/// model it has, and a session that belongs to another is opened again.
library;

import 'local_llm_runtime.dart';

class HeldSession {
  HeldSession(this._open);

  final Future<LlmSessionHandle> Function(LlmEngineHost host) _open;

  LlmEngineHost? _host;
  LlmSessionHandle? _session;

  /// Whether there is anything to [dispose].
  bool get isOpen => _session != null;

  Future<LlmSessionHandle> on(LlmEngineHost host) async {
    final open = _session;
    if (open != null && identical(host, _host)) return open;
    await dispose();
    final session = await _open(host);
    _host = host;
    _session = session;
    return session;
  }

  Future<void> dispose() async {
    final session = _session;
    _session = null;
    _host = null;
    await session?.dispose();
  }
}
