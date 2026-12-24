# Plan: batch A — quick wins

## Scope

1. Launch at login, restart on crash.
2. Keep the Mac awake while an agent works.
3. Battery light: amber ≤ 20 %, red ≤ 10 % (on battery), green when plugged in.
4. Caps Lock indicator.
5. Opening behaviour: instant / delay / click only.
6. Display without a notch: capsule under the menu bar.
7. End-of-session recap card.

## Decisions

| # | Decision | Why |
|---|---|---|
| 1 | `~/Library/LaunchAgents/com.copilot.notch.daemon.plist`: `RunAtLoad`, `KeepAlive = {SuccessfulExit: false}`, `ThrottleInterval 5`, loaded with `launchctl bootstrap gui/$UID` | Restarts after a crash, not after a clean exit (second instance exits 0) |
| 2 | `IOPMAssertionCreateWithName(PreventUserIdleSystemSleep)` while a session is working or waiting; released when none | Same as `caffeinate -i`; display may still sleep |
| 3 | Poll `IOPSCopyPowerSourcesInfo` every 30 s; show a 3 s "level" echo on threshold crossing and on plug/unplug; menu-bar light in amber / red / green | No permission; not a permanent light |
| 4 | Poll `CGEventSource.flagsState(.combinedSessionState)` for `.maskAlphaShift` every 0.2 s; 1.2 s echo "MAJ" on change | No Input Monitoring needed |
| 5 | Right-click on the island → menu "Ouverture : immédiate / avec délai (0,35 s) / au clic"; stored in `UserDefaults(suiteName: "local.copilot-notch")`; click mode opens on a click on the notch | No settings window yet (batch E) |
| 6 | No notch (`safeAreaInsets.top == 0`): closed island hidden; other states drawn as a rounded capsule 6 pt under the menu bar, trigger = top-centre 200 × menu-bar-height; panel and sizes recomputed on `didChangeScreenParametersNotification` | Never a black bar over the menu bar |
| 7 | On `done`, if the turn lasted ≥ 30 s: 4 s recap card (logo, "Claude a terminé", project, duration, number of tool calls); counts from `PostToolUse` (`hook_event_name`, or an extra `tool` arg for Copilot) | Short turns only get the green light |

Mode priority: permission > expanded > level > recap > echo > compact > closed.

## Testing

- Build without warnings; `launchctl print gui/$UID/com.copilot.notch.daemon` shows it running; `kill -9` → relaunched; second manual launch exits.
- `pmset -g assertions` shows the assertion while a fake session is working, gone after `done`.
- Caps Lock / volume / brightness → echo (manual).
- Fake 31 s session over the socket → recap card; 5 s session → no card.
- Right-click menu persists the choice across restarts.

## Implementation notes

- Tested: LaunchAgent running; `kill -9` → relaunched by launchd; a second manual launch exits 0; `pmset -g assertions` shows "Encoche : un agent IA travaille" while a session works; 31 s fake turn with 3 `PostToolUse` → recap (no crash).
- Not tested (needs the screen / keys): Caps Lock, battery thresholds, right-click menu, delay / click opening, no-notch capsule.
- Copilot `postToolUse` hook now passes `tool` so tool calls are counted; Claude uses `hook_event_name`.
- The daemon is now started by launchd only (`~/Library/LaunchAgents/com.copilot.notch.daemon.plist`). Reload after a rebuild: `launchctl kickstart -k gui/$(id -u)/com.copilot.notch.daemon`.
