## BM3.4 (Z): primary and accessory lot policy: report
Base revision: `007957d` (tag `build-mode-wave-3-start`) plus the siblings' in-flight files. Interface and examples: [BM3.4.interface.md](BM3.4.interface.md).

**Files and the grant for each**
| File | Change | Grant |
|---|---|---|
| `systems/zoning/build_mode/bm3_4_z/PropertyLotRules.gd` (new) | ownership, fit between structures, removal group, stale checks | prompt write scope |
| `systems/zoning/BuildingLotPolicy.gd` | adds `evaluate_property`, `check_ownership`, `removal_group`, `is_accessory`; existing functions untouched | prompt write scope |
| `systems/zoning/ParcelManager.gd` | adds `get_property`, `evaluate_property`; no existing function or save key changed | prompt write scope |
| `systems/metrics/MetricsService.gd` | accessories are not counted by use or as traffic; they still light the street | `WAVE-HANDOFF.md`, "Extra paths", BM3.4 row |
| `systems/scenarios/ScenarioService.gd` | goals skip accessories | same row |
| `systems/utilities/UtilityStatusMarkers.gd` | one badge per property, on the primary | manager's follow-up |
| `systems/economy/EconomyService.gd` | marks accessory rows; building grants skip them | manager's follow-up |
| `systems/economy/MunicipalBudget.gd` | accessory floor is left out of the sales-tax workers; property tax unchanged | manager's second follow-up |
| `tests/test_bm3_4_z.gd` (new), `wave-3/BM3.4.*` | | prompt write scope |

`data/ZoneParcel.gd` was granted and needed no change. `ParcelTool.gd` in the diff is BM3.2's.

**Commands**
| Command | Exit | Result |
|---|---|---|
| `scripts/check.sh` | 0 | no parse failures |
| `scripts/test.sh bm3_4_z` | 0 | discovered; 733 assertions, 0 failures |
| `scripts/test.sh architecture` | 0 | 1016 assertions, 0 failures |
| `scripts/test.sh` (second run) | 0 | 75307 assertions, 0 failures. Its only script error is the known one at exit from `PreviewPipeline.gd` |

**Follow-up runs** (economy, utilities, badges): check 0; `bm3_4_z` 0, 755 assertions; `economy` 0, 190; `p61` 0, 5478; `utilit` 0, 430; `architecture` 0, 1022 (one run before it failed on BM3.1's `BuildingProperty.gd`, since fixed there). Full suite NOT RUN after the follow-up, as instructed.
**Second follow-up** (`MunicipalBudget.gd`, one pass again): the before/after comparison was rerun and is identical for `homes` and `mixed`; the same accessory tests pass unchanged; check, `bm3_4_z`, `economy`, `p61` and `architecture` all 0 with the counts above.
New tests: a detached store pays the property tax of the same floor attached, adds no worker, and the budget still sums up; sheds reach no grant; one badge per property.

An earlier full run failed 3 assertions in BM3.1's then unfinished `test_bm3_1_b.gd`. 

**Unchanged without accessories**
- `BM3.4.evidence/same_as_before.gd` ran on a copy of the wave-start tag and on the current tree (siblings' work included). Every output line is identical (`before_*.txt`, `after_*.txt`).
  - `homes`: 161 lots, 48 buildings, homes and civic.
  - `mixed`: 72 lots in a commercial, an office, an industrial and a housing community, all built: 18 factories, 20 shops and offices (7 office towers), 11 homes, 23 civic.
  - Compared, before and after a save and reload: growth per cycle, occupied lots, both save sections, move-ins, people per lot, six metric fields, goal counts, treasury change per hour, every revenue and expense line, the economy's snapshot and save section, badges.
  - Mixed income over the two hours measured, in cents: property tax 6 496 + 514 + 198, sales tax 6 176 (772 workers), roads -7 752. That is 2 816 net per hour in both versions, without the one-time grants.
  - Badges use a utility network without lines, so all 48 and 72 buildings are marked.
- `SimService` never reads buildings: households come from lots. An accessory cannot add one.
- A test runs 147 single-building cases (shells, sites, rules) through old `evaluate()` and new `evaluate_property()`: same codes and verdicts.

**Acceptance, all tested:** detached garage, overlapping shed, courtyard, lot crossing, separately occupied unit, removal of the primary, stale lot or building, no second lot. House plus garage also pass the real `BuildingRegistry` with save and reload.

**Windowed check:** NOT RUN. This task draws nothing, and BM3.1's detached buildings were not yet in the builder. BM3.5 owns the combined check.

**Contract requests:** none beyond CR-094. For its entry: the functions above are additive.

**Open points**
- Building grants (25, 100, 200 buildings) also skip accessories; accepted by the manager.
- The policy sees a closed courtyard only if BM3.1 passes `holes` or separate wings; `get_property()` rows carry just the outer footprint.
- An accessory larger than its primary, or with another use, is a warning only. `occupied` must be set by the caller; nothing in a blueprint says a studio is let.
