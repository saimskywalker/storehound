# Changelog

## 1.0.0

The flags, the rule ids and the `storehound.yaml` keys are unchanged. See "Upgrading to 1.0" in the README for the short version.

### Breaking

- `imaji_store_preflight.yaml` is no longer read. When it is the only
  configuration file, the run stops with exit code 2 and asks you to rename
  it, instead of dropping its `ignore:` entries without a word.
- The `imaji_store_preflight` executable is removed. Run `storehound`.
- The GitHub Action moves to `saimskywalker/storehound@v1`.
- `paths:` values must be relative, use `/`, and stay inside the project. An
  absolute path or one with `..` is a configuration error (exit code 2).
- The JSON report's `projectRoot` is now relative to the working directory
  (`.` or, for example, `apps/my_app`) instead of an absolute path.
- A `storehound.yaml` in the project must be a regular file inside it, up to
  8 MB. A link that leaves the project was followed, and an error message
  could quote the file behind it; a broken link was ignored. Both now stop the
  run with exit code 2. To share a file between projects, name it with
  `--config`.
- `storehound release` stops with exit code 2: the word is reserved for a
  future command. Check a folder with that name with `--project release` or
  `./release`.
- Library: `Project` is a read-only snapshot with no I/O. `Project.load` is
  replaced by `loadProject`, and `PreflightConfig.load` by `loadConfigFile`
  (or `resolveConfig`, which also finds the file the way the command line
  does). The source tree is layered (`domain`, `parsing`, `store_data`,
  `rules`, `config`, `infrastructure`, `application`, `reporting`, `cli`);
  import `package:storehound/storehound.dart`, not files under `src/`.

### Added

- Rule `android-edge-to-edge`: warns about
  `windowOptOutEdgeToEdgeEnforcement` with `targetSdk` 36 or higher, where
  Android 16 ignores it, and notes it at 35. It also notes your own calls to
  the system bar colour methods Android 15 deprecated, and says which Play
  Console notices come from the Flutter engine instead.
- `Project.androidStyles` and `Project.androidSources`, which that rule reads,
  `Project.lockedVersions` and `Project.linkedPackagesNote`.
- `checkProject` runs the rules on a `Project` snapshot with no I/O, so a
  custom rule can be tested without fixture files. `runPreflight` is
  `loadProject` followed by `checkProject`.
- The plist and XML value types (`PlistDict`, `PlistString`, `XmlNode`, ...)
  are exported, so a custom rule can name them.
- `PreflightConfig.withFailOn` and `OptionChecks.calendarDate`.
- `purpose-string-missing` knows the photo library key of `gal` (a warning:
  needed to save to an album or on iOS 13) and of `mobile_scanner` (only next
  to `image_picker`, whose gallery its README means).

