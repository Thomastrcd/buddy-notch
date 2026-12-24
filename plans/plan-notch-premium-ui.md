# Plan: premium "island" UI for notch-daemon

## Context

The current bar is a black rectangle that resizes with a 0.12–0.28 s ease, emoji chips and grey text. It looks cheap.
Target: the *format* of notch apps : an island that grows out of the notch, live
agent status, an orange "waiting" state, and answering the permission from the bubble.
Own implementation and visuals only: no third-party assets, names, icons or copied layouts.

## Decisions

| Topic | Decision | Why |
|---|---|---|
| UI stack | SwiftUI views in an `NSHostingView`, AppKit kept for the panel, socket, hooks | Springs, morphing shapes and transitions are native in SwiftUI; one `swiftc` file still builds |
| Window | One fixed transparent panel (max island size) at the top centre; only the island is drawn | Animate the island, not the window frame: smooth springs, no layout-vs-frame bugs (cause of the stuck bar) |
| Clicks | `ignoresMouseEvents = true` unless the mouse is inside the island's current shape | The transparent area never blocks the menu bar |
| Shape | Custom `Shape`: flush top, concave "shoulders" at both top corners, bottom radius 10 (closed) → 24 (open) | Reads as the notch itself growing |
| Motion | `.spring(response: 0.38, dampingFraction: 0.78)`; content fades + scales from 0.96, staggered 30 ms | The "liquid" feel |
| Icons/type | SF Symbols, SF Pro; primary white, secondary white 55 %; no emoji | Native look |

## States

```mermaid
stateDiagram-v2
    [*] --> Closed
    Closed --> Compact: agent thinking / music playing
    Compact --> Closed: idle
    Closed --> Expanded: hover on notch
    Compact --> Expanded: hover on notch
    Expanded --> Closed: mouse leaves / click elsewhere / Esc
    Closed --> Permission: ask from hook
    Compact --> Permission: ask from hook
    Permission --> Compact: Allow / Deny (green or red flash 1.5 s)
    Permission --> Closed: Terminal / Esc / 90 s / close hook
```

- **Closed**: exactly the notch (185 × 32 pt), invisible on the hardware notch.
- **Compact**: notch + ~70 pt "ears": left = pulsing status dot / agent glyph, right = elapsed time or music bars.
- **Expanded** (hover, ~520 × 150 pt): row of cards — Agent (status, project, last command, timer), Now playing (artwork, title, ⏮ ⏯ ⏭), Weather + next event.
- **Permission** (~560 × 170 pt): orange glow pulsing around the island; project + command in a monospaced card; buttons *Refuser* (secondary), *Autoriser* (primary); *Répondre dans le terminal* as a text link (Esc). Buttons enabled after 0.8 s (kept).

## Implementation steps

1. `IslandModel: ObservableObject` — state (closed/compact/expanded/permission), agent info, music, weather, calendar. Existing modules write into it instead of owning `NSTextField`s.
2. `IslandShape` (animatable width, height, bottom radius, shoulder radius).
3. SwiftUI views: `CompactView`, `HomeView` (3 cards), `PermissionView`, glow modifier.
4. `NotchPanel` fixed frame + `NSHostingView`; hover poll (existing 0.1 s timer) computes the island rect from the model and toggles `ignoresMouseEvents`; triggers only on the physical notch rect (kept).
5. Agent status: `show` hook → compact "thinking"; `close` → idle (no hook changes needed).
6. Music: Apple Music/Spotify artwork via AppleScript (`artwork url` for Spotify, `raw data of artwork` for Music); controls via existing `playpause` + `next/previous track`.
7. Keep unchanged: socket protocol, risk filter, 90 s timeout, Terminal = empty answer, close-hook release, single-instance lock.

## Testing

- `swiftc` build without warnings.
- Geometry script (`CGWindowListCopyWindowInfo`): panel frame fixed; island closed = notch rect.
- Socket smoke tests with `notch-send.py`: `show`, `close`, and a fake `ask` payload (`{"toolArgs":{"command":"echo test"}}`) → answer with each button, check JSON written / nothing for Terminal.
- Manual: hover/leave, click a menu-bar icon beside the notch, Esc, permission while mouse away, music playing.

## Out of scope

Clipboard, shelf, teleprompter, voice, key sounds, glow themes, settings UI.

## Implementation notes (deviations)

- No ↩ shortcut on *Autoriser*: it needs the panel to be key, which would steal focus from the terminal; a stray Return could approve a command.
- No `@State`: the command-line toolchain lacks the SwiftUI macro plugin. Pulses (glow, dot) are driven by `TimelineView`.
- Find My chip dropped (not in the three cards).
- Hover poll is 50 ms (was 100 ms) so the click pass-through toggles quickly.
