import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../domain/project.dart';
import '../parsing/plist.dart';
import '../parsing/xml_tree.dart';
import 'workspace.dart';

/// Directories never searched: build output, dependency caches, VCS data.
const _skippedDirs = {
  '.dart_tool',
  '.git',
  '.gradle',
  '.symlinks',
  'build',
  'DerivedData',
  'Pods',
  'node_modules',
  'ephemeral',
};

/// Flutter SDK sources that set the default `flutter.targetSdkVersion`,
/// newest layout first.
const _flutterGradleDefaults = [
  'packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt',
  'packages/flutter_tools/gradle/src/main/groovy/flutter.groovy',
];

/// Files larger than this are not read. The largest store-facing file in a
/// real app, `project.pbxproj`, is well under 1 MB.
const maxFileBytes = 8 * 1024 * 1024;

/// Reads the Flutter project rooted at [rootPath] from disk.
///
/// Only regular files inside the project root are read, plus the Flutter SDK
/// source that sets `flutter.targetSdkVersion` and, for a pub workspace
/// member without a lock file of its own, `pubspec.yaml`, `pubspec.lock` and
/// `.dart_tool/package_graph.json` of the workspace root that lists it. A symbolic link that leads
/// outside the project, a file that is not a regular file, and a file over
/// [maxFileBytes] are recorded as a [FileProblem] and not read. A path set
/// under `paths:` that does not exist is a [FileProblem] too, so a typo
/// cannot switch a check off. Nothing is written and nothing leaves the
/// machine. [environment] defaults to
/// [Platform.environment] and is only consulted for `FLUTTER_ROOT`.
Project loadProject(
  String rootPath, {
  ProjectPaths paths = const ProjectPaths(),
  Map<String, String>? environment,
}) => _ProjectReader(
  p.normalize(p.absolute(rootPath)),
  environment ?? Platform.environment,
).read(paths);

enum _Presence { present, missing, hidden }

class _ProjectReader {
  _ProjectReader(this.root, this.environment);

  final String root;
  late final String realRoot = () {
    try {
      return Directory(root).resolveSymbolicLinksSync();
    } on FileSystemException {
      return root;
    }
  }();
  final Map<String, String> environment;
  final List<FileProblem> problems = [];

  /// Records [problem], once per path: several rules can need one file.
  void _problem(FileProblem problem) {
    if (problems.any((other) => other.path == problem.path)) return;
    problems.add(problem);
  }

  /// Whether something exists at [relative]. A directory on the way that this
  /// user may not enter hides its files, which would look like files that do
  /// not exist: that directory is recorded as a [FileProblem].
  _Presence _presence(String relative) {
    if (FileSystemEntity.typeSync(abs(relative), followLinks: false) !=
        FileSystemEntityType.notFound) {
      return _Presence.present;
    }
    String? parent;
    for (final part in p.posix.split(relative)) {
      final child = parent == null ? part : '$parent/$part';
      try {
        // Unlike `typeSync`, this throws when the parent cannot be entered.
        Directory(abs(child)).existsSync();
      } on FileSystemException catch (e) {
        _problem(
          FileProblem(
            parent ?? child,
            'cannot be opened: ${e.osError?.message ?? e.message}',
          ),
        );
        return _Presence.hidden;
      }
      parent = child;
    }
    return _Presence.missing;
  }

  String abs(String relative) => p.join(root, p.joinAll(relative.split('/')));

  String rel(String absolute) =>
      p.split(p.relative(absolute, from: root)).join('/');

