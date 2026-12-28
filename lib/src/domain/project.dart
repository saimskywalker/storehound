import 'package:yaml/yaml.dart';

import '../parsing/plist.dart';
import '../parsing/xml_tree.dart';

/// A file the project carries that could not be read, and why.
class FileProblem {
  /// Creates a problem record.
  const FileProblem(this.path, this.message, [this.line]);

  /// Project-relative path, `/`-separated.
  final String path;

  /// What is wrong with it.
  final String message;

  /// The 1-based line, when known.
  final int? line;
}

/// A parsed property list together with where it came from.
class PlistFile {
  /// Creates a record of a parsed property list.
  const PlistFile(this.path, this.root);

  /// Project-relative path, `/`-separated.
  final String path;

  /// The root dictionary.
  final PlistDict root;
}

/// A parsed XML document together with where it came from.
class XmlFile {
  /// Creates a record of a parsed XML document.
  const XmlFile(this.path, this.root);

  /// Project-relative path, `/`-separated.
  final String path;

  /// The root element.
  final XmlNode root;
}

/// A text file (Gradle scripts, Xcode project) together with where it came
/// from.
class TextFile {
  /// Creates a record of a text file.
  const TextFile(this.path, this.text);

  /// Project-relative path, `/`-separated.
  final String path;

  /// The file's contents.
  final String text;

  /// The 1-based line on which [match] starts.
  int lineOf(Match match) => lineAt(match.start);

  /// The 1-based line containing [offset].
  int lineAt(int offset) =>
      '\n'.allMatches(text.substring(0, offset.clamp(0, text.length))).length +
      1;
}

/// How a package arrived in the dependency graph, as `pubspec.lock` says.
enum DependencyKind {
  /// Listed under `dependencies:`.
  directMain,

  /// Listed under `dev_dependencies:`. Not linked into the app.
  directDev,

  /// Listed under `dependency_overrides:`.
  directOverridden,

  /// Pulled in by another package.
  transitive,
}

/// Paths a configuration can override. Every value is project-relative.
class ProjectPaths {
  /// Creates a set of path overrides; `null` means "use the default".
  const ProjectPaths({
    this.infoPlist,
    this.privacyManifest,
    this.entitlements,
    this.exportOptions,
    this.androidManifest,
    this.appGradle,
    this.arbDir,
  });

  /// `ios/Runner/Info.plist` by default.
  final String? infoPlist;

  /// `ios/Runner/PrivacyInfo.xcprivacy` by default.
  final String? privacyManifest;

  /// Every `*.entitlements` directly in `ios/Runner` by default.
  final List<String>? entitlements;

  /// Every `ExportOptions*.plist` found outside build output by default.
  final List<String>? exportOptions;

  /// `android/app/src/main/AndroidManifest.xml` by default.
  final String? androidManifest;

  /// `android/app/build.gradle.kts`, else `android/app/build.gradle`.
  final String? appGradle;

  /// `arb-dir` from `l10n.yaml`, else `lib/l10n`.
  final String? arbDir;
}

/// Everything the rules read from a Flutter project: a snapshot taken once,
/// before any rule runs.
///
/// Missing files are `null`; files that exist but cannot be parsed are also
/// `null` and are recorded in [problems], so a rule never has to tell the two
/// apart and an unreadable file is still reported exactly once.
///
/// The snapshot does no I/O of its own. `loadProject` builds one from disk;
/// tests and other tools can build one directly.
class Project {
  /// Creates a snapshot. Every collection defaults to empty.
  Project({
    required this.root,
    this.problems = const [],
    this.pubspec,
    this.lockedPackages,
    this.lockedVersions = const {},
    this.linkedPackagesNote,
    this.infoPlist,
    this.infoPlistPath = 'ios/Runner/Info.plist',
    this.privacyManifest,
    this.entitlements = const [],
    this.exportOptions = const [],
    this.xcodeProject,
    this.androidManifest,
    this.androidManifestPath = 'android/app/src/main/AndroidManifest.xml',
    this.appGradle,
    this.settingsGradle,
    this.rootGradle,
    this.androidStyles = const [],
    this.androidSources = const [],
    this.arbDir = 'lib/l10n',
    this.arbLocales = const {},
    this.lprojLocales = const {},
    this.hasIos = false,
    this.hasAndroid = false,
    this.flutterRoot,
    this.flutterGradleDefaults = const [],
  });

