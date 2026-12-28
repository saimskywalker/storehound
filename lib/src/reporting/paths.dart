/// Joins a display prefix (the project root relative to the working
/// directory, `/`-separated, possibly empty) with a project-relative path.
String displayPath(String prefix, String path) =>
    prefix.isEmpty ? path : '$prefix/$path';

// U+0085 is whitespace to the runner (.NET) but not to a Dart `\s`.
final _commandStart = RegExp(r'^([\s\u0085]*):(?=:)', multiLine: true);

/// [text] with everything the GitHub Actions runner would read as a workflow
/// command broken up by a zero-width space.
///
/// The runner (`src/Runner.Common/ActionCommand.cs` in actions/runner) runs
/// two forms: `::error file=...::` at the start of a log line, after leading
/// whitespace, and the older `##[error]` anywhere in a line. Reports and
/// error messages quote the project's files, which a pull request controls,
/// so neither may reach the log.
String neutraliseWorkflowCommands(String text) => text
    .replaceAllMapped(_commandStart, (m) => '${m[1]}:\u200b')
    .replaceAll('##[', '##\u200b[');

/// [json] with `##[` written as `#\u0023[`, which decodes to the same text
/// but is not a workflow command when the document is printed to a log. The
/// `::` form needs a line start, which JSON strings never are.
String escapeWorkflowCommandsInJson(String json) =>
    json.replaceAll('##[', r'#\u0023[');
