# CP4.3 review-fix — player rotation ownership in `PlaceBuildingTool`

**Verdict: PASS (lane scoped).** The ghost no longer drops an explicit rotation when the pointer
crosses a lot boundary. A rotation the player chose — before entering a planned lot, or while moving
from lot A through empty ground into lot B — is preserved; an untouched ghost still adopts each
community lot's own default. Relocation, activation and deactivation keep their legacy angles.

- Lane: **Z + B** (the CP4.3 dual grant) · Wave 4 · no git write, no worker agent.

## 1. The defect

`PlaceBuildingTool._apply_default_rotation()` tracked the last target lot and reset
`_player_rotation = false` on **every** target-lot change. Two real sequences were wrong:

1. **Rotate, then enter a planned lot.** R on open ground set the angle, then hovering an alley lot
   reset the flag and re-applied the lot default — the player's explicit turn was silently lost.
2. **Lot A → empty ground → lot B.** Leaving A cleared the flag, so B's default replaced an explicit
   angle the player had set on A.

Only the first hover of an untouched ghost was correct.

## 2. The fix

`systems/building_editor/PlaceBuildingTool.gd`:

- The transition reset and the `_orientation_lot` field are gone. `_player_rotation` is now the single
  owner of the angle: it is set by `R`, `,`/`.`, a rotation drag, the rotation slider, and
  `begin_relocate()` (which keeps the instance's own angle). While it is false the ghost is untouched
  and adopts the current community lot's default on each hover; once true nothing re-applies a
  default — not another lot, not the empty ground between two lots.
- `activate()`, `deactivate()` and `cancel()` never touch the flag, matching their existing behaviour
  of not resetting `rotation_rad` (legacy: a re-armed tool keeps the player's last angle).
- `relocating_id != &""` still suppresses the default outright, so a relocation preview can never be
  turned by a lot under the pointer.
- Ordinary (non-community) lots still never change the angle.

No signature, option or payload changed; `placement["orientation"]` and the `garage_access` advisory
path are untouched.

## 3. Regression tests

`tests/test_cp43_lot_access.gd`, three focused tests driven through the real `PlaceBuildingTool` with
a real `ParcelManager` and two community lots (east frontage and north frontage):

| Test | What it proves |
|---|---|
| `test_the_ghost_defaults_to_the_lot_rotation_and_keeps_a_manual_turn` (rewritten) | An untouched ghost takes A's default, then B's, then A's again; after `R` the manual angle survives a hover, empty ground, and the other lot |
| `test_a_manual_rotation_before_entering_a_lot_is_preserved` | Turn the ghost with `,` on open ground, then hover a planned lot: the angle is kept and the lot still publishes its own required orientation |
| `test_relocation_and_activation_keep_their_legacy_angles` | `begin_relocate()` keeps the instance's 0.7 rad angle through a hover; deactivate/activate keeps it; a slider angle of 30° also survives deactivate/activate |

The followup test that asserted the old "another lot defaults again" behaviour was updated to the
corrected semantics; the untouched-ghost half is still asserted per lot.

## 4. Commands and exit codes

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 469 scripts, 0 parse failures` · `OK` | **0** |
| `bash scripts/test.sh cp43_lot_access` | `test_cp43_lot_access.gd 102 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh zoning` | `test_zoning.gd 312 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh bc53_growth_policy` | `test_bc53_growth_policy.gd 280 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh bc62_growth` | `test_bc62_growth.gd 142 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh architecture` | `test_architecture.gd 813 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh` | `tests: 46135 assertions, 0 failures` · `OK` — the shared gate is green again | **0** |
| windowed boot, 1280×720, `--quit-after 600` | `Vulkan 1.4.359 - Forward+` on the RX 9060 XT, no `SCRIPT ERROR`/`ERROR` line | **0** |

The CP4.2 and CP4.5 reds recorded at the CP4.3 gate have been fixed by their own lanes; the full
suite now passes with this change in the tree.

## 5. Windowed check

**Bounded windowed boot — observed.** 600 frames at 1280×720 with a fresh `APPDATA`: clean boot,
Vulkan Forward+, no script errors.

**Windowed alley-facing R check — NOT RUN.** No windowed probe is in this grant (`ui/community/dev/`
belongs to the HUD prompts) and no fixture district with an alley block ships in the launch state, so
there is nothing to drive the house on. Exact check for the integrator:

1. Commit a plan with a rear-alley block, then arm the Buildings tool.
2. Hover an alley lot: the ghost's garage must face the alley before any key press.
3. Press `R` on open ground first, then hover the alley lot: the ghost must keep the R angle (the fix
   under review) and the reason line must read "The garage does not face the alley." until it is
   acknowledged.
4. Move the pointer from that lot across empty ground into a neighbouring alley lot: the R angle must
   not revert to that lot's default.
5. Re-arm the tool (`Esc`, then select Buildings): the last angle must be kept.

## 6. Known gaps

- **No "reset angle" affordance.** Once the player rotates, the only way back to the lot's default is
  to re-arm and use the slider to the computed angle; a reset control would need a `ToolOption` and a
  HUD pass, and neither is in this grant.
- **Windowed check not run** (§5).
- **Per-lot defaults are recomputed every hover** for an untouched ghost (`LotAccessOrientation.orient`
  is pure and cheap), so a plan edit under the pointer is reflected on the next frame.

## 7. Lane discipline

Only `systems/building_editor/PlaceBuildingTool.gd`, `tests/test_cp43_lot_access.gd`, this report and
`CP4.3.review-fix.done` were written. No git operation was run; the integrator commits and tags.