  Project read(ProjectPaths paths) {
    _requireConfigured(paths);
    final pubspec = _yaml('pubspec.yaml');
    final lock = _lock();
    // `pub get` in a workspace deletes the members' own lock files, so one
    // that exists means this project is resolved on its own.
    final workspace = lock == null && pubspec?['resolution'] == 'workspace'
        ? readWorkspacePackages(realRoot, pubspec!, maxBytes: maxFileBytes)
        : null;

    final infoPlistPath = paths.infoPlist ?? 'ios/Runner/Info.plist';
    final infoPlist = _plist(infoPlistPath);
    final privacyManifest = _plist(
      paths.privacyManifest ?? 'ios/Runner/PrivacyInfo.xcprivacy',
    );
    final entitlements = [
      for (final path in paths.entitlements ?? _defaultEntitlements())
        ?_plist(path),
    ];
    final exportOptions = [
      for (final path in paths.exportOptions ?? _defaultExportOptions())
        ?_plist(path),
    ];
    final xcodeProject = _text('ios/Runner.xcodeproj/project.pbxproj');

    final manifestPath =
        paths.androidManifest ?? 'android/app/src/main/AndroidManifest.xml';
    final androidManifest = _xml(manifestPath);
    final appGradle = paths.appGradle != null
        ? _text(paths.appGradle!)
        : _text('android/app/build.gradle.kts') ??
              _text('android/app/build.gradle');
    final settingsGradle =
        _text('android/settings.gradle.kts') ??
        _text('android/settings.gradle');
    final rootGradle =
        _text('android/build.gradle.kts') ?? _text('android/build.gradle');

    final androidStyles = _androidStyles(
      p.posix.normalize(p.posix.join(p.posix.dirname(manifestPath), 'res')),
    );
    final androidSources = _androidSources(
      p.posix.normalize(
        p.posix.join(
          p.posix.dirname(appGradle?.path ?? 'android/app/build.gradle'),
          'src',
        ),
      ),
    );

    final arbDir = paths.arbDir ?? _arbDirFromL10nYaml() ?? 'lib/l10n';
    final arbLocales = _arbLocales(arbDir);
    final flutterRoot = _flutterRoot();

    return Project(
      root: root,
      problems: List.unmodifiable(problems),
      pubspec: pubspec,
      lockedPackages: lock?.kinds ?? workspace?.kinds,
      lockedVersions: lock?.versions ?? workspace?.versions ?? const {},
      linkedPackagesNote: workspace?.note,
      infoPlist: infoPlist,
      infoPlistPath: infoPlistPath,
      privacyManifest: privacyManifest,
      entitlements: List.unmodifiable(entitlements),
      exportOptions: List.unmodifiable(exportOptions),
      xcodeProject: xcodeProject,
      androidManifest: androidManifest,
      androidManifestPath: manifestPath,
      appGradle: appGradle,
      settingsGradle: settingsGradle,
      rootGradle: rootGradle,
      androidStyles: List.unmodifiable(androidStyles),
      androidSources: List.unmodifiable(androidSources),
      arbDir: arbDir,
      arbLocales: Map.unmodifiable(arbLocales),
      lprojLocales: Set.unmodifiable(_lprojLocales()),
      hasIos: Directory(abs('ios')).existsSync(),
      hasAndroid: Directory(abs('android')).existsSync(),
      flutterRoot: flutterRoot,
      flutterGradleDefaults: flutterRoot == null
          ? const []
          : List.unmodifiable(_flutterDefaults(flutterRoot)),
    );
  }

  void _requireConfigured(ProjectPaths paths) {
    final configured = {
      'info_plist': [?paths.infoPlist],
      'privacy_manifest': [?paths.privacyManifest],
      'entitlements': ?paths.entitlements,
      'export_options': ?paths.exportOptions,
      'android_manifest': [?paths.androidManifest],
      'app_gradle': [?paths.appGradle],
    };
    for (final MapEntry(key: key, value: values) in configured.entries) {
      for (final relative in values) {
        if (_presence(relative) == _Presence.missing) {
          _problem(
            FileProblem(
              relative,
              'is set under `paths.$key` in the configuration but does not '
              'exist',
            ),
          );
        }
      }
    }
    final arbDir = paths.arbDir;
    if (arbDir != null &&
        _presence(arbDir) != _Presence.hidden &&
        !Directory(abs(arbDir)).existsSync()) {
      _problem(
        FileProblem(
          arbDir,
          'is set under `paths.arb_dir` in the configuration but is not a '
          'directory',
        ),
      );
    }
  }

