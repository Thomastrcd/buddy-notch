# Plan: themes and a cleaner editor

## Problems (user screenshot)

- Editor: name labels and ◐ / − / + badges sit on top of the previews and overlap them; long hints; previews cut at the edge.
- One look only; "Fond" is a gradient overlay, not a theme: cards, tabs and accents never change.

## Decisions

| Topic | Decision |
|---|---|
| Theme tokens | `ThemeTokens`: backdrop gradient, card surface, card stroke, accent, outlined cards. Passed down with a SwiftUI environment value from `IslandRoot`; `Card`, `WidgetBox`, detail panels and tabs read it |
| Themes | Nuit (default), Graphite, Aurore, Océan, Braise, Forêt, Lavande, Rose, Néon (outlined cards), Photo (user picture). The old "Fond" value migrates (none→Nuit, aurora→Aurore…) |
| Notch blending | The top of the open island stays black (notch height), the theme fades in below it |
| Accent | Selected tab, edit buttons, widget header icons, editor selection |
| Editor | Header shows a "Widgets / Thèmes" switch and a "Terminé" pill instead of the tabs. Widgets page: "Accueil" row (previews, name under each, ◐ and ✕ only on hover, drag to reorder, drag down to remove) and "Ajouter" (chips per widget, then its looks, click or drag to add, "Ajouté" when present). Thèmes page: grid of mini island previews |

## Testing

- Build clean; daemon running; old `homeBackground` migrates.
- Manual: each theme, editor hover controls, add / reorder / remove.
