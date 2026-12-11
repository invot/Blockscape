# CP4.3 — Lot access, garage orientation and growth rules (dual grant: lanes Z + B)

**Verdict: PASS (lane scoped).** A community lot that backs onto an alley now grows and accepts a
house whose garage faces that alley. One new pure class owns the orientation maths; the Lots tool
refuses to reshape or erase a planner lot and hands it back to the planner; the lot policy adds the
`garage_access` rule (advisory for a manual placement, strict for growth); the placement ghost takes
its default rotation from the lot while R and the fine keys still rotate freely; and the BC6.2 growth
runner re-checks the planned rotation through the same owner before it calls the placement facade.

- Lane: **Z + B** (integrator-approved dual grant) · Wave 4 · base `main`
- Workspace: `D:/projects/Blockscape`, no git write, no worker agent, local first.

## 1. Files

| Path | Lane | Change |
|---|---|---|
| `systems/building_editor/LotAccessOrientation.gd` | B | **new** — the one owner of front/garage facing |
| `systems/zoning/ParcelTool.gd` | Z | edited — refuses reshape/erase of a community lot, toasts, asks for `edit_community` |
| `systems/zoning/BuildingLotPolicy.gd` | Z | edited — `garage_access` rule, `garage_dir` request key |
| `systems/zoning/DistrictBuildingGrowth.gd` | Z | edited — the BC6.2 staging file: planned rotation re-checked through `orient()` |
| `systems/building_editor/BuildingPlacer.gd` | B | edited — `orientation_for()` static |
| `systems/building_editor/PlaceBuildingTool.gd` | B | edited — community-lot default rotation, manual turn preserved, orientation published |
| `tests/test_cp43_lot_access.gd` | — | **new** — 9 tests, 62 assertions |
| `systems/building_editor/LotAccessOrientation.gd.uid`, `tests/test_cp43_lot_access.gd.uid` | — | engine-generated sidecars |
| `agent-runs/community-planner/wave-4/CP4.3.report.md`, `CP4.3.done` | — | this report and marker |

Nothing else was written. Uncommitted sibling edits (`systems/community/**`, `ui/community/**`,
`data/community/presets/`, `tests/test_cp4[1-5]*`) belong to CP4.1/CP4.2/CP4.4/CP4.5 and were not
touched. No git operation was run.

## 2. What the feature does

**Lot intent vs design geometry.** `ZoneParcel` already carries `garage`, `frontage_dir` and
`access_dir` (CP2.4). The design carries the garage in the BC3.4 `authoring.features.site` bucket:
the item's own rotation plus its `side_load` control decide which face the door opens on. This task
adds the third piece — the rotation that makes the door face the lot's access — and gives it exactly
one owner, `LotAccessOrientation`, so the ghost, the policy and growth cannot disagree.

**`LotAccessOrientation.orient(parcel, footprint)`** (plan-space Vector2(x, z) metres):

- `rear_alley` → the garage door faces `access_dir` (falling back to the opposite of the frontage on
  a lot saved before the planner fields).
- `side_turn` → the door faces `access_dir` (the side street with the 7.5 m apron), falling back to
  a perpendicular of the frontage.
- `front` (and a community lot that names no garage but whose design has one) → the building's front
  faces `frontage_dir`.
- A design with no garage returns advisory `no_garage_for_alley` and never a block, and the caller
  keeps its angle.
- A lot with no intent **and** no stored direction (a drawn parcel, an old save) returns `ok: false`
  and changes nothing, so ordinary placement is untouched.
- `rotation_y` is Godot's yaw (radians, the value `BuildingPlacer.compute` takes); `rotation_deg` is
  the same turn in the plan/growth convention, so no reader re-derives the sign.

**Lots tool.** `ParcelTool` now refuses Move/Reshape and Erase on any lot with a `community_id`:
toast `"Part of <community>. Edit it in the planner"` and one
`EventBus.action_requested(&"edit_community", <the lot>)`. Erase is all-or-nothing: one planner lot
under the marquee refuses the whole command, so a community is never half-erased. A drawn lot still
erases normally (tested in the same test).

**Placement ghost.** Hovering a community lot defaults `rotation_rad` from `orient()`; R, comma,
period, a drag or the rotation slider sets a manual flag that keeps the player's angle for as long as
the pointer stays on that lot. Moving to another lot (or off all lots) defaults again. The placement
dictionary publishes `orientation` (`garage_side`, `has_garage`, `matches`, `issues`) for the HUD.

