import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// The layers under lib/src, in order: a folder may import from itself and
/// from folders listed before it, never from one listed after it.
const _layers = [
  'parsing',
  'domain',
  'store_data',
  'rules',
  'config',
  'infrastructure',
  'application',
  'reporting',
  'cli',
];

/// Folders whose code never touches the file system or the network.
const _pure = {
  'parsing',
  'domain',
  'store_data',
  'rules',
  'config',
  'application',
  'reporting',
};

final _directive = RegExp(r"^(?:import|export)\s+'([^']+)'", multiLine: true);

Map<String, List<String>> _importsByFile() => {
  for (final file in Directory('lib/src').listSync(recursive: true))
    if (file is File && file.path.endsWith('.dart'))
      p.relative(file.path, from: 'lib/src'): [
        for (final m in _directive.allMatches(file.readAsStringSync()))
          m.group(1)!,
      ],
};

String? _layerOf(String relative) {
  final parts = p.split(relative);
  return parts.length > 1 && _layers.contains(parts.first) ? parts.first : null;
}

void main() {
  final imports = _importsByFile();

  test('every folder under lib/src is a known layer', () {
    final folders = {
      for (final file in imports.keys)
        if (p.split(file).length > 1) p.split(file).first,
    };
    expect(folders.difference(_layers.toSet()), isEmpty);
  });

  test('layers only import from the layers below them', () {
    final violations = <String>[];
    imports.forEach((file, uris) {
      final from = _layerOf(file);
      if (from == null) return;
      for (final uri in uris) {
        if (uri.startsWith('package:') || uri.startsWith('dart:')) continue;
        final target = p.normalize(p.join(p.dirname(file), uri));
        final to = _layerOf(target);
        if (to != null && _layers.indexOf(to) > _layers.indexOf(from)) {
          violations.add('$file imports $target');
        }
      }
    });
    expect(violations, isEmpty);
  });

  test('pure layers do no I/O', () {
    final violations = [
      for (final MapEntry(key: file, value: uris) in imports.entries)
        if (_pure.contains(_layerOf(file)))
          for (final uri in uris)
            if (uri == 'dart:io' || uri.startsWith('package:http'))
              '$file: $uri',
    ];
    expect(violations, isEmpty);
  });

  test('nothing in lib opens a network connection', () {
    final network = RegExp(
      r'\b(HttpClient|Socket|RawSocket|WebSocket|HttpServer)\b',
    );
    final hits = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            network.hasMatch(file.readAsStringSync()))
          file.path,
    ];
    expect(hits, isEmpty);
  });
}
