import '../domain/finding.dart';
import '../domain/project.dart';
import '../domain/rule.dart';
import '../store_data/play_target_sdk.dart';

/// The app declares the `<queries>` its file picker resolves against.
class AndroidPickerQueriesRule extends Rule {
  /// Creates the rule.
  const AndroidPickerQueriesRule();

  @override
  String get id => 'android-picker-queries';

  @override
  String get title =>
      'File pickers have an OPEN_DOCUMENT <queries> entry in the manifest';

  @override
  RulePlatform get platform => RulePlatform.android;

  @override
  Severity get defaultSeverity => Severity.error;

  @override
  String get why =>
      'Since Android 11, `resolveActivity` only sees packages the app has '
      'declared visibility of. `file_picker` checks that call before '
      'launching, and for `FileType.any` and `FileType.custom` it launches '
      '`ACTION_OPEN_DOCUMENT` — while its own manifest only declares '
      '`GET_CONTENT`. On ROMs whose documents provider is not automatically '
      'visible the picker never opens and the plugin reports that no file '
      'manager exists. It builds, it passes every emulator test, and it is a '
      'permanent failure on the affected devices. Adding a storage permission '
      'does not help: no file was ever read. `android_file_picker` 2.1.2, '
      'which `file_picker` 13.3.1 and later require, declares the query '
      'itself, so the rule passes when pubspec.lock has it.';

  @override
  String get fix =>
      'Upgrade to `file_picker` 13.3.1 or later, or add to '
      'AndroidManifest.xml, as a child of <manifest>:\n'
      '  <queries>\n'
      '    <intent>\n'
      '      <action android:name="android.intent.action.OPEN_DOCUMENT" />\n'
      '      <category android:name="android.intent.category.OPENABLE" />\n'
      '      <data android:mimeType="*/*" />\n'
      '    </intent>\n'
      '  </queries>\n'
      'Keep the mimeType `*/*`: the extension filter travels in an extra that '
      'intent resolution never reads.';

  @override
  List<String> get docs => const [
    'https://developer.android.com/training/package-visibility',
    'https://developer.android.com/training/package-visibility/declaring',
    'https://developer.android.com/reference/android/content/Intent#ACTION_OPEN_DOCUMENT',
    'https://pub.dev/packages/android_file_picker/changelog#212',
  ];

  @override
  Set<String> get optionKeys => const {'plugins'};

  @override
  String? validateOptions(Map<String, Object?> options) =>
      OptionChecks.stringList('plugins', options['plugins']);

  static const _action = 'android.intent.action.OPEN_DOCUMENT';

  @override
  Iterable<Finding> check(RuleContext context) sync* {
    final project = context.project;
    final manifest = project.androidManifest;
    if (manifest == null) return;
    final android = project.lockedVersions['android_file_picker'];
    final fixed =
        android != null &&
        !Android16KbPageSizeRule._older(
          android.split(RegExp('[-+]')).first,
          const [2, 1, 2],
        );
    final plugins = [
      if (!fixed) 'file_picker',
      ...(context.options['plugins'] as List? ?? const []).cast<String>(),
    ].where(project.links).toList();
    if (plugins.isEmpty) return;
    final queries = manifest.root.elements('queries').toList();
    final intents = [
      for (final q in queries)
        for (final intent in q.elements('intent'))
          if (intent
              .elements('action')
              .any((a) => a.attributes['android:name'] == _action))
            intent,
    ];
    if (intents.isEmpty) {
      yield finding(
        '${plugins.join(', ')} ${plugins.length == 1 ? 'is' : 'are'} linked, '
        'but no <queries> <intent> declares `$_action`.',
        path: manifest.path,
        line: queries.isEmpty ? manifest.root.line : queries.first.line,
      );
      return;
    }
    final typed = intents.any(
      (i) => i
          .elements('data')
          .any((d) => d.attributes.containsKey('android:mimeType')),
    );
    if (!typed) {
      yield finding(
        'The `$_action` query has no <data android:mimeType="*/*"/>, so it '
        'does not match the typed intent the picker sends.',
        path: manifest.path,
        line: intents.first.line,
        severity: Severity.warning,
      );
    }
  }
}

