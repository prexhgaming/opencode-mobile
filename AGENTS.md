# AGENTS.md — Opencode (Flutter Android app)

## Environment
- There is **no Flutter SDK, Dart SDK or Android SDK** in this dev sandbox (low-memory device). Never run `flutter`, `dart`, `gradle` or `apk add` here — no local builds, no dependency installs beyond editing files.
- All compilation, tests and APK/AAB packaging happen in **GitHub Actions**. Push to `main` to trigger the build.
- Because there is no compiler here, run `python3 tool/check_dart_balance.py` before pushing: it flags unbalanced braces/brackets/quotes in `lib/` and `test/` (it understands Dart raw strings such as `r'\'`). Also run `python3 tool/check_imports.py`, which verifies that every `package:opencode/...` import points at a real file.

## Build & release
- `.github/workflows/android.yml`: JDK 17 + Flutter 3.29.3 (pinned) → `flutter analyze --no-fatal-infos` + `flutter test` first, then `flutter build apk --release --split-per-abi` + `appbundle`; pushing a `v*` tag also publishes a GitHub Release with the `gh` CLI. This is the only workflow.
- Each split APK is uploaded as its **own** artifact (`opencode-apk-arm64-v8a`, `opencode-apk-armeabi-v7a`, `opencode-apk-x86_64`) plus `opencode-aab` — never bundle the APKs into one multi-file artifact, so a single ABI can be downloaded directly.
- The Gradle wrapper **is committed** (`android/gradlew`, `android/gradle/wrapper/gradle-wrapper.jar` from gradle v8.11.1) so CI needs no scaffolding step. Keep it that way; `android/.gitignore` deliberately does not ignore it.
- Launcher icons are generated PNGs: regenerate with `python3 tool/generate_launcher_icons.py` (stdlib only, no Pillow).
- `flutter_markdown_plus` is pinned to **1.0.7**: 1.0.8+ pulls `markdown >=7.3.1`, which needs Dart ^3.9.0, but CI runs Dart 3.7.2 (Flutter 3.29.3). Bumping it requires bumping the Flutter version in the workflow first.
- `flutter analyze --no-fatal-infos` still treats **warnings** as fatal, so an unused import or an unused constructor parameter fails CI just like an error.

## Release signing
- This repository is **public**, so the upload keystore lives ONLY in GitHub Actions secrets: `ANDROID_KEYSTORE_BASE64` (base64 of the `.jks`), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Never commit a keystore, `key.properties` or the keystore archive — `.gitignore` blocks them and `uploads/` is ignored.
- The CI step `Recreate signing files from secrets` writes `android/opencode-release.jks` and `android/key.properties` **before** any build step, i.e. into the Gradle root project directory, and validates the JKS magic bytes (`feedfeed`). `storeFile` is written as `opencode-release.jks`, relative to `android/`.
- `android/app/build.gradle` needs all four keys *and* an existing keystore; it prints `Opencode: release builds are signed with upload key '<alias>'` (or `... fall back to the DEBUG keystore (reason)`), so a misconfigured secret is obvious in the CI log. Local template: `android/key.properties.example`.
- `Verify APK signature` runs `apksigner --print-certs` and fails the job when the APK is debug-signed while the secrets are configured.
- Keep the keystore safe: Play requires the same upload key for updates. If it leaks, rotate it and update the secrets with `gh secret set`.

## Code rules
- **Project isolation is enforced in `lib/data/sandbox/project_sandbox.dart`**: every read/write of project data must go through a `ProjectSandbox` instance; never build project paths with string concatenation, and never accept a path that has not passed `sanitizeRelativePath`.
- Each project owns `<appDocuments>/workspaces/<project-slug>/` with `files/`, `chat/agent_timeline.json`, `meta/{project,settings}.json` and `.opencode/`. `.opencode/` holds `plan.md`, `tool_state.json` and `backups/`; its contents are agent state, never part of the IDE file list. A new project starts **empty** — never seed sample/placeholder projects.
- App-level prefs live in `<appDocuments>/settings.json` (`SettingsProvider`), never inside a project sandbox.
- State: `ProjectProvider` (ChangeNotifier) owns projects, the All/Empty filter and all counters; UI reads counts from it so cards/tabs stay in sync.
- Theme tokens only: colours, radii, spacing and text styles come from `lib/core/theme/app_theme.dart` (`AppColors`, `AppRadii`, `AppSpacing`, `AppText`) — no hard-coded values in screens.
- Screens are feature-first under `lib/features/<feature>/` with local `widgets/` subfolders; reusable widgets live in `lib/shared/widgets/`.

