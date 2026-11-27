# Opencode — mobile coding workspace

A Flutter Android app for keeping many coding projects apart from each other:
every project gets its **own sandbox folder** on the device (its own files, its
own chat history, its own settings) plus its own configured AI model.

This repository is source-only. It is compiled and packaged by GitHub Actions —
no Android SDK is needed on the machine that edits it.

## Highlights

- **Warm light design system** — beige surfaces, orange accent, soft shadows,
  rounded cards, custom `</>` logo drawn with a `CustomPainter` (no image assets).
- **Animated splash** — logo scale + fade + glow + rotation, waits for the storage
  bootstrap, then fades into the dashboard.
- **Dashboard** — toolbar (logo tile, "Opencode", settings gear), an
  "ALL PROJECTS" header with a live counter and a **New project** button, and
  `All` / `Empty` filter tabs that show the current counts.
- **Project cards** — folder tile, project name, file count, storage size,
  branch/workspace count, an AI-model pill, a three-dot menu
  (rename, change model, reload from sandbox, delete) and **Chat** + **IDE** buttons.
- **Per-project chat** — history is stored inside that project's sandbox;
  the model call itself is an explicit stub (see below).
- **Per-project IDE** — browse, create, edit, save and delete files, with a path
  guard that rejects `..`, absolute paths and drive letters.
- **Settings** — default AI model, reduced motion, sandbox root path, version info.
- **No sample data** — the list starts empty and is rebuilt from the files on disk.

## Sandbox model

```
<app documents>/settings.json                 app-level preferences
<app documents>/workspaces/<project-id>/      one isolated project
├── files/                                    the project workspace files
├── chat/history.json                         that project's chat history
└── meta/project.json, meta/settings.json     name, dates, model, branches
```

`ProjectSandbox` validates every caller-supplied path with
`sanitizeRelativePath` and re-checks containment with `path.isWithin`, so a
project can never read, write or delete outside its own folder. Deleting a
project removes exactly one directory.

## Build with GitHub Actions (recommended)

1. Push this repository to GitHub (the CI workflows live in `.github/workflows/`).
2. The **Android build** workflow runs on every push to `main`, on pull requests
   and on tags: JDK 17 + Flutter 3.29.3, `flutter pub get`, then
   `flutter build apk --release --split-per-abi` and `flutter build appbundle --release`.
3. Download the artifacts from the workflow run summary
   (`app-arm64-v8a-release.apk`, `app-armeabi-v7a-release.apk`, `app-x86_64-release.apk`, `app-release.aab`).
4. The **CI** workflow runs `flutter analyze --no-fatal-infos` and `flutter test`.

To publish an installable release, tag a commit:

```bash
git tag v0.1.0
git push origin v0.1.0
```

The Android workflow then creates the GitHub release with the `gh` CLI and
attaches the APKs and the AAB.

### Optional release signing

Without secrets the release build is signed with the debug key, which is fine for
side-loading but not for the Play Store. Add these repository secrets to sign properly:

| Secret | Meaning |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | `base64 -w0 upload-keystore.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | keystore password |
| `ANDROID_KEY_ALIAS` | key alias |
| `ANDROID_KEY_PASSWORD` | key password |

The workflow writes `android/key.properties` from those secrets; `android/app/build.gradle`
uses it when present and falls back to the debug signing config otherwise.

## Local development

```bash
flutter pub get
flutter run          # on a connected device / emulator
flutter test         # unit tests (models, formatters, sandbox path guard, repository)
flutter analyze
```

The launcher icons are generated with the Python standard library only:

```bash
python3 tool/generate_launcher_icons.py
```

## Project layout

```
lib/
├── app.dart                  bootstrap: providers + splash → dashboard
├── main.dart                 entry point
├── core/theme/               colours, radii, spacing, typography, shadows, themes
├── core/utils/formatters.dart byte/date/slug formatting shared by the UI
├── data/local/               atomic JSON store
├── data/sandbox/             ProjectSandbox — the isolation boundary
├── data/repositories/        ProjectRepository — UI ⇄ sandboxes
├── models/                   Project, WorkspaceFile, ProjectBranch, ChatMessage, AiModel
├── state/                    ProjectProvider + SettingsProvider (ChangeNotifier)
├── shared/widgets/           logo, pills, buttons, cards, icon tiles, screen header
└── features/
    ├── splash/               animated launch screen
    ├── dashboard/            dashboard screen + toolbar, header, tabs, cards, empty state
    ├── projects/             create/rename dialog
    ├── chat/                 per-project chat
    ├── ide/                  per-project file explorer + editor
    └── settings/             settings screen + AI model picker
android/                      platform project (namespace com.opencode.mobile)
tool/                         launcher icon generator
```

## Not wired up yet

`ChatScreen` persists messages and produces a clearly-marked stub reply. Sending a
conversation to a real model and streaming the answer back is the next step — the
UI, the storage contract and the model selection are already in place.
