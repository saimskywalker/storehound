import 'finding.dart';

/// A suppression of specific findings.
class IgnoreEntry {
  /// Creates an ignore entry.
  const IgnoreEntry({
    required this.rule,
    required this.reason,
    this.path,
    this.match,
  });

  /// The rule whose findings are suppressed.
  final String rule;

  /// Why. Required, and shown in every report that lists the suppression.
  final String reason;

  /// Only findings in this project-relative path (exact, or a directory
  /// prefix ending in `/`).
  final String? path;

  /// Only findings whose message contains this text.
  final String? match;

  /// Whether this entry suppresses [finding].
  bool matches(Finding finding) {
    if (finding.ruleId != rule) return false;
    final path = this.path;
    if (path != null) {
      final actual = finding.path;
      if (actual == null) return false;
      if (path.endsWith('/') ? !actual.startsWith(path) : actual != path) {
        return false;
      }
    }
    final match = this.match;
    return match == null || finding.message.contains(match);
  }

  /// A short description used in reports, e.g. `rule @ path ~ "text"`.
  String describe() => [
    rule,
    if (path != null) '@ $path',
    if (match != null) '~ "$match"',
  ].join(' ');
}
