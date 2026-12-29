/// What an archive tool is, and how it fails.
///
/// The failure half is the important half. A 1.7B model will pass a number where
/// a string belongs, omit a required argument, and invent tool names — and every
/// one of those costs an iteration out of a budget of six. So a tool **never
/// throws**: it returns text the model can read and act on.
///
/// `docs/eng/06-ported-logic.md` §2 says the same thing from the loop's side:
/// *"runTool never throws; errors become (message, true)"*.
library;

import '../../../core/llm/llm_provider.dart';

export '../../../core/llm/llm_provider.dart' show ToolSpec;

/// The result of running a tool.
class ToolOutcome {
  const ToolOutcome(this.output, {this.isError = false});

  /// An error whose message tells the model what to do next.
  const ToolOutcome.error(this.output) : isError = true;

  final String output;
  final bool isError;

  @override
  String toString() => isError ? 'ToolOutcome.error($output)' : 'ToolOutcome($output)';
}

/// One tool the agent can call.
abstract interface class ArchiveTool {
  /// The name, description and JSON Schema the model is shown.
  ToolSpec get spec;

  /// Runs the tool. Must not throw — see the library comment.
  Future<ToolOutcome> call(Map<String, Object?> arguments);
}

/// Raised by the argument readers below and caught by the registry.
///
/// Never escapes the tool layer: `ToolRegistry.run` turns it into a
/// [ToolOutcome.error] carrying [message] verbatim.
class ToolArgumentError implements Exception {
  const ToolArgumentError(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Reads a required string argument.
///
/// Rejects an empty or whitespace-only value: a model that emits
/// `{"query": ""}` has failed to form a query, and running it would return
/// every row in the archive as though that were an answer.
String requireString(
  Map<String, Object?> arguments,
  String name, {
  required String tool,
  String? hint,
}) {
  final value = arguments[name];
  if (value == null) {
    throw ToolArgumentError(
      '$tool requires a "$name" argument.${hint == null ? '' : ' $hint'}',
    );
  }
  if (value is! String) {
    throw ToolArgumentError(
      '$tool requires "$name" to be a string; got ${_describe(value)}.'
      '${hint == null ? '' : ' $hint'}',
    );
  }
  if (value.trim().isEmpty) {
    throw ToolArgumentError(
      '$tool requires "$name" to be non-empty.'
      '${hint == null ? '' : ' $hint'}',
    );
  }
  return value.trim();
}

/// Reads an optional string argument.
///
/// An empty one is none: a model that fills in every field of a schema writes
/// `""` where it has nothing to say.
String? optionalString(
  Map<String, Object?> arguments,
  String name, {
  required String tool,
}) {
  final value = arguments[name];
  if (value == null) return null;
  if (value is! String) {
    throw ToolArgumentError(
      '$tool requires "$name" to be a string; got ${_describe(value)}.',
    );
  }
  final text = value.trim();
  return text.isEmpty ? null : text;
}

/// Reads an optional day, `2026-07-21`, as the moment it begins on this phone.
DateTime? optionalDay(
  Map<String, Object?> arguments,
  String name, {
  required String tool,
}) {
  final value = optionalString(arguments, name, tool: tool);
  if (value == null) return null;
  final parts = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  if (parts != null) {
    final [year, month, day] = [
      for (var i = 1; i <= 3; i++) int.parse(parts[i] ?? ''),
    ];
    final start = DateTime(year, month, day);
    // The 30th of February would be taken for the 2nd of March.
    if (start.month == month && start.day == day) return start;
  }
  throw ToolArgumentError(
    '$tool requires "$name" to be a date written as YYYY-MM-DD, like '
    '2026-07-21; got ${_describe(value)}.',
  );
}

/// Reads an optional positive integer, clamped to [max].
///
/// Accepts a numeric string as well as a number. Models emit `"limit": "20"`
/// often enough that rejecting it would spend an iteration teaching the model
/// something the tool could simply have accepted — and unlike a wrong *type* on
/// a required field, the intent here is unambiguous.
int optionalInt(
  Map<String, Object?> arguments,
  String name, {
  required String tool,
  required int fallback,
  int min = 1,
  required int max,
}) {
  final value = arguments[name];
  if (value == null) return fallback;

  final parsed = switch (value) {
    final int i => i,
    final double d => d.round(),
    final String s => int.tryParse(s.trim()),
    _ => null,
  };
  if (parsed == null) {
    throw ToolArgumentError(
      '$tool requires "$name" to be a whole number between $min and $max; '
      'got ${_describe(value)}.',
    );
  }
  return parsed.clamp(min, max);
}

String _describe(Object? value) => switch (value) {
  null => 'nothing',
  final String s => 'the string "${s.length > 40 ? '${s.substring(0, 40)}…' : s}"',
  int() || double() => 'a number',
  bool() => 'a boolean',
  List<Object?>() => 'a list',
  Map<Object?, Object?>() => 'an object',
  _ => 'a ${value.runtimeType}',
};
