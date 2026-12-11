## CP4.5 follow-up — presets through the real session, windowed, plus kernel repros

Follow-up to `CP4.5.report.md` item 3 (visual check) and the two kernel findings. No git
mutation, no shared UI edit, no change to `PresetLibrary`, the presets, the session or the HUD.
Everything below lives under `agent-runs/community-planner/wave-4/evidence/`.

### Files

- **Created** `evidence/cp45_session_probe.gd` — headless probe over the REAL
  `CommunityPlannerSession` (no fake): snapshot rows, thumbnails, and one `apply_preset` per id.
- **Created** `evidence/cp45_session_probe.json` — machine-readable output of the above.
- **Created** `evidence/cp45_window_probe.gd` + `evidence/cp45_window_probe_body.gd` — 1280×720
  proof over the REAL `Main.tscn`, REAL `CommunityPlannerHud` (frozen seam) and REAL session.
- **Created** `evidence/cp45_720p_preset_row.png` — the HUD's Streets step with the five cards.
- **Created** `evidence/cp45_720p_thumbnails.png` — the five thumbnails drawn from the live
  snapshot, one titled panel each.
- **Created** `evidence/cp45_repro.gd` + `evidence/cp45_repro.json` — deterministic,
  machine-readable reproduction of the grid and seed findings.
- No file edited anywhere else.

### Part A — do all five thumbnails reach the real session's snapshot?

`evidence/cp45_session_probe.gd` builds `CommunityPlannerSession.new()` and reads
`get_planner_snapshot()` directly, then applies each preset through
`request_planner_action(&"apply_preset", {"id": id})`.

Result: **PROBE PASS cp45_session_presets** (exit 0), 5 rows, and each row passes
label / description / thumbnail present / thumbnail streets / thumbnail lots:

| row | streets | lots |
|---|---|---|
| Garden Suburb | 18 | 105 |
| Alley Grid | 13 | 99 |
| Courts | 22 | 58 |
| Town Centre | 12 | 91 (2 zones) |
| Row Streets | 13 | 117 |

Each apply is accepted, loads a closed 19,200 m² boundary, and produces a different
`pattern`/`lot_width`/`lot_depth`/`curviness`/`rear_alleys`/`garage`/seed/zone signature: the
probe asserts all five signatures are distinct and none equals another. The JSON records the
row shapes and the applied signatures.

### Part A′ — windowed: readable and distinct through the frozen HUD seam

`"$(bash scripts/godot.sh)" --path . -s res://agent-runs/community-planner/wave-4/evidence/cp45_window_probe.gd`
→ **PROBE PASS cp45_presets_windowed**, exit 0, 40 `ok` assertions, two screenshots.

What the probe asserts, and what the PNGs show:

- the real host binds the real session, the Streets step opens, and
  `hud.get_visible_presets() == 5` — the cards come from `snapshot.presets`, not a fixture;
- every card exists (`get_preset_button(id)`), has readable text, and its rect ends above the
  720 px bottom edge (`cp45_720p_preset_row.png`: "Presets" row reading *Garden Suburb ·
  Alley Grid · Courts · Town Centre · Row Streets*, plan titled "Garden Suburb", seed 4, and the
  sliders showing 18 m / 24 m / 0.35 from that preset);
- pressing each card (real `pressed` → `intent apply_preset` → host → session) loads that
  preset's parameters and leaves a distinct plan; all five presses are distinct;
- `cp45_720p_thumbnails.png` draws the five snapshot thumbnails as titled mini-maps. Observed:
  Garden Suburb's organic curving lanes; Alley Grid's regular 12 m grid; Courts' branching
  courts with round bulbs; Town Centre's commercial strip and central park rendered as two
  orange zones over a mixed core; Row Streets' much finer 9.1 m grid on short blocks. Each
  panel is captioned with its lot / street / zone counts, and every layout is visibly different
  from the other four.

