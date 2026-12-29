/// Dispatch, and the single place argument failures become readable text.
///
/// Also the source of truth for which tools exist: what the model is offered
/// and what can be run are one list.
library;

import 'tool.dart';

class ToolRegistry {
  ToolRegistry(Iterable<ArchiveTool> tools)
    : _tools = {for (final tool in tools) tool.spec.name: tool};

  final Map<String, ArchiveTool> _tools;

  /// What the model is told it can call.
  List<ToolSpec> get specs => [for (final tool in _tools.values) tool.spec];

  List<String> get names => _tools.keys.toList();

  bool contains(String name) => _tools.containsKey(name);

  /// A registry with only the named tools, for the reduced 6 GB tier
  /// (`docs/eng/03-ml-stack.md` §2.4).
  ///
  /// Silently dropping an unknown name would let a tier ship with fewer tools
  /// than intended and no signal, so it throws — this is called at wiring time
  /// with literals, never with model output.
  ToolRegistry restrictedTo(Set<String> allowed) {
    final unknown = allowed.difference(_tools.keys.toSet());
    if (unknown.isNotEmpty) {
      throw ArgumentError(
        'no such tool: ${unknown.join(', ')}. Registered: ${names.join(', ')}',
      );
    }
    return ToolRegistry([
      for (final entry in _tools.entries)
        if (allowed.contains(entry.key)) entry.value,
    ]);
  }

  /// Runs [name] with [arguments], never throwing.
  ///
  /// Three failure modes, all of them returned rather than raised:
  /// an unknown tool name, a bad argument, and a tool that threw anyway. The
  /// last is a bug in the tool, but the loop is the wrong place to discover it —
  /// an exception there ends the whole answer, where a message costs one
  /// iteration and might still be recovered from.
  Future<ToolOutcome> run(String name, Map<String, Object?> arguments) async {
    final tool = _tools[name];
    if (tool == null) {
      return ToolOutcome.error(
        'No tool named "$name". Available: ${names.join(', ')}.',
      );
    }

    try {
      return await tool.call(arguments);
    } on ToolArgumentError catch (error) {
      return ToolOutcome.error(error.message);
    } on Object catch (error) {
      return ToolOutcome.error(
        '$name failed: $error. Try a different argument, or a different tool.',
      );
    }
  }
}
