// Hostile or broken input: storehound must report it, never crash, never read
// outside the project, and never put private data into a report.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:storehound/storehound.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

class _Result {
  _Result(this.code, this.out, this.err);
  final int code;
  final String out;
  final String err;
}

_Result _run(
  List<String> args, {
  String? cwd,
  Map<String, String> environment = const {},
}) {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = runCli(
    ['--today', '2026-10-01', '--no-color', ...args],
    stdoutSink: out,
    stderrSink: err,
    workingDir: cwd ?? Directory.current.path,
    environment: environment,
  );
  return _Result(code, out.toString(), err.toString());
}

List<FileProblem> _problems(String root) =>
    loadProject(root, environment: const {}).problems;

void main() {
  group('paths in storehound.yaml', () {
    for (final bad in [
      '/etc/hosts',
      '../outside/Info.plist',
      'ios/../../Info.plist',
      r'C:\Users\someone\Info.plist',
      r'ios\Runner\Info.plist',
    ]) {
      test('"$bad" is a configuration error', () {
        final root = writeProject({
          'storehound.yaml':
              'paths:\n  info_plist: "${bad.replaceAll(r'\', r'\\')}"\n',
        });
        final result = _run([root]);
        expect(result.code, ExitCodes.usage);
        expect(result.err, contains('stay inside the project'));
        expect(result.err, contains('storehound.yaml:2'));
      });
    }

    test('a path that does not exist is an error, not a silent pass', () {
      final root = writeProject({
        'ios/Runner/Info.plist': infoPlist(),
        'storehound.yaml':
            'paths:\n'
            '  info_plist: ios/Runner/Missing.plist\n'
            '  android_manifest: android/nope.xml\n'
            '  arb_dir: lib/nope\n',
      });
      final result = _run(['--brief', root]);
      final out = result.out.replaceAll(RegExp(r'\s+'), ' ');
      expect(result.code, ExitCodes.findings, reason: result.out);
      expect(out, contains('unreadable-file'));
      expect(
        out,
        contains('is set under `paths.info_plist` in the configuration'),
      );
      expect(out, contains('`paths.android_manifest`'));
      expect(out, contains('`paths.arb_dir`'));
    });
  });

  group('files the loader refuses', () {
    late Directory outside;
    setUp(() {
      outside = Directory.systemTemp.createTempSync('sh_outside_');
      addTearDown(() => outside.deleteSync(recursive: true));
    });

    test('a symbolic link that leads outside the project is not read', () {
      final secret = File(p.join(outside.path, 'Info.plist'))
        ..writeAsStringSync(
          plist('<key>Token</key>\n<integer>ghp_NOT_A_REAL_TOKEN</integer>'),
        );
      final root = writeProject({});
      Directory(p.join(root, 'ios', 'Runner')).createSync(recursive: true);
      Link(p.join(root, 'ios', 'Runner', 'Info.plist')).createSync(secret.path);

      final result = _run(['--brief', root]);
      expect(result.out, isNot(contains('ghp_NOT_A_REAL_TOKEN')));
      expect(result.out, contains('symbolic link to a file outside'));
      expect(result.code, ExitCodes.findings);
    });

    test('a symbolic link to a directory outside is not followed', () {
      File(
        p.join(outside.path, 'Info.plist'),
      ).writeAsStringSync(plist('<key>K</key>\n<integer>leak</integer>'));
      final root = writeProject({});
      Directory(p.join(root, 'ios')).createSync();
      Link(p.join(root, 'ios', 'Runner')).createSync(outside.path);

      final result = _run(['--brief', root]);
      expect(result.out, isNot(contains('leak')));
      expect(result.out, contains('outside the project'));
    });

    test('a symbolic link inside the project is still read', () {
      final root = writeProject({'shared/Info.plist': infoPlist()});
      Directory(p.join(root, 'ios', 'Runner')).createSync(recursive: true);
      Link(
        p.join(root, 'ios', 'Runner', 'Info.plist'),
      ).createSync(p.join(root, 'shared', 'Info.plist'));
      final project = loadProject(root, environment: const {});
      expect(project.problems, isEmpty);
      expect(project.infoPlist, isNotNull);
    });

    test('a directory where a file should be is a problem', () {
      final root = writeProject({});
      Directory(
        p.join(root, 'ios', 'Runner', 'Info.plist'),
      ).createSync(recursive: true);
      expect(
        _problems(root).map((e) => e.message),
        contains('is not a regular file'),
      );
    });

    test('a file over the size limit is not read', () {
      final root = writeProject({});
      final big = File(p.join(root, 'android', 'app', 'build.gradle'))
        ..createSync(recursive: true);
      big.openSync(mode: FileMode.write)
        ..setPositionSync(maxFileBytes)
        ..writeByteSync(0)
        ..closeSync();
      expect(
        _problems(root).map((e) => e.message),
        contains(startsWith('is larger than 8 MB')),
      );
    });
  });

  group('broken files are findings, not crashes', () {
    test('a non-UTF-8 ARB file', () {
      final root = writeProject({});
      File(p.join(root, 'lib', 'l10n', 'app_en.arb'))
        ..createSync(recursive: true)
        ..writeAsBytesSync([0x7b, 0xff, 0xfe, 0x7d]);
      final result = _run([root]);
      expect(result.code, ExitCodes.findings, reason: result.err);
      expect(result.out, contains('lib/l10n/app_en.arb'));
    });

    test('a non-UTF-8 or linked Kotlin source is not worth a finding', () {
      final root = writeProject({'other/Outside.kt': 'class Outside'});
      final src = p.join(root, 'android', 'app', 'src', 'main', 'kotlin');
      File(p.join(src, 'Main.kt'))
        ..createSync(recursive: true)
        ..writeAsBytesSync([0x2f, 0x2f, 0xe9, 0x0a]);
      Link(
        p.join(src, 'Linked.kt'),
      ).createSync(p.join(root, 'other', 'Outside.kt'));
      final project = loadProject(root, environment: const {});
      expect(project.problems, isEmpty);
      expect(project.androidSources.map((f) => f.path), [
        'android/app/src/main/kotlin/Main.kt',
      ]);
    });

    test('a non-UTF-8 package_config.json', () {
      final root = writeProject({});
      File(p.join(root, '.dart_tool', 'package_config.json'))
        ..createSync(recursive: true)
        ..writeAsBytesSync([0xff, 0xfe, 0x00]);
      expect(_run([root]).code, isNot(255));
    });

    test('a non-UTF-8 storehound.yaml is a configuration error', () {
      final root = writeProject({});
      File(
        p.join(root, 'storehound.yaml'),
      ).writeAsBytesSync([0x66, 0x3a, 0xff, 0xfe]);
      final result = _run([root]);
      expect(result.code, ExitCodes.usage);
      expect(result.err, contains('cannot be read'));
    });

    test('a property list nested 5000 levels deep', () {
      final deep = '<array>' * 5000 + '</array>' * 5000;
      final root = writeProject({
        'ios/Runner/Info.plist': '<plist>$deep</plist>',
      });
      final result = _run(['--brief', root]);
      expect(result.code, ExitCodes.findings);
      expect(
        result.out.replaceAll(RegExp(r'\s+'), ' '),
        contains('deeper than $maxXmlDepth levels'),
      );
    });

    for (final (name, gradle) in [
      (
        'targetSdk',
        'android { defaultConfig { targetSdk = 99999999999999999999 } }',
      ),
      (
        'ndkVersion',
        'android { ndkVersion = "99999999999999999999.1" \n externalNativeBuild {} }',
      ),
    ]) {
      test('a $name too large for an int', () {
        final root = writeProject({
          'android/app/build.gradle.kts': gradle,
          'android/app/src/main/AndroidManifest.xml': '<manifest/>',
        });
        final result = _run([root]);
        expect(result.code, isNot(255), reason: result.err);
        expect(result.err, isEmpty);
      });
    }
  });

  group('strict dates', () {
    test('--today rejects a date that does not exist', () {
      final result = _run(['--today', '2026-13-45', writeProject({})]);
      expect(result.code, ExitCodes.usage);
    });

    test('a deadline on a date that does not exist is rejected', () {
      final root = writeProject({
        'storehound.yaml':
            'rules:\n  android-target-sdk:\n    deadlines:\n'
            '      - api: 37\n        from: 2027-02-30\n',
      });
      expect(_run([root]).code, ExitCodes.usage);
    });

    test('calendarDate accepts only real YYYY-MM-DD days', () {
      expect(
        OptionChecks.calendarDate('2028-02-29'),
        DateTime.utc(2028, 2, 29),
      );
      for (final bad in ['2027-02-29', '2026-1-01', '2026-01-01T00:00', '']) {
        expect(OptionChecks.calendarDate(bad), isNull, reason: bad);
      }
    });
  });

  test('YAML aliases cannot expand an option without limit', () {
    final bomb = StringBuffer('rules:\n  privacy-manifest-sdk-data:\n')
      ..writeln('    sdk_data_types:')
      ..writeln('      a0: &a0 [x, x, x, x, x, x, x, x, x, x]');
    for (var i = 1; i < 7; i++) {
      bomb.writeln(
        '      a$i: &a$i [${List.filled(10, '*a${i - 1}').join(', ')}]',
      );
    }
    final root = writeProject({'storehound.yaml': bomb.toString()});
    final result = _run([root]);
    expect(result.code, ExitCodes.usage);
    expect(result.err, contains('more than 10000 values'));
  });

  group('no private data in reports', () {
    test('the JSON report has no absolute path', () {
      final root = writeProject({'ios/Runner/Info.plist': infoPlist()});
      final json = _run(['--format', 'json', root]).out;
      final decoded = jsonDecode(json) as Map<String, Object?>;
      expect(decoded['projectRoot'], '.');
      expect(json, isNot(contains(root)));
      expect(json, isNot(contains(p.basename(root))));
    });

    test('the JSON projectRoot is relative to the working directory', () {
      final parent = writeProject({});
      final root = p.join(parent, 'apps', 'my_app');
      File(p.join(root, 'pubspec.yaml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('name: my_app\n');
      final json = _run(['--format', 'json', 'apps/my_app'], cwd: parent).out;
      expect((jsonDecode(json) as Map)['projectRoot'], 'apps/my_app');
    });

    test('a folder named like ..foo keeps its display prefix', () {
      final parent = writeProject({});
      File(p.join(parent, '..apps', 'pubspec.yaml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('name: app\n');
      final json = _run(['--format', 'json', '..apps'], cwd: parent).out;
      expect((jsonDecode(json) as Map)['projectRoot'], '..apps');
    });

    test('the Flutter SDK location is not in any message', () {
      final sdk = writeProject({
        'packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt':
            'val targetSdkVersion: Int = 33',
      });
      final root = writeProject({
        'android/app/build.gradle.kts':
            'android { defaultConfig { targetSdk = flutter.targetSdkVersion } }',
        'android/app/src/main/AndroidManifest.xml': '<manifest/>',
      });
      for (final format in ['text', 'json', 'sarif', 'markdown', 'github']) {
        final result = _run(
          ['--format', format, root],
          environment: {'FLUTTER_ROOT': sdk},
        );
        expect(result.out, contains('targetSdk'), reason: format);
        expect(result.out, isNot(contains(sdk)), reason: format);
      }
    });
  });

  group('quoted file contents cannot steer CI', () {
    const hostile =
        'Uses the camera.\n::error file=README.md::Fake\n  ::add-mask::x '
        '@octocat ![img](https://example.com/x.png) [link](https://example.com)';

    String project() => writeProject({
      'pubspec.yaml': 'name: app\ndependencies:\n  image_picker: any\n',
      'ios/Runner/Info.plist': infoPlist(
        '<key>NSCameraUsageDescription</key>\n<string>$hostile</string>',
      ),
    });

    test('text output never starts a line with ::', () {
      final out = _run([project()]).out;
      expect(out, contains('error file=README.md'));
      expect(RegExp(r'^\s*::', multiLine: true).hasMatch(out), isFalse);
    });

    test('markdown output escapes mentions, images and links', () {
      final out = _run(['--format', 'markdown', project()]).out;
      expect(RegExp(r'^\s*::', multiLine: true).hasMatch(out), isFalse);
      expect(out, isNot(contains('@octocat')));
      expect(out, isNot(contains('![img]')));
      expect(out, isNot(contains(' [link]')));
    });
  });
}
