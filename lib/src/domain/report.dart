import 'finding.dart';
import 'rule.dart';
import 'suppression.dart';

/// A finding that an `ignore` entry suppressed.
class SuppressedFinding {
  /// Creates a record of a suppression.
  const SuppressedFinding(this.finding, this.entry);

  /// The finding as the rule reported it.
  final Finding finding;

  /// The configuration entry that suppressed it.
  final IgnoreEntry entry;
}

/// A rule that did not run because the configuration disabled it.
class DisabledRule {
  /// Creates a record of a disabled rule.
  const DisabledRule(this.rule, this.reason);

  /// The rule.
  final Rule rule;

  /// The reason the configuration gives.
  final String reason;
}

/// The outcome of a run.
class PreflightReport {
  /// Creates a report.
  const PreflightReport({
    required this.projectRoot,
    required this.rules,
    required this.findings,
    required this.suppressed,
    required this.disabled,
    required this.unusedIgnores,
    required this.failOn,
  });

  /// Absolute path of the project that was checked.
  final String projectRoot;

  /// The rules that ran.
  final List<Rule> rules;

  /// Active findings, in rule order.
  final List<Finding> findings;

  /// Findings an `ignore` entry suppressed.
  final List<SuppressedFinding> suppressed;

  /// Rules the configuration turned off.
  final List<DisabledRule> disabled;

  /// `ignore` entries that matched nothing — candidates for deletion.
  final List<IgnoreEntry> unusedIgnores;

  /// The failure threshold in effect, or `null` for never.
  final Severity? failOn;

  /// Number of active findings with [severity].
  int count(Severity severity) =>
      findings.where((f) => f.severity == severity).length;

  /// Whether any active finding meets [failOn].
  bool get failed {
    final threshold = failOn;
    return threshold != null &&
        findings.any((f) => f.severity.meets(threshold));
  }

  /// The exit code the command line ends with for this report: 1 when it
  /// [failed], else 0.
  int get exitCode => failed ? 1 : 0;

  /// The rule with [id], whether it ran or was disabled.
  Rule? ruleById(String id) {
    for (final r in [...rules, ...disabled.map((d) => d.rule)]) {
      if (r.id == id) return r;
    }
    return null;
  }
}
