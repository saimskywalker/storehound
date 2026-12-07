import 'dart:io';

import 'package:path/path.dart' as p;

import '../config/config.dart';
import '../domain/rule.dart';

/// Reads and validates the configuration file at [path] against
/// [knownRules].
///
/// Throws [ConfigException] when the file is missing or invalid.
PreflightConfig loadConfigFile(String path, List<Rule> knownRules) {
  final file = File(path);
  if (!file.existsSync()) {
    throw ConfigException('configuration file not found', path: path);
  }
  final String text;
  try {
    text = file.readAsStringSync();
  } on FileSystemException catch (e) {
    throw ConfigException('cannot be read: ${e.message}', path: path);
  }
  return PreflightConfig.parse(text, knownRules, source: path);
}

/// Finds the configuration for a run: [explicit] (relative to [cwd]) when
/// given, else [configFileName] in [root], else the defaults.
///
/// Throws [ConfigException] for an invalid file, and when [root] only has
/// the pre-rename [legacyConfigFileName].
PreflightConfig resolveConfig({
  required String? explicit,
  required String cwd,
  required String root,
  required List<Rule> knownRules,
}) {
  if (explicit != null) {
    return loadConfigFile(p.join(cwd, explicit), knownRules);
  }
  final path = p.join(root, configFileName);
  if (File(path).existsSync()) return loadConfigFile(path, knownRules);
  final legacy = p.join(root, legacyConfigFileName);
  if (File(legacy).existsSync()) {
    throw ConfigException(
      '$legacyConfigFileName is no longer read since storehound 1.0; rename '
      'it to $configFileName',
      path: legacy,
    );
  }
  return const PreflightConfig();
}
