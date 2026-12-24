# Wave 9: manager's notes

Read "For Wave 9" in `wave-8/WAVE-HANDOFF.md` first; its rules hold, and its grants only where named here. Contract is v15.

- **The user's own uncommitted work: do not edit, stage or revert** the files listed at the end of that handoff, nor `docs/road-building/`.
- Scratch `APPDATA` for EVERY run, `check.sh` included. The shared tree always parses: risky edits and "fails without the fix" proofs go in a scratch copy. Keep `wave-9/<id>.progress.md` current enough to continue from it alone.
- You need a path outside your Write scope and these notes: ask the manager first, do not grant it to yourself.
- Stop only processes you started. A Godot window you did not start may be the user's.

**BM9.4 (C)** publishes `BM9.4.interface.md` first: identity and state of details (generated, locked, detached, suppressed), palettes, templates versus independent copies, missing optional assets, cost. Also **G2, decided:** the default coverage and density of climbers become 80 % and 80 % for new plants (`core/build_mode/bm8_5_c/ClimberRules.gd`, granted). Existing plants, saves and their prices must not change: check how a row without the key is read.

**BM9.1 (B)** publishes properties and actions for BM9.3 early. Also **G1**: on lots that bend inwards a saved design with a porch must open inside the lot when there is room (`bm7_1_b/PlatformSite.gd`, granted). Also granted: `bm2_2_b/`, `bm3_1_b/`, `bm7_1_b/`, `bm8_1_b/` as far as details stand on or against platforms and trellises. Details stay off doors, steps, ramps and the way to them; plants and details do not stand in each other.

**BM9.2 (A)** publishes names, footprints, tint regions and triangle counts early. Downloads only within rule 13, logged and credited. Mipmaps on. No pow(), sqrt() or normalize() on values that can be negative or zero in a shader: it glowed white in the city while the asset viewer looked fine. Look at your assets in the real district.

**BM9.3 (H)** (also granted: `ui/build_mode/bm7_3_h/`, `ui/build_mode/bm8_4_h/`, `ui/flyout/`; "Show" for links in the builder if time allows): no label repeated across menu levels, no level with a single child, controls must not push the chosen tab's content down, no cut-off text. Judge your own pictures at 100 % and 150 %. Drive your real buttons, not session actions.

**Everyone:** never write a player's own choice over with an automatic one. Older saves and blueprints open unchanged at the same price. Scenes that hold 60 FPS keep it: many small details must be drawn in batches.

**Granted later:** BM9.1 `systems/building_editor/BuildingRegistry.gd` (hook for batched drawing of decoration).
BM9.4 `data/BuildingCosts.gd` (one line) and, at the gate, `skills/01-architecture-contracts.md` (v16).
