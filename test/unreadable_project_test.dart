@TestOn('!windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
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

/// Sets the permissions of [path] until the test ends.
void chmod(String mode, String path) {
  void set(String mode) =>
      expect(Process.runSync('chmod', [mode, path]).exitCode, 0);
  set(mode);
  addTearDown(() => set('755'));
}

/// Root may enter any directory, so permissions cannot be tested as root.
final asRoot = '${Process.runSync('id', ['-u']).stdout}'.trim() == '0';

void main() {
  group('a directory that cannot be entered', skip: asRoot, () {
    for (final (dir, mode) in [
      ('ios', '000'),
      ('ios/Runner', '000'),
      ('ios/Runner', '600'),
      ('android', '000'),
      ('android/app/src/main', '000'),
      ('lib', '000'),
    ]) {
      test('$dir with mode $mode is one finding', () {
        final root = writeProject({
          'pubspec.yaml': 'name: app\n',
          'ios/Runner/Info.plist': infoPlist(),
          'android/app/src/main/AndroidManifest.xml': '<manifest/>',
          'lib/l10n/app_en.arb': '{"@@locale": "en"}',
        });
        chmod(mode, p.join(root, dir));
        final result = run([root, '--format', 'json']);
        expect(result.code, ExitCodes.findings, reason: result.err);
        final json = jsonDecode(result.out) as Map<String, Object?>;
        final unreadable = (json['findings']! as List)
            .cast<Map<String, Object?>>()
            .where((f) => f['id'] == 'unreadable-file');
        expect(unreadable.map((f) => f['path']), [dir]);
        expect(unreadable.single['message'], isNot(contains(root)));
      });
    }

    test('exits 2 when it is the project itself', () {
      final root = writeProject({'pubspec.yaml': 'name: app\n'});
      chmod('000', root);
      final result = run([root]);
      expect(result.code, ExitCodes.usage);
      expect(result.err, contains('Cannot read'));
    });
  });

  group('storehound.yaml in the project', () {
    late String root;
    setUp(() => root = writeProject({'pubspec.yaml': 'name: app\n'}));
    String config() => p.join(root, 'storehound.yaml');

    void expectRefused(String reason) {
      for (final args in [
        [root],
        [root, '--list-rules'],
      ]) {
        final result = run(args);
        expect(result.code, ExitCodes.usage);
        expect(result.err, contains(reason));
        expect(result.err, isNot(contains('fake_secret')));
      }
    }

    test('is not read through a link that leaves the project', () {
      final outside = writeProject({'other.txt': 'fake_secret: 1\n'});
      Link(config()).createSync(p.join(outside, 'other.txt'));
      expectRefused('outside the project');
    });

    test('is read when it is named with --config', () {
      final outside = writeProject({'shared.yaml': 'fail_on: never\n'});
      Link(config()).createSync(p.join(outside, 'shared.yaml'));
      expect(run([root, '--config', config()]).code, ExitCodes.ok);
    });

    test('is read through a link inside the project', () {
      File(p.join(root, 'real.yaml')).writeAsStringSync('fake_secret: 1\n');
      Link(config()).createSync('real.yaml');
      expect(run([root]).err, contains('unknown key'));
    });

    test('stops the run when it is a broken link', () {
      Link(config()).createSync('missing.yaml');
      expectRefused('broken symbolic link');
    });

    test('stops the run when it is a directory', () {
      Directory(config()).createSync();
      expectRefused('not a regular file');
    });

    test('stops the run when it is a pipe, without waiting for it', () {
      expect(Process.runSync('mkfifo', [config()]).exitCode, 0);
      expectRefused('not a regular file');
    });

    test('stops the run when it is over 8 MB', () {
      File(config()).writeAsStringSync('#' * (maxFileBytes + 1));
      expectRefused('larger than 8 MB');
    });
  });

  test('a package_config.json that is a pipe is not waited for', () async {
    final root = writeProject({'pubspec.yaml': 'name: app\n'});
    final path = p.join(root, '.dart_tool', 'package_config.json');
    Directory(p.dirname(path)).createSync();
    expect(Process.runSync('mkfifo', [path]).exitCode, 0);
    final process = await Process.start(Platform.resolvedExecutable, [
      'bin/storehound.dart',
      root,
    ]);
    final code = await process.exitCode.timeout(
      const Duration(seconds: 60),
      onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
    expect(code, 0);
  });
}
