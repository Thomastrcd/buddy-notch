# Why Buddy Notch asks for each permission

Every permission is optional: without it, only the feature in its row is off. Everything runs on the Mac. The only network calls are the weather (wttr.in), stock quotes (Yahoo Finance), and the YAZIO, Hevy and GitHub widgets if you use them.

| Permission (System Settings → Privacy & Security) | Feature | What the app does with it | Without it |
|---|---|---|---|
| **Input Monitoring** | Volume / brightness HUD in the notch; dictation key | Listens to the volume, brightness and right ⌥ keys only (event tap). Key presses are not logged or stored. | Apple's HUD only; no dictation shortcut |
| **Accessibility** ("App Management / protection override" on newer macOS) | Hide Apple's HUD; type the dictated text | Swallows the volume/brightness key event after showing its own HUD; sends one ⌘V to paste the dictated text where the cursor is. | Both HUDs show; dictated text stays in the clipboard |
| **Full Disk Access** | App notifications in the notch | Reads the macOS notification database (read-only) to show Messages, Mail… banners. This is the only way macOS exposes other apps' notifications. | No notifications in the notch |
| **Calendars** | Agenda widget, meeting mode | Reads upcoming events (3 days). | No agenda |
| **Reminders** | Reminders widget | Reads reminders, ticks and adds them. | No reminders widget |
| **Microphone + Speech Recognition** | Dictation (hold right ⌥) | Records only while the key is held; on-device speech recognition. | No dictation |
| **Location** | Weather | City-level position for the forecast, only if no city is set in Settings. | Weather from the city setting or an IP guess |
| **Automation** (Music, Spotify) | Music widget | Reads the current track and sends play / pause / next. | No music widget |
| **Desktop / Downloads folders** | Screenshot cord; AirDrop arrivals | Watches the screenshot folder and Downloads for new files. | No screenshot cord |
| **Administrator password** (once, optional) | Fan control | Installs a tiny root helper (`/Library/PrivilegedHelperTools/app.buddynotch.fanhelper`) that only accepts "status", "set 0–1" and "auto" from your user, and restores automatic fans if the app stops. | Fan speeds shown, not controllable |

Other things the app reads, without a macOS permission:

- **Agent hooks**: Claude Code, Codex, Cursor and Copilot send their status to a private socket (`~/.buddy-notch/run`, your user only). Permission answers go back the same way; risky commands always go back to the terminal.
- **Clipboard**: copy history kept in memory for the Copies tab.
- **Claude Desktop config** (`claude_desktop_config.json`): only to reuse the YAZIO / Hevy credentials of their MCP servers if you click "Connecter". Secrets are stored in `~/.buddy-notch/secrets.json` (mode 600).
