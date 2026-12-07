import 'package:yaml/yaml.dart';

import '../domain/finding.dart';
import '../domain/project.dart';
import '../domain/rule.dart';
import '../domain/suppression.dart';
import '../rules/project_checks.dart';

/// The configuration file name looked up in the project root.
const configFileName = 'storehound.yaml';

/// The configuration file name used before the package was renamed to
/// storehound (it was imaji_store_preflight). It is no longer read; when it
/// is the only configuration file, the run stops with a usage error so its
/// `ignore:` entries are not dropped silently.
const legacyConfigFileName = 'imaji_store_preflight.yaml';

/// Thrown for a configuration file that is malformed or breaks a policy
/// (for example, disabling a rule without a reason).
class ConfigException implements Exception {
  /// Creates the exception.
  ConfigException(this.message, {this.path, this.line});

  /// What is wrong.
  final String message;

  /// The configuration file, when known.
  final String? path;

  /// The 1-based line, when known.
  final int? line;

  @override
  String toString() {
    final where = [?path, if (line != null) '$line'].join(':');
    return where.isEmpty ? message : '$where: $message';
  }
}

/// Per-rule configuration.
class RuleConfig {
  /// Creates a rule configuration.
  const RuleConfig({
    this.enabled = true,
    this.reason,
    this.severity,
    this.options = const {},
  });

  /// Whether the rule runs.
  final bool enabled;

  /// Why the rule is disabled. Required when [enabled] is false.
  final String? reason;

  /// Severity that replaces the rule's own for every finding it reports.
  final Severity? severity;

  /// Rule-specific options.
  final Map<String, Object?> options;
}

/// The whole configuration.
class PreflightConfig {
  /// Creates a configuration; the defaults equal having no file at all.
  const PreflightConfig({
    this.rules = const {},
    this.ignores = const [],
    this.failOn = Severity.error,
    this.paths = const ProjectPaths(),
    this.checkRules = const [],
    this.source,
  });

  /// Configuration by rule id.
  final Map<String, RuleConfig> rules;

  /// Finding suppressions.
  final List<IgnoreEntry> ignores;

  /// The lowest severity that makes the run fail, or `null` for never.
  final Severity? failOn;

  /// Path overrides.
  final ProjectPaths paths;

  /// The project checks from the `checks:` section, in file order.
  /// `runPreflight` runs them after the built-in rules.
  final List<ProjectCheckRule> checkRules;

  /// The file this configuration was read from, if any.
  final String? source;

  /// The configuration for rule [id] (defaults when not configured).
  RuleConfig forRule(String id) => rules[id] ?? const RuleConfig();

  /// A copy with a different [failOn]; `null` means never fail.
  PreflightConfig withFailOn(Severity? failOn) => PreflightConfig(
    rules: rules,
    ignores: ignores,
    failOn: failOn,
    paths: paths,
    checkRules: checkRules,
    source: source,
  );

  /// Parses configuration [text], validating it against [knownRules].
  static PreflightConfig parse(
    String text,
    List<Rule> knownRules, {
    String? source,
  }) {
    final Object? doc;
    try {
      doc = loadYaml(text, sourceUrl: source == null ? null : Uri.file(source));
    } on YamlException catch (e) {
      throw ConfigException(
        e.message,
        path: source,
        line: e.span == null ? null : e.span!.start.line + 1,
      );
    }
    if (doc == null) return PreflightConfig(source: source);
    if (doc is! YamlMap) {
      throw ConfigException('the top level must be a map', path: source);
    }
    return _Parser(source, {for (final r in knownRules) r.id: r}).parse(doc);
  }
}

class _Parser {
  _Parser(this.source, this.rules);

  final String? source;
  final Map<String, Rule> rules;

  Never fail(String message, [Object? node]) => throw ConfigException(
    message,
    path: source,
    line: node is YamlNode ? node.span.start.line + 1 : null,
  );

  YamlNode nodeOf(YamlMap map, Object key) =>
      map.nodes[key] ?? map.nodes.entries.first.value;

  void allowOnly(YamlMap map, Set<String> keys, String where) {
    for (final key in map.nodes.keys) {
      final name = key is YamlScalar ? key.value : key;
      if (!keys.contains(name)) {
        fail(
          'unknown key `$name` in $where; expected one of '
          '${(keys.toList()..sort()).join(', ')}',
          key,
        );
      }
    }
  }

  String? optString(YamlMap map, String key) {
    final value = map[key];
    if (value == null) return null;
    if (value is! String || value.trim().isEmpty) {
      fail('`$key` must be a non-empty string', nodeOf(map, key));
    }
    return value;
  }

