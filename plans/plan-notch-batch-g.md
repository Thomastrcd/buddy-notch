# Plan — Batch G: meeting under the camera, cord+, Lumi, Codex/Cursor, animated themes, clock and sky

## Goal

Close the gaps with a notch app's features page (items 3–8 of the comparison).

## Design

```mermaid
flowchart LR
    Cal[EventKit events] --> Soon[meetingSoon ≤ 15 min] --> Compact[compact ears: calendar + "dans 5 min"]
    Shots[Desktop screenshots] --> Cord
    AirDrop[~/Downloads, quarantine agent sharingd] --> Cord
    Cord --> QL[QuickLook thumbnails: images, videos, files]
    Hooks[Claude / Copilot / Codex / Cursor hooks] --> Sessions --> Lumi[fireflies in the compact ear and agents widget]
    Themes[ThemeID + animated scenes] --> Backdrop[TimelineView + Canvas]
```

| Item | Decision |
|------|----------|
| 3 Meeting | `meetingSoon`: first timed event starting within 15 min (or started < 5 min ago). Compact mode shows a calendar dot + "dans N min" / "maintenant" when no agent needs attention. Clock tick every 20 s. Feature `meetingSoon` |
| 4 Cord | Feature `instantShots`: sets `com.apple.screencapture show-thumbnail = false` (restored when off). Feature `airdropCord`: watch ~/Downloads, new file whose quarantine agent is `sharingd` joins the cord. Thumbnails through QuickLookThumbnailing (videos show a frame). Right-click "Masquer la corde"; a 3 pt edge strip brings it back on hover |
| 5 Lumi | `Firefly` view per session: glowing core + halo, flicker, bobbing; white working, orange attention, green done. Several dance with phase offsets; the one waiting steps forward (bigger, lower). Used in the compact ear and the agents widgets (logo kept small next to it) |
| 6 Codex / Cursor | Codex `~/.codex/hooks.json` (SessionStart, UserPromptSubmit, Pre/PostToolUse, Stop, SessionEnd → `status codex …`). Cursor `~/.cursor/hooks.json` replaces the dead previous notch app entries (beforeSubmitPrompt, after* , stop → `status cursor …`, `conversation_id` as session). Icons: Cursor.app icon, Codex SF symbol fallback. Backups kept |
| 7 Themes | New animated `ThemeID`s: Marbre, Ondes, Chrome, Sumi, Riso, Opale; drawn with Canvas in a 20 fps TimelineView, only while the island is open |
| 8 Clock / sky | `HomeCard.clock` (Élastique: digits spring on change; Analogique; Mini). Weather widget gets an animated sky (sun rays, drifting clouds, rain, snow, night stars) by condition |

## Testing

- Build clean; daemon running; log lines for AirDrop watch and hooks.
- Hooks: send fake `status codex working` / `status cursor done` through hook.sh and check sessions.
- Manual: meeting pill, cord hide/show, themes, clock.

## Results

- Build clean; daemon running; log shows "screenshots: watching" and "airdrop: watching Downloads"; `show-thumbnail` now 0.
- Fake `status codex working` and `status cursor done` (Cursor payload with `conversation_id` / `workspace_roots`) created sessions with the right agent and project; test sessions ended.
- CPU: blurred firefly halos cost ~46 % while an agent works; replaced by radial gradients at 20 fps → ~10 %.
- Backups: ~/.cursor/hooks.json.bak-previous. Codex hooks written to ~/.codex/hooks.json (old previous notch app file stays as .bak-previous).

## CPU near zero + buddy (follow-up)

- Agent indicator, equalizer: CALayers with repeating CAAnimations (animated by the render server, no SwiftUI frame per tick). Fireflies replaced by a little walking buddy (round body, blinking eyes, cheeks, swinging legs): walks while working, jumps when it needs you, rests and breathes when done; the waiting one is bigger, others dimmed.
- Notifications: the SQLite DB is only opened when its file or WAL mtime changes; AX tree walk only as a fallback.
- Measured: ~46 % → ~10 % → ~1–2 % while an agent works.
- Fix: a Claude status event without `session_id` created a ghost session (id "claude") that never received "done", so the buddy kept walking and the timer kept counting while nothing ran. Such events (except Copilot, which has no ids) are ignored, and ghost sessions are pruned, also after a restart. Buddy animations restart when the view returns to the window or the window becomes visible again.
