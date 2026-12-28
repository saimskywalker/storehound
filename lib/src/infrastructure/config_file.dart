import 'dart:io';

import 'package:path/path.dart' as p;

import '../config/config.dart';
import '../domain/rule.dart';
import 'project_loader.dart' show maxFileBytes;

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
/// Unlike an [explicit] file, one found in [root] comes with the project, so
/// it must be a regular file inside it, of at most [maxFileBytes].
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
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    _requireOwnFile(path, root);
    return loadConfigFile(path, knownRules);
  }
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

void _requireOwnFile(String path, String root) {
  Never refuse(String reason) => throw ConfigException(reason, path: path);

  final String real;
  try {
    real = File(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    refuse('is a broken symbolic link');
  }
  if (!p.isWithin(Directory(root).resolveSymbolicLinksSync(), real)) {
    refuse(
      'is a symbolic link to a file outside the project and was not read; '
      'name the file with --config to use it',
    );
  }
  if (FileSystemEntity.typeSync(real) != FileSystemEntityType.file) {
    refuse('is not a regular file');
  }
  if (File(real).lengthSync() > maxFileBytes) {
    refuse('is larger than ${maxFileBytes ~/ (1024 * 1024)} MB');
  }
}
