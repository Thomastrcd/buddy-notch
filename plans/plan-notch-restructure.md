# Plan — Restructure the daemon (generic, scalable), then dictation

## Goal

`src/notch-daemon.swift` is one 7,800-line file. Adding a widget touches six `switch` statements spread over it. Split it by domain and make widgets and services pluggable, **with no behavior change**, before adding dictation.

## Target layout

```mermaid
flowchart TD
    main[App/main.swift] --> AD[App/AppDelegate] --> NC[App/NotchController]
    AD --> SV[Services/*: NotchService]
    AD --> SS[Core/SocketServer]
    NC --> IM[Model/IslandModel]
    IM --> V[Views/Island/*]
    V --> H[Views/Home/*] --> REG[Widgets/WidgetRegistry]
    REG --> W1[Widgets/Agents.swift]
    REG --> W2[Widgets/Music.swift]
    REG --> Wn[Widgets/… one file per widget]
```

```
src/NotchDaemon/
  App/        main.swift, AppDelegate.swift, NotchController.swift (+ panel classes)
  Core/       Log.swift, Risk.swift, SocketServer.swift, Keychain.swift, Polling.swift
  Model/      IslandModel.swift, Agents.swift, Levels.swift, Features.swift, Themes.swift,
              Pages.swift, Data.swift, Calc.swift
  Services/   one file per service (Music, Weather, Reminders, Calendar, Clipboard, SystemLevel,
              Yazio, Hevy, GitHub, SystemKeys, Notices, Screenshots, Meeting, Power)
  Views/      Shared/ (palette, Card, Surface, buttons), Island/ (root, compact, level, notice,
              recap, echo, expanded, permission, question), Agents/ (logos, buddy, dots),
              Home/ (home, pager, backdrops, scenes), Editor/, Files/ (clipboard, shelf, cord,
              drop), Tools/, Settings/
  Widgets/    WidgetRegistry.swift + one file per widget (views, looks, detail page)
  Debug/      Snapshot.swift
```

## Decisions

| Topic | Decision |
|-------|----------|
| Split | Mechanical first: each top-level declaration (with its doc comment) moves to its file unchanged. File-scope `private` helpers used across files become internal. Build must pass before step 2 |
| Widgets | `HomeCard` becomes an open `struct` id (not an enum). `WidgetSpec` holds title, looks, width per look, card view, detail view. `WidgetRegistry.all` lists specs. All `switch` statements on cards and looks are replaced by registry lookups. New widget = one file + one registry line |
| Services | `protocol NotchService: AnyObject { func start() }`; the delegate keeps `[NotchService]` and starts them in order |
| Polling | `Repeating.every(_:_:)` for the many `Timer(...) + RunLoop.main.add(.common)` |
| Build | `build.sh` compiles every `.swift` under `src/NotchDaemon` (top-level code only in `main.swift`). Old single file is removed after the build passes (backup kept) |

## Testing

- Build clean after each step.
- Debug snapshot of every page (`notch-send.py snapshot`) before and after: same widgets and looks.
- Fake `status` hooks (Claude, Codex, Cursor) still create sessions; CPU idle ≈ 1–2 %.
- Persisted data (pages, widgets, themes) loads unchanged: widget ids stay the same strings.

## Then: dictation

Separate plan (`plan-notch-dictation.md`) once the restructure is in.

## Results

- `src/notch-daemon.swift` (7,845 lines) → `src/NotchDaemon/` (70 files, 17 folders). Split by script: all 7,821 code lines kept, no text lost; file-scope `private` became internal. The old file is backed up outside the repo.
- **Widgets:** `HomeCard` is now an open id struct, and `WidgetSpec` + `WidgetRegistry` replace the old `switch`es: model looks/widths/titles, home card view and detail page. The agents, music and info cards moved out of `HomeView` into `AgentsCard`, `MusicCard` and `InfoCard`. Stored ids are unchanged, so pages load as before.
- **Services:** `protocol NotchService` + `ServiceRegistry.all` (start order) replace 30 lines of hand wiring in `AppDelegate`; the clock timer became `ClockService`. `Repeating.every` replaced 13 hand-made `.common` timers.
- **Build:** `build.sh` compiles every file under `src/NotchDaemon` with `-wmo`.
- **Checked:**
  - Clean build.
  - Offscreen snapshots of pages 1 and 2 are byte-identical to before. Page 0 differs only by its animated backdrop: the offscreen renderer cannot draw a scroll view's content, which was already true before the split.
  - Real-window capture shows the widgets, and the row scroll and page drag work.
  - A Codex hook still creates and ends a session.
  - Idle CPU is 0.9 %.

### Adding a widget now

1. `Widgets/FooWidget.swift`: views (card for each look, detail page).
2. In that file: `extension HomeCard { static let foo = HomeCard(rawValue: "foo") }` and `extension WidgetSpec { static let foo = WidgetSpec(.foo, "Foo", looks: [(.standard, 150), (.small, 112)], view: …, detail: …) }`.
3. Add `.foo` to `WidgetRegistry.all`.

### Adding a service

A final class `FooService: NotchService` with `init(model:)` and `start()`, then one line in `ServiceRegistry.all`.

## Rename to Buddy Notch

| Old | New |
|-----|-----|
| `src/NotchDaemon`, `notch-daemon` binary | `src/BuddyNotch`, `buddy-notch` |
| `~/.copilot/notch/` | `~/.buddy-notch/` (hook.sh, buddy-send.py, icons, secrets.json) |
| LaunchAgent `com.copilot.notch.daemon` | `app.buddynotch.agent` (installed by `build.sh --install`, home path templated) |
| `/tmp/copilot-notch.sock`, `…-daemon.log`, `…-daemon.lock` | `/tmp/buddy-notch.sock`, `.log`, `.lock` |
| defaults `local.copilot-notch` | `local.buddy-notch` (data copied) |
| UTType `local.copilot-notch.page` | `local.buddy-notch.page` |

- **Kept on purpose:**
  - Code-signing identifier `local.copilot-notch.daemon` and certificate "Encoche Dev". macOS ties granted permissions to them.
  - Internal type names (`IslandModel`, `NotchController`…): "notch" is the hardware.
- **Agent hooks** in Claude, Copilot, Codex and Cursor now call `$HOME/.buddy-notch/hook.sh`; templates are in `hooks/`.
- **YAZIO client credentials** moved out of the code into `secrets.json` (not committed).
- **Input Monitoring** was lost because it is keyed by binary path: re-add `buddy-notch`.
- 2026-12-25: signing moved to a new self-signed certificate "Buddy Notch" and the dev identifier `app.buddynotch.dev` (the user accepted the one-time permission reset).
