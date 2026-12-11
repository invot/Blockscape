# CP0.1 review fixes — report

- **Outcome:** PASS. Four review findings fixed; targeted gates green.
- **Scope:** `tests/test_cp01_baseline.gd`, `tests/test_architecture.gd`, and the docs that
  repeated the retracted claim. No production code changed, no git mutation.

## Findings and fixes

### 1. Boot-key test asserted without a mounted shell

`test_planner_service_keys_are_unregistered_at_boot` checked `ServiceLocator` on a bare test root.
Lane roots register in `_ready()`, so that could pass without Main ever booting and would never
catch a `CommunityRoot` that registered early.

**Fixed:** the test now spawns the real `Main.tscn` through the existing `_spawn_main()`, asserts
`main.is_inside_tree()`, then checks the four keys while mounted, then frees it. It remains inert
once `CommunityRoot.tscn` exists, as CP0.1 intended (CP2.1 owns the live assertions).

### 2. Contract header pinned to `v4` forever

`check_true(text.contains("(v4, FROZEN)"))` would fail a safe additive v5 bump, which is not a
regression.

**Fixed:** the test matches `\(v(\d+), FROZEN\)` in the header line and asserts the number is
**>= 4**, so the reservation floor is tested, not the bump number. The reserved names are still
asserted individually, and the test now also pins the §14 seams this pack depends on:
`func register_batch`, `func remove_batch`, `func community_parcels`, `&"alley"`, and the
`tool:community_planner` / `edit_community` / `delete_community` ids.

### 3. Architecture recursion probe over-constrained `data/`

The probe required **every** JSON under `res://data` to begin with `res://data/scenarios/`, so any
legitimate fixture or lookup table elsewhere in `data/` would turn the architecture gate red.

**Fixed:** the probe now names one known nested fixture
(`res://data/scenarios/retail_boulevard_mall.json`), asserts it exists, and asserts the recursive
scan returned it. Nothing else under `data/` is constrained.

**Removed as a redundant self-check:** `test_community_roots_are_scanned_by_the_layer_rules` and its
`COMMUNITY_ROOTS` constant. It only re-walked two roots and asserted paths begin with those roots;
it tested the walker again, not the layer rules. The real coverage is unchanged — `test_data_is_pure`
scans `res://data` recursively and `test_systems_do_not_reference_ui` scans `res://systems`
recursively, so `data/community/**` and `systems/community/**` are covered by the policy tests
themselves.

### 4. Docs claimed `RoadRoot` never drops the road tool on mode exit

That was wrong. `systems/interaction/InteractionController.gd:279-286` — `_on_ui_mode_changed()` —
deactivates the active tool whenever the new mode is not an authoring mode
(`GameState.is_authoring_mode()` false), and cancels the stroke. So a road tool armed with `P`
cannot survive into Community mode in the normal path either.

**Fixed in docs only:**
- `skills/11-tools-and-input.md` §8 note: names the controller deactivation and states the
  `RoadRoot` no-controller fallback refuses the same input on the same condition.
- `skills/12-community-planner.md` §3: same sentence, in the `P` separation paragraph.
- `docs/CONTRACT-REQUESTS.md` CR-066: resolution now records the controller behaviour and that no
  production input change was needed.
- `agent-runs/community-planner/wave-0/CP0.1.report.md` follow-up 2: struck through and corrected.
- `agent-runs/community-planner/wave-0/CP0.1.followup.report.md`: follow-up 2 retracted.

**RoadRoot fallback consistency, no production change:** `systems/roads/RoadRoot.gd` was **not**
modified. Its `_unhandled_input()` already returns early unless the road tool is active **and**
`GameState.is_authoring_mode()` (`RoadRoot.gd:109-113`), which is the same condition the controller
applies before deactivating. Both paths refuse `P` outside authoring modes; only the controller
also actively clears the tool. `CONTROLS.md` already described this correctly and was left alone.

### 5. CP2.1 asserted keys owned by parallel waves

The handoff told CP2.1 to prove that all four planner keys resolve at boot. Wave 2 runs in
parallel: `&"community_planner_hud"` belongs to CP1.5 and `&"road_batch"` to CP2.3, so either may
legitimately be absent when CP2.1's tests run, and asserting on them would fail a correct build.

**Fixed:** CP2.1's handoff now asserts only its own `&"communities"` and `&"community_planner"`
keys plus the SaveService provider, the reserved scene as the last lane root, and clean
`_exit_tree` removal. It states explicitly that the HUD and road-batch keys may be null and are
tested in CP1.5 and CP2.3 respectively.

### 6. CP6.1 required byte-identical saves

`SaveService.collect_save()` stamps `created_at` from wall-clock time (`core/SaveService.gd:118`),
so two identical saves can differ in the envelope and a byte comparison would flake across a
second boundary.

**Fixed:** CP6.1's two-owner step now compares each provider's own payload from `save_state`,
ignoring `created_at`, and keeps the stable-id, no-duplicate and empty-case requirements.

## Files

| File | Change |
|---|---|
| `tests/test_cp01_baseline.gd` | Mounted-Main key test; version-floor header check; §14 seam assertions |
| `tests/test_architecture.gd` | Named nested-fixture recursion probe; removed the community self-check and its constant |
| `skills/11-tools-and-input.md` | `P` note now names the controller deactivation and the fallback gate |
| `skills/12-community-planner.md` | `P` paragraph corrected (132 lines, under the 150 cap) |
| `docs/CONTRACT-REQUESTS.md` | CR-066 resolution corrected |
| `agent-runs/.../CP0.1.report.md` | Follow-up 2 corrected |
| `agent-runs/.../CP0.1.followup.report.md` | Follow-up 2 retracted |
| `docs/community-planner/prompts/CP2.1.prompt.txt` | Handoff asserts only this lane's keys and provider |
| `docs/community-planner/prompts/CP6.1.prompt.txt` | Compares provider payloads, ignoring `created_at` |
| `agent-runs/.../CP0.1.review-fix.report.md` / `.done` | This report and `PASS` |

No scene, resource, UID sidecar or production script changed.

## Checks (targeted)

| Command | Result |
|---|---|
| `bash scripts/check.sh` | `check: 369 scripts, 0 parse failures`, exit 0 |
| `bash scripts/test.sh cp01_baseline` | 38 assertions, 0 failures, exit 0 (first run 37/1: the `^`-anchored header regex; fixed, then green) |
| `bash scripts/test.sh architecture` | 646 assertions, 0 failures, exit 0 |
| `bash scripts/test.sh contract` | 610 assertions, 0 failures, exit 0 — includes `test_contract_requests.gd` 212/0, so the CR-066 edit keeps the inbox valid |

The architecture total moved from 651 to 646 with the removed self-check and the narrower recursion
probe; the policy assertions themselves are unchanged. The two prompt edits above are text only and
were not re-run through the suites. The full suite was not run: the checkout carries other agents'
in-flight edits (`systems/building_editor/**`, `test_bc71_release.gd`, `test_zz_bc71probe.gd`,
`tests/acceptance/studio_*.gd`, `ParcelBoundaryEdit.gd`), so a full-suite result would not be
attributable to this round.

## Remaining work

None for this review. Waves 1–5 and CP6.1 proceed as planned; CP2.1 inherits the live-root
registration handoff already written into its prompt.
