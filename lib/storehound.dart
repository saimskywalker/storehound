/// Catch App Store and Google Play rejections in a Flutter project before
/// review.
///
/// The command-line tool is the main entry point (`dart run storehound`),
/// but every layer is usable as a library:
///
/// * **Load**: `resolveConfig` or `loadConfigFile` read `storehound.yaml`;
///   `loadProject` reads the project into a `Project` snapshot.
/// * **Check**: `runPreflight` loads and checks a project in one call;
///   `checkProject` checks a snapshot you already have, with no I/O.
/// * **Report**: `renderText`, `renderJson`, `renderSarif`,
///   `renderMarkdown` and `renderGithub` turn a `PreflightReport` into text.
///
/// To write a rule, extend `Rule` and read files through
/// `RuleContext.project`; see CONTRIBUTING.md.
library;

export 'src/application/run_preflight.dart';
export 'src/cli/cli.dart' show ExitCodes, runCli;
export 'src/config/config.dart';
export 'src/domain/finding.dart';
export 'src/domain/project.dart';
export 'src/domain/report.dart';
export 'src/domain/rule.dart';
export 'src/domain/suppression.dart';
export 'src/infrastructure/config_file.dart';
export 'src/infrastructure/project_loader.dart';
export 'src/parsing/plist.dart';
export 'src/parsing/xml_tree.dart' show XmlNode, XmlTreeException, maxXmlDepth;
export 'src/reporting/ci_reporters.dart' show renderGithub, renderMarkdown;
export 'src/reporting/machine_reporters.dart' show renderJson, renderSarif;
export 'src/reporting/text_reporter.dart'
    show renderExplain, renderRuleList, renderText;
export 'src/rules/all_rules.dart';
export 'src/rules/project_checks.dart';
export 'src/version.dart';
