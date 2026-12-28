// Pub workspaces (https://dart.dev/tools/pub/workspaces): one pubspec.lock and
// one package graph next to the workspace root, none next to the members.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:storehound/storehound.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

const _graphPath = '.dart_tool/package_graph.json';

String _member(String name, Map<String, List<String>> sections) => [
  'name: $name',
  'resolution: workspace',
  for (final MapEntry(key: section, value: names) in sections.entries) ...[
    '$section:',
    for (final n in names) '  $n: any',
  ],
  '',
].join('\n');

String _root(List<String> members, {String? resolution}) =>
    jsonEncode({'name': '_', 'resolution': ?resolution, 'workspace': members});

String _graph(Map<String, List<String>> packages) => jsonEncode({
  'roots': ['_', 'shop', 'scan', 'media'],
  'packages': [
    for (final MapEntry(key: name, value: dependencies) in packages.entries)
      {'name': name, 'version': '1.0.0', 'dependencies': dependencies},
  ],
});

/// `shop` links gal through the `media` member; only `scan` links
/// mobile_scanner. As `flutter pub get` wrote it for the same layout.
Map<String, String> _workspace() => {
  'pubspec.yaml': _root(['apps/shop', 'apps/scan', 'packages/media']),
  'pubspec.lock': lock(
    {
      for (final n in ['gal', 'mobile_scanner', 'android_file_picker', 'lints'])
        n: 'transitive',
    },
    versions: {'android_file_picker': '2.4.1'},
  ),
  _graphPath: _graph({
    'shop': ['media', 'file_picker'],
    'scan': ['mobile_scanner'],
    'media': ['gal'],
    'gal': ['media'],
    'file_picker': ['android_file_picker'],
  }),
  'apps/shop/pubspec.yaml': _member('shop', {
    'dependencies': ['media', 'file_picker'],
    'dev_dependencies': ['lints', 'gal'],
  }),
  'apps/shop/ios/Runner/Info.plist': infoPlist(),
};

Project _load(Map<String, String> files, [String member = 'apps/shop']) =>
    loadProject(p.join(writeProject(files), member), environment: const {});

