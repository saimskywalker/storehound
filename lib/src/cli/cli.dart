import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import '../application/run_preflight.dart';
import '../config/config.dart';
import '../domain/finding.dart';
import '../domain/rule.dart';
import '../infrastructure/config_file.dart';
import '../infrastructure/project_loader.dart';
import '../reporting/ci_reporters.dart';
import '../reporting/machine_reporters.dart';
import '../reporting/paths.dart';
import '../reporting/text_reporter.dart';
import '../rules/all_rules.dart';
import '../rules/project_checks.dart';
import '../version.dart';

/// Exit codes of the command-line tool.
abstract final class ExitCodes {
  /// No finding at or above the failure threshold.
  static const ok = 0;

  /// At least one finding at or above the failure threshold.
  static const findings = 1;

  /// The project could not be checked: bad arguments, a bad configuration
  /// file, a project directory that is missing, unreadable or not a Flutter
  /// project, or an `--output` file that cannot be written.
  ///
  /// A single unreadable file in the project is an `unreadable-file` finding
  /// instead, since the rest was checked.
  static const usage = 2;
}

ArgParser _parser() => ArgParser(usageLineLength: 80)
  ..addOption(
    'project',
    abbr: 'p',
    help: 'Flutter project root to check.',
    defaultsTo: '.',
    valueHelp: 'dir',
  )
  ..addOption(
    'config',
    abbr: 'c',
    help:
        'Configuration file. Defaults to $configFileName in the project root, '
        'when present.',
    valueHelp: 'file',
  )
  ..addOption(
    'format',
    abbr: 'f',
    help: 'Output format.',
    allowed: ['text', 'json', 'sarif', 'markdown', 'github'],
    defaultsTo: 'text',
  )
  ..addFlag('sarif', negatable: false, help: 'Shorthand for --format sarif.')
  ..addOption(
    'output',
    abbr: 'o',
    help:
        'Write the report to this file instead of stdout '
        '(a one-line summary still goes to stderr).',
    valueHelp: 'file',
  )
  ..addOption(
    'fail-on',
    help:
        'Lowest severity that makes the exit code 1. '
        'Overrides `fail_on` in the configuration (default: error).',
    allowed: ['error', 'warning', 'info', 'never'],
  )
  ..addOption(
    'today',
    help: 'Date that deadlines are measured against, for reproducible runs.',
    valueHelp: 'YYYY-MM-DD',
  )
  ..addFlag(
    'brief',
    negatable: false,
    help: 'Text output without the why/fix explanation under each rule.',
  )
  ..addFlag(
    'color',
    help:
        'Colour text output. Default: when stdout is a terminal and '
        'NO_COLOR is unset.',
  )
  ..addFlag(
    'list-rules',
    negatable: false,
    help:
        'List every rule, and the project checks in the configuration, '
        'and exit.',
  )
  ..addOption(
    'explain',
    help:
        'Explain one rule (why it exists, how to fix it) and exit. '
        'A project check is `check:<name>`.',
    valueHelp: 'rule-id',
  )
  ..addFlag('version', negatable: false, help: 'Print the version and exit.')
  ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.');