- JSON report: `exitCode`, and `id` in every finding. `rule` stays and has the
  same value. The [schema policy](doc/configuration.md#json-report) is written
  down: new fields can appear without a new `schemaVersion`, so ignore fields
  you do not know.
- `PreflightReport.exitCode`.

### Fixed

- A folder in the project that cannot be entered is one `unreadable-file`
  error. Before, the run crashed (exit 255), or passed as if the files in it
  did not exist. A project folder that cannot be entered exits 2.
- A `package_config.json` or `storehound.yaml` that is a pipe or a device no
  longer hangs the run.
- A `paths:` value that points at a file that does not exist is now an
  `unreadable-file` error. Before, the rules that needed the file were
  skipped and the run passed.
- Files reached through a symbolic link that leads outside the project are
  not read; neither are special files (FIFOs, devices) or files over 8 MB.
  Each is reported as an `unreadable-file` error.
- No more crashes (exit 255) on a non-UTF-8 ARB file,
  `package_config.json` or `storehound.yaml`, on a directory that cannot be
  listed, on a `targetSdk` or `ndkVersion` too large for an integer, or on a
  property list nested thousands of levels deep (XML nesting is capped at
  256 levels).
- `--today` and `deadlines[].from` accept only real `YYYY-MM-DD` dates;
  `2026-13-45` was rolled over to a date in 2027.
- A pub workspace member has no `pubspec.lock`, so plugins that other packages
  pull in were missed without a word. They are now read from the workspace's
  lock file and package graph, without the plugins of other members. When
  `flutter pub get` has not run, a note on stderr says what was not checked.
- `android-picker-queries` no longer reports `file_picker` when
  `pubspec.lock` has `android_file_picker` 2.1.2 or newer (`file_picker`
  13.3.1 and later), which declares the `OPEN_DOCUMENT` query itself.
- `purpose-string-quality` no longer reports a purpose string in a script
  other than Latin (Japanese, Cyrillic, Arabic, ...) as an error. Its word
  lists are English, so every such string "only restated the permission", even
  one listed under `linked_only`.
- `purpose-string-quality` looks for an example ("for example", "such as") only
  in text it recognises as English, or when `extra_example_markers` is set. A
  good string in Indonesian, Spanish or German no longer "gives no example".
  In other languages a string with few but long words is not too short.
- A YAML option that uses aliases to expand to more than 10,000 values is a
  configuration error instead of using gigabytes of memory.
- A project folder whose name starts with `..` (like `..apps`) keeps its
  path prefix in reports.
- SARIF locations are percent-encoded, as the format requires. A space, `#`,
  `%` or non-ASCII character in a path could make code scanning miss the file.

### Security and privacy

- Reports no longer contain the Flutter SDK location: the
  `android-target-sdk` message says "from the Flutter SDK" without the path,
  which usually included the user's home directory.
- Reports and error messages break up text that GitHub Actions would run as a
  workflow command: `::error::`, `::add-mask::`, ... at the start of a line,
  and the older `##[error]` form anywhere in a line. A purpose string or file
  name in a pull request could otherwise add fake annotations or hide log
  output. JSON and SARIF write `##[` with a `\u0023` escape and decode to the
  original text.
- Markdown reports escape `@mentions`, links and images in quoted values, so
  a pull request comment cannot ping people or load remote images.
- The GitHub Action installs its dependencies from the committed
  `pubspec.lock` (`dart pub get --enforce-lockfile`).
- The `PR rules` workflow prints the file names and lines it quotes from a
  pull request with workflow commands stopped, so a file named
  `::error::...` can no longer add annotations or change the job.
- `test/architecture_test.dart` fails if code outside the loader and the
  command line touches the file system, or if anything opens a network
  connection.
- README and SECURITY.md describe what storehound reads, writes and sends
  (nothing).

### Docs

- README rewritten: contents, severity labels, rules grouped by store,
  configuration and output format overviews, "Your data", and upgrade notes.
- `doc/pr-comment.md` installed a version that does not exist (`^0.3.0`).
- `doc/configuration.md`: the library layers and their entry points.

## 0.2.2

- A composite GitHub Action (`uses: saimskywalker/storehound@v0`): annotations,
  a job summary, the JSON report as the `storehound-report` artifact and, with
  `sarif: true`, a code scanning upload that cannot fail the job. Inputs:
  `project`, `fail-on`, `version`, `sarif`, `artifact-name`.
- A pre-commit hook, `storehound`, that runs when a store-facing file changes.
- `doc/pr-comment.md`: a recipe for posting the Markdown report as a pull
  request comment.
- `--format markdown` writes the first 50 findings, most severe first, and
  how to fix them, for `$GITHUB_STEP_SUMMARY` or a pull request comment.
- `--format github` prints findings as workflow commands, which GitHub shows
  as annotations: most severe first, at most 10 of each kind, then one notice
  with the number left out. Findings without a file point at `pubspec.yaml`.
- The `android-16kb-page-size` fix text asks for alignmint 1.3.0 or newer,
  the first version that judges compressed native libraries correctly.

## 0.2.1

- The `android-16kb-page-size` fix text and the FAQ link the ELF alignment
  check by its current name, alignmint.
- Project checks: app-specific pins under `checks:` in `storehound.yaml`, for
  `Info.plist` keys (with nested keys) and `AndroidManifest.xml` attributes,
  with the operators `exists`, `absent`, `equals`, `absent_or_equals`,
  `not_equals`, `contains`, `none_of` and `matches`. Each check needs a
  `reason`, defaults to `error`, and is reported in text, JSON and SARIF as
  `check:<name>` with the file and line of the value (or of its parent when
  it is missing). `ignore`, `rules` and `--explain check:<name>` accept it.
  A mistake in a check is a configuration error with its line (exit code 2).
- The production-shaped fixture pins five values with `checks:`.
- `--list-rules` also lists the project checks from the configuration file,
  with their severity and reason.
- `purpose-string-missing` gives each built-in plugin key a level, with a
  link to the plugin README section it comes from (table in
  `doc/rules.md`). A missing required key is still an error; a missing
  conditional key is a warning that states the condition. image_picker's
  `NSMicrophoneUsageDescription` is conditional ("only if you record video"),
  so an image_picker app without it now gets a warning instead of an error.
  `purpose-string-quality` accepts a "not used" string for a conditional key.
- The `rejected_app` fixture links `local_auth` without
  `NSFaceIDUsageDescription`, so it misses one required and one conditional
  key.
- The `--output` summary on stderr says "1 error" and "1 warning" instead of
  "1 errors" and "1 warnings".

## 0.2.0

Renamed from imaji_store_preflight. Same rules and CLI; the command is now
`storehound`.

- The configuration file is `storehound.yaml`. An existing
  `imaji_store_preflight.yaml` is still read when `storehound.yaml` is absent,
  with a note to rename it.
- `dart pub global activate storehound` also installs an
  `imaji_store_preflight` command for this release only; it will be removed
  in the next minor release.
- The library import is `package:storehound/storehound.dart`.
- Reports name the tool `storehound`: the text summary, JSON `tool.name`, and
  the SARIF driver `name` and `informationUri`.
- `push-entitlement` reads `CODE_SIGN_ENTITLEMENTS` from the Xcode project
  when Debug and Release sign with different entitlements files: a Release
  file without `aps-environment` is reported even when the Debug file has
  it, and so is a project where only Debug configurations sign with
  entitlements.
- `android-target-sdk` and `android-16kb-page-size` ignore commented-out
  lines in Gradle scripts, so `// targetSdk = 34` above the real value is no
  longer reported.
- A production-shaped test fixture (flavors, SwiftPM only, AGP 9, Debug and
  Release entitlements, a large commented `Info.plist`) that CI checks with
  `--fail-on info`.
- `purpose-string-missing` reports keys for protected APIs that a bundled
  native SDK only references (ITMS-90683 is a static check), listed with the
  new `linked_by_plugin` option or the new `linkedApiReferences` table (empty
  until a row has binary evidence). A CoreLocation reference asks for both
  `NSLocationWhenInUseUsageDescription` and
  `NSLocationAlwaysAndWhenInUseUsageDescription`.
- `purpose-string-quality` accepts an honest "not used" string (says the app
  does not use the resource and why the key is present) without an example,
  recognised by its wording (`extra_unused_markers` adds phrases) or listed
  under the new `linked_only` option. Such a string is an error while a plugin
  that requests the permission is a direct dependency, and a warning when that
  plugin is transitive. "Not used." on its own is still an error.

## 0.1.2

- pubspec description mentions entitlements and CI.
- README: a GitHub Actions job with SARIF upload and the exit codes, so the
  CI setup is on the pub.dev page; the Actions example uses
  `actions/checkout@v6` and `github/codeql-action/upload-sarif@v4`.

## 0.1.1

Documentation and rule text only; no rule logic or CLI behaviour changes.

- `android-16kb-page-size` states Google Play's 16 KB requirement as the
  Android page-sizes guide now does: apps targeting Android 15 (API level 35)
  or higher must support 16 KB pages on 64-bit devices, and from
  1 February 2027 an update without that support cannot be released. The old
  text said bundles have been refused at upload since 1 November 2025; that
  date is the requirement's announced start, not a release block. The rule's
  docs link now points at the guide's "Google Play compatibility requirement"
  section and the announcement post; the AGP finding no longer claims older
  versions align to 4 KB, and the fix adds the AGP 8.0-and-older
  `android.bundle.enableUncompressedNativeLibs = false` step from the guide.

- README: pub.dev version and pub points badges; install pinned to
  `^0.1.0`; the GitHub Actions example activates `^0.1.0` and explains that a
  Dart-only runner cannot resolve `flutter.targetSdkVersion`.
- README rule table corrected against the code: `background-modes-justified`
  wants an `allow` justification for every mode (a linked plugin only lowers
  the finding to a warning); `export-options-build-number` checks App Store
  Connect export methods only; `android-16kb-page-size` is skipped below
  `targetSdk` 35; `privacy-manifest-present`,
  `tracking-usage-description`, `purpose-string-missing` and
  `push-entitlement` list what they actually check.
- README command line: `--version` and `--help` listed, every exit-code `2`
  case named, and the example summary line matches a real run.
- CONTRIBUTING: the CI commands listed as CI runs them.

## 0.1.0

First release.

- Rules engine with per-rule enable/disable (a reason is required), severity
  overrides, rule options and `ignore` entries (a reason is required);
  configuration in `imaji_store_preflight.yaml`, validated with line numbers.
- Text (with why/fix per rule), JSON (`schemaVersion: 1`) and SARIF 2.1.0
  output; exit codes 0 / 1 / 2; `--fail-on`, `--today`, `--list-rules`,
  `--explain`.
- XML property list reader with line tracking; binary plists are refused with
  a `plutil` conversion hint.
- iOS rules: `privacy-manifest-present`, `privacy-manifest-values`,
  `privacy-manifest-tracking`, `privacy-manifest-sdk-data`,
  `tracking-usage-description`, `purpose-string-missing`,
  `purpose-string-quality`, `background-modes-justified`,
  `export-options-build-number`, `bundle-localizations`, `push-entitlement`.
- Android rules: `android-picker-queries`, `android-target-sdk` (dated Play
  deadline table, follows `flutter.targetSdkVersion` into the Flutter SDK),
  `android-16kb-page-size`.
- `unreadable-file` for configuration files that cannot be parsed.
