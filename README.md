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
- **Per-project IDE** — browse, create, edit, save and delete files, with a path
  guard that rejects `..`, absolute paths and drive letters.
- **Agent chat, one per project** — a real streaming conversation with the zyn-api engine:
  tool calls (read/write/edit files, search; `bash` is still a
  placeholder), a live activity timeline, plan approval, a stop button and
  per-project persistence.
- **Built-in engine** — the zyn-api request path runs inside the app on loopback
  with a per-install key; there is no external server to run or configure.
  Settings shows its status, model count and refresh/restart actions, plus a live
  model picker; the agent is always bound to exactly one project workspace.
- **Settings** — default AI model, reduced motion, sandbox root path, version info.
- **No sample data** — the list starts empty and is rebuilt from the files on disk.

## Sandbox model

```
<app documents>/settings.json                 app-level preferences
<app documents>/workspaces/<project-id>/      one isolated project
├── files/                                    the project workspace files
├── chat/history.json                         that project's chat history
├── chat/agent_timeline.json                  the agent chat transcript
└── meta/project.json, meta/settings.json     name, dates, model, branches
```

`ProjectSandbox` validates every caller-supplied path with
`sanitizeRelativePath` and re-checks containment with `path.isWithin`, so a
project can never read, write or delete outside its own folder. Deleting a
project removes exactly one directory.

## Agent chat and the zyn-api engine

The **Chat** tab is a real coding agent, not a mock. It talks to `zyn-api`, an
OpenAI-compatible router that runs on the device (Termux) or on any machine in
your network.

1. Start the engine — it prints a local API key on first boot:

   ```bash
   node src/index.js     # inside a zyn-api checkout, or: npx zyn-api
   ```

   It listens on `http://127.0.0.1:18080` and exposes `/v1` plus a public `/health`.

2. In the app open **Settings → Zyn API engine**, paste the endpoint
   (`http://127.0.0.1:18080/v1` when the engine runs on the phone, `10.0.2.2` from
   the Android emulator, or the LAN address of another machine) and the API key,
   then tap **Test connection**. Choose the engine model there as well; `auto`
   lets the router pick a free model and fail over by itself.

3. Open the **Chat** tab, tap the project chip to bind a workspace, and ask for
   something. The agent can only touch the bound project.

What the agent can do — every entry is a tool defined in `lib/tools/`:

| Tool | Purpose |
| --- | --- |
| `read`, `glob`, `grep` | inspect the workspace: read a file or list a directory, find paths by pattern, search text |
| `write`, `edit` | create or change files (old/new text replacement) |
| `bash` | run a shell command inside the workspace |
| `webfetch` | read a public URL |
| `present_plan` | propose a plan and wait for approval |

Every action shows up in the timeline as it happens (with expandable output), and
the transcript is stored per project, so switching projects switches conversations.
The engine URL is plain HTTP on loopback/LAN, which is why the app ships
`android/app/src/main/res/xml/network_security_config.xml`.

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

There is no Dart SDK in the sandbox this repo is edited in, so two Python checks
stand in for a compile pass before pushing:

```bash
python3 tool/check_dart_balance.py   # unbalanced braces/brackets/quotes
python3 tool/check_imports.py        # package:opencode imports that point nowhere
```

## Project layout

```
lib/
├── app.dart                  bootstrap: providers + splash → HomeShell
├── main.dart                 entry point
├── core/theme/               colours, radii, spacing, typography, shadows, themes
├── core/utils/formatters.dart byte/date/duration formatting shared by the UI
├── data/local/               atomic JSON store
├── data/sandbox/             ProjectSandbox — the isolation boundary
├── data/repositories/        ProjectRepository — UI ⇄ sandboxes
├── data/api/                 zyn-api client: SSE decoder, models, errors, streaming
├── models/                   Project, WorkspaceFile, ChatMessage, AiModel, AgentEvent
├── services/agent_engine.dart the agent loop: stream → tools → repeat
├── tools/                    tool schemas + sandbox-bound implementations
├── state/                    ProjectProvider + SettingsProvider (ChangeNotifier)
├── shared/widgets/           logo, pills, buttons, cards, icon tiles, file type icons
└── features/
    ├── splash/               animated launch screen
    ├── dashboard/            dashboard screen + toolbar, header, tabs, cards, empty state
    ├── projects/             create/rename dialog
    ├── ide/                  per-project file explorer + editor
    ├── agent/                per-project agent chat + timeline, tool rows, composer, model picker
    └── settings/             settings screen, AI model picker, engine section
android/                      platform project (namespace com.opencode.mobile)
tool/                         launcher icon generator + pre-push Dart checks
```

## What runs, and what is out of scope

Every project opens straight into its own engine-backed chat: the transcript is
stored in that project's `chat/agent_timeline.json`, and the agent can only touch
that project's workspace. The older per-project `chat/history.json` store is no
longer read by any screen.

The agent's `bash` tool runs through `Process.run` with its working directory
set to the project's `files/` directory, so files created by a command are the
same files the file tools and the IDE read. Output and the exit code are
returned, and a non-zero exit is reported as a failure. `workspace_diagnostics`
verifies create/write/list/read end to end with a temporary probe file and
cleans it up afterwards.

The built-in engine is a Dart port of the part of zyn-api the app needs: the
OpenCode fingerprint (headers, session ids, tool aliasing, history repair,
`<env>` block), the live model catalog, quota failover and SSE streaming. The
admin dashboard, relay deployment, forward-proxy egress pools and the Kilo
upstream are **not** ported — they need credentials or infrastructure a phone
does not have. Direct egress plus per-model failover is what makes the agent
work.