**Policy rule.** `BuildingLotPolicy` gains `CODE_GARAGE_ACCESS = &"garage_access"`. It infers where
the garage opens from the proposal's own hardscape (the authored site polygon sits outside the door
face) or from an explicit `garage_dir` request key, compares it with the lot's required direction at
a 30° tolerance, and emits one advisory issue. Advisory for `evaluate()` (acknowledgeable through the
existing quote flow); a hard filter for `evaluate_for_growth()`, because strict eligibility treats
every issue as a refusal. Nothing is judged without both a garage intent and evidence, so legacy
parcels and garage-less designs are never refused by this rule.

**Growth (BC6.2 staging file).** `DistrictBuildingGrowth._execute_request()` re-checks the planned
`rotation_deg` through `LotAccessOrientation.evaluate()` immediately before the facade call and skips
the lot with `reason_code &"garage_access"` when the garage no longer faces the access. A design
without a garage, or a lot with no intent, passes untouched.

## 3. Interfaces created (handoff)

```gdscript
# systems/building_editor/LotAccessOrientation.gd (lane B)
static func orient(parcel: ZoneParcel, footprint: Variant = null) -> Dictionary
#   {ok, rotation_y (Godot yaw, rad), rotation_deg (plan/growth, deg), garage_side,
#    has_garage, front_dir, door_dir, want_dir, matches, issues: Array[Dictionary]}
static func evaluate(parcel: ZoneParcel, footprint: Variant, rotation_y: float) -> Dictionary
static func check_placement(parcel: ZoneParcel, shells: Array[PackedVector2Array],
        site: PackedVector2Array, garage_dir: Variant = null) -> Dictionary   # {} or one issue
static func required_direction(parcel: ZoneParcel) -> Vector2
static func garage_info(footprint: Variant) -> Dictionary   # {has_garage, dir, side_load, item_id}
static func direction_ok(actual: Vector2, expected: Vector2) -> bool
static func longest_edge_outward(polygon: PackedVector2Array) -> Vector2
const CODE_NO_GARAGE := &"no_garage_for_alley"
const CODE_GARAGE_ACCESS := &"garage_access"

# systems/building_editor/BuildingPlacer.gd
static func orientation_for(blueprint: BuildingBlueprint, parcel: ZoneParcel) -> Dictionary

# systems/zoning/BuildingLotPolicy.gd
const CODE_GARAGE_ACCESS := &"garage_access"
const KEY_GARAGE_DIR := "garage_dir"

# systems/zoning/DistrictBuildingGrowth.gd
const REASON_GARAGE_ACCESS := &"garage_access"    # skip reason_code in the growth summary

# systems/building_editor/PlaceBuildingTool.gd
placement["orientation"] = LotAccessOrientation.evaluate(parcel, blueprint, rotation_rad)
```

## 4. Commands and exit codes

All from `/d/projects/Blockscape`.

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | first run `465 scripts, 2 parse failures` (`systems/community/generation/StreetSynth.gd`, `systems/community/site/NeighbourSnap.gd` — CP4.2/CP4.5 mid-write); retry `check: 466 scripts, 0 parse failures` · `OK` | **0** (retry) |
| `bash scripts/test.sh cp43_lot_access` | `test_cp43_lot_access.gd 62 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh zoning` | `test_zoning.gd 312 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh bc53_growth_policy` | `test_bc53_growth_policy.gd 280 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh bc62_growth` | `test_bc62_growth.gd 142 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh architecture` | `test_architecture.gd 813 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh` | `tests: 45775 assertions, 8 failures` · `FAILED` — sibling tasks only (§5) | **1** |
| windowed boot, 1280×720, `--quit-after 600` | `Vulkan 1.4.359 - Forward+ - AMD Radeon RX 9060 XT`, no `SCRIPT ERROR` / `ERROR` line, clean exit | **0** |

## 5. Full-suite reds (not CP4.3)

`bash scripts/test.sh` is red on eight assertions, every one in another Wave 4 task's files:

- `test_cp13_street_synth.gd :: test_existing_road_is_kept` and
  `test_cp42_site.gd :: test_existing_road_crossing_the_area_is_kept_joined_and_free` — a 31.3°
  existing-road junction (**CP4.2**).
- `test_cp21_session.gd :: test_unknown_or_malformed_intents_return_false` and
  `test_cp41_commit.gd :: test_session_gate_refusal_and_fix_routing` — the commit refusal / gate
  wiring (**CP4.1**).
- `test_cp45_presets.gd :: test_lots_tile_every_block_they_claim` ×2 — the `garden_suburb` preset
  coverage invariant (**CP4.5**).
- `test_hud_binding.gd` / `test_hud_chrome.gd` — `ui/community/dev/cp44_probe_body.gd` imports a
  data resource (**CP4.4**).

Every CP4.3 suite, `test_zoning`, both Building Creator growth suites and the architecture gate pass
in the same tree.

## 6. Visual check

