/// Joins a display prefix (the project root relative to the working
/// directory, `/`-separated, possibly empty) with a project-relative path.
String displayPath(String prefix, String path) =>
    prefix.isEmpty ? path : '$prefix/$path';

final _commandStart = RegExp(r'^(\s*):(?=:)', multiLine: true);

/// [text] with every line that would start with `::` broken up by a
/// zero-width space.
///
/// The GitHub Actions runner treats a log line that starts with `::` (after
/// leading whitespace) as a workflow command, such as `::add-mask::` or
/// `::error file=...::`. Text and Markdown reports quote the project's files,
/// which a pull request controls, so those lines must never reach the log as
/// commands.
String neutraliseWorkflowCommands(String text) =>
    text.replaceAllMapped(_commandStart, (m) => '${m[1]}:\u200b');
