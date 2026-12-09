# Audio Credits

Every file under `assets/audio/` is listed here, including the generator in `source/`. The
top-level `assets/CREDITS.md` has one folder row that points to this file; the rows below are the
per-file detail for the pack.

| File | Source | Licence | Date | Modified |
|---|---|---|---|---|
| `ui/ui_click.wav`, `ui/ui_hover.wav`, `ui/ui_confirm.wav`, `ui/ui_cancel.wav` | Generated locally by `assets/audio/source/gen_audio.js` (sine bursts, no samples) | CC0-1.0 (project-generated) | 2026-12-09 | none |
| `build/build_place.wav`, `build/build_undo.wav` | Generated locally by `assets/audio/source/gen_audio.js` | CC0-1.0 (project-generated) | 2026-12-09 | none |
| `ambience/ambience_city_day.wav` | Generated locally by `assets/audio/source/gen_audio.js`: 8 s seam-free drone, 41.25–165 Hz partials, one breath per loop | CC0-1.0 (project-generated) | 2026-12-09 | none |
| `source/gen_audio.js` | Hand-written Node.js generator (sine synthesis, no samples); writes every WAV in this table | CC0-1.0 (project-generated) | 2026-12-09 | none |

Format: 16-bit PCM, mono, 22 050 Hz. Regenerate with `node assets/audio/source/gen_audio.js`
from the project root; the generator is deterministic except for the 30 ms noise transient on
`build_place.wav`.

These are **placeholders**: they prove the cue wiring end to end and are quiet enough to ship
in a preview build. A recorded sound pack replaces them in 0.2 and must be CC0/MIT/OFL.
