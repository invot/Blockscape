# Build-mode tracker (kept by the managing session)

Effort per task. "S" = Sonnet, otherwise Opus.

| Wave | Tasks and effort |
|---|---|
| 0 | BM0.1 medium · BM0.2 medium S · BM0.3 medium S · BM0.4 medium S |
| 1 | BM1.1 high · BM1.2 high · BM1.3 medium · BM1.4 medium S |
| 2 | BM2.1 medium · BM2.2 high · BM2.3 medium S · BM2.4 medium S |
| 3 | BM3.1 high · BM3.2 high · BM3.3 medium S · BM3.4 medium · BM3.5 high |
| 4 | BM4.1 high · BM4.2 medium · BM4.3 medium · BM4.4 low S · BM4.5 medium |
| 5 | BM5.1 high · BM5.2 high · BM5.3 medium S · BM5.4 medium S · BM5.5 medium |
| 6 | BM6.1 high · BM6.2 medium · BM6.3 medium · BM6.4 medium S · BM6.5 high |
| 7 | BM7.1 high · BM7.2 medium S · BM7.3 medium S · BM7.4 medium |
| 8 | BM8.1 medium · BM8.2 high · BM8.3 medium S · BM8.4 medium S · BM8.5 high |
| 9 | BM9.1 high · BM9.2 medium S · BM9.3 medium S · BM9.4 medium |
| 10 | BM10.1 medium · BM10.2 medium · BM10.3 low S · BM10.4 medium S · BM10.5 medium |
| 11 | BM11.1 high · BM11.2 high · BM11.3 high · BM11.4 medium · BM11.5 medium |

## Log
- 2026-12-22 Set up. "Map edges and crash fixes" session is still editing roads/terrain in this checkout; the Wave 0 baseline waits for it.
- 2026-12-22 16:25 BM0.2 PASS, BM0.4 PASS (own reports; not yet reviewed by BM0.1). User committed 87e35f9. BM0.3 started. BM0.1 waits for vehicle edits to stop.
- 2026-12-22 16:35 User stopped "Map edges and crash fixes" and asked to roll it into the waves. Added as BM0.5 (high, Opus), prompt in wave-0/BM0.5.prompt.txt. BM0.1 now waits for BM0.3 and BM0.5. Wave 0 is therefore audits plus this one source-editing task.
- Vehicle edits in the tree (Vehicle*, RoadTraffic, TitleDistrict, CREDITS): author not identified. Leave alone, include in the baseline snapshot.
- 2026-12-22 BM0.3 PASS. Follow-ups for BM0.1: no prompt owns CrowdRenderer.gd or LotGardens.gd/GardenKit.gd, BM4.2 scope misses the existing foliage shader, walkers stand at terrain height under raised paths.
- 2026-12-22 User is away. Decisions: commit each passed wave to main (local, tags, no push; first may include the vehicle edits) · manager effort raised to high · CC0 downloads from 4 named sources, 200 MB cap · after two failed repair rounds continue only if automated tests pass and later waves do not rely on the broken part, log it as failed, otherwise stop.

