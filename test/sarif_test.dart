import 'dart:convert';

import 'package:storehound/storehound.dart';
import 'package:test/test.dart';

void main() {
  late Map<String, Object?> sarif;
  late PreflightReport report;

  setUpAll(() {
    const root = 'test/fixtures/rejected_app';
    report = runPreflight(
      root,
      config: loadConfigFile('$root/$configFileName', builtInRules),
      today: DateTime.utc(2026, 10, 1),
      environment: const {},
    );
    sarif =
        jsonDecode(renderSarif(report, pathPrefix: root))
            as Map<String, Object?>;
  });

  Map<String, Object?> run() =>
      (sarif['runs'] as List).single as Map<String, Object?>;

  test('is SARIF 2.1.0 with the tool described', () {
    expect(sarif['version'], '2.1.0');
    expect(sarif[r'$schema'], contains('sarif-2.1.0'));
    final driver = (run()['tool'] as Map)['driver'] as Map;
    expect(driver['name'], packageName);
    expect(driver['version'], packageVersion);
    final rules = (driver['rules'] as List).cast<Map<String, Object?>>();
    expect(rules.map((r) => r['id']), report.rules.map((r) => r.id));
    for (final rule in rules) {
      expect(rule['helpUri'], startsWith('https://'));
      expect((rule['help'] as Map)['markdown'], contains('**How to fix.**'));
    }
  });

  test('results carry level, message and a repository-relative location', () {
    final results = (run()['results'] as List).cast<Map<String, Object?>>();
    expect(results.length, report.findings.length + report.suppressed.length);
    final export = results.firstWhere(
      (r) => r['ruleId'] == 'export-options-build-number',
    );
    expect(export['level'], 'error');
    final location =
        ((export['locations'] as List).single as Map)['physicalLocation']
            as Map;
    expect(location['artifactLocation'], {
      'uri': 'test/fixtures/rejected_app/ios/ExportOptions.plist',
      'uriBaseId': '%SRCROOT%',
    });
    expect(location['region'], {'startLine': 7});
    final ruleIndex = export['ruleIndex'] as int;
    final rules = ((run()['tool'] as Map)['driver'] as Map)['rules'] as List;
    expect((rules[ruleIndex] as Map)['id'], 'export-options-build-number');
  });

  group('a location is a URI that decodes to the path', () {
    PreflightReport reportAt(String path, {IgnoreEntry? ignored}) {
      final finding = Finding(
        ruleId: 'unreadable-file',
        severity: Severity.error,
        message: 'fake',
        path: path,
      );
      return PreflightReport(
        projectRoot: '/fake',
        rules: builtInRules,
        findings: [if (ignored == null) finding],
        suppressed: [if (ignored != null) SuppressedFinding(finding, ignored)],
        disabled: const [],
        unusedIgnores: const [],
        failOn: Severity.error,
      );
    }

    String uriOf(PreflightReport report, String prefix) {
      final sarif = jsonDecode(renderSarif(report, pathPrefix: prefix)) as Map;
      final run = (sarif['runs'] as List).single as Map;
      final result = (run['results'] as List).single as Map;
      final location = (result['locations'] as List).single as Map;
      final physical = location['physicalLocation'] as Map;
      return (physical['artifactLocation'] as Map)['uri'] as String;
    }

    for (final (prefix, path, uri) in [
      ('', 'ios/My App/Info.plist', 'ios/My%20App/Info.plist'),
      ('', 'ios/a#b?c.plist', 'ios/a%23b%3Fc.plist'),
      ('', 'ios/100%.plist', 'ios/100%25.plist'),
      ('', 'ios/a%20b.plist', 'ios/a%2520b.plist'),
      ('', 'lib/é/日本.arb', 'lib/%C3%A9/%E6%97%A5%E6%9C%AC.arb'),
      ('', 'a:b/c[1].plist', 'a%3Ab/c%5B1%5D.plist'),
      ('apps/My App#1', 'ios/x.plist', 'apps/My%20App%231/ios/x.plist'),
      ('apps/shop', 'ios/Info.plist', 'apps/shop/ios/Info.plist'),
    ]) {
      test('$prefix $path', () {
        final full = prefix.isEmpty ? path : '$prefix/$path';
        final report = reportAt(path);
        final actual = uriOf(report, prefix);
        expect(actual, uri);
        final parsed = Uri.parse(actual);
        expect(
          parsed.hasScheme || parsed.hasQuery || parsed.hasFragment,
          false,
        );
        expect(parsed.pathSegments.join('/'), full);

        // Only a SARIF location is a URI; JSON keeps the path itself.
        final json = jsonDecode(renderJson(report, pathPrefix: prefix)) as Map;
        expect(((json['findings'] as List).single as Map)['path'], full);
      });
    }

    test('also for a suppressed finding', () {
      final report = reportAt(
        'ios/My App/Info.plist',
        ignored: const IgnoreEntry(rule: 'unreadable-file', reason: 'fake'),
      );
      expect(uriOf(report, ''), 'ios/My%20App/Info.plist');
    });
  });

  test('warnings map to warning and info to note', () {
    final levels = {
      for (final r in (run()['results'] as List).cast<Map<String, Object?>>())
        r['level'],
    };
    expect(levels, containsAll(['error', 'warning']));
    expect(levels.difference({'error', 'warning', 'note'}), isEmpty);
  });

  test('suppressed findings carry their justification', () {
    final suppressed = (run()['results'] as List)
        .cast<Map<String, Object?>>()
        .where((r) => r.containsKey('suppressions'))
        .toList();
    expect(suppressed, hasLength(1));
    expect(suppressed.single['suppressions'], [
      {
        'kind': 'external',
        'justification': 'Wording approved in a previous review.',
      },
    ]);
  });
}
