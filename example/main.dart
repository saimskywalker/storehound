// Runs the store checks on a Flutter project and prints the report.
//
//   dart run example/main.dart path/to/flutter_app
import 'dart:io';

import 'package:storehound/storehound.dart';

void main(List<String> args) {
  final root = args.isEmpty ? '.' : args.first;

  // storehound.yaml in the project root, or the defaults when there is none.
  final config = resolveConfig(
    explicit: null,
    cwd: Directory.current.path,
    root: root,
    knownRules: builtInRules,
  );

  final report = runPreflight(root, config: config);
  stdout.write(renderText(report));

  // Or work with the findings directly:
  for (final finding in report.findings) {
    if (finding.severity == Severity.error) {
      stderr.writeln('${finding.ruleId} at ${finding.location}');
    }
  }
  exitCode = report.failed ? 1 : 0;
}
