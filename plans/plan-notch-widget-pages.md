# Plan: widget detail pages and drag-and-drop home editor

## Decisions

| Topic | Decision |
|---|---|
| Open a widget | Click on a card background (its buttons keep their action) → detail page inside the island (600 × notch + 280); "‹ Name" pill to go back; closing the island or changing tab resets it. Note: expand button (its editor takes the clicks) |
| Music page | 150 pt artwork, title / artist / album, seekable timeline, big controls, app volume slider (AppleScript `sound volume`), "Ouvrir Spotify/Musique" |
| Agents page | Every session: state, time, last message, tool count, folder (opens in Finder), per-session auto-approve toggle. `AgentSession.cwd` added |
| Weather & agenda page | wttr.in `format=j1&lang=fr`: place, temp, feels, humidity, wind, next 7 hours, 3 days. Events of the next 3 days (incl. all-day), grouped by day, calendar colour, location |
| Reminders page | Up to 20 reminders, tick to complete, field to add one to the default list |
| Pomodoro page | Big timer + focus / break / long break durations (persisted) |
| Home editor | Two rows of real widget previews (scaled 0.6, inert): "Sur l'accueil" (drag to reorder, drag down or − to remove) and "Widgets disponibles" (drag up or + to add); live reorder through a `DropDelegate`; background picker kept |
| Install | `build.sh` copies to a temp name then `mv` over the binary: `rm`+`cp` still got the first launch killed ("Launch Constraint Violation") |

## Testing

- Build clean; daemon running, no crash report after install.
- wttr.in JSON parsed shape checked (11°, "Couvert", 3 days, place); Spotify album and volume returned by AppleScript.
- Manual: each page, drag-and-drop reorder / add / remove.

## Edit mode like the iPhone (added)

- Long press (0.45 s) on a home widget → `jiggle`: widgets wiggle (TimelineView rotation, ±1.3°), inert; "−" badge removes, ◐ badge cycles the look, drag to reorder (same `CardDrop`), dashed "+" slot at the end.
- Header in this mode: "+" (opens the widget gallery), palette (themes), "OK". The gallery's button reads "Retour" and goes back to the wiggling home. Closing the island ends the mode.

## Hevy widget (added)

- Official API `api.hevyapp.com/v1`, `api-key` header; key from Claude Desktop's MCP env (`HEVY_API_KEY`) or pasted once (Keychain `hevy.key`).
- 20 latest workouts + count + routines; this week (Mon–Sun dots), volume (kg × reps, warm-ups excluded), duration, last workout with best set per exercise, next routine = least recently done. Looks: Standard, Mini (sessions this week), Large. Refresh every 30 min and on open (≥ 5 min apart).
- Checked: key works (216 workouts, last "Pull", 3 routines); no Hevy error in the daemon log after install.

## Home pages (added)

- `HomePage` (name, SF Symbol, widget ids), stored as JSON (`homePages`) + `pageIndex`. `homeCards` is now a computed view of the current page, so all editing code is unchanged.
- First run: old home → "Accueil", plus "Santé" (YAZIO, Hevy, YAZIO mini) and "Dev" (Agents large, GitHub, Pomodoro ring).
- Page switcher left of the tabs (icons, current one named). Edit mode: switcher in the header with names; right-click a page → rename (inline field), icon, move left / right, delete; "+" menu → empty page or a template (Santé, Dev, Focus); drop a dragged widget on a page chip to move it there. Empty page shows "+".

## Pages editor and per-page theme (added)

- `HomePage.theme` (optional ThemeID): switching page applies it, else the default theme; choosing a theme saves it on the current page.
- Editor gets a third tab "Pages": a card per page (theme preview with theme menu, icon menu, name field, widget count, move ←/→, delete), "Nouvelle page" (empty or template). Edit-mode header gets a Pages button.

## Page management v2 (replaces the page switcher and the Pages tab)

- Normal: the home tab shows the current page's icon and name; page dots on the right of the header (click to switch, hover = name).
- Edit mode (long press): wiggling widgets, "Personnaliser" button, page dots, "OK".
- "Personnaliser" (790 wide): left sidebar of pages (click to select, selected row = name field, icon menu, "…" → up / down / delete, widget count, drop a widget on a row to move it there, "Nouvelle page" → empty or template); right: Widgets | Thème for the selected page.

## Trackpad paging (added)

- Home shows all pages side by side (`pager`); a local `.scrollWheel` monitor turns a horizontal two-finger swipe into `pageDrag` (live offset, rubber band at the ends); on lift it snaps with a spring to the next / previous page (18 % of the width or a quick flick). Vertical scrolls and other tabs are untouched; momentum is swallowed.
- A page whose widgets don't fit is scaled down slightly instead of scrolling (the scroll would fight the swipe). Edit mode keeps the scrollable row.
- Update: no scale-down. A horizontal swipe first scrolls the current page's row (`rowOffset`, with inertia); only what goes past the end of the row moves the page (`pageDrag`), and releasing past 15 % (or a flick while already past the end) switches page. Going back lands at the end of the previous row, so all pages read as one continuous strip. Page icon / new page / page actions use inline buttons (SwiftUI `Menu` didn't open from the non-activating panel).
- Fix: a swipe whose "ended" event never reached the notch left `pageDrag` at the rubber-band offset (row shifted ~20 pt, first widget spilling past the island edge). The tick now settles any leftover drag 0.3 s after the last scroll event; closing the island resets it. Debug: `notch-send.py snapshot` renders every page to /tmp/notch-snap-N.png.
- Page list: rows are draggable to reorder (live, `PageRowDrop`), ≡ grip as a hint; the selected row is no longer a text field (it swallowed the drag) — double-click the name to rename. Widgets dropped on a row still move to that page.
- Root cause of the "missing card background" on screen: content moved with `.offset` inside a clipped container (custom row scroll and the page strip) — SwiftUI culled shape layers (card fills, rings) with a stale rect while text stayed. Now: each page row is a native horizontal `ScrollView` (inertia, correct clipping; `onScrollGeometryChange` publishes whether it is at its start / end); the strip is shifted by layout (negative leading padding), not `offset`; only the current page and its neighbours are built. The swipe monitor lets the scroll view have the gesture and only takes over (page drag) once the row is at its edge in that direction.
- **Weather and agenda split (2026-12-25):** the combined "Météo & agenda" widget (`info`) became two widgets, each with standard / small / wide looks and its own detail page:
  - `weather`: standard = sky card; small = icon, temperature, place; wide = sky card plus the next 5 hours.
  - `agenda`: standard = day plus 2 events and a "+N" counter; small = day plus the next event (all-day events count); wide = the same as standard, wider.
  - Stored ids are migrated at load: `info` → `weather.small` + `agenda.small`, `info.weather` → `weather`, `info.agenda` → `agenda`. The unused `WidgetStyle.weather` / `.agenda` looks were removed.
