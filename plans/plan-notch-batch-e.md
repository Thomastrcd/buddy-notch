# Plan: batch E — light styles and settings window

## Decisions

| Topic | Decision | Why |
|---|---|---|
| Light style | Barre + contour (default, as before), Contour, Halo (wide soft glow under the island), Aucune | Few clear looks |
| Light colour | Ambre (default), Rose, Violet, Bleu, Vert, Arc-en-ciel (hue cycles over 6 s); levels keep their own colour unless turned off; intensity 30–100 %; "Tester" lights it 2.5 s | |
| Feature switches | One `Feature` enum, all on by default, stored as a dictionary in the defaults suite; checked at each entry point (ask, showLevel, showRecap, clipboard poll, screenshot scan, drop detection, keep-awake, sounds, "Toujours" button) | One place to add a switch |
| Permissions / questions off | The daemon answers empty at once → the agent asks in its own UI | Same path as "Répondre dans le terminal" |
| Start at login | `launchctl enable/disable gui/$UID/com.copilot.notch.daemon`, read with `print-disabled` | The LaunchAgent stays installed; no extra file |
| Settings window | Standard `NSWindow` with a grouped SwiftUI `Form`, opened from right-click → "Réglages…" | No Dock icon needed (accessory app) |

## Testing

- Build clean; daemon running; a benign Claude ask still pending and released (features on by default); `print-disabled` shows the agent enabled.
- Manual: every toggle, styles, colours, intensity, "Tester", start-at-login toggle.

## Light: notch kept dark (added)

- The menu-bar beam across the screen is kept, with a hole the width of the island (soft 14 pt edges), so the notch itself is not lit.
- The outline glow is masked to the lower part of the island (top edge dark).
