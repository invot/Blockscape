# RB9.3 V report - traffic accuracy and replay cost

- Exact conservation: one 900 vph trip along two directed segments puts exactly 900 vph on each traversed movement and 900 vph total per segment with no volume on the opposite direction; repeated settle/step/settle does not drift.
- Two runs with the same schedule give identical summary and queue rows. Playback speed 1x and 8x keeps the same vehicle count; same-speed replay gives identical vehicle ids and counts.
- Dynamic reroute: removing the used branch reroutes the trip through the open branch; blocking both branches drops the trip instead of ghosting and validate_schedule names the unserved pair.
- Trial at 1x and 8x keeps the same measured baseline/candidate summaries; cancel restores the exact live graph and treasury.
- Test: `bash scripts/test.sh rb9_3_v` 27/0.
- Gaps: movement connectivity is verified for the scored fixture and node/lane routes, not every possible turn combination; worker-thread trial runs and per-lane car-following are out of scope by Jared's instruction.
