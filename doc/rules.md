# Rules

`storehound --list-rules` prints the rule list and
`storehound --explain <rule-id>` prints the full why, fix, options
and documentation links for one rule.

## Problems this solves

If you got one of these, this is the rule that catches it before upload.
Planned rules link the issue that tracks them.

| Store message or rejection | Caught by | Related upstream threads |
|---|---|---|
| ITMS-90683: Missing purpose string in Info.plist, for a plugin you use (`image_picker`, `camera`, `geolocator`, `local_auth`, …) | `purpose-string-missing` | |
| ITMS-90683 for an API your app never calls, referenced by a dependency | `purpose-string-missing` with `linked_by_plugin` (built-in SDK rows and the SwiftPM case planned: [#25](https://github.com/saimskywalker/storehound/issues/25), [#12](https://github.com/saimskywalker/storehound/issues/12)) | [flutter/flutter#21941](https://github.com/flutter/flutter/issues/21941) |
| Guideline 5.1.1(ii): the purpose string does not explain how the app uses the data | `purpose-string-quality` | |
| ITMS-91053: Missing API declaration: your app's own privacy manifest is missing, not in Copy Bundle Resources, or uses a value Apple does not define | `privacy-manifest-present`, `privacy-manifest-values` | [flutter/flutter#145269](https://github.com/flutter/flutter/issues/145269), [flutter/flutter#143232](https://github.com/flutter/flutter/issues/143232) |
| ITMS-91053 for required-reason APIs called from FFI or native assets | planned: [#17](https://github.com/saimskywalker/storehound/issues/17) | [flutter/flutter#147186](https://github.com/flutter/flutter/issues/147186), [flutter/flutter#140966](https://github.com/flutter/flutter/issues/140966) |
| ITMS-91061: Missing privacy manifest for a third-party SDK | planned: [#13](https://github.com/saimskywalker/storehound/issues/13) | [firebase/flutterfire#16937](https://github.com/firebase/flutterfire/issues/16937) |
| Privacy manifest declares no collected data while Firebase, AdMob, Sentry or another known SDK is linked | `privacy-manifest-sdk-data` | |
| App Store Connect refuses "Add for Review": `NSUserTrackingUsageDescription` present while no tracking is declared | `tracking-usage-description` | |
| Guideline 2.5.4: "unable to locate any features that require persistent audio" | `background-modes-justified` | |
| Missing Push Notification Entitlement, or pushes that never arrive, with a push SDK linked | `push-entitlement` | [flutter/flutter#14182](https://github.com/flutter/flutter/issues/14182) |
| Google Play refuses an update below the target API level deadline | `android-target-sdk` | |
| Google Play 16 KB page-size requirement (the build toolchain; prebuilt `.so` files need the built APK/AAB) | `android-16kb-page-size` | |
| Google Play Photo and Video Permissions policy (`READ_MEDIA_IMAGES` / `READ_MEDIA_VIDEO`) | planned: [#10](https://github.com/saimskywalker/storehound/issues/10) | [flutter/flutter#173536](https://github.com/flutter/flutter/issues/173536), [flutter/flutter#171494](https://github.com/flutter/flutter/issues/171494) |
| Google Play: manifest does not include the `AD_ID` permission | planned: [#18](https://github.com/saimskywalker/storehound/issues/18) | [googleads/googleads-mobile-flutter#922](https://github.com/googleads/googleads-mobile-flutter/issues/922) |
| Google Play "edge-to-edge may not display for all users" and "deprecated APIs or parameters for edge-to-edge" warnings, for the part your project can fix (the Flutter engine causes some of them itself) | `android-edge-to-edge` | [flutter/flutter#192921](https://github.com/flutter/flutter/issues/192921), [flutter/flutter#183372](https://github.com/flutter/flutter/issues/183372) |

## All rules

| Rule | Checks | Prevents |
|---|---|---|
| `privacy-manifest-present` | `PrivacyInfo.xcprivacy` exists (warning) and is in Copy Bundle Resources (error) | ITMS-91053 at upload when the app's own code uses a required-reason API; a manifest that never reaches the bundle |
| `privacy-manifest-values` | Data types, purposes, required-reason API categories and reason codes are Apple's exact values | A misspelt type that silently declares nothing; ITMS-91053 for an unapproved reason |
| `privacy-manifest-tracking` | `NSPrivacyTracking` agrees with each entry's Tracking flag and with `NSPrivacyTrackingDomains` | A manifest that contradicts itself and the privacy label |
| `privacy-manifest-sdk-data` | Collected data covers what linked SDKs (Firebase, AdMob, StoreKit, Sentry, …) collect, read from `pubspec.lock` | "Collects nothing" next to an analytics SDK, a label/manifest mismatch reviewers flag |
| `tracking-usage-description` | `NSUserTrackingUsageDescription` exists exactly when `PrivacyInfo.xcprivacy` declares tracking; warns when `app_tracking_transparency` is linked without it | App Store Connect refusing "Add for Review"; an ATT request that terminates the app |
| `purpose-string-missing` | Plugins that touch the camera, microphone, photos, location, contacts, Face ID… have their `NS…UsageDescription` (an error for a required key, a warning that states the condition for a conditional one; see [Plugin purpose strings](#plugin-purpose-strings)); Always location also has When-In-Use; protected APIs a bundled SDK only references (`linked_by_plugin`) have their key too, both location keys for a CoreLocation reference | ITMS-90683 "Missing purpose string", also for an API the app never calls; a crash at the first permission request |
| `purpose-string-quality` | Purpose strings name a feature and give an example instead of restating the permission; a string for a key the app does not use says so and why the key is there (recognised by its wording or listed under `linked_only`), and is an error while a plugin that requests the permission is a direct dependency | Guideline 5.1.1(ii) rejection ("needs camera access"); a "not used" string users see in a real permission prompt. The word lists are English: in another language only the length is checked, unless `extra_example_markers` lists that language's words for "for example"; in another script (Japanese, Cyrillic, …) only that the string is not empty or a placeholder |
| `background-modes-justified` | Every `UIBackgroundModes` entry is a mode Apple defines and has a justification recorded under `allow`: an error when no linked plugin uses the mode, a warning when one plausibly does; `processing` also needs `BGTaskSchedulerPermittedIdentifiers` | Guideline 2.5.4 rejection ("unable to locate any features that require persistent audio") |
| `export-options-build-number` | Every `ExportOptions*.plist` with method `app-store` / `app-store-connect` sets `manageAppVersionAndBuildNumber` to false (it defaults to YES) | Xcode silently bumping `CFBundleVersion` at export |
| `bundle-localizations` | `CFBundleLocalizations` matches your ARB locales | Store listing and system prompts stuck in one language, or a listing that claims a language you don't ship |
| `push-entitlement` | Apps using push (FCM, OneSignal, Airship, `remote-notification`) carry `aps-environment`, set to `development` or `production`, also in the entitlements file each Release configuration signs with (`CODE_SIGN_ENTITLEMENTS`) when Debug and Release use different files | Notifications that never arrive, with nothing failing |
| `android-picker-queries` | `file_picker` apps declare an `OPEN_DOCUMENT` `<queries>` intent, unless `android_file_picker` 2.1.2 or newer (`file_picker` 13.3.1+) brings it | A file picker that never opens on some Android ROMs |
| `android-target-sdk` | `targetSdk` meets Google Play's current deadline (dated table, overridable; follows `flutter.targetSdkVersion` into your Flutter SDK) | Play Console refusing your update, usually during an urgent fix |
| `android-16kb-page-size` | When `targetSdk` is 35+ or cannot be determined: Android Gradle Plugin ≥ 8.5.1 (or legacy packaging), NDK r28+ for your own native code | Play not letting you release an update without 16 KB page-size support, from 1 February 2027 ([Android guide](https://developer.android.com/guide/practices/page-sizes#google-play-compatibility-requirement)) |
| `android-edge-to-edge` | When `targetSdk` is 35+: no `android:windowOptOutEdgeToEdgeEnforcement` in `res/values*/styles.xml` or `themes.xml` (a warning from 36, where Android 16 ignores it, unless `values-v36` redefines the style without it; a note at 35), and no `Window.setStatusBarColor`, `setNavigationBarColor` or `setNavigationBarDividerColor` in your own Kotlin and Java (a note) | Screens that end up under the system bars after a `targetSdk` bump ([Android 16](https://developer.android.com/about/versions/16/behavior-changes-16#edge-to-edge), [Flutter guide](https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge)); Play Console's deprecated API notice ([Android 15](https://developer.android.com/about/versions/15/behavior-changes-15#edge-to-edge)) |
| `unreadable-file` | Every file above parses (binary plists get a `plutil` hint) | Rules silently passing a file nobody could read |

## Plugin purpose strings

`purpose-string-missing` knows the Info.plist keys these plugins ask for. Each
key is **required** (every app that links the plugin needs it; missing is an
error) or **conditional** (the plugin's README asks for it only when you use
one feature; missing is a warning that names the feature). A key is
conditional only when the plugin's own README says so. Keys you add with
`required_by_plugin` are required.

| Plugin | Required | Conditional | Source |
|---|---|---|---|
| `image_picker` | `NSPhotoLibraryUsageDescription`, `NSCameraUsageDescription` | `NSMicrophoneUsageDescription`: only if you record video | [README, "iOS"](https://pub.dev/packages/image_picker#ios) |
| `camera` | `NSCameraUsageDescription`, `NSMicrophoneUsageDescription` | | [README, "iOS"](https://pub.dev/packages/camera#ios) |
| `mobile_scanner` | `NSCameraUsageDescription` | `NSPhotoLibraryUsageDescription`: only if you scan codes from the gallery with `image_picker` (not asked for unless `image_picker` is linked) | [README, "iOS"](https://pub.dev/packages/mobile_scanner#ios) |
| `geolocator` | `NSLocationWhenInUseUsageDescription` | | [README, "Usage" → "iOS"](https://pub.dev/packages/geolocator#usage) |
| `location` | `NSLocationWhenInUseUsageDescription` | | [README, "iOS"](https://pub.dev/packages/location#ios) |
| `record` | `NSMicrophoneUsageDescription` | | [README, "iOS"](https://pub.dev/packages/record#ios) |
| `flutter_sound` | `NSMicrophoneUsageDescription` | | [Installation guide, "Post Installation"](https://flutter-sound.canardoux.xyz/tau/guides/guides-install.html#post-installation) |
| `speech_to_text` | `NSSpeechRecognitionUsageDescription`, `NSMicrophoneUsageDescription` | | [README, "iOS & macOS"](https://pub.dev/packages/speech_to_text#ios--macos) |
| `local_auth` | `NSFaceIDUsageDescription` | | [local_auth_darwin README, "Setup"](https://pub.dev/packages/local_auth_darwin#setup) |
| `flutter_contacts` | `NSContactsUsageDescription` | | [README, "Configure Permissions"](https://pub.dev/packages/flutter_contacts#2-configure-permissions) |
| `flutter_blue_plus` | `NSBluetoothAlwaysUsageDescription` | | [README, "Add permissions for iOS"](https://pub.dev/packages/flutter_blue_plus#add-permissions-for-ios) |
| `photo_manager` | `NSPhotoLibraryUsageDescription` | | [README, "iOS config preparation"](https://pub.dev/packages/photo_manager#ios-config-preparation) |
| `gal` | `NSPhotoLibraryAddUsageDescription` | `NSPhotoLibraryUsageDescription`: only if you save to an album or support iOS 13 | [README, "iOS Setup"](https://pub.dev/packages/gal#ios-setup) |
| `flutter_webrtc` | `NSCameraUsageDescription`, `NSMicrophoneUsageDescription` | | [README, "iOS"](https://pub.dev/packages/flutter_webrtc#ios) |
| `livekit_client` | `NSCameraUsageDescription`, `NSMicrophoneUsageDescription` | | [README, "iOS"](https://pub.dev/packages/livekit_client#ios) |
| `agora_rtc_engine` | `NSMicrophoneUsageDescription`, `NSCameraUsageDescription` | | [README, "iOS & macOS"](https://pub.dev/packages/agora_rtc_engine#ios--macos) |

When another linked plugin requires the same key, or a bundled SDK references
its API (`linked_by_plugin`), the missing key is an error. A purpose string
that says the app does not use a conditional key's resource is not reported
by `purpose-string-quality`, since the app may not use that feature.

## What a finding looks like

Without `--brief`, every rule also says
**why** it matters, **how to fix** it, and links Apple's or Google's
documentation:

```text
purpose-string-missing — Linked plugins have the purpose strings they need
  error  ios/Runner/Info.plist
    `NSPhotoLibraryUsageDescription` is missing, but image_picker needs it.
  …
  why: App Store Connect rejects an upload whose code references a protected
  resource without its Info.plist purpose string (ITMS-90683, "Missing purpose
  string"), and iOS terminates the app the first time it asks for a permission
  whose string is missing. Neither shows up in a simulator run that never
  reaches the permission prompt. The upload check is static: a protected API
  that a bundled native SDK only references (linked, never requested) needs its
  key too, and a CoreLocation reference usually includes the Always
  authorization API, so both location keys are asked for. A key a plugin's
  README asks for only when you use one of its features (image_picker's
  microphone key, for recording video) is a warning that names the feature.
  fix: Add the key to ios/Runner/Info.plist with a sentence that names the
  feature and gives an example (see `purpose-string-quality`). When a dependency
  only references the API, add the key anyway with a sentence saying the app
  does not use the resource and why the key is present (see
  `purpose-string-quality` -> `linked_only`); deleting it only fails the next
  upload. For a warning about a key needed only for one feature, add the key if
  the app uses that feature, or `ignore` the finding with the reason. Extend the
  plugin table with the `required_by_plugin` option, and record SDKs that only
  reference an API with `linked_by_plugin`.
  docs: https://developer.apple.com/documentation/uikit/requesting-access-to-protected-resources
```

`--format json` and `--sarif` give the same findings in machine-readable form.