void main() {
  test('a member links what its own dependencies pull in', () {
    final project = _load(_workspace());
    expect(project.linkedPackages, {
      'media',
      'file_picker',
      'gal',
      'android_file_picker',
    });
    expect(project.linksDirectly('file_picker'), isTrue);
    expect(project.linksDirectly('gal'), isFalse);
    expect(project.lockedPackages!['lints'], DependencyKind.directDev);
    expect(project.lockedVersions['android_file_picker'], '2.4.1');
    expect(project.linkedPackagesNote, isNull);
    expect(project.problems, isEmpty);
  });

  test('findings name transitive plugins, not those of other members', () {
    final root = writeProject(_workspace());
    final out = StringBuffer();
    final err = StringBuffer();
    runCli(
      ['--project', 'apps/shop', '--brief', '--no-color'],
      stdoutSink: out,
      stderrSink: err,
      workingDir: root,
      environment: const {},
    );
    expect(out.toString(), contains('gal needs it'));
    expect(out.toString(), isNot(contains('mobile_scanner')));
    expect(err.toString(), isEmpty);
  });

  test('globs and nested workspaces are followed', () {
    expect(
      _load({
        ..._workspace(),
        'pubspec.yaml': _root(['apps/*', 'packages/**']),
      }).links('gal'),
      isTrue,
    );
    expect(
      _load({
        ..._workspace(),
        'pubspec.yaml': _root(['apps']),
        'apps/pubspec.yaml': _root(['shop'], resolution: 'workspace'),
      }).links('gal'),
      isTrue,
    );
    expect(
      _load({
        ..._workspace(),
        'pubspec.yaml': _root(['apps', 'apps/shop']),
        'apps/pubspec.yaml': _root([], resolution: 'workspace'),
      }).links('gal'),
      isTrue,
      reason: 'the root itself lists the package below another member',
    );
  });

  test('a glob made of stars does not hang the run', () {
    final project = _load({
      ..._workspace(),
      'pubspec.yaml': _root(['${'*a' * 5000}b', '${'**/' * 2000}x']),
    });
    expect(project.linkedPackagesNote, isNotNull);
  }, timeout: const Timeout(Duration(seconds: 20)));

  group('without a usable graph only the direct dependencies are known', () {
    void expectUnknown(Project project, Object note) {
      expect(project.linkedPackages, {'media', 'file_picker'});
      expect(project.linkedPackagesNote, note);
      expect(project.problems, isEmpty);
    }

    test('no pub get was run', () {
      final project = _load(_workspace()..remove(_graphPath));
      expectUnknown(project, contains('flutter pub get'));
      expect(project.lockedVersions['android_file_picker'], '2.4.1');
    });

    test('the graph is older than pubspec.yaml, broken, or of another '
        'shape', () {
      for (final graph in [
        _graph({
          'shop': ['media'],
          'media': ['gal'],
        }),
        '{',
        '[]',
        '{"packages": [1, {"name": 2}, {"name": "shop", "dependencies": 3}]}',
      ]) {
        expectUnknown(
          _load({..._workspace(), _graphPath: graph}),
          contains('up-to-date'),
        );
      }
    });

    test('no lock file', () {
      expectUnknown(
        _load(_workspace()..remove('pubspec.lock')),
        contains('no readable pubspec.lock'),
      );
    });

    test('the command line says so on stderr and exits as before', () {
      final err = StringBuffer();
      final out = StringBuffer();
      final code = runCli(
        ['--project', 'apps/shop', '--format', 'json'],
        stdoutSink: out,
        stderrSink: err,
        workingDir: writeProject(_workspace()..remove(_graphPath)),
        environment: const {},
      );
      expect(code, ExitCodes.ok);
      expect(err.toString(), startsWith('Note: this project is a pub'));
      expect(jsonDecode(out.toString()), isA<Map<String, Object?>>());
    });
  });

  test('a lock file of its own wins and nothing above is read', () {
    final project = _load({
      ..._workspace(),
      'apps/shop/pubspec.lock': lockOf(['camera']),
    });
    expect(project.linkedPackages, {'camera'});
    expect(project.lockedVersions, {'camera': '1.0.0'});
    expect(project.linkedPackagesNote, isNull);
  });

  group('files above the project are not read', () {
    void expectUnread(Project project) {
      expect(project.linkedPackages, {'media', 'file_picker'});
      expect(project.lockedVersions, isEmpty);
      expect(project.linkedPackagesNote, isNotNull);
    }

    test('when the parent does not list the project', () {
      for (final members in [
        <String>[],
        ['apps/scan'],
        ['apps'],
        ['apps/sho'],
        ['apps/shop/ios'],
        ['../apps/shop'],
        ['*'],
      ]) {
        expectUnread(_load({..._workspace(), 'pubspec.yaml': _root(members)}));
      }
      expectUnread(_load({..._workspace(), 'pubspec.yaml': 'workspace: 1\n'}));
      expectUnread(_load({..._workspace(), 'pubspec.yaml': 'a: [\n'}));
    });

    test('past the first pubspec.yaml that is not a member', () {
      expectUnread(
        _load({..._workspace(), 'apps/pubspec.yaml': 'name: other\n'}),
      );
    });

    test('when the project does not say it is a member', () {
      final project = _load({
        ..._workspace(),
        'apps/shop/pubspec.yaml': 'name: shop\ndependencies:\n  media: any\n',
      });
      expect(project.linkedPackages, {'media'});
      expect(project.lockedVersions, isEmpty);
      expect(project.linkedPackagesNote, isNull);
    });

    for (final linked in ['pubspec.yaml', 'pubspec.lock', _graphPath]) {
      test('when $linked is a symbolic link', () {
        final root = writeProject(_workspace());
        final file = File(p.join(root, linked));
        final moved = p.join(root, 'moved');
        file.renameSync(moved);
        Link(file.path).createSync(moved);
        final project = loadProject(
          p.join(root, 'apps', 'shop'),
          environment: const {},
        );
        expect(project.linkedPackages, {'media', 'file_picker'});
        expect(project.linkedPackagesNote, isNotNull);
      });
    }

    test('when .dart_tool is a symbolic link', () {
      final root = writeProject(_workspace());
      final tool = Directory(p.join(root, '.dart_tool'));
      tool.renameSync(p.join(root, 'moved'));
      Link(tool.path).createSync(p.join(root, 'moved'));
      final project = loadProject(
        p.join(root, 'apps', 'shop'),
        environment: const {},
      );
      expect(project.linkedPackages, {'media', 'file_picker'});
    });

    test('when the listed member is a link to a project elsewhere', () {
      final elsewhere = writeProject({
        'pubspec.yaml': _member('shop', {
          'dependencies': ['media', 'file_picker'],
        }),
      });
      final root = writeProject(_workspace());
      final member = p.join(root, 'apps', 'shop');
      Directory(member).deleteSync(recursive: true);
      Link(member).createSync(elsewhere);
      expectUnread(loadProject(member, environment: const {}));
    });
  });

  test('nothing from the workspace files reaches a report', () {
    final files = _workspace();
    files['pubspec.lock'] = '${files['pubspec.lock']}\n# SECRET_COMMENT\n';
    files['pubspec.yaml'] = jsonEncode({
      'name': 'SECRET_NAME',
      'workspace': ['apps/shop'],
    });
    final root = writeProject(files);
    for (final format in ['text', 'json', 'sarif', 'markdown', 'github']) {
      final out = StringBuffer();
      runCli(
        ['--format', format, p.join(root, 'apps', 'shop')],
        stdoutSink: out,
        stderrSink: out,
        workingDir: root,
        environment: const {},
      );
      expect(out.toString(), isNot(contains('SECRET')), reason: format);
      expect(out.toString(), isNot(contains(root)), reason: format);
    }
  });
}