  List<String>? optStringList(YamlMap map, String key) {
    final value = map[key];
    if (value == null) return null;
    if (value is String) return [value];
    if (value is! YamlList || value.any((v) => v is! String)) {
      fail('`$key` must be a string or a list of strings', nodeOf(map, key));
    }
    return value.cast<String>();
  }

  PreflightConfig parse(YamlMap doc) {
    allowOnly(doc, const {
      'fail_on',
      'paths',
      'checks',
      'rules',
      'ignore',
    }, 'the file');

    Severity? failOn = Severity.error;
    final failOnValue = doc['fail_on'];
    if (failOnValue != null) {
      if (failOnValue == 'never') {
        failOn = null;
      } else {
        failOn = Severity.tryParse('$failOnValue');
        if (failOn == null) {
          fail(
            '`fail_on` must be error, warning, info or never',
            nodeOf(doc, 'fail_on'),
          );
        }
      }
    }

    // Checks first: `rules` and `ignore` may name them as `check:<name>`.
    final checks = _checks(doc);
    for (final check in checks) {
      rules[check.id] = check;
    }
    return PreflightConfig(
      failOn: failOn,
      paths: _paths(doc),
      checkRules: checks,
      rules: _rules(doc),
      ignores: _ignores(doc),
      source: source,
    );
  }

  ProjectPaths _paths(YamlMap doc) {
    final paths = doc['paths'];
    if (paths == null) return const ProjectPaths();
    if (paths is! YamlMap) fail('`paths` must be a map', nodeOf(doc, 'paths'));
    allowOnly(paths, const {
      'info_plist',
      'privacy_manifest',
      'entitlements',
      'export_options',
      'android_manifest',
      'app_gradle',
      'arb_dir',
    }, '`paths`');
    String? one(String key) {
      final value = optString(paths, key);
      if (value != null) _checkInside(value, key, nodeOf(paths, key));
      return value;
    }

    List<String>? many(String key) {
      final values = optStringList(paths, key);
      for (final value in values ?? const <String>[]) {
        _checkInside(value, key, nodeOf(paths, key));
      }
      return values;
    }

    return ProjectPaths(
      infoPlist: one('info_plist'),
      privacyManifest: one('privacy_manifest'),
      entitlements: many('entitlements'),
      exportOptions: many('export_options'),
      androidManifest: one('android_manifest'),
      appGradle: one('app_gradle'),
      arbDir: one('arb_dir'),
    );
  }

