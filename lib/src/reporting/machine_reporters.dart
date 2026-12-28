import 'dart:convert';

import '../domain/finding.dart';
import '../domain/report.dart';
import '../domain/rule.dart';
import '../version.dart';
import 'paths.dart';

Map<String, Object?> _rule(Rule r) => {
  'id': r.id,
  'title': r.title,
  'platform': r.platform.name,
  'defaultSeverity': r.defaultSeverity.name,
  'why': r.why,
  'fix': r.fix,
  'docs': r.docs,
};

Map<String, Object?> _finding(Finding f, String prefix) => {
  'id': f.ruleId,
  'rule': f.ruleId,
  'severity': f.severity.name,
  'message': f.message,
  'path': f.path == null ? null : displayPath(prefix, f.path!),
  'line': f.line,
};

/// Renders the report as a stable JSON document (schema version 1).
///
/// The version is raised when a field is removed, renamed or changes meaning.
/// New fields can appear without that, so readers ignore keys they do not
/// know. A finding's `rule` repeats its `id`.
///
/// Paths are relative to the working directory the tool ran in, like the
/// text output, so they can be opened directly.
String renderJson(PreflightReport report, {String pathPrefix = ''}) {
  final json = {
    'schemaVersion': 1,
    'tool': {'name': packageName, 'version': packageVersion},
    'exitCode': report.exitCode,
    'summary': {
      for (final s in Severity.values) s.name: report.count(s),
      'suppressed': report.suppressed.length,
    },
    'findings': [for (final f in report.findings) _finding(f, pathPrefix)],
    // Relative, like every path in the report: an absolute path would put
    // the user name and home directory into uploaded CI artifacts.
    'projectRoot': pathPrefix.isEmpty ? '.' : pathPrefix,
    'failOn': report.failOn?.name,
    'failed': report.failed,
    'suppressed': [
      for (final s in report.suppressed)
        {..._finding(s.finding, pathPrefix), 'reason': s.entry.reason},
    ],
    'disabledRules': [
      for (final d in report.disabled) {'rule': d.rule.id, 'reason': d.reason},
    ],
    'unusedIgnores': [
      for (final e in report.unusedIgnores)
        {'rule': e.rule, 'path': e.path, 'match': e.match, 'reason': e.reason},
    ],
    'rules': [for (final r in report.rules) _rule(r)],
  };
  return escapeWorkflowCommandsInJson(
    const JsonEncoder.withIndent('  ').convert(json),
  );
}

String _sarifLevel(Severity s) => switch (s) {
  Severity.error => 'error',
  Severity.warning => 'warning',
  Severity.info => 'note',
};

/// The `/`-separated relative [path] as a URI reference (RFC 3986), which
/// SARIF requires of `artifactLocation.uri`: each segment percent-encoded,
/// so a `#`, `%` or space in a file name does not change what it points at.
String _uriReference(String path) =>
    path.split('/').map(Uri.encodeComponent).join('/');

/// Renders the report as SARIF 2.1.0 for GitHub code scanning.
///
/// Artifact URIs are relative to `%SRCROOT%`, which is the working directory
/// the tool ran in — run it from the repository root (with `--project` for a
/// Flutter app in a subdirectory) so that GitHub can place annotations.
/// Suppressed findings are included with their justification, which code
/// scanning shows as dismissed rather than dropping them.
String renderSarif(PreflightReport report, {String pathPrefix = ''}) {
  final rules = report.rules;
  final index = {for (var i = 0; i < rules.length; i++) rules[i].id: i};

  Map<String, Object?> result(Finding f, {String? suppression}) {
    final location = <String, Object?>{
      'physicalLocation': {
        'artifactLocation': {
          'uri': _uriReference(
            displayPath(pathPrefix, f.path ?? 'pubspec.yaml'),
          ),
          'uriBaseId': '%SRCROOT%',
        },
        if (f.line != null) 'region': {'startLine': f.line},
      },
    };
    return {
      'ruleId': f.ruleId,
      if (index[f.ruleId] != null) 'ruleIndex': index[f.ruleId],
      'level': _sarifLevel(f.severity),
      'message': {'text': f.message},
      'locations': [location],
      if (suppression != null)
        'suppressions': [
          {'kind': 'external', 'justification': suppression},
        ],
    };
  }

  final sarif = {
    r'$schema': 'https://json.schemastore.org/sarif-2.1.0.json',
    'version': '2.1.0',
    'runs': [
      {
        'tool': {
          'driver': {
            'name': packageName,
            'version': packageVersion,
            'semanticVersion': packageVersion,
            'informationUri': repositoryUrl,
            'rules': [
              for (final r in rules)
                {
                  'id': r.id,
                  'name': r.id,
                  'shortDescription': {'text': r.title},
                  'fullDescription': {'text': r.why},
                  'help': {
                    'text': '${r.why}\n\nHow to fix: ${r.fix}',
                    'markdown':
                        '**Why it matters.** ${r.why}\n\n'
                        '**How to fix.** ${r.fix}\n\n'
                        '${r.docs.map((d) => '- <$d>').join('\n')}',
                  },
                  if (r.docs.isNotEmpty) 'helpUri': r.docs.first,
                  'defaultConfiguration': {
                    'level': _sarifLevel(r.defaultSeverity),
                  },
                  'properties': {
                    'tags': [r.platform.name, 'store-review'],
                  },
                },
            ],
          },
        },
        'results': [
          for (final f in report.findings) result(f),
          for (final s in report.suppressed)
            result(s.finding, suppression: s.entry.reason),
        ],
      },
    ],
  };
  return escapeWorkflowCommandsInJson(
    const JsonEncoder.withIndent('  ').convert(sarif),
  );
}