/// Runs the command-line tool with [arguments] and returns the exit code.
///
/// [stdoutSink] and [stderrSink] default to the process streams; [workingDir]
/// and [environment] default to the process's. All four exist for tests.
int runCli(
  List<String> arguments, {
  StringSink? stdoutSink,
  StringSink? stderrSink,
  String? workingDir,
  Map<String, String>? environment,
}) {
  final out = stdoutSink ?? stdout;
  final errSink = stderrSink ?? stderr;
  // Error messages quote arguments and configuration values too.
  void err(String message) =>
      errSink.writeln(neutraliseWorkflowCommands(message));
  final cwd = p.normalize(p.absolute(workingDir ?? Directory.current.path));
  final env = environment ?? Platform.environment;
  final parser = _parser();

  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on FormatException catch (e) {
    err('${e.message}\n\n${_usage(parser)}');
    return ExitCodes.usage;
  }

  if (args.flag('help')) {
    out.writeln(_usage(parser));
    return ExitCodes.ok;
  }
  if (args.flag('version')) {
    out.writeln('$packageName $packageVersion');
    return ExitCodes.ok;
  }
  final explain = args.option('explain');
  if (explain != null) {
    for (final rule in builtInRules) {
      if (rule.id == explain) {
        out.writeln(renderExplain(rule));
        return ExitCodes.ok;
      }
    }
    // A project check lives in the configuration, which is loaded below.
    if (!explain.startsWith(checkRulePrefix)) {
      err('Unknown rule `$explain`. Run --list-rules to see them all.');
      return ExitCodes.usage;
    }
  }

  if (args.rest.firstOrNull == 'release') {
    err(
      '`release` is reserved for a future command. To check a folder with '
      'that name, use --project release or ./release.',
    );
    return ExitCodes.usage;
  }
  var projectArg = args.option('project')!;
  if (args.rest.length == 1 && projectArg == '.') {
    projectArg = args.rest.single;
  } else if (args.rest.isNotEmpty) {
    err('Unexpected arguments: ${args.rest.join(' ')}');
    return ExitCodes.usage;
  }
  final root = p.normalize(p.join(cwd, projectArg));
  if (args.flag('list-rules')) {
    // Works anywhere; project checks are listed when a configuration exists.
    final PreflightConfig config;
    try {
      config = resolveConfig(
        explicit: args.option('config'),
        cwd: cwd,
        root: root,
        knownRules: builtInRules,
      );
    } on ConfigException catch (e) {
      err('Invalid configuration: $e');
      return ExitCodes.usage;
    }
    out.writeln(
      renderRuleList(
        builtInRules,
        checks: config.checkRules,
        checksSource: config.source == null
            ? null
            : p.relative(config.source!, from: cwd),
      ),
    );
    return ExitCodes.ok;
  }
  final bool looksLikeFlutter;
  try {
    if (!Directory(root).existsSync()) {
      err('Project directory not found: $root');
      return ExitCodes.usage;
    }
    looksLikeFlutter =
        File(p.join(root, 'pubspec.yaml')).existsSync() ||
        Directory(p.join(root, 'ios')).existsSync() ||
        Directory(p.join(root, 'android')).existsSync();
  } on FileSystemException catch (e) {
    err('Cannot read $root: ${e.osError?.message ?? e.message}');
    return ExitCodes.usage;
  }
  if (!looksLikeFlutter) {
    err(
      '$root has no pubspec.yaml, ios/ or android/; pass the Flutter project '
      'root with --project.',
    );
    return ExitCodes.usage;
  }

  PreflightConfig config;
  try {
    config = resolveConfig(
      explicit: args.option('config'),
      cwd: cwd,
      root: root,
      knownRules: builtInRules,
    );
  } on ConfigException catch (e) {
    err('Invalid configuration: $e');
    return ExitCodes.usage;
  }
  if (explain != null) {
    for (final check in config.checkRules) {
      if (check.id == explain) {
        out.writeln(renderExplain(check));
        return ExitCodes.ok;
      }
    }
    final name = explain.substring(checkRulePrefix.length);
    err(switch (config.source) {
      null => 'Unknown check `$explain`: no configuration file was found.',
      final source =>
        'Unknown check `$explain`: $source has no `$name` '
            'under `checks:`.',
    });
    return ExitCodes.usage;
  }
  if (args.option('fail-on') case final failOn?) {
    config = config.withFailOn(
      failOn == 'never' ? null : Severity.tryParse(failOn),
    );
  }

  DateTime? today;
  if (args.option('today') case final value?) {
    today = OptionChecks.calendarDate(value);
    if (today == null) {
      err('--today must be a date like 2026-08-31, got "$value".');
      return ExitCodes.usage;
    }
  }

  final project = loadProject(root, paths: config.paths, environment: env);
  if (project.linkedPackagesNote case final note?) err('Note: $note');
  final report = checkProject(project, config: config, today: today);

  final relative = p.relative(root, from: cwd);
  // Locations are shown relative to the working directory only when the
  // project is inside it; otherwise relative to the project root. Either way
  // no output carries an absolute path.
  final prefix = p.isWithin(cwd, root) ? p.split(relative).join('/') : '';
  final format = args.flag('sarif') ? 'sarif' : args.option('format')!;
  final output = args.option('output');
  final color = args.wasParsed('color')
      ? args.flag('color')
      : output == null &&
            stdoutSink == null &&
            stdout.hasTerminal &&
            !env.containsKey('NO_COLOR');
  final rendered = switch (format) {
    'json' => renderJson(report, pathPrefix: prefix),
    'sarif' => renderSarif(report, pathPrefix: prefix),
    'markdown' => renderMarkdown(report, pathPrefix: prefix),
    'github' => renderGithub(report, pathPrefix: prefix),
    _ => renderText(
      report,
      pathPrefix: prefix,
      color: color,
      explain: !args.flag('brief'),
    ),
  };

  if (output != null) {
    try {
      File(p.join(cwd, output))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(rendered.endsWith('\n') ? rendered : '$rendered\n');
    } on FileSystemException catch (e) {
      err('Cannot write $output: ${e.message}');
      return ExitCodes.usage;
    }
    err('$packageName: ${severityCounts(report)}; report written to $output');
  } else {
    out.write(rendered.endsWith('\n') ? rendered : '$rendered\n');
  }
  return report.exitCode;
}

String _usage(ArgParser parser) =>
    '''
Catch App Store and Google Play rejections in a Flutter project before review.

Usage: $packageName [options] [project-dir]

${parser.usage}

Exit codes: 0 no failing findings, 1 failing findings, 2 could not check
(bad arguments or configuration, or no readable Flutter project).
Docs: $repositoryUrl''';