  /// Fails unless [value] is a `/`-separated path that stays inside the
  /// project: storehound never reads files outside the project root.
  void _checkInside(String value, String key, YamlNode? node) {
    final absolute =
        value.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(value);
    if (absolute || value.contains(r'\') || value.split('/').contains('..')) {
      fail(
        '`paths.$key` must be relative to the project root, use `/`, and '
        'stay inside the project (got "$value")',
        node,
      );
    }
  }

  Map<String, RuleConfig> _rules(YamlMap doc) {
    final section = doc['rules'];
    if (section == null) return const {};
    if (section is! YamlMap) {
      fail('`rules` must be a map', nodeOf(doc, 'rules'));
    }
    final result = <String, RuleConfig>{};
    for (final MapEntry(key: keyNode, value: valueNode)
        in section.nodes.entries) {
      final id = keyNode is YamlScalar ? '${keyNode.value}' : '$keyNode';
      final rule = rules[id];
      if (rule == null) {
        fail('unknown rule `$id` (see `--list-rules`)', keyNode);
      }
      final value = valueNode.value;
      if (value is bool) {
        if (value) {
          result[id] = const RuleConfig();
          continue;
        }
        fail(
          'disabling `$id` needs a reason: write '
          '`$id: {enabled: false, reason: "..."}`',
          valueNode,
        );
      }
      if (valueNode is! YamlMap) {
        fail('`rules.$id` must be a map or `true`', valueNode);
      }
      allowOnly(valueNode, {
        'enabled',
        'reason',
        'severity',
        ...rule.optionKeys,
      }, '`rules.$id`');
      final enabled = valueNode['enabled'] ?? true;
      if (enabled is! bool) {
        fail('`enabled` must be true or false', nodeOf(valueNode, 'enabled'));
      }
      final reason = optString(valueNode, 'reason');
      if (!enabled && reason == null) {
        fail(
          'disabling `$id` needs a non-empty `reason`, so the next person '
          'knows why the check is off',
          valueNode,
        );
      }
      Severity? severity;
      if (valueNode['severity'] != null) {
        severity = Severity.tryParse('${valueNode['severity']}');
        if (severity == null) {
          fail(
            '`severity` must be error, warning or info',
            nodeOf(valueNode, 'severity'),
          );
        }
      }
      final options = <String, Object?>{
        for (final key in rule.optionKeys)
          if (valueNode.containsKey(key))
            key: _plain(valueNode[key], nodeOf(valueNode, key)),
      };
      if (options.isNotEmpty) {
        final error = rule.validateOptions(options);
        if (error != null) fail('`rules.$id`: $error', valueNode);
      }
      result[id] = RuleConfig(
        enabled: enabled,
        reason: reason,
        severity: severity,
        options: options,
      );
    }
    return result;
  }

  List<IgnoreEntry> _ignores(YamlMap doc) {
    final section = doc['ignore'];
    if (section == null) return const [];
    if (section is! YamlList) {
      fail('`ignore` must be a list', nodeOf(doc, 'ignore'));
    }
    final entries = <IgnoreEntry>[];
    for (final node in section.nodes) {
      if (node is! YamlMap) fail('each `ignore` entry must be a map', node);
      entries.add(_ignore(node));
    }
    return entries;
  }

  IgnoreEntry _ignore(YamlMap node) {
    allowOnly(node, const {'rule', 'path', 'match', 'reason'}, '`ignore`');
    final rule = optString(node, 'rule');
    if (rule == null) fail('an `ignore` entry needs `rule`', node);
    if (!rules.containsKey(rule)) {
      fail('unknown rule `$rule` in `ignore`', nodeOf(node, 'rule'));
    }
    final reason = optString(node, 'reason');
    if (reason == null) {
      fail(
        'an `ignore` entry needs a non-empty `reason`, so the next person '
        'knows why the finding is accepted',
        node,
      );
    }
    return IgnoreEntry(
      rule: rule,
      reason: reason,
      path: optString(node, 'path'),
      match: optString(node, 'match'),
    );
  }

  static final _checkName = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');

  List<ProjectCheckRule> _checks(YamlMap doc) {
    final section = doc['checks'];
    if (section == null) return const [];
    if (section is! YamlMap) {
      fail('`checks` must be a map of check names', nodeOf(doc, 'checks'));
    }
    return [
      for (final MapEntry(key: keyNode, value: valueNode)
          in section.nodes.entries)
        _check(keyNode, valueNode),
    ];
  }

  ProjectCheckRule _check(Object? keyNode, YamlNode node) {
    final name = keyNode is YamlScalar ? '${keyNode.value}' : '$keyNode';
    if (!_checkName.hasMatch(name)) {
      fail(
        'check name `$name` must be kebab-case (lowercase letters, digits '
        'and single hyphens), like `no-backup`',
        keyNode,
      );
    }
    final where = '`checks.$name`';
    if (node is! YamlMap) fail('$where must be a map', node);

    final fileValue = optString(node, 'file');
    if (fileValue == null) {
      fail(
        '$where needs `file`: '
        '${CheckFile.values.map((f) => f.key).join(' or ')}',
        node,
      );
    }
    final file = CheckFile.values.where((f) => f.key == fileValue).firstOrNull;
    if (file == null) {
      fail(
        'unknown file `$fileValue` in $where; expected one of '
        '${CheckFile.values.map((f) => f.key).join(', ')}',
        nodeOf(node, 'file'),
      );
    }
    final operatorKeys = {for (final o in CheckOperator.values) o.key};
    allowOnly(node, {
      'file',
      'reason',
      'severity',
      ...switch (file) {
        CheckFile.infoPlist => const {'key'},
        CheckFile.androidManifest => const {'element', 'attribute'},
      },
      ...operatorKeys,
    }, where);

    final reason = optString(node, 'reason');
    if (reason == null) {
      fail(
        '$where needs a non-empty `reason`, so the next person knows why '
        'the value is pinned',
        node,
      );
    }
    var severity = Severity.error;
    if (node['severity'] != null) {
      severity =
          Severity.tryParse('${node['severity']}') ??
          fail(
            '`severity` must be error, warning or info',
            nodeOf(node, 'severity'),
          );
    }

    final operators = [
      for (final o in CheckOperator.values)
        if (node.containsKey(o.key)) o,
    ];
    if (operators.length != 1) {
      fail(
        operators.isEmpty
            ? '$where needs one of ${operatorKeys.join(', ')}'
            : '$where has ${operators.map((o) => '`${o.key}`').join(' and ')}; '
                  'use one per check',
        node,
      );
    }
    final operator = operators.single;
    final expected = _operand(
      operator,
      file,
      node.nodes[operator.key]!,
      '$where `${operator.key}`',
    );

    switch (file) {
      case CheckFile.infoPlist:
        return ProjectCheckRule(
          name: name,
          file: file,
          keyPath: _keyPath(node, where),
          operator: operator,
          expected: expected,
          reason: reason,
          severity: severity,
        );
      case CheckFile.androidManifest:
        final element = optString(node, 'element');
        final attribute = optString(node, 'attribute');
        if (element == null || attribute == null) {
          fail(
            '$where needs `element` and `attribute`, e.g. '
            '`element: application` and `attribute: android:allowBackup`',
            node,
          );
        }
        return ProjectCheckRule(
          name: name,
          file: file,
          element: element,
          attribute: attribute,
          operator: operator,
          expected: expected,
          reason: reason,
          severity: severity,
        );
    }
  }

  /// `key: A.B.C` (a dot steps into a nested dictionary) or
  /// `key: [A, B.with.dots]` (one item per dictionary, taken literally).
  List<String> _keyPath(YamlMap node, String where) {
    final value = node['key'];
    if (value == null) {
      fail('$where needs `key`, e.g. `key: UIBackgroundModes`', node);
    }
    final keyNode = nodeOf(node, 'key');
    final segments = switch (value) {
      final String s => s.split('.'),
      final YamlList l when l.isNotEmpty && l.every((v) => v is String) =>
        l.cast<String>().toList(),
      _ => fail('`key` must be a string or a list of strings', keyNode),
    };
    if (segments.any((s) => s.trim().isEmpty)) {
      fail('`key` has an empty part: `$value`', keyNode);
    }
    return segments;
  }

  /// Validates an operator's value and converts it to what
  /// [ProjectCheckRule.expected] holds.
  Object _operand(
    CheckOperator operator,
    CheckFile file,
    YamlNode node,
    String where,
  ) {
    final value = node.value;
    final manifest = file == CheckFile.androidManifest;
    final scalarHint = manifest
        ? 'a string (attribute values are text: write `"false"`, not `false`)'
        : 'a string, boolean or number';

    Object scalar(YamlNode item) {
      final v = item.value;
      if (v is String) return v;
      if (!manifest && (v is bool || v is num)) return v as Object;
      fail('$where must be $scalarHint', item);
    }

    switch (operator) {
      case CheckOperator.exists || CheckOperator.absent:
        if (value != true) {
          fail(
            '$where takes `true`; for the opposite, use '
            '`${operator == CheckOperator.exists ? 'absent' : 'exists'}: '
            'true`',
            node,
          );
        }
        return true;
      case CheckOperator.equals ||
          CheckOperator.absentOrEquals ||
          CheckOperator.notEquals:
        if (node is YamlList) {
          if (manifest) {
            fail(
              '$where takes one value; use `contains` or `none_of` for '
              'several',
              node,
            );
          }
          return [for (final item in node.nodes) scalar(item)];
        }
        return scalar(node);
      case CheckOperator.contains || CheckOperator.noneOf:
        if (node is YamlList) {
          if (node.isEmpty) fail('$where must list at least one value', node);
          return [for (final item in node.nodes) scalar(item)];
        }
        return [scalar(node)];
      case CheckOperator.matches:
        if (value is! String || value.isEmpty) {
          fail('$where must be a regular expression, as a string', node);
        }
        try {
          return RegExp(value);
        } on FormatException catch (e) {
          fail('$where is not a valid regular expression: ${e.message}', node);
        }
    }
  }

  /// The most values one rule option may expand to. YAML aliases can make a
  /// few lines expand to billions of values; no real option comes close.
  static const _maxOptionValues = 10000;

  /// Converts YAML collections into plain Dart ones so rules never depend on
  /// `package:yaml` types. Fails when aliases expand the value past
  /// [_maxOptionValues].
  Object? _plain(Object? value, YamlNode? node) {
    var budget = _maxOptionValues;
    Object? convert(Object? v) {
      if (--budget < 0) {
        fail(
          'this option expands to more than $_maxOptionValues values '
          '(check for YAML aliases)',
          node,
        );
      }
      return switch (v) {
        final YamlMap m => {
          for (final e in m.entries) '${e.key}': convert(e.value),
        },
        final YamlList l => [for (final item in l) convert(item)],
        _ => v,
      };
    }

    return convert(value);
  }
}
