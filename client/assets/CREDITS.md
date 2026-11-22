# Asset credits

Every third-party asset in this project is CC0 (public domain) or under a permissive licence, and was
downloaded from the author's official site only. Nothing here is a mirror copy. Credit is not
required for CC0 but is given anyway.

## 3D world (models, sky)

| Asset | Author | Source | Licence | Used for |
|---|---|---|---|---|
| Furniture Kit 2.0 | Kenney | https://kenney.nl/assets/furniture-kit | CC0 1.0 | Office walls, windows, doorway, desk, chair, monitors, shelves, sofa, rugs, lamps, plants (`assets/models/furniture/`) |
| City Kit (Commercial) 2.1 | Kenney | https://kenney.nl/assets/city-kit-commercial | CC0 1.0 | Neighbouring buildings and skyline (`assets/models/city/commercial/`) |
| City Kit (Suburban) 2.0 | Kenney | https://kenney.nl/assets/city-kit-suburban | CC0 1.0 | Street trees and planters (`assets/models/city/suburban/`) |
| City Kit (Roads) 2.2 | Kenney | https://kenney.nl/assets/city-kit-roads | CC0 1.0 | Road, zebra crossing, sidewalk, street lamps (`assets/models/city/roads/`) |
| Car Kit 3.1 | Kenney | https://kenney.nl/assets/car-kit | CC0 1.0 | Parked and driving cars (`assets/models/cars/`) |
| Mini Characters 2.0 | Kenney | https://kenney.nl/assets/mini-characters | CC0 1.0 | Animated founder and street pedestrians, with idle, walk, sprint and sit clips (`assets/models/characters/`) |
| Kloofendal 48d Partly Cloudy (Pure Sky), 2k HDR | Greg Zaal (original), Jarod Guest (sky edits) | https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky | CC0 1.0 | Sky, ambient light and reflections (`assets/hdri/`) |

Only the files the game uses are kept in the repository (a subset of each kit). Kenney's licence
text for each kit is CC0 1.0: https://creativecommons.org/publicdomain/zero/1.0/

## Generated in code (no third-party material)

| Asset | Where | Notes |
|---|---|---|
| Oak plank floor texture | `scripts/world/procedural_textures.gd` | Deterministic, drawn at start-up |
| Desk monitor image | `scripts/world/procedural_textures.gd` | Decorative dashboard pattern, no numbers |
| Framed wall art | `scripts/world/procedural_textures.gd` | Abstract colour fields in the game palette |
| Interaction highlight shader | `assets/materials/interact_highlight.gdshader` | Rim glow, original |

## Audio

| Asset | Author | Source | Licence | Files used |
|---|---|---|---|---|
| Interface Sounds 1.0 | Kenney | https://kenney.nl/assets/interface-sounds | CC0 1.0 | `assets/audio/ui/`: click_001, confirmation_001, error_001, open_001, close_001, toggle_001, tick_001, select_001, back_001 (.ogg) |
| UI Audio 1.0 | Kenney | https://kenney.nl/assets/ui-audio | CC0 1.0 | `assets/audio/ui/`: click3, rollover1 (.ogg) |
| Impact Sounds 1.0 | Kenney | https://kenney.nl/assets/impact-sounds | CC0 1.0 | `assets/audio/footsteps/`: footstep_wood_000..004 (office floor), footstep_concrete_000..004 (street) (.ogg) |

The office room tone and the street ambience are not recordings: they are synthesized at start-up
from seeded noise in `scripts/audio/ambience_synth.gd` (no third-party material).

## UI: fonts and icons

| Asset | Author | Source | Licence | Files |
|---|---|---|---|---|
| Inter 4.1 (Regular, Medium, SemiBold, Bold static TTF) | Rasmus Andersson | https://github.com/rsms/inter (release v4.1, `Inter-4.1.zip`) | SIL Open Font License 1.1 | `assets/fonts/Inter-*.ttf`, licence text in `assets/fonts/Inter-LICENSE.txt` |
| Tabler Icons 3.x (outline set, 31 icons: layout-dashboard, building-skyscraper, package, users, chart-pie, report-money, coins, trophy, news, wifi, wifi-off, bell, x, check, alert-triangle, trending-up, trending-down, user-plus, rocket, power, cash, briefcase, target, info-circle, circle-check, circle-x, chevron-right, currency-euro, clock, plus, minus) | Paweł Kuna and contributors | https://github.com/tabler/tabler-icons | MIT | `assets/ui/icons/*.svg`, licence text in `assets/ui/icons/Tabler-LICENSE.txt` |

Notes
- The Tabler SVGs were copied unchanged except that the `currentColor` stroke was replaced by white
  (`#FFFFFF`) and the metadata comment header was removed, so the UI can tint them through theme icon colours.
- Tabular numerals come from the Inter `tnum` OpenType feature (enabled in `themes/entrepreneur_os.tres`).

The UI and footstep clips are loudness-normalised copies of the Kenney originals (gain and peak limiting only, re-encoded to Ogg Vorbis); see `audio/LEVELS.md`.
