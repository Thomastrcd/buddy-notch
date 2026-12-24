# Plan: batch B — home and tools

## Scope

Reminders to tick · pinned note · calculator · Pomodoro · teleprompter · customisable home (cards, order, background).

## Decisions

| Topic | Decision | Why |
|---|---|---|
| Navigation | Tabs: Accueil · Copies · Outils. Outils = Calculatrice / Pomodoro / Prompteur (icon column) | Same island size (560 × notch + 168) |
| Home | Horizontal row of cards chosen and ordered by the user: Agents, Musique, Météo & agenda, Rappels, Note, Pomodoro. "Personnaliser" button → edit mode (show/hide, move left/right, background) | Customisable without a settings window |
| Background | Presets (Aucun, Aurore, Océan, Braise, Graphite) as soft gradients, or a photo picked with `NSOpenPanel`; darkened for legibility | Own visuals |
| Persistence | `UserDefaults(suiteName: "local.copilot-notch")`: cards, background, photo path, note, teleprompter text and speed, Pomodoro durations | Survives restarts |
| Reminders | EventKit, incomplete reminders, 6 first (due date first); tick → `isCompleted = true`; refresh on `EKEventStoreChanged` | Native data |
| Permissions | Embed an `Info.plist` in the binary (`-sectcreate __TEXT __info_plist`) with a bundle id and usage strings for Calendars, Reminders, Apple Events; `build.sh` does the build | TCC needs usage strings; also fixes the calendar card |
| Text input | Panel becomes key only when a field is clicked; while it is key the island does not auto-close on mouse leave (click elsewhere / Esc closes) | Typing a note must not be interrupted |
| Calculator | Own parser (+ − × ÷ % ^, parentheses, unary minus, `,` or `.` decimals); live result; "Copier" | `NSExpression` raises on bad input and would crash the daemon |
| Pomodoro | 25 / 5 / 15 min, long break every 4; play/pause, reset, skip; compact island shows the remaining time; end of phase → sound + 3 s echo | Classic rhythm |
| Teleprompter | Text + speed (20–120 pt/s); Play → `.prompter` mode under the notch (near the camera), text scrolls up with faded edges; click or Esc stops; priority above hover | Reading while looking at the camera |

Mode priority: permission > prompter > expanded > level > recap > echo > compact > closed.

## Testing

- `build.sh` builds without warnings; `otool -s __TEXT __info_plist` shows the plist.
- Calculator parser: unit checks run from a small Swift test file (`2+3*4=14`, `(1+2)^2=9`, `-3+5=2`, `10/4=2,5`, `1/0` → error, `2+` → error).
- Pomodoro with a 3 s test duration over the socket-free path: phase switches.
- Manual: reminders tick, note persists after restart, prompter scrolls, home edit mode and background.

## Implementation notes

- Build and install with `./build.sh --install` (embeds `src/Info.plist`, copies scripts and icons, `launchctl kickstart`). Plain `swiftc` builds lose the usage strings.
- Tested: build clean; `__info_plist` present; calculator parser 14/14 cases (incl. `1/0`, `2+`, `((2)` → no result, `2^3^2 = 512`, French formatting `1 234 567,891`); Reminders access granted (log), daemon running under launchd.
- Not tested (needs the screen): every view, Pomodoro phase switch, teleprompter scrolling, home editor and photo background.
- Teleprompter has priority over hover; click on it or Esc pauses it.
