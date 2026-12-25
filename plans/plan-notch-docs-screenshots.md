# Plan: docs with screenshots

## Goal
Show what Buddy Notch looks like (README, widget reference) without publishing any personal data.

## Design
- `Debug/DocShots.swift`, socket command `docshots`: a separate `IslandModel` filled with fictional data (agents, music, weather in Lisbon, events, health, repos `demo/*`, quotes). Shared stores (devices, stocks, countdowns, system stats) are swapped for demo values and restored; `IslandModel.defaults` points to a throwaway suite during the render so real pages are never written.
- Offscreen `ImageRenderer` limits, handled with `\.docRender`: horizontal / vertical `ScrollView` → plain layout (`MaybeScroll`), CALayer buddies → SwiftUI fireflies; text fields (Note, calculator) and the camera are skipped; app icons are flattened to bitmaps (workspace icons washed out the whole render); the permission shot waits for the anti-misclick delay and is masked to the island shape.
- `scripts/docshots.sh` renders, copies to `docs/images/` and compresses with pngquant (~1 MB total).
- Docs: README hero image + screenshots table, `docs/reference/widgets.md` (one section per widget).

## Testing
- Settings domain exported before and compared after a render: no change made by the render.
- Every shot checked visually and scanned for the offscreen placeholder yellow.