  /// The file at [relative] when it is safe to read, else `null`. Records a
  /// [FileProblem] for a file that exists but must not be read.
  File? _open(String relative) {
    final path = abs(relative);
    if (_presence(relative) != _Presence.present) return null;
    final String real;
    try {
      real = File(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      _problem(FileProblem(relative, 'is a broken symbolic link'));
      return null;
    }
    if (!p.isWithin(realRoot, real)) {
      _problem(
        FileProblem(
          relative,
          'is a symbolic link to a file outside the project; storehound '
          'only reads files inside the project',
        ),
      );
      return null;
    }
    if (FileSystemEntity.typeSync(real) != FileSystemEntityType.file) {
      _problem(FileProblem(relative, 'is not a regular file'));
      return null;
    }
    final file = File(real);
    try {
      if (file.lengthSync() > maxFileBytes) {
        _problem(
          FileProblem(
            relative,
            'is larger than ${maxFileBytes ~/ (1024 * 1024)} MB and was not '
            'read',
          ),
        );
        return null;
      }
    } on FileSystemException catch (e) {
      _problem(FileProblem(relative, 'cannot be read: ${e.message}'));
      return null;
    }
    return file;
  }

  String? _read(String relative) {
    final file = _open(relative);
    if (file == null) return null;
    try {
      return file.readAsStringSync();
    } on FileSystemException catch (e) {
      _problem(FileProblem(relative, 'cannot be read: ${e.message}'));
      return null;
    }
  }

  /// The entries of the project directory [relative], or none when it is
  /// missing or cannot be listed.
  List<FileSystemEntity> _list(String relative) {
    if (_presence(relative) != _Presence.present) return const [];
    final dir = Directory(abs(relative));
    try {
      if (!dir.existsSync()) return const [];
      return dir.listSync(followLinks: false);
    } on FileSystemException catch (e) {
      _problem(FileProblem(relative, 'cannot be listed: ${e.message}'));
      return const [];
    }
  }

  TextFile? _text(String relative) {
    final text = _read(relative);
    return text == null ? null : TextFile(relative, text);
  }

  XmlFile? _xml(String relative) {
    final text = _read(relative);
    if (text == null) return null;
    try {
      return XmlFile(relative, parseXmlTree(text));
    } on XmlTreeException catch (e) {
      _problem(
        FileProblem(relative, 'is not well-formed XML: ${e.message}', e.line),
      );
      return null;
    }
  }

  YamlMap? _yaml(String relative) {
    final text = _read(relative);
    if (text == null) return null;
    try {
      final doc = loadYaml(text);
      return doc is YamlMap ? doc : null;
    } on YamlException catch (e) {
      _problem(
        FileProblem(
          relative,
          'is not valid YAML: ${e.message}',
          e.span == null ? null : e.span!.start.line + 1,
        ),
      );
      return null;
    }
  }

  PlistFile? _plist(String relative) {
    final file = _open(relative);
    if (file == null) return null;
    try {
      final value = parsePlistBytes(file.readAsBytesSync());
      if (value is! PlistDict) {
        _problem(
          FileProblem(relative, 'must have a <dict> at its root', value.line),
        );
        return null;
      }
      return PlistFile(relative, value);
    } on PlistFormatException catch (e) {
      _problem(FileProblem(relative, e.message, e.line));
      return null;
    } on FileSystemException catch (e) {
      _problem(FileProblem(relative, 'cannot be read: ${e.message}'));
      return null;
    }
  }

  ({Map<String, DependencyKind> kinds, Map<String, String> versions})? _lock() {
    final lock = _yaml('pubspec.lock');
    final packages = lock?['packages'];
    if (packages is! YamlMap) return null;
    return (
      kinds: Map.unmodifiable({
        for (final MapEntry(:key, :value) in packages.entries)
          if (key is String && value is YamlMap)
            key: switch (value['dependency']) {
              'direct main' => DependencyKind.directMain,
              'direct dev' => DependencyKind.directDev,
              'direct overridden' => DependencyKind.directOverridden,
              _ => DependencyKind.transitive,
            },
      }),
      versions: Map.unmodifiable({
        for (final MapEntry(:key, :value) in packages.entries)
          if (key is String && value is YamlMap)
            if (value['version'] case final String version) key: version,
      }),
    );
  }

  List<String> _defaultEntitlements() => [
    for (final e in _list('ios/Runner'))
      if (e is! Directory && e.path.endsWith('.entitlements')) rel(e.path),
  ]..sort();

  List<String> _defaultExportOptions() {
    final found = <String>[];
    void walk(Directory dir, int depth) {
      if (depth > 4) return;
      final List<FileSystemEntity> entries;
      try {
        entries = dir.listSync(followLinks: false);
      } on FileSystemException {
        return;
      }
      for (final e in entries) {
        final name = p.basename(e.path);
        if (e is Directory) {
          if (!_skippedDirs.contains(name) && !name.startsWith('.')) {
            walk(e, depth + 1);
          }
        } else if (e is! Directory &&
            name.startsWith('ExportOptions') &&
            name.endsWith('.plist')) {
          found.add(rel(e.path));
        }
      }
    }

    walk(Directory(root), 0);
    return found..sort();
  }

  List<XmlFile> _androidStyles(String resDir) {
    final dirs = [
      for (final e in _list(resDir))
        if (e is Directory)
          if (p.basename(e.path) case final name
              when name == 'values' || name.startsWith('values-'))
            '$resDir/$name',
    ]..sort();
    return [
      for (final dir in dirs)
        for (final name in const ['styles.xml', 'themes.xml'])
          ?_xml('$dir/$name'),
    ];
  }

  /// Sources are only searched for a few calls, so a file that cannot be
  /// read, or a link, is left out instead of recorded as a problem.
  List<TextFile> _androidSources(String srcDir) {
    final found = <TextFile>[];
    void walk(Directory dir, int depth) {
      if (depth > 32) return;
      final List<FileSystemEntity> entries;
      try {
        entries = dir.listSync(followLinks: false);
      } on FileSystemException {
        return;
      }
      for (final e in entries) {
        if (e is Directory) {
          walk(e, depth + 1);
        } else if (e is File &&
            (e.path.endsWith('.kt') || e.path.endsWith('.java'))) {
          try {
            if (e.lengthSync() > maxFileBytes) continue;
            final text = utf8.decode(e.readAsBytesSync(), allowMalformed: true);
            found.add(TextFile(rel(e.path), text));
          } on FileSystemException {
            continue;
          }
        }
      }
    }

    final dir = Directory(abs(srcDir));
    if (FileSystemEntity.isDirectorySync(dir.path) &&
        p.isWithin(realRoot, dir.resolveSymbolicLinksSync())) {
      walk(dir, 0);
    }
    return found..sort((a, b) => a.path.compareTo(b.path));
  }

  Set<String> _lprojLocales() {
    return {
      for (final entity in _list('ios/Runner'))
        if (entity is Directory && entity.path.endsWith('.lproj'))
          if (p.basenameWithoutExtension(entity.path) case final name
              when name != 'Base')
            name,
    };
  }

  String? _arbDirFromL10nYaml() {
    final l10n = _yaml('l10n.yaml');
    final dir = l10n?['arb-dir'];
    return dir is String ? p.split(p.normalize(dir)).join('/') : null;
  }

  static final _localeSuffix = RegExp(
    r'_([a-z]{2,3}(?:[_-](?:[A-Z][a-z]{3}|[A-Z]{2}|\d{3}))*)$',
  );

  Map<String, String> _arbLocales(String arbDir) {
    final locales = <String, String>{};
    final files = _list(
      arbDir,
    ).where((e) => e is! Directory && e.path.endsWith('.arb'));
    for (final file in files) {
      final relative = rel(file.path);
      final text = _read(relative);
      if (text == null) continue;
      String? locale;
      try {
        final json = jsonDecode(text);
        if (json is Map && json['@@locale'] is String) {
          locale = json['@@locale'] as String;
        }
      } on FormatException catch (e) {
        _problem(FileProblem(relative, 'is not valid JSON: ${e.message}'));
        continue;
      }
      locale ??= _localeSuffix
          .firstMatch(p.basenameWithoutExtension(file.path))
          ?.group(1);
      if (locale != null) locales[relative] = locale;
    }
    return locales;
  }

  String? _flutterRoot() {
    final config = File(abs('.dart_tool/package_config.json'));
    if (FileSystemEntity.typeSync(config.path) == FileSystemEntityType.file) {
      try {
        final json = jsonDecode(config.readAsStringSync());
        if (json is Map && json['flutterRoot'] is String) {
          return Uri.parse(json['flutterRoot'] as String).toFilePath();
        }
      } on FormatException {
        // Fall through to the environment.
      } on FileSystemException {
        // Same: an unreadable or non-UTF-8 file is not worth failing over.
      }
    }
    return environment['FLUTTER_ROOT'];
  }

  List<TextFile> _flutterDefaults(String flutterRoot) => [
    for (final candidate in _flutterGradleDefaults)
      ?_sdkFile(candidate, File(p.join(flutterRoot, candidate))),
  ];

  /// A Flutter SDK source, when it is a regular file of a sane size.
  TextFile? _sdkFile(String path, File file) {
    try {
      if (FileSystemEntity.typeSync(file.path) != FileSystemEntityType.file ||
          file.lengthSync() > maxFileBytes) {
        return null;
      }
      return TextFile(path, file.readAsStringSync());
    } on FileSystemException {
      return null;
    }
  }
}
