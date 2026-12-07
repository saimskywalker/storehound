import '../config/config.dart';
import '../domain/finding.dart';
import '../domain/project.dart';
import '../domain/report.dart';
import '../domain/rule.dart';
import '../domain/suppression.dart';
import '../infrastructure/project_loader.dart';
import '../rules/all_rules.dart';

/// Checks the Flutter project at [projectRoot].
///
/// [today] fixes the date deadline rules measure against (default: now, in
/// UTC). [rules] replaces the built-in rule set, which is mostly useful in
/// tests; the project checks in [PreflightConfig.checkRules] run after them
/// either way. [environment] is passed to [loadProject].
///
/// To check a [Project] you built yourself, use [checkProject].
PreflightReport runPreflight(
  String projectRoot, {
  PreflightConfig config = const PreflightConfig(),
  DateTime? today,
  List<Rule> rules = builtInRules,
  Map<String, String>? environment,
}) {
  final project = loadProject(
    projectRoot,
    paths: config.paths,
    environment: environment,
  );
  return checkProject(project, config: config, today: today, rules: rules);
}

/// Runs [rules] and the configuration's project checks over [project].
///
/// This is the pure part of [runPreflight]: it does no I/O, so the same
/// snapshot always gives the same report.
PreflightReport checkProject(
  Project project, {
  PreflightConfig config = const PreflightConfig(),
  DateTime? today,
  List<Rule> rules = builtInRules,
}) {
  final now = today ?? DateTime.now().toUtc();
  final day = DateTime.utc(now.year, now.month, now.day);

  final ran = <Rule>[];
  final disabled = <DisabledRule>[];
  final findings = <Finding>[];
  final suppressed = <SuppressedFinding>[];
  final usedIgnores = <IgnoreEntry>{};

  for (final rule in [...rules, ...config.checkRules]) {
    final ruleConfig = config.forRule(rule.id);
    if (!ruleConfig.enabled) {
      disabled.add(DisabledRule(rule, ruleConfig.reason ?? ''));
      continue;
    }
    ran.add(rule);
    final context = RuleContext(
      project: project,
      options: ruleConfig.options,
      today: day,
    );
    for (var finding in rule.check(context)) {
      if (ruleConfig.severity case final severity?) {
        finding = finding.withSeverity(severity);
      }
      IgnoreEntry? entry;
      for (final candidate in config.ignores) {
        if (candidate.matches(finding)) {
          entry = candidate;
          break;
        }
      }
      if (entry == null) {
        findings.add(finding);
      } else {
        usedIgnores.add(entry);
        suppressed.add(SuppressedFinding(finding, entry));
      }
    }
  }

  return PreflightReport(
    projectRoot: project.root,
    rules: ran,
    findings: findings,
    suppressed: suppressed,
    disabled: disabled,
    unusedIgnores: [
      for (final e in config.ignores)
        if (!usedIgnores.contains(e)) e,
    ],
    failOn: config.failOn,
  );
}