**Windowed boot — observed.** 600 frames at 1280×720 with a fresh `APPDATA`: Vulkan 1.4.359 Forward+
on the RX 9060 XT, the Main scene installs every lane root (including `ParcelRoot` and
`BuildingRoot`), exit 0, no script errors.

**Windowed garage placement — NOT RUN.** There is no windowed probe in this grant and no fixture
district with an alley lot in the shipped launch state. Exact check for the integrator:

1. Commit a community plan that has a block with a rear alley, so its alley lots carry
   `garage = rear_alley` and an `access_dir` pointing into the alley.
2. Arm the Buildings tool and hover one of those lots; the ghost's garage face must point at the
   alley before any key press (the default comes from `orient()`).
3. Press `R` once; the house must turn 45° and stay turned while the pointer stays on the lot.
4. Move the pointer to another lot; that lot's default must apply again.
5. Return to the first lot, rotate the house 90° by hand, and confirm the reason line reads "The
   garage does not face the alley." and Apply is offered only after the advisory is acknowledged.
6. Place, save, reload: the rotation, the lot association and the garage intent must survive.

## 7. Contract requests / proposed exceptions

No frozen signature was changed. One real contract defect blocks a sibling task:

```markdown
### CR-XXX — `EventBus.action_requested` cannot carry the DESIGN §11 payload
- Requested by: lane Z (CP4.3), needed by lane H (CP4.4)
- Why: DESIGN.md §11 and contract §14 name `edit_community` / `delete_community` with payload
  `{community_id}`, but the frozen signal is `signal action_requested(action_id: StringName,
  target: Object)`. A Dictionary is not an Object: emitting one errors with
  "Cannot convert argument 1 from Dictionary to Object" and the listener is not called (verified
  with a headless probe on the pinned 4.8-beta3).
- Proposed signature: widen the second parameter to `Variant` (all call sites already tolerate it),
  or add a small typed payload resource. No other signature changes.
- Fallback used meanwhile: `ParcelTool` passes the emitting `ZoneParcel` as the Object; it carries
  `community_id` (and its polygon), so a listener can still route the request.
- Blocks: CP4.4's overview Edit/Delete actions and any planner-side `edit_community` handler.
```

## 8. Known gaps

- **Windowed check not run** (§6) — no probe in the grant and no fixture alley district.
- **Door direction is inferred from hardscape** when the policy has no `garage_dir`: the site
  centroid minus the shell centroid. A lot with an apron and a large parking pad can skew it; the
  explicit `garage_dir` request key is the precise escape hatch and the ghost path never relies on
  the inference (the tool knows the blueprint).
- **30° alignment tolerance.** A deliberately diagonal alley up to 30° off is legal; a 90° error is
  caught. The number is one constant (`ALIGN_TOLERANCE_DEG`).
- **Growth skips, it does not re-rank.** A candidate planned at the wrong angle is skipped by the
  BC6.2 runner (and recorded in its failure memory) instead of the planner trying the correct angle
  first. Feeding `LotAccessOrientation` into `CONTEXT_ROTATIONS` ranking is the follow-up.
- **A front-load design on a corner `side_turn` lot** is a mismatch by design: growth skips it and a
  manual placement is advised. Only a side-load garage (BC3.4) satisfies a side street.
- **The erase quote still shows the refund** for a community lot it will then refuse: the commit is
  all-or-nothing, the preview is not filtered.
- **Manual rotation is per lot.** Leaving a lot and coming back re-defaults; that is the documented
  rule, but there is no "pin my angle" control.
- **The advisory blocks Apply until acknowledged** because the existing quote flow requires it; the
  issue itself stays `severity: advisory`, so it never becomes a policy block.

## 9. Follow-ups, prioritized

1. **Fix the `edit_community` payload contract before CP4.4 ships** (§7). Until the signal accepts a
   Dictionary (or a payload resource), the planner overview cannot send the documented payload.
2. **Feed orientation into growth ranking** (`CONTEXT_ROTATIONS` prefers the `orient()` angle) so a
   correctly oriented candidate wins instead of a wrongly oriented one being skipped.
3. **Run the windowed garage check** (§6) during the wave gate — it is the only unverified
   acceptance step for this task.
4. **Tighten the policy inference** to the apron piece nearest the shell (largest site area adjacent
   to the body) instead of the combined site centroid.
5. **Exclude community lots from the erase quote** so the preview never advertises a refund the
   commit refuses.

## 10. Lane discipline

Only the seven granted files, their generated `.uid` sidecars, this report and `CP4.3.done` were
written. `ParcelManager`, `ZoneParcel`, `DistrictBuildingGrowthPolicy`, `LiveLotQuote`,
`ApplyLotEditCommand`, `CommunityPlannerSession`, `docs/CONTRACT-REQUESTS.md` and every sibling lane
are untouched. No git operation was run; the integrator commits and tags.
