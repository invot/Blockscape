# Wave 7 handoff (BM7.4)

**Gate: PASS** (second gate, 2026-12-23). Nothing blocks Wave 8. D8 (wrong grass colour behind the stone edge) is worth a small fix before the wave is committed. The full suite was not part of this gate; the manager runs it. Contract is v14 (CR-102). Defects, numbers and what was not run: [BM7.4.report.md](BM7.4.report.md). Earlier decisions stand.

| Provider | File | Consumer |
|---|---|---|
| BM7.4 | [BM7.4.interface.md](BM7.4.interface.md): rows, hosts, price, bounds | BM7.1, BM7.3 |
| BM7.1 | [BM7.1.interface.md](BM7.1.interface.md): actions, snapshot, handles | BM7.3 |
| BM7.2 | [BM7.2.interface.md](BM7.2.interface.md): finishes, components, kit | BM7.1, BM7.3 |

## Decisions
1. A row holds the player's wish; what fits is worked out and never written back.
2. A lost host never deletes a row: not drawn, free of charge, reported, back with undo.
3. The ground under posts and steps and the price are stored in the plan, so preview, applied and restored buildings agree.
4. Everything has to stay inside the lot (blocking). The setback counts for walls only.
5. No recurring cost.
6. The ground under a platform is levelled with the house, only downwards, and priced as "Site grading". The old heights stay in the building (`attachment_cut`), so removal, move, bulldozing and undo bring it back.

## For Wave 8
Rules to keep:
- A trellis or climber on a porch, deck or wall names its host as `AttachmentRules` does (part or attachment id, face, storey, followed end). Ids come from `next_mass_id()` and are never used again.
- Host geometry comes from the solved plan: `BlockPlan.platforms()` / `platform(id)`; `stood_on()` and `hung_over()` for what is in front of or above a wall bay. Never from the mesh.
- Doors and windows move with details, links and platforms: ask `detail_at()` each time, store no opening position.
- A missing host is reported and kept, free of charge, until the player moves or removes it. New keys in `blocks` are written only when used, so older designs keep price and signature.
- `BlockPlan.compile()` stores the price. After a move call `PlatformSite.settled()`; quote and command must use the same settled plan (`settled_blueprint` in the quote).
- Probes: search for `CHECK FAIL`; one window at a time; `TREE=<export of the last wave>` for prices and speed.

| Open item | Owner | Path to grant |
|---|---|---|
| **D8:** the lawn behind a cut's stone edge is much darker than the lot's lawn | BM7.1, now or in BM8.1 | `bm7_1_b/bank_lawn.gdshader`, `BuildingMaterials.gd` |
| D9: a saved design with a porch can open past the lot line, and Center does not help | next B task | `systems/building_editor/blocks/BlockLotSite.gd`, `BlockSession.gd` |
| "Raise the floor" is offered where the door forbids it | BM7.1 | `PlatformGrade.gd` (`issues_of`) |
| A deck added over a standing fence or path is not refused; a porch with rails and no way down is walked through | next I, R and Z tasks | `FencePlatforms.gd`, `PathPlan.gd`, `PathPorches.gd` |
| Buildings placed in the same edit are not seen as neighbours when ground is levelled | next B task | `PlatformGrade.gd`, `BuildingProperty.gd` |
| D7: posts made longer by a move are free | manager decides | `LiveLotQuote.gd`, `RelocateBuildingCommand.gd` |
| Paths stop on a bank above water; boardwalk dips into a lake's raised rim | next R task | `PathRibbons.gd`, `systems/roads/build_mode/bm5_1_r/PathPlan.gd` |
| Porch drag 23 ms, on slopes 30, up to 50 ms (BM7.1's figures); 6-floor drag 19 ms: the whole mesh is rebuilt | BM11.2 | `BlockMeshBuilder.gd`, `PlatformLayout.gd` |
| Crowd tick after an edit, p95 25 ms; loading 300 houses 12 s | BM11.2 | `CrowdRenderer.gd`, `SaveService` providers |
| Cars do not stop for people on crossings | next R task | `RoadTraffic.gd` (the user's own file: ask first) |
| At 150 % a drop-down near the card's end opens over its button; no "Show" for links; no gate tags on fence strokes | BM8.4 | `ui/build_mode/bm7_3_h/`, `FenceTool` |
| Self-growing buildings do not fit platforms to the ground; Studio copies leave out cornices and columns | next B task | `BuildingRoot.gd` |
| Open items of Wave 6 not named here | as in its handoff | |

**The user's own files, not part of the wave:** the list in [MANAGER-NOTES.md](MANAGER-NOTES.md); all equal the backup copy. `docs/road-building/` belongs to the user and another session. Leave both out of the wave's commit.