**Seam limit, stated plainly:** the frozen HUD renders a preset card from `label` and
`description` only; it does not draw `thumbnail` polylines. So "readable in the windowed HUD" is
proven for the cards, and "the thumbnails are readable and distinct" is proven in the
evidence-only canvas that reads the same snapshot rows. Making the card itself show the
mini-map is a one-method change in `ui/community/**` (lane H), which this task was told not to
make. The board overlay lives only in this probe and is not product UI.

### Part B — deterministic machine-readable reproductions for the owning lanes

`"$(bash scripts/godot.sh)" --headless --path . -s res://agent-runs/community-planner/wave-4/evidence/cp45_repro.gd`
→ exit 0, writes `evidence/cp45_repro.json` (18 cases, JSON validated by a parser).

Each case carries: `id`, `finding`, the free-text claim, the exact `params` (JSON-safe:
StringNames as strings, `setbacks_m` as `[x, y, z]`), the fixture, `blocks`, `lots`, every
`blocking` issue with its `code`/`severity`/`reason`, `coverage_ok`, `area_error_ratio`,
`overlap_pairs` and up to six per-block `coverage_failures` with the overlapping lot indices and
areas. The fixture block names the exact seam:
`PresetLibrary.canonical_snapshot(params, zones) -> PlanEvaluator.evaluate()`, boundary "160 ×
120 m rectangle centred on the origin, CCW", entries `edge 0 t=0.25` and `edge 2 t=0.35`.

Current snapshot of the findings (pinned to this build; `StreetSynth`/`GridPattern` are being
edited by CP4.2 while this ran, so the depth threshold moved from the CP4.5 report):

| finding | owner | failing cases | detail |
|---|---|---|---|
| A — grid connectivity | lane P, `StreetSynth` grid fill / `_finalise` | 3 / 6 depth cases | depth 22 m: coverage fails (3 overlap pairs, 0.2 % err); depth 24 m: 5 blocking `street_disconnected`; depth 26 m: clean; depth 30 m: 5 blocking + 6 overlap pairs |
| B — lot coverage | lane P, `LotTiler` coverage invariant | 7 / 12 seeds | curving 18 m / 24 m: seeds 2, 6, 7, 8, 9, 10, 11 fail (area error 2.3 %–115 %, 3–9 overlap pairs); seeds 1, 3, 4, 5, 12 clean |

Reproduce with the command above; the JSON is diffable between builds, which is what makes it a
handoff rather than a screenshot. Finding B is what makes **Vary** able to produce a plan whose
lots do not tile, so it is the higher product risk of the two.

### Commands run (real output, exit codes)

```
bash scripts/check.sh                                     -> 469 scripts, 0 parse failures   exit 0
bash scripts/test.sh cp45_presets                         -> 800 assertions, 0 failures      exit 0
bash scripts/test.sh architecture                         -> 813 assertions, 0 failures      exit 0
godot --headless -s evidence/cp45_session_probe.gd        -> PROBE PASS, 5 rows             exit 0
godot -s evidence/cp45_window_probe.gd                    -> PROBE PASS, 40 ok, 2 shots     exit 0
godot --headless -s evidence/cp45_repro.gd                -> 18 cases written               exit 0
python json.load(cp45_repro.json, cp45_session_probe.json) -> ok (18 rows / 5 rows)
```

The full `scripts/test.sh` remains the integrator's gate, as before.

### Remaining work

1. **Lane H (CP4.4/CP1.5):** draw `thumbnail.streets` / `.lots` / `.zones` inside the preset
   card (or a hover preview) so the mini-map is product UI, not just the snapshot payload. The
   payload is already there and proven readable at 720p.
2. **Lane P (CP4.2 / CP1.4):** take `cp45_repro.json` finding A and B as red fixtures; finding B
   needs a decision (fix `LotTiler`, or have `vary_seed` reject a plan whose coverage fails).
3. **Integrator:** windowed wave check can now reuse `cp45_window_probe.gd` as the preset half;
   it needs no fake session and no HUD edit.

### `.done`

`agent-runs/community-planner/wave-4/CP4.5.followup.done` contains `PASS`: the session-snapshot
half, the windowed read/distinct check and both reproductions are complete, and every command
above exited 0.
