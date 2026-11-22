# Asset credits

Every third-party asset shipped with the game, its author, official source and licence.
Sections are grouped by track so they can be extended independently.

## UI: fonts and icons

| Asset | Author | Source | Licence | Files |
|---|---|---|---|---|
| Inter 4.1 (Regular, Medium, SemiBold, Bold static TTF) | Rasmus Andersson | https://github.com/rsms/inter (release v4.1, `Inter-4.1.zip`) | SIL Open Font License 1.1 | `assets/fonts/Inter-*.ttf`, licence text in `assets/fonts/Inter-LICENSE.txt` |
| Tabler Icons 3.x (outline set, 31 icons: layout-dashboard, building-skyscraper, package, users, chart-pie, report-money, coins, trophy, news, wifi, wifi-off, bell, x, check, alert-triangle, trending-up, trending-down, user-plus, rocket, power, cash, briefcase, target, info-circle, circle-check, circle-x, chevron-right, currency-euro, clock, plus, minus) | Paweł Kuna and contributors | https://github.com/tabler/tabler-icons | MIT | `assets/ui/icons/*.svg`, licence text in `assets/ui/icons/Tabler-LICENSE.txt` |

Notes
- The Tabler SVGs were copied unchanged except that the `currentColor` stroke was replaced by white
  (`#FFFFFF`) and the metadata comment header was removed, so the UI can tint them through theme icon colours.
- Tabular numerals come from the Inter `tnum` OpenType feature (enabled in `themes/entrepreneur_os.tres`).
