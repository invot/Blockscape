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