## Agent engine
- Each project opens straight into its own engine-driven chat (`lib/features/agent/project_chat_screen.dart`, `lib/services/agent_engine.dart`, `lib/data/api/`). One engine instance per project, built over `sandboxFor(projectId)`, transcript in that project's `chat/agent_timeline.json`. There is **no global chat tab** — the project card is the entry point, so never add a screen that spans projects. The legacy `chat/history.json` store is unused; never merge it with the agent timeline.
- Engine settings (endpoint, local API key, engine model, bound project) live in the app-level `settings.json`, never inside a project sandbox. `SettingsProvider.normalizeBaseUrl` rewrites whatever the user pastes into an absolute base ending in `/v1`, so build URLs from the getters (`chatCompletionsUrl`, `modelsUrl`, `healthUrl`) instead of concatenating. The built-in engine writes those values itself at boot; the endpoint and key fields on the settings screen exist only as an advanced override.
- Tool names are the **real OpenCode names** (`read`, `write`, `edit`, `bash`, `grep`, `glob`, `webfetch`) plus the app-only `present_plan`, `workspace_diagnostics`, `read_plan`, `write_plan`, `read_tool_state`, `write_tool_state`, `list_backups`, `restore_file` and `clear_backups`. Do not rename them to dodge zyn-api's alias list: a colliding name is exactly what the router expects — it suffixes it on the wire (`read` → `read_pi`) and `compileToolAliasRestorer` restores the caller's name on every streamed line, so the app never sees an alias. `test/tool_registry_test.dart` asserts the declared names are this set. `read` serves a file *or* a directory: it probes `sandbox.resolveDirectory(path).exists()` first, because `readFileContent` reports a directory as `SandboxViolation`, not `FileSystemException` — catching the wrong one silently makes the directory branch unreachable.
- The agent is bound to one `ProjectSandbox` per engine instance; every tool path goes through `sanitizeRelativePath`. Never give a tool a raw `File` path built by hand.
- The engine is **built in** (`lib/engine/`), listening on loopback with a key generated per install. `LocalEngine` is started in `app.dart` before the first frame and its URL/key are written into `SettingsProvider`; never reintroduce an external server or ask the user to paste an endpoint. `EngineServer` is the Dart port of the zyn-api request path; the admin API, relays, forward-proxy pools and Kilo are deliberately out of scope.
- The OpenCode fingerprint is exact on purpose: `opencode_ids.dart` mints bit-shaped `ses_`/`msg_` ids, `opencode_fingerprint.dart` builds the headers and `<env>` block, and `opencode_tools_alias.dart` aliases colliding tool names on the way upstream and restores them per SSE line. Changing any of these can silently turn the upstream free tier into a 429 — keep the tests in `test/opencode_fingerprint_test.dart` and `test/engine_server_test.dart` passing. The UA must be `opencode/<version>/opencode` — three segments: the npm registry returns a bare version, so `applyUserAgent` appends the wrapper, and a two-segment UA is rejected by the gate.
- `bash` now runs through `Process.start` with its working directory set to the
  sandbox's `files/` directory, so shell-created files are the same files the
  file tools and the IDE see. Output and the exit code are returned; a non-zero
  exit is an error. `workspace_diagnostics` verifies create/write/list/read
  end to end and cleans up after itself. Neither tool leaks environment
  variables or credentials.
- Tool writes bypass `ProjectProvider`, so its in-memory project list (and the
  IDE tree) is stale until `ProjectProvider.refresh()` re-scans. The chat screen
  refreshes when a turn ends; the IDE refreshes on entry, on pull and via its
  header button. `write`/`edit` re-read the file and report absolute path, size
  and whether the content matched — keep that contract when adding a tool, and
  never report a write from the fact that the call returned.
- A restored transcript is **history**: `AgentEngine._restore` flags every saved
  `error` event `AgentEvent.historical`, and the timeline renders those muted under a
  "Previous attempt" label instead of the live red alert, so reopening a chat never
  looks like something just broke. Keep the row — dropping it would leave a prompt
  with no explanation — and keep `historical` wired through the `copyWith`/JSON
  round-trip in `lib/models/agent_event.dart`.
- `AgentEngine.stepCount` counts the **current** turn only and is reset when the turn
  ends; `ExecutionStatusBar` renders only while `isRunning`. Without both, the counter
  survives the turn and a stale progress strip sits above the composer for the rest of
  the session.