/// A resolved `targetSdk` and where it came from.
class ResolvedTargetSdk {
  /// Creates a resolution result.
  const ResolvedTargetSdk(this.value, this.source, {this.path, this.line});

  /// The API level, or `null` when it could not be determined.
  final int? value;

  /// Human-readable description of where [value] came from, or why not.
  final String source;

  /// The file the declaration is in.
  final String? path;

  /// The line of the declaration.
  final int? line;
}

final _literalTarget = RegExp(
  r'targetSdk(?:Version)?\s*(?:=\s*|\(\s*|\s+)(\d+)',
);
final _flutterTarget = RegExp(
  r'targetSdk(?:Version)?\s*(?:=\s*|\(\s*|\s+)flutter\.targetSdkVersion',
);
final _flutterDefault = RegExp(r'targetSdkVersion\s*(?::\s*Int\s*)?=\s*(\d+)');

/// [source] (Gradle, Kotlin or Java) with `//` and `/* */` comments replaced by
/// spaces, line breaks kept, so a match's offset still gives its line in the
/// original. A commented-out `targetSdk = 34` must not count.
String _withoutComments(String source) {
  final out = StringBuffer();
  var i = 0;
  while (i < source.length) {
    final c = source[i];
    if (c == '"' || c == "'") {
      final start = i++;
      while (i < source.length && source[i] != c && source[i] != '\n') {
        if (source[i] == '\\') i++;
        i++;
      }
      i = i < source.length && source[i] == c ? i + 1 : i;
      out.write(source.substring(start, i.clamp(0, source.length)));
    } else if (source.startsWith('//', i)) {
      final end = source.indexOf('\n', i);
      final stop = end == -1 ? source.length : end;
      out.write(' ' * (stop - i));
      i = stop;
    } else if (source.startsWith('/*', i)) {
      final end = source.indexOf('*/', i + 2);
      final stop = end == -1 ? source.length : end + 2;
      out.write(source.substring(i, stop).replaceAll(RegExp(r'[^\n]'), ' '));
      i = stop;
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

/// Works out the app's `targetSdk` from its Gradle script, following
/// `flutter.targetSdkVersion` into the Flutter SDK when it can.
ResolvedTargetSdk resolveTargetSdk(Project project) {
  final gradle = project.appGradle;
  if (gradle == null) {
    return const ResolvedTargetSdk(null, 'no android/app Gradle script');
  }
  final code = _withoutComments(gradle.text);
  final literal = _literalTarget.firstMatch(code);
  if (literal != null) {
    final value = int.tryParse(literal.group(1)!);
    return ResolvedTargetSdk(
      value,
      value == null
          ? '${gradle.path} declares a targetSdk too large to be an API level'
          : gradle.path,
      path: gradle.path,
      line: gradle.lineOf(literal),
    );
  }
  final viaFlutter = _flutterTarget.firstMatch(code);
  if (viaFlutter == null) {
    return ResolvedTargetSdk(
      null,
      'no targetSdk declaration found in ${gradle.path}',
      path: gradle.path,
    );
  }
  final line = gradle.lineOf(viaFlutter);
  for (final defaults in project.flutterGradleDefaults) {
    final value = int.tryParse(
      _flutterDefault.firstMatch(defaults.text)?.group(1) ?? '',
    );
    if (value != null) {
      // The SDK path is left out on purpose: it would put the user's home
      // directory into reports that end up in CI artifacts and PR comments.
      return ResolvedTargetSdk(
        value,
        'flutter.targetSdkVersion from the Flutter SDK',
        path: gradle.path,
        line: line,
      );
    }
  }
  return ResolvedTargetSdk(
    null,
    '${gradle.path} uses flutter.targetSdkVersion and the Flutter SDK could '
    'not be located (run `flutter pub get` or set FLUTTER_ROOT)',
    path: gradle.path,
    line: line,
  );
}

/// `targetSdk` meets Google Play's current requirement.
class AndroidTargetSdkRule extends Rule {
  /// Creates the rule.
  const AndroidTargetSdkRule();

  @override
  String get id => 'android-target-sdk';

  @override
  String get title => "targetSdk meets Google Play's current deadline";

  @override
  RulePlatform get platform => RulePlatform.android;

  @override
  Severity get defaultSeverity => Severity.error;

  @override
  String get why =>
      'Each year Google Play raises the minimum target API level for new apps '
      'and app updates. After the deadline the Play Console refuses to '
      'publish an update that targets an older level — usually discovered '
      'during an urgent fix, when the target bump (with its behaviour '
      'changes) is the last thing anyone wants to ship.';

  @override
  String get fix =>
      'Raise `targetSdk` in android/app/build.gradle(.kts), or upgrade '
      'Flutter if it comes from `flutter.targetSdkVersion`, and test the '
      "behaviour changes listed for that API level. Use this rule's "
      '`deadlines` option to add a newly announced deadline or an extension '
      'Google granted you, `warn_days` to change how early you are warned, '
      'and `target_sdk` to state the value when it cannot be detected.';

  @override
  List<String> get docs => const [
    'https://developer.android.com/google/play/requirements/target-sdk',
    'https://support.google.com/googleplay/android-developer/answer/11926878',
  ];

  @override
  Set<String> get optionKeys => const {'target_sdk', 'deadlines', 'warn_days'};

  @override
  String? validateOptions(Map<String, Object?> options) {
    if (options.containsKey('target_sdk') && options['target_sdk'] is! int) {
      return '`target_sdk` must be an integer API level';
    }
    if (options.containsKey('warn_days')) {
      final days = options['warn_days'];
      if (days is! int || days < 0) {
        return '`warn_days` must be a non-negative integer';
      }
    }
    if (options.containsKey('deadlines')) {
      final rows = options['deadlines'];
      if (rows is! List) return '`deadlines` must be a list';
      for (final row in rows) {
        if (row is! Map ||
            row['api'] is! int ||
            row['from'] == null ||
            OptionChecks.calendarDate(row['from']) == null) {
          return 'each `deadlines` entry needs `api` (integer) and `from` '
              '(YYYY-MM-DD)';
        }
      }
    }
    return null;
  }

  /// The effective deadline table for [options], oldest first.
  static List<TargetSdkDeadline> deadlines(Map<String, Object?> options) {
    final byApi = {for (final d in builtInTargetSdkDeadlines) d.apiLevel: d};
    for (final row
        in (options['deadlines'] as List? ?? const [])
            .cast<Map<Object?, Object?>>()) {
      final api = row['api'] as int;
      final from = OptionChecks.calendarDate(row['from'])!;
      byApi[api] = TargetSdkDeadline(
        api,
        DateTime.utc(from.year, from.month, from.day),
      );
    }
    return byApi.values.toList()..sort((a, b) => a.from.compareTo(b.from));
  }

  static String _date(DateTime d) => d.toIso8601String().substring(0, 10);

  @override
  Iterable<Finding> check(RuleContext context) sync* {
    final project = context.project;
    if (project.appGradle == null && project.androidManifest == null) return;
    final override = context.options['target_sdk'] as int?;
    final resolved = override != null
        ? ResolvedTargetSdk(override, 'the `target_sdk` option')
        : resolveTargetSdk(project);
    final target = resolved.value;
    if (target == null) {
      yield finding(
        'Could not determine targetSdk: ${resolved.source}. Set the '
        '`target_sdk` option to check it against the Play deadline.',
        path: resolved.path,
        line: resolved.line,
        severity: Severity.info,
      );
      return;
    }
    final today = context.today;
    final table = deadlines(context.options);
    TargetSdkDeadline? current;
    TargetSdkDeadline? next;
    for (final row in table) {
      if (!row.from.isAfter(today)) {
        if (current == null || row.apiLevel > current.apiLevel) current = row;
      } else {
        next ??= row;
      }
    }
    if (current != null && target < current.apiLevel) {
      yield finding(
        'targetSdk is $target (${resolved.source}), but since '
        '${_date(current.from)} Google Play requires at least '
        '${current.apiLevel} for new apps and updates.',
        path: resolved.path,
        line: resolved.line,
      );
      return;
    }
    final warnDays = context.options['warn_days'] as int? ?? 120;
    if (next != null &&
        target < next.apiLevel &&
        next.from.difference(today).inDays <= warnDays) {
      yield finding(
        'targetSdk is $target; from ${_date(next.from)} '
        '(${next.from.difference(today).inDays} days) Google Play requires '
        '${next.apiLevel}.',
        path: resolved.path,
        line: resolved.line,
        severity: Severity.warning,
      );
    }
  }
}

/// The Android build packages native libraries for 16 KB memory pages.
class Android16KbPageSizeRule extends Rule {
  /// Creates the rule.
  const Android16KbPageSizeRule();

  @override
  String get id => 'android-16kb-page-size';

  @override
  String get title => 'The build toolchain supports 16 KB page sizes';

  @override
  RulePlatform get platform => RulePlatform.android;

  @override
  Severity get defaultSeverity => Severity.warning;

  // Policy text follows the "Google Play compatibility requirement" section of
  // https://developer.android.com/guide/practices/page-sizes (last updated
  // 2026-09-16) and the announcement at
  // https://android-developers.googleblog.com/2025/05/prepare-play-apps-for-devices-with-16kb-page-size.html.
  // The AGP 8.5.1 and NDK r28 thresholds come from the same guide's "Update
  // the packaging of your shared libraries" and "Compile your app using 16 KB
  // ELF alignment" sections.
  @override
  String get why =>
      'Google Play requires apps that target Android 15 (API level 35) or '
      'higher to support 16 KB memory page sizes on 64-bit devices; the '
      'requirement was announced for new apps and updates submitted from '
      '1 November 2025, and from 1 February 2027 an app update without '
      '16 KB support cannot be released. Uncompressed native libraries must '
      'be 16 KB zip-aligned in the APK/AAB, which needs Android Gradle Plugin '
      '8.5.1 or later; with older versions an app built from a bundle in '
      'Play may not install on 16 KB devices.';

  @override
  String get fix =>
      'Upgrade the Android Gradle Plugin to 8.5.1 or later (in '
      'android/settings.gradle(.kts)); if that is impossible, set '
      '`packaging.jniLibs.useLegacyPackaging = true` (on AGP 8.0 or older, '
      'also `android.bundle.enableUncompressedNativeLibs = false` in '
      'android/gradle.properties). Projects with their own '
      'C/C++ code also need NDK r28+ (or the 16 KB linker flag). Source '
      'checks cannot see prebuilt `.so` files inside plugins: verify the '
      'built bundle with alignmint 1.3.0 or newer '
      '(https://github.com/saimskywalker/alignmint), the first version that '
      'judges compressed native libraries correctly, or the '
      '`check_elf_alignment.sh` script from the Android documentation.';

  @override
  List<String> get docs => const [
    'https://developer.android.com/guide/practices/page-sizes#google-play-compatibility-requirement',
    'https://android-developers.googleblog.com/2025/05/prepare-play-apps-for-devices-with-16kb-page-size.html',
  ];

  static final _pluginsDsl = RegExp(
    r'''com\.android\.application["']?\s*\)?\s+version\s+["']([\d.]+)["']''',
  );
  static final _classpath = RegExp(
    r'''com\.android\.tools\.build:gradle:([\d.]+)''',
  );
  static final _legacyPackaging = RegExp(r'useLegacyPackaging\s*(?:=\s*)?true');
  static final _ndk = RegExp(r'''ndkVersion\s*(?:=\s*)?["'](\d+)\.''');

  static bool _older(String version, List<int> than) {
    final parts = version.split('.').map(int.tryParse).toList();
    for (var i = 0; i < than.length; i++) {
      final v = i < parts.length ? (parts[i] ?? 0) : 0;
      if (v != than[i]) return v < than[i];
    }
    return false;
  }

  @override
  Iterable<Finding> check(RuleContext context) sync* {
    final project = context.project;
    final app = project.appGradle;
    if (app == null) return;
    final target = resolveTargetSdk(project).value;
    if (target != null && target < 35) return;

    TextFile? agpFile;
    Match? agp;
    for (final (file, pattern) in [
      (project.settingsGradle, _pluginsDsl),
      (project.rootGradle, _classpath),
    ]) {
      final match = file == null
          ? null
          : pattern.firstMatch(_withoutComments(file.text));
      if (match != null) {
        agpFile = file;
        agp = match;
        break;
      }
    }
    final appCode = _withoutComments(app.text);
    if (agp != null &&
        _older(agp.group(1)!, const [8, 5, 1]) &&
        !_legacyPackaging.hasMatch(appCode)) {
      yield finding(
        'Android Gradle Plugin ${agp.group(1)} is older than 8.5.1, the '
        'version needed to 16 KB zip-align uncompressed native libraries.',
        path: agpFile!.path,
        line: agpFile.lineOf(agp),
      );
    }
    final ndk = _ndk.firstMatch(appCode);
    if (ndk != null &&
        (int.tryParse(ndk.group(1)!) ?? 28) < 28 &&
        appCode.contains('externalNativeBuild')) {
      yield finding(
        'NDK ${ndk.group(1)} does not produce 16 KB-aligned libraries by '
        'default, and this module builds its own native code.',
        path: app.path,
        line: app.lineOf(ndk),
      );
    }
  }
}

/// The app does not rely on the edge-to-edge opt-out or on the system bar
/// colour APIs that Android 15 deprecated.
class AndroidEdgeToEdgeRule extends Rule {
  /// Creates the rule.
  const AndroidEdgeToEdgeRule();

  @override
  String get id => 'android-edge-to-edge';

  @override
  String get title =>
      'The app does not opt out of edge-to-edge or set system bar colours';

  @override
  RulePlatform get platform => RulePlatform.android;

  @override
  Severity get defaultSeverity => Severity.warning;

  // The behaviour follows "Edge-to-edge enforcement" and "Deprecated APIs" in
  // https://developer.android.com/about/versions/15/behavior-changes-15,
  // "Edge to edge opt-out going away" in
  // https://developer.android.com/about/versions/16/behavior-changes-16 and
  // Flutter's migration guide, all linked under `docs`.
  @override
  String get why =>
      'Android 15 draws an app that targets API level 35 edge-to-edge, behind '
      'the status and navigation bars. '
      '`android:windowOptOutEdgeToEdgeEnforcement` turned that off, but once '
      'the app targets API level 36 it is disabled on Android 16 devices, so '
      'content the opt-out kept clear of the bars ends up under them; '
      "Flutter's migration guide adds that it might crash the app there. "
      '`Window.setStatusBarColor`, `setNavigationBarColor` and '
      '`setNavigationBarDividerColor` are deprecated since API level 35, and '
      'Play Console lists them under "Your app uses deprecated APIs or '
      'parameters for edge-to-edge". This rule only reports what your own '
      'project can fix. The Flutter engine calls the same methods '
      '(`io.flutter.plugin.platform.PlatformPlugin`), and "Edge-to-edge may '
      'not display for all users" can also come from the engine '
      '(flutter/flutter#192921): those notices can stay after this rule '
      'passes, and nothing in your project removes them.';

  @override
  String get fix =>
      'Remove `android:windowOptOutEdgeToEdgeEnforcement` from the styles and '
      'keep content clear of the bars in Flutter, with `SafeArea`, `Scaffold` '
      'or `MediaQuery.paddingOf`. To keep the opt-out on Android 15 devices a '
      'little longer, define the same styles without it in '
      'res/values-v36/styles.xml (and res/values-night-v36/styles.xml). '
      'Remove calls that set bar colours and draw the colour behind the bars '
      'in Flutter instead; for edge-to-edge on older Android versions call '
      '`SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)`, or '
      '`enableEdgeToEdge()` in an activity that extends '
      '`FlutterFragmentActivity`.';

  @override
  List<String> get docs => const [
    'https://developer.android.com/about/versions/16/behavior-changes-16#edge-to-edge',
    'https://developer.android.com/about/versions/15/behavior-changes-15#edge-to-edge',
    'https://developer.android.com/reference/android/R.attr#windowOptOutEdgeToEdgeEnforcement',
    'https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge',
    'https://github.com/flutter/flutter/issues/192921',
  ];

  static const _optOut = 'android:windowOptOutEdgeToEdgeEnforcement';

  static final _versionQualifier = RegExp(r'^v(\d+)$');

  /// A call or Kotlin property assignment on a window: `window.statusBarColor
  /// = …`, `getWindow().setStatusBarColor(…)`.
  static final _barColor = RegExp(
    r'\b(?:window|getWindow\s*\(\s*\))\s*(?:\?|!!)?\s*\.\s*(?:'
    r'set(StatusBar|NavigationBarDivider|NavigationBar)Color\s*\(|'
    r'(statusBar|navigationBarDivider|navigationBar)Color\s*=(?!=))',
  );

  /// The qualifiers of [path]'s `values*` directory without the platform
  /// version, and that version (0 when there is none).
  static (String, int) _qualifiers(String path) {
    final parts = path.split('/');
    final names = parts[parts.length - 2].split('-');
    final version = _versionQualifier.firstMatch(names.last);
    if (version == null) return (names.join('-'), 0);
    return (
      names.take(names.length - 1).join('-'),
      int.tryParse(version.group(1)!) ?? 0,
    );
  }

  @override
  Iterable<Finding> check(RuleContext context) sync* {
    final project = context.project;
    final target = resolveTargetSdk(project).value;
    if (target == null || target < 35) return;

    // Per qualifiers and style name, the highest platform version up to
    // `target` that defines the style: the one a device on that version uses.
    final effective = <(String, String?), int>{};
    for (final file in project.androidStyles) {
      final (qualifiers, version) = _qualifiers(file.path);
      if (version > target) continue;
      for (final style in file.root.elements('style')) {
        final key = (qualifiers, style.attributes['name']);
        if (version >= (effective[key] ?? 0)) effective[key] = version;
      }
    }
    for (final file in project.androidStyles) {
      final (qualifiers, version) = _qualifiers(file.path);
      final optOuts = [
        for (final style in file.root.elements('style'))
          if (effective[(qualifiers, style.attributes['name'])] == version)
            for (final item in style.elements('item'))
              if (item.attributes['name'] == _optOut &&
                  item.text.trim().toLowerCase() == 'true')
                (style.attributes['name'], item.line),
      ];
      if (optOuts.isEmpty) continue;
      final styles = [for (final (name, _) in optOuts) '`$name`'].join(', ');
      yield finding(
        target >= 36
            ? '`$_optOut` (in $styles) is ignored on Android 16 and later '
                  'because targetSdk is $target; the app is drawn '
                  'edge-to-edge there.'
            : '`$_optOut` (in $styles) is a temporary opt-out: it is ignored '
                  'on Android 16 and later once targetSdk is 36, which Google '
                  "Play's target API deadline asks for (see "
                  '`android-target-sdk`).',
        path: file.path,
        line: optOuts.first.$2,
        severity: target >= 36 ? null : Severity.info,
      );
    }

    for (final source in project.androidSources) {
      final matches = _barColor
          .allMatches(_withoutComments(source.text))
          .toList();
      if (matches.isEmpty) continue;
      final methods = {
        for (final m in matches)
          if (m.group(1) ?? m.group(2) case final name?)
            '`Window.set${name[0].toUpperCase()}${name.substring(1)}Color`',
      };
      yield finding(
        'Calls ${methods.join(', ')}, deprecated since Android 15 (API level '
        '35). Play Console reports such calls as "deprecated APIs or '
        'parameters for edge-to-edge"; these are in your project, unlike the '
        "ones it lists for the Flutter engine's `PlatformPlugin`.",
        path: source.path,
        line: source.lineOf(matches.first),
        severity: Severity.info,
      );
    }
  }
}