## If the managing session is resumed (limit pause, compaction)
Read this file and RUN-RULES.md, list linked sessions, and compare with wave-N/*.done. Resume an unfinished session by message; do not start a duplicate. C's flow: start C first, siblings after WAVE-HANDOFF.md exists, resume C for the final gate, then the manager reviews, repairs, commits and tags.
- 2026-12-22 17:01 BM0.5 PASS; diff reviewed by the manager. Second-entrance freeze proven and fixed (TerrainDrape), dark map edge fixed (outer ground was wound face down). Not viewed: water border. Tag build-mode-wave-0-start = 020cae3. BM0.1 started.
- 2026-12-22 17:50 BM0.1 PASS. Manager reran check, full suite, architecture: all exit 0. Wave 0 accepted and committed. For the user: the game refuses their autosave.res (10 lots, 14 buildings, no community), origin unknown, untouched. Backup of saves, blueprints and settings: D:/projects/Blockscape-user-data-backup-2026-12-22.
- Wave 1 started: BM1.1 high, BM1.2 high, BM1.3 medium, BM1.4 medium S. BM1.1 ends its first turn without .done and is resumed for the gate.
- 2026-12-22 17:55 The app refuses new sessions on automated turns and the user is away, so from Wave 1 tasks run as background agents named bm1-1, bm1-2 and so on (Agent tool, effort and model per the table). Resume one with SendMessage to its name.
- Wave 1 agent ids for SendMessage: BM1.1 a3f7fa1daa837dcda · BM1.2 af4ad67607dc451b0 · BM1.3 aa31aea00d0db07f7 · BM1.4 a2e21f1f7222e8e90. Hourly check is cron job 085cbb3e.
- 2026-12-22 18:03 BM1.1 part 1 done (draft store, district_uid); final gate pending. BM1.4 granted test_hud_binding.gd and test_ux24_minimap.gd. Open risk: a free design from a never-saved district stays on disk but is never offered again; raise at the gate.
- 2026-12-22 18:14 BM1.3 PASS (own report). Carry forward: Shift-releases-snap missing in lot, prop, road and building tools -> BM3.2 (grant needed for the tools outside its scope; BM3.1 for the building tool); bulldoze drag not rolled back on focus loss -> BM6.3 (DemolishTool); cancelled building rotation keeps its angle -> BM3.1. For BM1.1's gate: CONTROLS.md and skills/11 (Home, cursor zoom, Esc order).
- 2026-12-22 18:18 BM1.2 PASS (own report). Behaviour to review at the gate and with the user: saving from a standing building makes a new design; buildings placed from the three creator stock designs can no longer be reshaped with blocks (CR-090) -> BM2.2 should make them block-editable without losing authoring, or offer a converted copy.
- 2026-12-22 18:19 BM1.4 PASS (own report), doing a Controls-page follow-up. BM1.1 resumed for the Wave 1 final gate.
- For BM2.4 (manager's visual review of Wave 1): icons on the selected dark buttons (Select, Apply changes) stay dark and are nearly invisible; the right panel keeps full height when mostly empty, covering the view.
- 2026-12-22 18:39 Wave 1 accepted: BM1.1 gate PASS; manager reran check, architecture, full suite (67225 assertions, 0 failures). Committed and tagged. Wave 2 started.
- Wave 2 agent ids: BM2.1 a44d7501b758278ea · BM2.2 a9e14ac27063869e4 · BM2.3 a02e8193f17419291 · BM2.4 ad197ed5475194fe8.
- 2026-12-22 18:49 BM2.1 part 1 done, gate pending (must remove the PENDING early return in test_new_and_unknown_keys_survive_two_saves). SaveService now moves a refused save to a free slot before a new autosave can overwrite it.
- 2026-12-22 19:20 BM2.4 PASS (own report; full suite 73442, 0 failures). Surface-scope click vs resize handle sent to BM2.2. Gate must still view: entrances and foundations close up in every style, 150% UI scale, title-screen builder.
- 2026-12-22 19:23 BM2.2 PASS (own report); full suite NOT run on its final two edits, so the gate must. Drag p95 33-41 ms at 6 floors, worse above; the plan's target IS under 50 ms -> BM3.1 watch, BM11.2 fix. BM2.4 polish done.
- 2026-12-22 19:23 BM2.3 PASS (own report; never saw a green full suite; nothing downloaded). BM2.1 resumed for the Wave 2 final gate.
- 2026-12-22 19:40 Wave 2 gate FAIL, repair round 1 of 2: BM2.2 (lost door, opening size on door, hand-set windows jump, 21 storeys) and BM2.3 (mipmaps; granted 9 .import files). When both are back, resume BM2.1 for a rerun with one extra full suite allowed.
- 2026-12-22 19:41 BM2.3 repair done (mipmaps on; flicker not remeasured, gate must). For BM5.3: six assets/generated/roads/*.png.import have mipmaps off too; measure and fix, needs a grant.
- 2026-12-22 20:02 BM2.2 repair done (full suite 73729, 0 failures; 300-run fuzz clean). BM2.1 resumed to rerun the gate.
- 2026-12-22 20:16 Wave 2 accepted after one repair round; manager reran check, architecture, full suite (73729, 0 failures). Not repeated after repairs: ten styles on a slope, title builder, 150% scale. Committed and tagged.
