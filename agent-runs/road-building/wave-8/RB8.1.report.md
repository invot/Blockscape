# RB8.1 C report - workshop, records and saves

- Scope: automatic entrances/community streets, versioned workshop records/drafts, save/load guards, retry and continue in free build.
- Commands: `bash scripts/check.sh` (756 scripts, 0 parse failures); `bash scripts/test.sh rb8_1_c` (10/0); `bash scripts/test.sh rb8_2_cs` (64/0); `bash scripts/test.sh scenarios` (314/0); `bash scripts/test.sh save` (170/0).
- Records publish only with plan_accepted, measured, demand_id and matching content_version. Save version 2 stores workshop_records/workshop_drafts/workshop_source; version 1 saves pass through. Wrong-version records/drafts are dropped on load. Retry keeps best/draft; free build records the source and keeps records/drafts.
- Wave 8 windowed board exit 0, `RB8 window failures []`, 3 PNGs + windowed.txt in RB8.1.evidence.
- GAP: live mid-play save/load via full world was not exercised in the windowed run; service-level save/load is covered headlessly. Retry/recovery uses the scenario owner, not a separate district transaction.
