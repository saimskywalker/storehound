import 'dart:convert';
import 'dart:io';

import 'package:storehound/storehound.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

({int code, String out, String err}) run(List<String> args, {String? cwd}) {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = runCli(
    ['--today', '2026-10-01', ...args],
    stdoutSink: out,
    stderrSink: err,
    workingDir: cwd ?? Directory.current.path,
    environment: const {},
  );
  return (code: code, out: out.toString(), err: err.toString());
}

void main() {
  const rejected = 'test/fixtures/rejected_app';
  const clean = 'test/fixtures/clean_app';

  group('the word `release`', () {
    late String cwd;
    setUp(() {
      cwd = writeProject({
        for (final dir in ['release', 'other'])
          '$dir/pubspec.yaml': 'name: app\n',
      });
    });

    test('is reserved as the first argument', () {
      for (final args in [
        ['release'],
        ['release', 'x'],
        ['-p', 'other', 'release'],
      ]) {
        final result = run(args, cwd: cwd);
        expect(result.code, ExitCodes.usage, reason: '$args');
        expect(result.out, isEmpty);
        expect(result.err, contains('reserved for a future command'));
        expect(result.err, contains('--project release'));
      }
    });

    test('still names a folder with --project or a path', () {
      for (final args in [
        ['--project', 'release'],
        ['./release'],
        ['release/'],
        ['other'],
      ]) {
        final result = run(args, cwd: cwd);
        expect(result.code, ExitCodes.ok, reason: '$args ${result.err}');
      }
    });
  });

  group('json', () {
    test('exitCode is the exit code of the process', () {
      final warned = writeProject({'ios/Runner/Info.plist': infoPlist()});
      for (final (args, code) in [
        ([clean], 0),
        ([rejected], 1),
        ([rejected, '--fail-on', 'never'], 0),
        ([warned], 0),
        ([warned, '--fail-on', 'warning'], 1),
      ]) {
        final result = run([...args, '--format', 'json']);
        expect(result.code, code, reason: '$args');
        final json = jsonDecode(result.out) as Map<String, Object?>;
        expect(json['exitCode'], code, reason: '$args');
        expect(json.keys.take(5), [
          'schemaVersion',
          'tool',
          'exitCode',
          'summary',
          'findings',
        ]);
      }
    });

    test('a finding has its rule id as `id` and as `rule`', () {
      final json =
          jsonDecode(run([rejected, '--format', 'json']).out)
              as Map<String, Object?>;
      final findings = [
        ...json['findings']! as List,
        ...json['suppressed']! as List,
      ].cast<Map<String, Object?>>();
      expect(findings, isNotEmpty);
      for (final finding in findings) {
        expect(finding['id'], isA<String>());
        expect(finding['id'], finding['rule']);
      }
    });

    test('nothing is printed on stdout when the project was not checked', () {
      final result = run(['no/such/dir', '--format', 'json']);
      expect(result.code, ExitCodes.usage);
      expect(result.out, isEmpty);
    });
  });
}