  /// Absolute, normalised project root.
  final String root;

  /// Files that exist but could not be read.
  final List<FileProblem> problems;

  /// `pubspec.yaml`, when present and readable.
  final YamlMap? pubspec;

  /// Packages from `pubspec.lock`, when present: name to how it was pulled in.
  /// For a pub workspace member, only the packages that member uses.
  final Map<String, DependencyKind>? lockedPackages;

  /// Versions from `pubspec.lock`, by package name.
  final Map<String, String> lockedVersions;

  /// Why [linkedPackages] may miss packages other packages pull in, for a
  /// person to read; `null` when it is not known to be incomplete. Set for a
  /// pub workspace member whose workspace could not be read.
  final String? linkedPackagesNote;

  /// `ios/Runner/Info.plist`.
  final PlistFile? infoPlist;

  /// Where [infoPlist] is read from (project-relative), whether or not it
  /// exists.
  final String infoPlistPath;

  /// The app's privacy manifest.
  final PlistFile? privacyManifest;

  /// Entitlements files, in path order.
  final List<PlistFile> entitlements;

  /// Export options property lists, in path order.
  final List<PlistFile> exportOptions;

  /// `ios/Runner.xcodeproj/project.pbxproj`.
  final TextFile? xcodeProject;

  /// The main Android manifest.
  final XmlFile? androidManifest;

  /// Where [androidManifest] is read from (project-relative), whether or not
  /// it exists.
  final String androidManifestPath;

  /// The app module's Gradle script.
  final TextFile? appGradle;

  /// `android/settings.gradle(.kts)`.
  final TextFile? settingsGradle;

  /// `android/build.gradle(.kts)`.
  final TextFile? rootGradle;

  /// `styles.xml` and `themes.xml` from every `res/values*` directory next to
  /// [androidManifest], in path order.
  final List<XmlFile> androidStyles;

  /// Kotlin and Java files in the `src` directory next to [appGradle], in
  /// path order.
  final List<TextFile> androidSources;

  /// The ARB directory (project-relative), whether or not it exists.
  final String arbDir;

  /// ARB files found in [arbDir]: project-relative path to locale.
  final Map<String, String> arbLocales;

  /// `.lproj` directory names directly in `ios/Runner`, without extension.
  final Set<String> lprojLocales;

  /// Whether the project has an `ios/` directory.
  final bool hasIos;

  /// Whether the project has an `android/` directory.
  final bool hasAndroid;

  /// The Flutter SDK root, from `.dart_tool/package_config.json`'s
  /// `flutterRoot` or the `FLUTTER_ROOT` environment variable.
  final String? flutterRoot;

  /// The Flutter SDK sources that may set `flutter.targetSdkVersion`, newest
  /// layout first; empty when [flutterRoot] is unknown. Each
  /// [TextFile.path] is relative to [flutterRoot].
  final List<TextFile> flutterGradleDefaults;

  /// Names of packages linked into the app: everything in `pubspec.lock`
  /// except direct dev dependencies, or — without a lock file — the
  /// `dependencies:` of `pubspec.yaml`.
  late final Set<String> linkedPackages = () {
    final lock = lockedPackages;
    if (lock != null) {
      return {
        for (final MapEntry(:key, :value) in lock.entries)
          if (value != DependencyKind.directDev) key,
      };
    }
    final deps = pubspec?['dependencies'];
    return deps is YamlMap ? deps.keys.whereType<String>().toSet() : <String>{};
  }();

  /// Whether [package] is linked into the app.
  bool links(String package) => linkedPackages.contains(package);

  /// Whether [package] is linked into the app as one of its own
  /// `dependencies:` rather than pulled in by another package. Without a lock
  /// file every linked package is direct.
  bool linksDirectly(String package) {
    if (!links(package)) return false;
    final kind = lockedPackages?[package];
    return kind == null || kind != DependencyKind.transitive;
  }
}
