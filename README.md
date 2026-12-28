# storehound

**Catch the configuration mistakes that get App Store and Google Play builds
refused, before you upload.**

One Dart command reads your Flutter app's `Info.plist`, privacy manifest,
entitlements, export options, Gradle scripts and `AndroidManifest.xml`, and
fails CI when something in them would cost you a review cycle. It does not
build the app, so it needs no Xcode, no macOS runner and no signing setup,
and it answers in about a second.

[![pub version](https://img.shields.io/pub/v/storehound.svg)](https://pub.dev/packages/storehound)
[![pub points](https://img.shields.io/pub/points/storehound)](https://pub.dev/packages/storehound/score)
[![CI](https://github.com/saimskywalker/storehound/actions/workflows/ci.yml/badge.svg)](https://github.com/saimskywalker/storehound/actions/workflows/ci.yml)
[![Dart](https://img.shields.io/badge/dart-%E2%89%A5%203.8-0175C2?logo=dart)](https://dart.dev/get-dart)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/saimskywalker/storehound/blob/main/LICENSE)

![iOS](https://img.shields.io/badge/iOS-App%20Store-black?logo=apple)
![Android](https://img.shields.io/badge/Android-Google%20Play-3DDC84?logo=android&logoColor=white)
![runs offline](https://img.shields.io/badge/network-none-success)
![no macOS needed](https://img.shields.io/badge/macOS-not%20needed-lightgrey)

![storehound 1.0 in a terminal: a privacy manifest that contradicts firebase_analytics, missing and vague purpose strings, unjustified background modes, an outdated targetSdk](https://raw.githubusercontent.com/saimskywalker/storehound/main/doc/images/terminal.png)

<sub>`storehound --brief` on [storehound-demo](https://github.com/saimskywalker/storehound-demo), a Flutter app with common mistakes.</sub>

[Install](#install) · [What it checks](#what-it-checks) · [Configuration](#configuration) · [CI](#run-it-in-ci) · [Your data](#your-data) · [Upgrading to 1.0](#upgrading-to-10) · [Contributing](#contributing)

## Install

Needs Dart 3.8 or newer (Flutter 3.32 and later). It runs anywhere Dart
runs; CI tests it on Linux.

```bash
dart pub global activate storehound   # or: flutter pub add --dev storehound
cd my_flutter_app
storehound                            # or: dart run storehound
```

| Exit code | Meaning |
|:---:|---|
| `0` | No finding at or above `--fail-on` (default `error`) |
| `1` | At least one finding at or above `--fail-on` |
| `2` | Could not check: bad arguments, an invalid `storehound.yaml`, or no readable Flutter project |

A key that a plugin needs in every app is an error. A key its README asks
for only for one feature, like the microphone for recording video, is a
warning that names the feature. Without `--brief`, each finding also says
why it matters, how to fix it, and links Apple's or Google's documentation.

## What it checks

16 rules, each built on a public Apple or Google source.
`storehound --explain <rule-id>` prints the reason, the fix, the options and
the links for one rule, and
[doc/rules.md](https://github.com/saimskywalker/storehound/blob/main/doc/rules.md) maps each rule to the store message it
prevents.

**Severity:**
![error](https://img.shields.io/badge/-error-d73a4a) blocks a release or
breaks a feature ·
![warning](https://img.shields.io/badge/-warning-bf8700) probably wrong, or
a heuristic.
You can change any rule's severity in `storehound.yaml`.

### ![iOS](https://img.shields.io/badge/iOS-App%20Store-black?logo=apple)

| Rule | Default | Catches |
|---|:---:|---|
| `purpose-string-missing` | ![error](https://img.shields.io/badge/-error-d73a4a) | ITMS-90683 "Missing purpose string" for plugins like `image_picker`, `camera`, `geolocator` |
| `purpose-string-quality` | ![error](https://img.shields.io/badge/-error-d73a4a) | Guideline 5.1.1(ii): a purpose string that only restates the permission |
| `privacy-manifest-present` | ![warning](https://img.shields.io/badge/-warning-bf8700) | ITMS-91053: no `PrivacyInfo.xcprivacy`, or one missing from Copy Bundle Resources |
| `privacy-manifest-values` | ![error](https://img.shields.io/badge/-error-d73a4a) | Data types, purposes and reason codes that are not Apple's exact values |
| `privacy-manifest-tracking` | ![error](https://img.shields.io/badge/-error-d73a4a) | `NSPrivacyTracking` contradicting the entries or tracking domains |
| `privacy-manifest-sdk-data` | ![error](https://img.shields.io/badge/-error-d73a4a) | "Collects nothing" while Firebase, AdMob, Sentry or another known SDK is linked |
| `tracking-usage-description` | ![error](https://img.shields.io/badge/-error-d73a4a) | "Add for Review" refused over `NSUserTrackingUsageDescription` vs declared tracking |
| `background-modes-justified` | ![error](https://img.shields.io/badge/-error-d73a4a) | Guideline 2.5.4: background modes with no feature behind them |
| `push-entitlement` | ![warning](https://img.shields.io/badge/-warning-bf8700) | A push SDK linked without `aps-environment`, so notifications never arrive |
| `export-options-build-number` | ![error](https://img.shields.io/badge/-error-d73a4a) | Xcode silently bumping `CFBundleVersion` at export |
| `bundle-localizations` | ![warning](https://img.shields.io/badge/-warning-bf8700) | `CFBundleLocalizations` out of sync with your ARB locales |

### ![Android](https://img.shields.io/badge/Android-Google%20Play-3DDC84?logo=android&logoColor=white)

| Rule | Default | Catches |
|---|:---:|---|
| `android-target-sdk` | ![error](https://img.shields.io/badge/-error-d73a4a) | `targetSdk` below Google Play's current deadline |
| `android-16kb-page-size` | ![warning](https://img.shields.io/badge/-warning-bf8700) | A build toolchain without 16 KB page-size support |
| `android-edge-to-edge` | ![warning](https://img.shields.io/badge/-warning-bf8700) | An edge-to-edge opt-out Android 16 ignores; your own calls to the bar colour APIs Play Console reports as deprecated |
| `android-picker-queries` | ![error](https://img.shields.io/badge/-error-d73a4a) | `file_picker` without an `OPEN_DOCUMENT` `<queries>` entry |

### Both

| Rule | Default | Catches |
|---|:---:|---|
| `unreadable-file` | ![error](https://img.shields.io/badge/-error-d73a4a) | A config file that does not parse, so the other rules would silently pass |

It reads configuration files, and searches `android/app/src` for the system
bar colour calls. It does not see your binary, your store
listing or how the app behaves, so a clean run means "none of these known
mistakes", not "approved" ([FAQ](https://github.com/saimskywalker/storehound/blob/main/doc/faq.md)).

**Is it noisy?** It should not be. CI runs it with `--fail-on info` on
[a production-shaped fixture](https://github.com/saimskywalker/storehound/tree/main/test/fixtures/production_app)
(two flavors, SwiftPM only, AGP 9, a large commented `Info.plist`) and
expects no findings at all. If it flags something on your app that is not a
real problem, please [open an issue](https://github.com/saimskywalker/storehound/issues/new/choose)
with an anonymised copy of the lines involved.

## Configuration

Optional. Put `storehound.yaml` next to `pubspec.yaml`. Turning a rule off
or ignoring a finding needs a written reason, and an `ignore` entry that no
longer matches anything is reported:

```yaml
fail_on: error            # error (default), warning, info or never

rules:
  bundle-localizations:
    enabled: false
    reason: English-only app; app_en.arb is the only ARB file.
  push-entitlement:
    severity: error

ignore:
  - rule: purpose-string-quality
    path: ios/Runner/Info.plist
    match: NSLocationWhenInUseUsageDescription
    reason: Wording approved by App Review in build 412.

checks:                   # your own pins, reported as check:<name>
  no-backup:
    file: android_manifest
    element: application
    attribute: android:allowBackup
    equals: "false"
    reason: Tokens live in shared preferences.
```

The [configuration reference](https://github.com/saimskywalker/storehound/blob/main/doc/configuration.md) covers every key,
rule options, custom paths and the check operators.

## Run it in CI

```yaml
name: Store preflight
on: [push, pull_request]

jobs:
  storehound:
    runs-on: ubuntu-latest
    permissions:
      contents: read
    steps:
      - uses: actions/checkout@v6
        with:
          persist-credentials: false
      - uses: saimskywalker/storehound@v1
```

The job fails on errors, annotates the pull request, writes a job summary
and uploads the JSON report as the `storehound-report` artifact. With
`sarif: true` and `security-events: write`, findings also go to code
scanning. [doc/github-actions.md](https://github.com/saimskywalker/storehound/blob/main/doc/github-actions.md) has the inputs,
a pull request comment and monorepo setups.

![The same findings as pull request annotations](https://raw.githubusercontent.com/saimskywalker/storehound/main/doc/images/annotations.png)

Any other CI can call the command:

```bash
storehound --project apps/my_app --format json --output storehound.json
```

<details><summary>pre-commit hook</summary>

With storehound on your `PATH`, add this to `.pre-commit-config.yaml`. It
runs when a store-facing file changes:

```yaml
repos:
  - repo: https://github.com/saimskywalker/storehound
    rev: v1.0.0
    hooks:
      - id: storehound
        # entry: dart run storehound   # when it is a dev dependency
```

</details>

| `--format` | For |
|---|---|
| `text` (default) | A terminal. `--brief` drops the why/fix text. |
| `json` | Scripts. [Stable schema](https://github.com/saimskywalker/storehound/blob/main/doc/configuration.md#json-report), `schemaVersion: 1`. |
| `sarif` | GitHub code scanning and other SARIF viewers. |
| `markdown` | `$GITHUB_STEP_SUMMARY` or a [pull request comment](https://github.com/saimskywalker/storehound/blob/main/doc/pr-comment.md). |
| `github` | Annotations on the pull request diff. |

## Your data

storehound is safe to run on a private codebase and on pull requests from
people you do not know:

- **Offline.** No network requests, no telemetry, no update check. A test
  fails the build if code that opens a connection is added.
- **Reads only inside the project**, plus the Flutter SDK source that sets
  `flutter.targetSdkVersion` and, for a pub workspace member, the
  [lock file and package graph](https://github.com/saimskywalker/storehound/blob/main/SECURITY.md)
  of the workspace that lists it. It does not follow a symbolic link out of the
  project, and `paths:` cannot point outside it. Running checks
  writes only the `--output` file.
- **No private paths in reports.** Locations are project-relative; no home
  directory, user name or environment variable.
- **Quoted text cannot steer CI.** A finding can quote a purpose string, so
  text that GitHub Actions would run as a command is broken up, and
  Markdown output escapes mentions, links and images. Still, look at a
  report before you post it somewhere public.

Report a leak privately, as [SECURITY.md](https://github.com/saimskywalker/storehound/blob/main/SECURITY.md) describes.

## Use it as a library

```dart
import 'package:storehound/storehound.dart';

void main() => print(renderText(runPreflight('path/to/flutter_app')));
```

`runPreflight` is `loadProject` (reads files) followed by `checkProject`
(no I/O), so custom rules can be tested on a `Project` built in memory. See
[library use](https://github.com/saimskywalker/storehound/blob/main/doc/configuration.md#use-it-as-a-library) and the
[API docs](https://pub.dev/documentation/storehound/latest/).

## Upgrading to 1.0

Rule ids, flags and `storehound.yaml` keys are unchanged. What changed:

- Rename `imaji_store_preflight.yaml` to `storehound.yaml`; the old name now
  stops the run with exit code `2` instead of being read. The
  `imaji_store_preflight` command is gone.
- The Action is `saimskywalker/storehound@v1`.
- New rule `android-edge-to-edge` and a photo library warning for `gal`. They
  report warnings and notes, so a run fails on them only with `fail_on:
  warning` or `info`.
- `paths:` must stay inside the project, and a path that does not exist is
  reported instead of silently skipping rules.
- `storehound.yaml` may not be a link out of the project; use `--config`.
- `storehound release` is reserved. Check a folder with that name with
  `--project release`.
- JSON `projectRoot` is relative (`.` or `apps/my_app`), and findings have an
  `id` next to `rule`.
- Library: `Project.load` → `loadProject`, `PreflightConfig.load` →
  `loadConfigFile` or `resolveConfig`.

Details in the [CHANGELOG](https://github.com/saimskywalker/storehound/blob/main/CHANGELOG.md#100).

## Contributing

Contributions are welcome, from a one-line docs fix to a new rule. You do not
need to know App Store or Play review well to start: the issues below spell
out what to change, where, and how to tell you are done.

[![good first issue](https://img.shields.io/github/issues/saimskywalker/storehound/good%20first%20issue?label=good%20first%20issue&color=7057ff)](https://github.com/saimskywalker/storehound/issues?q=is%3Aopen+label%3A%22good+first+issue%22+label%3Aaccepted)
[![help wanted](https://img.shields.io/github/issues/saimskywalker/storehound/help%20wanted?label=help%20wanted&color=008672)](https://github.com/saimskywalker/storehound/issues?q=is%3Aopen+label%3A%22help+wanted%22+label%3Aaccepted)
[![documentation](https://img.shields.io/github/issues/saimskywalker/storehound/documentation?label=documentation&color=0075ca)](https://github.com/saimskywalker/storehound/issues?q=is%3Aopen+label%3Adocumentation+label%3Aaccepted)

### Pick something

| Label | What it means |
|---|---|
| `good first issue` | Small and self-contained. The issue lists the files to touch and a "Done when" checklist. |
| `help wanted` | Bigger, or needs some Apple or Google background. Ask in the issue if anything is unclear. |
| `documentation` | Docs, examples and FAQ answers. No Dart needed for most of them. |
| `accepted` | Ready to work on. Only issues with this label can be closed by a pull request. |

Comment on the issue before you start, so two people do not do the same
work. No issue fits? The two things that help most are:

- **A rejection no rule catches.** Open an issue with the `ITMS-` code or the
  anonymised reviewer wording, and the public Apple or Google page behind it.
- **A wrong or missing value in a data table**: privacy types and reasons,
  the SDK to data type map, Play's target API deadlines. Link the source.

### Make the change

```bash
git clone https://github.com/<you>/storehound && cd storehound
dart pub get
dart run storehound --project test/fixtures/rejected_app   # see it work
dart format . && dart analyze --fatal-infos && dart test   # before a PR
```

### What a pull request needs

The `PR rules` check enforces the first three:

- **`Closes #N`** pointing at an `accepted` issue, and one issue per pull
  request.
- **A test** for every change under `lib/` or `bin/`. A bug fix comes with a
  test that fails without it.
- **At most 400 changed lines**, and no `// ignore:` or other suppressions.
- **Sources, not memory.** Rules and data come from public Apple or Google
  pages, and fixtures are invented (`com.example.*`, `example.com`).
- **AI use is fine.** Say which tool and model in the template's "AI use"
  section, write the description yourself, and make sure you understand
  every line you submit.

[CONTRIBUTING.md](https://github.com/saimskywalker/storehound/blob/main/CONTRIBUTING.md)
walks through adding a rule step by step, and
[AGENTS.md](https://github.com/saimskywalker/storehound/blob/main/AGENTS.md)
is the brief to give a coding agent.

### What you can expect

A reply on new issues and pull requests within 3 days, and a review within
7 days of the checks going green. If that slips, a comment pinging the
maintainer is welcome.

Questions and ideas that are not bugs go to
[Discussions](https://github.com/saimskywalker/storehound/discussions).
Please follow the
[code of conduct](https://github.com/saimskywalker/storehound/blob/main/CODE_OF_CONDUCT.md).

## Trademarks

Apple, App Store, iOS and Xcode are trademarks of Apple Inc. Google Play and
Android are trademarks of Google LLC. This project is not affiliated with or
endorsed by either; the names only say which store rules a check is about.

## License

MIT © saimskywalker. See [LICENSE](https://github.com/saimskywalker/storehound/blob/main/LICENSE).
