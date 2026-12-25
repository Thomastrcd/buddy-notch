# Plan: batch D — shelf and screenshot cord

## Decisions

| Topic | Decision | Why |
|---|---|---|
| Drop on the notch | Detect a file drag (drag pasteboard `changeCount` changes while the button is down, with file URLs); near the top centre (≤ 90 pt from the top, ± 320 pt) the island opens a drop zone (`.drop` mode, 440 × notch + 110). SwiftUI `onDrop(of: [.fileURL])` adds the files | No drag events reach a window the cursor isn't over; polling the drag pasteboard is cheap |
| Shelf | New tab "Étagère": file tiles (icon, name); drag a tile out to any app; buttons AirDrop (one / all), Afficher dans le Finder, Retirer, Tout retirer. Stores references (paths), not copies; persisted; missing files dropped at load | Files stay where they are |
| Tabs | Accueil · Copies · Étagère · Outils; only the selected tab shows its title | Fits 560 pt with the search field |
| AirDrop | `NSSharingService(named: .sendViaAirDrop)` | System AirDrop sheet |
| Screenshot cord | Watch the screenshot folder (`com.apple.screencapture` `location`, default Desktop) with a `DispatchSource` on the directory; new image whose name starts with "Capture d’écran" / "Screenshot" / "Enregistrement" within 10 s → hangs on a cord on the right screen edge (own small panel). Keeps the last 5. Opens for 6 s, then folds to a thin tab; hover unfolds | Screenshots at hand, own visuals |
| Cord actions | Drag a shot to an app; click = open; right-click: Copier, Afficher dans le Finder, Placer dans la corbeille, Retirer de la corde; "Tout retirer" | |
| macOS thumbnail delay | Not changed (would need `defaults write com.apple.screencapture show-thumbnail -bool false`); mentioned to the user | Don't change system settings silently |

## Testing

- Build clean.
- Create a file named "Capture d’écran test.png" in the screenshot folder → cord shows it (log line); delete it → gone at next action.
- Manual: drag a Finder file to the notch → shelf; drag it out; AirDrop sheet opens.

## Implementation notes

- The screenshot watcher runs on its own queue: the first `open()` of Desktop waits for the macOS privacy prompt and froze the main thread when done there.
- `build.sh --install` removes the installed binary before copying: overwriting a signed binary in place got the new process killed (`OS_REASON_CODESIGNING`, launchd "spawn failed").
- Tested: build clean; daemon running; a file "Capture d’écran test-encoche 2.png" created on Desktop was detected (log); deleting it removes it from the cord.
- Not tested (needs the screen): drop zone while dragging, shelf tiles and drag-out, AirDrop sheet, cord rendering and hover.
