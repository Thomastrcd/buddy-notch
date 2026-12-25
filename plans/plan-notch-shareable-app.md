# Plan: shareable Buddy Notch.app

## Goal
Friends install Buddy Notch from a `.dmg` without a terminal: drag to Applications, open, follow the quick setup. Free distribution (no Apple Developer ID), so Gatekeeper asks once ("Open Anyway").

## Design

```mermaid
flowchart LR
    B[build.sh --app] --> A[Buddy Notch.app]
    A --> D[BuddyNotch.dmg]
    D -->|drag to /Applications| L[First launch]
    L --> S[Sync hook.sh, buddy-send.py, icons to ~/.buddy-notch]
    L --> R[SMAppService login item]
    L --> Q[Quick setup: permissions + Connect agents]
    Q --> H[HookInstaller merges JSON configs]
```

| Part | Change |
|------|--------|
| Bundle | `Buddy Notch.app/Contents/{Info.plist, MacOS/BuddyNotch, Resources/{hook.sh, buddy-send.py, buddy-fan-helper, icons/, hooks/, AppIcon.icns}}`. Bundle id `app.buddynotch.BuddyNotch`, `LSUIElement`. |
| `Core/AppInstall.swift` | `isBundle`, `resource(name)` (bundle or `~/.buddy-notch`), `syncScripts()` at launch (keeps the stable `$HOME/.buddy-notch/hook.sh` path the hooks call), login item via `SMAppService.mainApp` (bundle only; the dev build keeps its LaunchAgent). |
| `Core/HookInstaller.swift` | For Claude, Codex, Cursor, Copilot: detect the agent (config dir exists), detect our hooks (`.buddy-notch/hook.sh` in a command), merge template entries without touching others, one-time backup `*.buddy-backup`. Codex: also `[features] hooks = true` in `config.toml`. |
| Setup checklist | New item "Brancher tes agents IA" (one click), "Lancer à l'ouverture de session" item for the bundle; Finder reveal points at the app. |
| Fan helper | Install script copies from `AppInstall.resource("buddy-fan-helper")`. |
| `build.sh --app` | Builds the bundle, generates the icon (`scripts/make-icon.swift`), signs (Encoche Dev if present, else ad hoc; helper first), makes `build/BuddyNotch.dmg` (app + Applications link). |
| README | "Install (friends)" section: dmg, Open Anyway, quick setup. |

## Testing
- Build the bundle and dmg; `codesign --verify --deep`; mount the dmg and list it.
- HookInstaller on temp copies of real configs: idempotent (second run adds nothing), other hooks kept, valid JSON.
- Running the bundle on this Mac exits on the single-instance lock while the dev daemon runs (no double notch).
