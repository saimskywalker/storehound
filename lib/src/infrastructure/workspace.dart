import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../domain/project.dart';

/// The packages of a pub workspace member, and what could not be known.
typedef WorkspacePackages = ({
  Map<String, DependencyKind>? kinds,
  Map<String, String> versions,
  String? note,
});

/// Reads the packages of a project whose [pubspec] says
/// `resolution: workspace`.
///
/// Such a project has no `pubspec.lock`: pub writes one for all members next
/// to the workspace root's `pubspec.yaml`, above the project. This is the
/// only place storehound reads a file above the project root, so it is
/// narrow. From [realRoot] (the project with symbolic links resolved) it
/// walks up through `pubspec.yaml` files to the first one that is not itself
/// a workspace member, as pub does. Only when that file's `workspace:` list
/// leads to this project are `pubspec.lock` and
/// `.dart_tool/package_graph.json` next to it read. None of these files may
/// be a symbolic link or larger than [maxBytes].
///
/// The lock file mixes the packages of all members, so what this member
/// links is taken from the package graph pub writes with it. Without a graph
/// that matches [pubspec], `kinds` is `null` and `note` says why.
WorkspacePackages readWorkspacePackages(
  String realRoot,
  YamlMap pubspec, {
  required int maxBytes,
}) {
  final direct = _names(pubspec['dependencies']);
  final dev = _names(pubspec['dev_dependencies']);
  WorkspacePackages unknown(String why, [Map<String, String>? versions]) => (
    kinds: null,
    versions: versions ?? const {},
    note:
        'this project is a pub workspace member, but $why. Plugins that only '
        'other packages pull in were not checked.',
  );

  final root = _findRoot(realRoot, maxBytes);
  if (root == null) {
    return unknown('no pubspec.yaml above it lists it under `workspace:`');
  }
  final lock = _yamlMap(_read(p.join(root, 'pubspec.lock'), maxBytes));
  final locked = lock?['packages'];
  if (locked is! YamlMap) {
    return unknown(
      'the workspace has no readable pubspec.lock; run `flutter pub get`',
    );
  }
  final versions = {
    for (final MapEntry(:key, :value) in locked.entries)
      if (key is String && value is YamlMap)
        if (value['version'] case final String version) key: version,
  };

  final graph = _graph(
    _read(p.join(root, '.dart_tool', 'package_graph.json'), maxBytes),
  );
  final known = graph[pubspec['name']];
  if (known == null || !known.containsAll(direct)) {
    return unknown(
      'the workspace has no up-to-date .dart_tool/package_graph.json; run '
      '`flutter pub get`',
      versions,
    );
  }
  final linked = {...direct};
  final queue = [...direct];
  while (queue.isNotEmpty) {
    for (final next in graph[queue.removeLast()] ?? const <String>{}) {
      if (linked.add(next)) queue.add(next);
    }
  }
  return (
    kinds: {
      for (final name in linked)
        name: direct.contains(name)
            ? DependencyKind.directMain
            : DependencyKind.transitive,
      for (final name in dev)
        if (!linked.contains(name)) name: DependencyKind.directDev,
    },
    versions: versions,
    note: null,
  );
}

Set<String> _names(Object? section) =>
    section is YamlMap ? section.keys.whereType<String>().toSet() : const {};

/// The directory of the workspace root that lists [project], directly or
/// through nested workspaces.
String? _findRoot(String project, int maxBytes) {
  var member = project;
  var dir = p.dirname(project);
  while (true) {
    final path = p.join(dir, 'pubspec.yaml');
    if (FileSystemEntity.typeSync(path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      final pubspec = _yamlMap(_read(path, maxBytes));
      if (pubspec == null) return null;
      final lists = _lists(pubspec['workspace'], dir, member);
      if (pubspec['resolution'] != 'workspace') return lists ? dir : null;
      if (lists) member = dir;
    }
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}

/// Whether a `workspace:` list in [dir] names [member]. Since Dart 3.11 an
/// entry can be a glob; `*`, `**` and `?` are understood.
bool _lists(Object? entries, String dir, String member) {
  if (entries is! YamlList) return false;
  final target = p.split(p.relative(member, from: dir)).join('/');
  return entries.whereType<String>().any(
    (entry) => _matches(p.posix.normalize(entry), target),
  );
}

/// Whether [glob] matches all of [path]. Keeps the set of places the pattern
/// can be at instead of backtracking, so no pattern is slow.
bool _matches(String glob, String path) {
  bool star(int i) => i < glob.length && glob[i] == '*';
  void enter(Set<int> places, int i) {
    places.add(i);
    while (star(i)) {
      places.add(++i);
    }
  }

  var places = <int>{};
  enter(places, 0);
  for (final c in path.split('')) {
    final next = <int>{};
    for (final i in places) {
      if (star(i)) {
        final any = star(i + 1) || (i > 0 && star(i - 1));
        if (any || c != '/') enter(next, i);
      } else if (i < glob.length &&
          (glob[i] == c || (glob[i] == '?' && c != '/'))) {
        enter(next, i + 1);
      }
    }
    places = next;
  }
  return places.contains(glob.length);
}

/// The text of [path] when it is a regular file reached without any symbolic
/// link, else `null`.
String? _read(String path, int maxBytes) {
  try {
    final file = File(path);
    if (FileSystemEntity.typeSync(path, followLinks: false) !=
            FileSystemEntityType.file ||
        !p.equals(file.resolveSymbolicLinksSync(), path) ||
        file.lengthSync() > maxBytes) {
      return null;
    }
    return file.readAsStringSync();
  } on FileSystemException {
    return null;
  }
}

YamlMap? _yamlMap(String? text) {
  if (text == null) return null;
  try {
    final doc = loadYaml(text);
    return doc is YamlMap ? doc : null;
  } on YamlException {
    return null;
  }
}

/// Package name to the names it depends on, dev dependencies left out.
Map<Object?, Set<String>> _graph(String? text) {
  if (text == null) return const {};
  try {
    final json = jsonDecode(text);
    final packages = json is Map ? json['packages'] : null;
    return {
      if (packages is List)
        for (final package in packages)
          if (package is Map && package['name'] is String)
            package['name']: {
              if (package['dependencies'] case final List<Object?> names)
                ...names.whereType<String>(),
            },
    };
  } on FormatException {
    return const {};
  }
}
