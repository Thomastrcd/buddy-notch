# Plan: batch F — paste/undo echo, replace the system HUD, app notifications

## Decisions

| Topic | Decision | Why |
|---|---|---|
| Permission | One Accessibility grant (asked once, polled every 3 s); the signed binary keeps it across rebuilds | One active event tap covers both keyboard features |
| Paste / undo / screenshot echo | Tap on `keyDown`, never swallowed: ⌘V "Collé", ⌘Z "Annulé", ⇧⌘Z "Rétabli", ⇧⌘3/4/5 "Capture"; no autorepeat | |
| Replace system HUD | Tap on system-defined events (subtype 8): volume up/down/mute and brightness up/down are swallowed and applied here (CoreAudio `VirtualMainVolume` + mute, private `DisplayServicesSetBrightness`), steps 1/16, ⇧⌥ = 1/64; the notch HUD shows through the existing level polling | macOS has no API to hide its HUD; swallowing the key is the only way |
| Safety | A key passes to macOS when the volume is not settable (HDMI…), brightness API missing, in meeting mode, or the level HUD is off; tap re-enabled after a timeout | Never lose volume/brightness control |
| App notifications | Best effort: poll the Notification Center process (`com.apple.notificationcenterui`) through Accessibility every 1 s; a banner = pressable AXGroup with ≤ 6 static texts; one new banner → `.notice` mode 4.5 s (title + body). Logged as `notice …` | No public API; private layout, may need tuning |
| Switches | Settings section "Système": pasteEcho, systemHUD, appNotices | |

## Testing

- Build clean; daemon running; Accessibility asked (log `keys: asking Accessibility`).
- After the grant: log `keys: tap installed`; volume/brightness keys → no macOS HUD, notch HUD; ⌘V → "Collé"; a notification → `notice` log line.

## Implementation notes

- macOS 27 moved general Accessibility access out of the "Accessibility" pane (now only for apps with an Accessibility designation) into Privacy & Security → "System & App Protection Override" (per-app destinations or "Control Your Entire Mac and All Apps"). "Input Monitoring" still exists.
- So the keyboard tap is split: listen-only tap with Input Monitoring (shortcut echoes); active tap, which can swallow volume/brightness keys, only with override access. The daemon upgrades the tap when access arrives (checked every 3 s).
- App notifications need override access with the Notification Center as destination.

## Notifications in the notch v2 (added)

- Accessibility can't be granted on macOS 27 for this binary, so the AX banner reader never ran. New path: read the Notification Center database (`~/Library/Group Containers/group.com.apple.usernoted/db2/db`, SQLite, read-only) every 1.5 s; new `record` rows → `req.titl/subt/body` + app bundle id. Needs Full Disk Access (Settings shows the state and a button).
- Look like the reference: app icon 44 pt, app name, bold "title · subtitle", body on 2 lines; 6 s; click opens the app.
- The macOS banner still shows too (can be turned off per app in Notifications settings).

## Quick setup (added)

- `SetupItem` checklist (notifications / Full Disk Access, input monitoring, calendar + reminders, YAZIO, Hevy): status, why, exact steps, one button (opens the right Privacy pane and reveals the binary, or connects). Refreshed every second.
- Island: orange "N réglages" pill at the left of the home header → "Configuration" page. Settings window: "Configuration rapide" section first.

## More ⌘ shortcut echoes (added)

- `LevelKind.command` with its own symbol and light colour; table of ⌘ (and ⇧⌘) key codes: save, save as, select all, cut, find, find next, new, new folder, new tab, reopen tab, close, quit, print, reload, bold, italic, underline, settings, zoom +/−/0, minimise, hide, open, move to trash. Label shows the front app ("Enregistré · Cursor"). Same toggle as the paste echo. Works with the listen-only tap.
