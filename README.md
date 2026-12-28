# Buddy Notch

A living MacBook notch for AI coding agents. Claude Code, GitHub Copilot CLI, Codex, Cursor and Antigravity each get a little buddy under the camera. It walks while the agent works, jumps when it needs you and rests when it is done. Hover the notch to open an island with widgets, the clipboard, a file shelf and tools. Agent permissions and questions can be answered right from it.

![Buddy Notch home page](docs/images/home-aurora.png)

## Install

Needs macOS 26 or later on an Apple silicon Mac.

1. Download `BuddyNotch.dmg` from the latest [release](https://github.com/Thomastrcd/buddy-notch/releases/latest), open it and drag **Buddy Notch** into **Applications**.
2. Open it. The app isn't notarized by Apple, so macOS blocks the first launch: go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** (once).
3. Hover the notch. The orange **réglages** pill opens the quick setup:
   - **Brancher tes agents IA**: one click adds the hooks to Claude Code, Codex, Cursor, Copilot CLI and Antigravity (your other settings stay, a `*.buddy-backup` copy is kept).
   - Start at login, then the macOS permissions you want (keys, calendar, dictation…). Why each one: [docs/explanation/permissions.md](docs/explanation/permissions.md).

To build the app yourself: `./build.sh --app` makes `build/Buddy Notch.app` and `build/BuddyNotch.dmg`. Tests: `./tests/run.sh`.

Releases are built by GitHub Actions: pushing a tag `vX.Y.Z` builds, signs and publishes the dmg.

## Features

- **Agents:**
  - Live status per AI: one buddy each, with a life of its own (wanders, looks around, hops, sits, stretches, yawns, dances and wears headphones while your music plays, dozes when done). In the open island they share a little world along the top band: a lamp, a desk with a laptop, a plant, a bench with a coffee mug and a ball they use; two depth lanes so they pass in front of and behind each other; the notch is a tunnel; stars at night.
  - Claude permission and question prompts answered in the notch, with auto-approve per session.
  - Launch animation when a new agent session starts, and an end-of-task recap.
  - Keeps the Mac awake while an agent works.
- **Home pages:**
  - Several pages ("Accueil", "Santé", "Dev"…), each with its own widgets and theme.
  - Paging with a two-finger swipe, a click-and-drag, the mouse wheel (it scrolls the row, then turns the page past its end) or the page dots; iPhone-like jiggle editing.
  - Widgets: Agents, Music, Weather, Agenda, Reminders, Note, Pomodoro, Clock, Batteries, Countdown, Stocks, System (with fan control), GitHub, YAZIO, Hevy and Mirror. Each has several looks and a detail page: see [the widget reference](docs/reference/widgets.md).
  - Themes, including animated ones and Liquid Glass.
- **System:**
  - Volume, brightness, battery and caps-lock HUD.
  - ⌘ shortcut echoes.
  - App notifications.
  - Next meeting under the camera.
  - Edge light.
  - Works on every screen: the island follows the mouse from one display to another (setting "Écrans").
- **Files:**
  - Clipboard history.
  - Drop shelf.
  - Screenshot and AirDrop cord.
- **Dictation:** hold right ⌥, speak, release. On-device speech recognition types at the cursor, with a selectable language.

## Screenshots

Fictional demo data. More in [the widget reference](docs/reference/widgets.md).

| | |
|---|---|
| ![Permission prompt](docs/images/state-permission.png) | ![System detail](docs/images/detail-system.png) |
| Answer an agent's permission request from the notch | System monitor, top apps and fan control |
| ![Ocean theme](docs/images/home-ocean.png) | ![Ember theme](docs/images/home-ember.png) |
| Clock, system and batteries on the Océan theme | Health widgets on the Braise theme |
| ![Opal theme](docs/images/home-opal.png) | ![Weather detail](docs/images/detail-weather.png) |
| GitHub, stocks and a countdown on the animated Opale theme | Weather detail page |

## Build from source

Requirements: macOS 26+ on a Mac with a notch, Xcode command-line tools.

```bash
./build.sh --install
```

This builds `build/buddy-notch`, installs it in `~/.buddy-notch/` with the hook scripts, and loads the LaunchAgent `app.buddynotch.agent` (it starts at login and restarts after a crash). For stable macOS permissions across rebuilds, create a self-signed code-signing certificate named **Buddy Notch** (Keychain Access → Certificate Assistant → Create a Certificate, type Code Signing). Without it the build is signed ad hoc and macOS asks again after each build.

Then connect your agents with the templates in [`hooks/`](hooks/):

| Agent | File |
|-------|------|
| Claude Code | merge `hooks/claude-settings.json` into `~/.claude/settings.json` |
| Copilot CLI | copy `hooks/copilot.json` to `~/.copilot/hooks/` |
| Codex | `hooks/codex.json` → `~/.codex/hooks.json` |
| Cursor | `hooks/cursor.json` → `~/.cursor/hooks.json` |
| Antigravity | merge `hooks/antigravity.json` into `~/.gemini/config/hooks.json` (status only: Antigravity has no permission-request hook) |

The island's quick setup (orange "réglages" pill) walks through the macOS permissions: Input Monitoring, Calendar, Reminders, Full Disk Access for notifications, and microphone + speech for dictation.

Optional secrets live in `~/.buddy-notch/secrets.json` (mode 600):

- **YAZIO:** `yazio.clientId` / `yazio.clientSecret`. Use the public app client of the community `yazio` npm package. The account login happens in the widget, and only the refresh token is stored.
- **Hevy:** `hevy.key` (API key), or paste the key in the widget.

## Architecture

```mermaid
flowchart LR
    Agents[Agent hooks] -->|hook.sh → buddy-send.py| Sock[/~/.buddy-notch/run/buddy-notch.sock/]
    Sock --> Server[SocketServer]
    Server --> Model[IslandModel]
    Services[Services: music, weather, keys, dictation…] --> Model
    Model --> Views[SwiftUI island in a non-activating panel]
    Views --> Registry[WidgetRegistry]
```

```
src/BuddyNotch/
  App/        entry point, app delegate, notch panel controller
  Core/       logging, socket server, secrets, service protocol + registry, timers
  Model/      IslandModel and value types (agents, pages, themes, settings)
  Services/   one NotchService per data source
  Views/      island, home pager, editor, settings, setup, shared UI
  Widgets/    one file per widget + WidgetRegistry
```

- **Add a widget:**
  1. Create `Widgets/FooWidget.swift` with its views.
  2. In the same file, declare the id with `extension HomeCard { static let foo = HomeCard(rawValue: "foo") }`.
  3. In the same file, add a `WidgetSpec` (title, looks with widths, card view, detail view).
  4. Add `.foo` to `WidgetRegistry.all`.
- **Add a service:** write a final class conforming to `NotchService` (`init(model:)`, `start()`), then add it to `ServiceRegistry.all`.

Design notes and history are in [`plans/`](plans/).

## Debug

```bash
tail -f ~/Library/Logs/BuddyNotch/buddy-notch.log
echo '{}' | python3 ~/.buddy-notch/buddy-send.py snapshot   # renders every page to ~/.buddy-notch/run/notch-snap-N.png and the real window to ~/.buddy-notch/run/notch-win-*.png
```

## License

[MIT](LICENSE). Claude, Claude Code, Codex, Cursor, GitHub Copilot, Google Antigravity, YAZIO and Hevy are trademarks of their owners; Buddy Notch works with them and is not affiliated with or endorsed by them. The Copilot icon is a GitHub Octicon ([MIT](src/icons/LICENSE-octicons.txt)).
