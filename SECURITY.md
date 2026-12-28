# Security policy

## Supported versions

Fixes land on the latest minor release only.

| Version | Supported |
|---|---|
| 1.x | Yes |
| Older | No |

## What storehound does with your project

- It reads store-facing files and the Kotlin and Java files in
  `android/app/src` inside the project directory, and the Flutter SDK source
  that sets `flutter.targetSdkVersion`. It does not follow a symbolic link
  out of the project, and does not read special files or files over 8 MB.
  The same goes for `storehound.yaml` in the project; a file you name with
  `--config` may be anywhere.
- One exception reads above the project. A pub workspace member
  (`resolution: workspace`) has no `pubspec.lock` of its own, so storehound
  looks at the `pubspec.yaml` files in the folders above, up to the first one
  that is not a workspace member. If its `workspace:` list leads to this
  project, it reads `pubspec.lock` and `.dart_tool/package_graph.json` next
  to it; otherwise nothing more. Symbolic links are refused, and only package
  names, versions and dependencies are used, never quoted from there.
- It makes no network requests and sends no telemetry.
  `test/architecture_test.dart` fails if code that opens a connection is
  added.
- Running checks writes only the report you ask for with `--output`.
- Reports contain project-relative paths only. They can quote values from
  your files, such as a purpose string, because that is what a finding is
  about.
- Reports and error messages neutralise text that GitHub Actions would run
  as workflow commands (`::error::` and `##[error]`), and Markdown reports
  escape mentions, links and images, because a pull request controls the
  files being quoted.

## Reporting a vulnerability

`storehound` reads project files such as `Info.plist`, privacy
manifests and `AndroidManifest.xml`, often in CI. A crafted project file that
makes it hang, crash, read outside the project, write somewhere unexpected,
or put private data (an absolute path, an environment variable, a file it
should not have read) into a report is a security problem.

Please report privately: open this repository's **Security** tab and choose
**Report a vulnerability**. This creates a private advisory that only you and
the maintainer can see.

Do **not** open a public issue, pull request or discussion for a
vulnerability.

Useful things to include:

- the package version, `dart --version` and the host OS
- the exact command you ran
- a minimal project or file that reproduces it (invented, never a real
  app's configuration)
- what an attacker could achieve, and any fix you have in mind

## What to expect

You will usually get a first reply within a week. Once the issue is
confirmed, a fix is prepared in the private advisory, released, and the
advisory is published with credit to you unless you prefer otherwise.
