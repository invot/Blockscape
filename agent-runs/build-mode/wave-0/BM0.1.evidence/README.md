# Repeating the BM0.1 checks

From the repo root in Git Bash, nothing else running, screen on:

    P=agent-runs/build-mode/wave-0/BM0.1.evidence/probe
    LIMIT=130 bash $P/run.sh C:/tmp/bm scenes.gd cottage

| Script | Arguments |
|---|---|
| `scenes.gd` | `cottage` (1), `suburban` (2), `street` (3), `landscaped` (4), `apartment` (5), `district` (6), `continuous` (7); `placing` = cost of building number N |
| `plants.gd` | `bare`, `meadow`, `woodland80`, `woodland`; `edge_road`, `edge_water` |
| `flow.gd` | `make`, then `edit`, then `reload`, `diff bm01-edited` with the same scratch folder; `title`; `focus`; `old <slot>`; `scenario <id>` |
| `vsync.gd` | shows the 60 Hz presentation lock |

`run.sh` points `APPDATA` at the scratch folder, so the player's files are never opened. For `old`, copy a save there first. Each scene takes 15–60 s.

**Fixed conditions:** sandbox 400 m, meadow, road border, clock stopped, default settings, 1600×900, 60 warm-up frames then 300 measured.
**Communities:** scenes 1–5 and 7 use `Rect2(-120, 40, 240, 140)`, grid, seed 7, lots 18×28 m (36×44 m for 5 and 7). Scene 6 uses `Rect2(-190, -190, 380, 372)`, lots 12×20 m.
**Cameras:** close = pitch 25, elevation 12, 90° sweep around the subject; district = pitch 50, elevation 220, 60° sweep around the centre; builder orbit = 16 m, pitch 0.12 rad, half turn. Vegetation views copy BM0.3's two fixed cameras.
**Frame time** is drawn but not presented. **Input to visible** runs from the pointer event to the end of the frame that drew the change; add up to one frame of OS input wait and the display's delay.
Scene 6 delays the district bake until all 300 buildings stand. That is setup only.
The probes read private fields. If one is renamed, update the probe and nothing else.
