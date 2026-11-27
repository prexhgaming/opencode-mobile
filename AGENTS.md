# AGENTS.md — Opencode (Flutter Android app)

## Environment
- There is **no Flutter SDK, Dart SDK or Android SDK** in this dev sandbox (low-memory device). Never run `flutter`, `dart`, `gradle` or `apk add` here — no local builds, no dependency installs beyond editing files.
- All compilation, tests and APK/AAB packaging happen in **GitHub Actions**. Push to `main` to trigger the build.

## Build & release
- `.github/workflows/android.yml`: JDK 17 + Flutter 3.29.3 (pinned) → `flutter build apk --release --split-per-abi` + `appbundle` → artifacts; pushing a `v*` tag also publishes a GitHub Release with the `gh` CLI.
- `.github/workflows/ci.yml`: `flutter analyze --no-fatal-infos` + `flutter test`.
- Release signing is optional: put `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` in repo secrets; otherwise `android/app/build.gradle` falls back to debug signing.
- The Gradle wrapper **is committed** (`android/gradlew`, `android/gradle/wrapper/gradle-wrapper.jar` from gradle v8.11.1) so CI needs no scaffolding step. Keep it that way; `android/.gitignore` deliberately does not ignore it.
- Launcher icons are generated PNGs: regenerate with `python3 tool/generate_launcher_icons.py` (stdlib only, no Pillow).

## Release signing
- This repository is **public**, so the upload keystore lives ONLY in GitHub Actions secrets: `ANDROID_KEYSTORE_BASE64` (base64 of the `.jks`), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Never commit a keystore, `key.properties` or the keystore archive — `.gitignore` blocks them and `uploads/` is ignored.
- The workflow decodes the secret to `android/opencode-release.jks` and writes `android/key.properties`; `android/app/build.gradle` then signs `release` with it, falling back to debug signing when the secret is absent. `Verify APK signature` prints the certificate the build was signed with.
- Keep the keystore safe: Play requires the same upload key for updates. If it leaks, rotate it and update the secrets with `gh secret set`.

## Code rules
- **Project isolation is enforced in `lib/data/sandbox/project_sandbox.dart`**: every read/write of project data must go through a `ProjectSandbox` instance; never build project paths with string concatenation, and never accept a path that has not passed `sanitizeRelativePath`.
- Each project owns `<appDocuments>/workspaces/<project-slug>/` with `files/`, `chat/history.json` and `meta/{project,settings}.json`. A new project starts **empty** — never seed sample/placeholder projects.
- App-level prefs live in `<appDocuments>/settings.json` (`SettingsProvider`), never inside a project sandbox.
- State: `ProjectProvider` (ChangeNotifier) owns projects, the All/Empty filter and all counters; UI reads counts from it so cards/tabs stay in sync.
- Theme tokens only: colours, radii, spacing and text styles come from `lib/core/theme/app_theme.dart` (`AppColors`, `AppRadii`, `AppSpacing`, `AppText`) — no hard-coded values in screens.
- Screens are feature-first under `lib/features/<feature>/` with local `widgets/` subfolders; reusable widgets live in `lib/shared/widgets/`.
