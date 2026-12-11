# CP1.5 review-fix — card label band and rail clearance

Two review findings, both fixed inside lane H (`ui/community/**`, `tests/test_cp15_hud.gd`).
No district HUD file was edited; the drawer/top-chrome coexistence stays a CP2.1 handoff.

## 1. Pattern card labels pressed into the rounded corners

`ui/community/planner_pattern_card.gd`:
- Card grew from 110×76 to **112×84** so the label gets a real band, not the last 6 px.
- `LABEL_BAND 22`, `LABEL_GAP 3`, `LABEL_INSET 12`, `LABEL_BASELINE_INSET 7`, thumbnail inset
  10 / top 7. The thumbnail now ends at y 59, the text box starts at 62, the baseline is 77
  and the lowest descender stays 4 px above the 84 px bottom edge. The 12 px left inset is
  wider than the `R_SM` (10) corner arc at that height, so no glyph enters the arc.
- New geometry accessors `get_card_size()`, `get_thumbnail_rect()`, `get_label_rect()`,
  `get_label_text()`. They fall back to `custom_minimum_size` before the first container pass,
  so a headless test can assert the layout without waiting a frame.

`tests/test_cp15_hud.gd` — new `test_four_pattern_cards_pad_the_label_band`: builds the 4-pattern
fixture (grid, curving, courts, mixed) at 1280×720 and asserts for each card that the thumbnail
does not intersect the label, that the thumbnail ends above the label, that the label clears the
left corner arc, that its descenders stay 4 px above the bottom edge, and that the card is
keyboard reachable. 302 assertions total (was 255).

## 2. Step rail overlapped the district's Sandbox / Scenarios row

`ui/community/community_planner_hud.gd`:
- `RAIL_TOP` moved from 64 to **96**: below the district chip (bottom 44) and below the scenario
  panel's secondary row (bottom 88 in the live district). At 720 the rail is 96..368, the hint
  strip 434..462 and the bottom panel 462..680 — the rail keeps its full 272 px height.
- `set_top_inset(px)` / `get_top_inset()`: the session owner can push the rail lower when real
  chrome is taller than the base; **RAIL_TOP is a floor**, so an inset can never lift the rail
  back into the chrome.

`ui/community/dev/planner_hud_probe_body.gd`: measures the live chrome (`DistrictStatusChip`
bottom and every visible `PanelContainer` under `ScenarioHud`, between frames so the scenario
panel is laid out) and calls `set_top_inset(chrome + 4)`. Real run: `top_chrome=88.0
rail_top=96.0`, so the base floor is what places the rail — and the probe now proves the
measurement path against the real district window.

`tests/test_cp15_hud.gd`: the layout test asserts the rail starts at `RAIL_TOP` and clears the
hint strip at both sizes; a new block asserts a 150 px inset pushes it to 150 and that a 10 px
request is clamped back to `RAIL_TOP`.

## Checks (real output)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/test.sh cp15_hud` | **0** | `test_cp15_hud.gd 302 assertions, 0 failures` |
| `bash scripts/check.sh` (project) | **0** | `404 scripts, 0 parse failures` |
| windowed probe `-s res://ui/community/dev/planner_hud_probe.gd` | **0** | `district=true hud=true bound=true`, `top_chrome=88.0 rail_top=96.0`, 2 captures error 0 |

Pointer surface is unchanged at both sizes: free canvas and hint strip → `ViewportHost:SubViewportContainer`,
Commit → `Commit:Button`.

## Evidence, refreshed and viewed

- `evidence/cp15_hud_over_district_1280x720.png` — rail starts at 96, clear of the
  Sandbox/Scenarios panel; four cards in one row with padded, whole labels (Grid selected, with
  white label on ink); district bottom bar fully visible below the docked planner.
- `evidence/cp15_hud_over_district_2560x1440.png` — same five panels at full size.

## Handoffs unchanged

1. **CP2.1 / integrator — district coexistence.** Mounting the host under the live district,
   publishing the DESIGN §11 snapshot, closing the district drawer (it still ghosts through the
   pearl glass) and calling `set_bottom_inset(BottomBar.HEIGHT)` / `set_top_inset(...)` if the
   chrome grows are all still CP2.1's. Nothing in `ui/HUDRoot.gd` or `ui/scenario/**` was edited.
2. **CP2.2 / CP4.1 — commit surface keys** (`quote`, `commit_confirm`).
3. **CP1.3 / CP1.4 — real `patterns[].preview` polylines** to replace the probe thumbnails.

## Gaps

- Full `scripts/test.sh` not re-run; the change is lane H plus its own test, and the project
  parse gate is green.
- 2560 capture was checked as a downscaled preview only (the PNG itself is 1.2 MB).
